"""Benchmark tahap "Menyusun kesimpulan" app Sentimen Lab dengan beberapa model Ollama.

Prompt, pemilihan sampel (60 komentar per sentimen), num_ctx 16384, temperature 0.1, dan 3 rangkuman paralel
disalin dari Intelligence.swift (Summarizer.summarize / overall / full). Thinking dimatikan (think: false)
untuk model yang mendukungnya; model lain dipanggil tanpa opsi itu.

Pakai: python3 evaluasi/kesimpulan/bench_kesimpulan.py <run.json dari ~/Library/Application Support/SentimenLab/runs> \
           <keluaran.json> model1 [model2 ...]
"""
import json, subprocess, sys, time, urllib.error, urllib.request
from concurrent.futures import ThreadPoolExecutor

RUN, OUT, MODELS = sys.argv[1], sys.argv[2], sys.argv[3:]
# Batas token keluaran. App tidak membatasi, tapi di uji 9 Des gemma4:e4b (runner mlx + format json) sekali mengulang
# terus sampai timeout 15 menit; dengan batas ini model seperti itu tercatat "terpotong" alih-alih menggantung.
# Keluaran normal cuma ±250-700 token, jadi batas ini tidak memengaruhi model yang berjalan wajar.
BATAS = 3000
d = json.load(open(RUN, encoding="utf-8"))
topik = d["config"]["topik"]
tanya = d.get("pertanyaan")
base = [i for i in d["items"] if i.get("kategori") == "Komentar"] or d["items"]
S = ["Positif", "Netral", "Negatif"]


def pick(items, n=60):
    s = sorted(items, key=lambda i: -(i.get("engagement", 0) + i.get("bobot", 1) * 5))
    if len(s) <= n:
        return s
    per = {}
    for x in s:
        per.setdefault(x["source"], []).append(x)
    out = []
    while len(out) < n and any(per.values()):
        for k in sorted(per):
            if len(out) < n and per[k]:
                out.append(per[k].pop(0))
    return out


def chat(model, system, user):
    body = {"model": model, "stream": False, "format": "json", "keep_alive": "10m",
            "options": {"temperature": 0.1, "num_ctx": 16384, "num_predict": BATAS},
            "messages": [{"role": "system", "content": system}, {"role": "user", "content": user}]}
    for think in (False, None):
        b = dict(body, **({"think": think} if think is not None else {}))
        req = urllib.request.Request("http://127.0.0.1:11434/api/chat", json.dumps(b).encode(),
                                     {"Content-Type": "application/json"})
        try:
            j = json.load(urllib.request.urlopen(req, timeout=900))
            if j.get("done_reason") == "length":
                return {"terpotong": True}, j
            try:
                return json.loads(j["message"]["content"]), j
            except json.JSONDecodeError:
                return {"json_rusak": True}, j
        except urllib.error.HTTPError as e:
            if think is None or e.code != 400:
                raise


def rangkum(model, s):
    it = pick([i for i in base if i["sentimen"] == s])
    baris = []
    for n, i in enumerate(it):
        teks = i["isi"][:260] + ("…" if len(i["isi"]) > 260 else "")
        serupa = f", +{i.get('bobot', 1) - 1} serupa" if i.get("bobot", 1) > 1 else ""
        baris.append(f"[{n + 1}] ({i['source']}, aspek {i['aspek']}{serupa}) {teks}")
    system = (f'Kamu analis opini publik. Kamu akan menerima komentar-komentar bernada {s.upper()} tentang "{topik}".\n'
              'Kelompokkan komentar ke 2-5 tema yang paling sering muncul. Jangan mengarang isi yang tidak ada di komentar.\n'
              'Balas HANYA JSON:\n'
              f'{{"kesimpulan": "2-3 kalimat Bahasa Indonesia: mengapa orang bernada {s.lower()}, apa poin utamanya",\n'
              ' "tema": [{"judul": "maks 6 kata", "penjelasan": "1 kalimat", "nomor": [nomor komentar yang termasuk tema ini]}]}')
    user = (f"Pertanyaan pengguna: {tanya}\n\n" if tanya else "") + "Komentar:\n" + "\n".join(baris)
    t = time.time()
    o, j = chat(model, system, user)
    return {"sentimen": s, "detik": round(time.time() - t, 1), "token_prompt": j.get("prompt_eval_count"),
            "token_keluar": j.get("eval_count"), "sampel": len(it), "gagal": o.get("terpotong") and "terpotong" or o.get("json_rusak") and "json rusak", "kesimpulan": o.get("kesimpulan"),
            "tema": [{"judul": t.get("judul"), "penjelasan": t.get("penjelasan"), "nomor": t.get("nomor")} for t in o.get("tema", [])],
            "teks_sampel": [i["isi"][:260] for i in it]}


try:
    hasil = json.load(open(OUT, encoding="utf-8"))   # model yang sudah diukur di file keluaran disimpan, yang diminta diukur ulang
except (FileNotFoundError, json.JSONDecodeError):
    hasil = {}
for m in MODELS:
    for x in MODELS:
        subprocess.run(["ollama", "stop", x], capture_output=True)
    t0 = time.time()
    chat(m, 'Balas JSON {"ok": true}', "tes")
    muat = time.time() - t0
    t = time.time()
    with ThreadPoolExecutor(3) as ex:
        parts = list(ex.map(lambda s: rangkum(m, s), S))
    t_part = time.time() - t
    n = len(base)
    jumlah = {s: sum(1 for i in base if i["sentimen"] == s) for s in S}
    ringkas = "\n".join(f"{p['sentimen']} {round(100 * jumlah[p['sentimen']] / n)}% ({jumlah[p['sentimen']]} komentar): {p['kesimpulan'] or '-'}" for p in parts)
    sys_umum = ('Kamu analis opini publik. Tulis kesimpulan umum 3-4 kalimat Bahasa Indonesia yang menjawab pertanyaan pengguna\n'
                'berdasarkan rasio sentimen dan rangkuman tiap kelompok. Sebutkan kecenderungan utamanya dengan angka persen. Jangan mengarang.\n'
                'Balas HANYA JSON: {"kesimpulan_umum": "..."}')
    t = time.time()
    u, _ = chat(m, sys_umum, f"Pertanyaan: {tanya or 'Bagaimana opini publik tentang ' + topik + '?'}\nTopik: {topik}\n\n{ringkas}")
    t_umum = time.time() - t
    hasil[m] = {"detik_muat": round(muat, 1), "detik_per_sentimen": round(t_part, 1), "detik_umum": round(t_umum, 1),
                "detik_total": round(t_part + t_umum, 1), "per_sentimen": parts, "kesimpulan_umum": u.get("kesimpulan_umum")}
    print(m, {k: v for k, v in hasil[m].items() if k.startswith("detik")}, flush=True)
    json.dump(hasil, open(OUT, "w", encoding="utf-8"), ensure_ascii=False, indent=1)
for x in MODELS:
    subprocess.run(["ollama", "stop", x], capture_output=True)
