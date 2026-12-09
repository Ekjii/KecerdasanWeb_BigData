"""Data latih fine-tune model "Menyusun kesimpulan" (qwen3.5:4b) dengan distilasi dari gemma4:12b (guru, thinking mati).

Guru dipilih dari benchmark 9 Des (HASIL.md): kesimpulan gemma4:12b paling rapi dan spesifik, tapi 2,6x lebih lambat.
Prompt sistem & format pesan user disalin persis dari app (Intelligence.swift: Summarizer.summarize / overall),
jadi model hasil latih langsung cocok dipakai app.

Sumber: riwayat run app Sentimen Lab (~/Library/Application Support/SentimenLab/runs), tanpa data Reddit.
Run uji (0D1B5767, 8772F24C) TIDAK dipakai, dan komentar yang teksnya sama dengan komentar run uji ikut dibuang,
supaya benchmark sesudahnya adil.

Run yang setelah disaring tinggal < 50 komentar dilewati. Satu "set" = satu run + satu seed: sampel acak komentar Positif, Netral, Negatif (12-60 per sentimen, lalu diurutkan
seperti Summarizer.pick) → 3 rangkuman guru + 1 kesimpulan umum guru = 4 contoh latih.

Pakai: python3 buat_data_latih.py <folder keluaran> [jumlah_set]
"""
import json, os, random, re, sys, time, urllib.request
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

RUNS = Path.home() / "Library/Application Support/SentimenLab/runs"
UJI = {"0D1B5767", "8772F24C"}
GURU = "gemma4:12b"
S = ["Positif", "Netral", "Negatif"]
OUT = Path(sys.argv[1]); N_SET = int(sys.argv[2]) if len(sys.argv) > 2 else 72
OUT.mkdir(parents=True, exist_ok=True)
norm = lambda t: re.sub(r"[^a-z0-9]", "", t.lower())[:120]


def pick(items, n=60):   # = Summarizer.pick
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


def prompt_rangkum(s, topik, tanya, sample):
    baris = []
    for n, i in enumerate(sample):
        teks = i["isi"][:260] + ("…" if len(i["isi"]) > 260 else "")
        serupa = f", +{i.get('bobot', 1) - 1} serupa" if i.get("bobot", 1) > 1 else ""
        baris.append(f"[{n + 1}] ({i['source']}, aspek {i['aspek']}{serupa}) {teks}")
    system = (f'Kamu analis opini publik. Kamu akan menerima komentar-komentar bernada {s.upper()} tentang "{topik}".\n'
              'Kelompokkan komentar ke 2-5 tema yang paling sering muncul. Jangan mengarang isi yang tidak ada di komentar.\n'
              'Balas HANYA JSON:\n'
              f'{{"kesimpulan": "2-3 kalimat Bahasa Indonesia: mengapa orang bernada {s.lower()}, apa poin utamanya",\n'
              ' "tema": [{"judul": "maks 6 kata", "penjelasan": "1 kalimat", "nomor": [nomor komentar yang termasuk tema ini]}]}')
    user = (f"Pertanyaan pengguna: {tanya}\n\n" if tanya else "") + "Komentar:\n" + "\n".join(baris)
    return system, user


SYS_UMUM = ('Kamu analis opini publik. Tulis kesimpulan umum 3-4 kalimat Bahasa Indonesia yang menjawab pertanyaan pengguna\n'
            'berdasarkan rasio sentimen dan rangkuman tiap kelompok. Sebutkan kecenderungan utamanya dengan angka persen. Jangan mengarang.\n'
            'Balas HANYA JSON: {"kesimpulan_umum": "..."}')


def chat(system, user):
    b = {"model": GURU, "stream": False, "format": "json", "think": False, "keep_alive": "30m",
         "options": {"temperature": 0.1, "num_ctx": 16384, "num_predict": 3000},
         "messages": [{"role": "system", "content": system}, {"role": "user", "content": user}]}
    for _ in range(2):
        try:
            r = json.load(urllib.request.urlopen(urllib.request.Request(
                "http://127.0.0.1:11434/api/chat", json.dumps(b).encode(), {"Content-Type": "application/json"}), timeout=900))
            if r.get("done_reason") == "length":
                continue
            return json.loads(r["message"]["content"])
        except Exception:
            time.sleep(2)
    return None


def bersihkan(o, n):
    """Validasi & rapikan jawaban guru seperti app: nomor 1..n, tidak dobel antar tema, minimal 2 tema."""
    if not isinstance(o, dict) or not isinstance(o.get("kesimpulan"), str) or not o["kesimpulan"].strip():
        return None
    tema, dipakai = [], set()
    for t in o.get("tema") or []:
        if not isinstance(t, dict) or not isinstance(t.get("judul"), str):
            continue
        nomor = []
        for x in t.get("nomor") or []:
            try:
                x = int(x)
            except (TypeError, ValueError):
                continue
            if 1 <= x <= n and x not in dipakai and x not in nomor:
                nomor.append(x)
        if not nomor:
            continue
        dipakai.update(nomor)
        tema.append({"judul": t["judul"].strip(), "penjelasan": str(t.get("penjelasan", "")).strip(), "nomor": nomor})
    if not 2 <= len(tema) <= 5:
        return None
    return {"kesimpulan": o["kesimpulan"].strip(), "tema": tema}


# --- kumpulkan komentar per run (tanpa run uji, tanpa teks yang muncul di run uji, tanpa Reddit)
runs, teks_uji = [], set()
for f in sorted(RUNS.glob("*.json")):
    d = json.load(open(f, encoding="utf-8"))
    kom = [i for i in d["items"] if i.get("kategori") == "Komentar"] or d["items"]
    if f.name[:8] in UJI:
        teks_uji.update(norm(i["isi"]) for i in kom)
    else:
        runs.append((f.name[:8], d, kom))
data_run = []
for kode, d, kom in runs:
    kom = [i for i in kom if "reddit" not in i["source"].lower() and norm(i["isi"]) not in teks_uji]
    per = {s: [i for i in kom if i["sentimen"] == s] for s in S}
    total_bobot = sum(i.get("bobot", 1) for i in kom)
    pct = {s: round(100 * sum(i.get("bobot", 1) for i in per[s]) / total_bobot) for s in S}
    jml = {s: sum(i.get("bobot", 1) for i in per[s]) for s in S}
    data_run.append({"kode": kode, "topik": d["config"]["topik"], "tanya": d.get("pertanyaan"), "per": per, "pct": pct, "jml": jml})
    print(kode, {s: len(per[s]) for s in S}, flush=True)

# --- susun set
rng = random.Random(9)
jobs, sets = [], []
# run kecil (komentarnya hampir semua sama dengan run uji) dilewati; run lain dipilih berbobot akar jumlah komentar
data_run = [r for r in data_run if sum(len(v) for v in r["per"].values()) >= 50]
bobot_run = [sum(len(v) for v in r["per"].values()) ** 0.5 for r in data_run]
print("run dipakai:", [r["kode"] for r in data_run], flush=True)
for k in range(N_SET):
    r = rng.choices(data_run, weights=bobot_run)[0]
    st = {"run": r["kode"], "seed": k, "part": {}}
    for s in S:
        pool = r["per"][s]
        if len(pool) < 8:
            continue
        n = rng.randint(min(12, len(pool)), min(60, len(pool)))
        sample = pick(rng.sample(pool, n))
        system, user = prompt_rangkum(s, r["topik"], r["tanya"], sample)
        jobs.append((k, s, system, user, len(sample)))
    st["r"] = r
    sets.append(st)

hasil_rangkum = {}
t0 = time.time()


def kerja(job):
    k, s, system, user, n = job
    return k, s, system, user, bersihkan(chat(system, user), n)


with ThreadPoolExecutor(4) as ex:
    for i, (k, s, system, user, o) in enumerate(ex.map(kerja, jobs), 1):
        hasil_rangkum[(k, s)] = (system, user, o)
        if i % 10 == 0:
            print(f"rangkuman {i}/{len(jobs)} · {time.time() - t0:.0f} dtk", flush=True)

contoh = []
for (k, s), (system, user, o) in hasil_rangkum.items():
    if o:
        contoh.append({"jenis": "rangkum", "set": k, "sentimen": s, "messages": [
            {"role": "system", "content": system}, {"role": "user", "content": user},
            {"role": "assistant", "content": json.dumps(o, ensure_ascii=False)}]})


def umum(st):
    k, r = st["seed"], st["r"]
    parts = {s: hasil_rangkum.get((k, s), (None, None, None))[2] for s in S}
    ringkas = "\n".join(f"{s} {r['pct'][s]}% ({r['jml'][s]} komentar): {(parts[s] or {}).get('kesimpulan') or '-'}" for s in S)
    user = f"Pertanyaan: {r['tanya'] or 'Bagaimana opini publik tentang ' + r['topik'] + '?'}\nTopik: {r['topik']}\n\n{ringkas}"
    o = chat(SYS_UMUM, user)
    if isinstance(o, dict) and isinstance(o.get("kesimpulan_umum"), str) and o["kesimpulan_umum"].strip():
        return {"jenis": "umum", "set": k, "messages": [
            {"role": "system", "content": SYS_UMUM}, {"role": "user", "content": user},
            {"role": "assistant", "content": json.dumps({"kesimpulan_umum": o["kesimpulan_umum"].strip()}, ensure_ascii=False)}]}


with ThreadPoolExecutor(4) as ex:
    contoh += [c for c in ex.map(umum, sets) if c]

json.dump(contoh, open(OUT / "contoh_guru.json", "w", encoding="utf-8"), ensure_ascii=False, indent=1)
gagal = sum(1 for v in hasil_rangkum.values() if not v[2])
print(f"SELESAI: {len(contoh)} contoh ({sum(c['jenis'] == 'rangkum' for c in contoh)} rangkuman, "
      f"{sum(c['jenis'] == 'umum' for c in contoh)} umum), rangkuman ditolak {gagal}, {time.time() - t0:.0f} dtk", flush=True)
