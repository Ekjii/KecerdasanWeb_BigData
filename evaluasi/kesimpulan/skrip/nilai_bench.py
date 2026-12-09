"""Nilai keluaran bench_kesimpulan.py: metrik otomatis + juri buta qwen2.5:14b (bukan guru, keluarga beda).

Metrik per rangkuman sentimen: JSON sah, jumlah tema (aturan 2-5), cakupan (komentar sampel yang masuk ≥1 tema),
nomor ganda (komentar di >1 tema), nomor di luar jangkauan, judul > 6 kata.
Juri: untuk tiap sentimen, rangkuman model A vs B (urutan ditukar 2x supaya adil) + daftar komentar aslinya;
juri memilih mana yang lebih setia ke komentar, lebih spesifik, dan nadanya cocok dengan sentimennya.
Pakai: python3 nilai_bench.py <model A> <model B> bench1.json [bench2.json ...]
"""
import json, sys, urllib.request

A, B, FILES = sys.argv[1], sys.argv[2], sys.argv[3:]
JURI = "qwen2.5:14b"


def metrik(p):
    if p.get("gagal"):
        return {"gagal": 1}
    n = p["sampel"]; nomor = [x for t in p["tema"] for x in (t.get("nomor") or []) if isinstance(x, int)]
    sah = [x for x in nomor if 1 <= x <= n]
    return {"gagal": 0, "tema": len(p["tema"]), "tema_ok": int(2 <= len(p["tema"]) <= 5),
            "cakupan": len(set(sah)) / n if n else 0, "ganda": len(sah) - len(set(sah)), "luar": len(nomor) - len(sah),
            "judul_panjang": sum(1 for t in p["tema"] if len((t.get("judul") or "").split()) > 6)}


def teks(p):
    return json.dumps({"kesimpulan": p.get("kesimpulan"), "tema": [{"judul": t["judul"], "penjelasan": t["penjelasan"],
                       "jumlah_komentar": len(t.get("nomor") or [])} for t in p["tema"]]}, ensure_ascii=False, indent=1)


def juri(sent, komentar, r1, r2):
    sys_ = ("Kamu penilai ketat. Ada komentar-komentar bernada " + sent.upper() + " dan dua rangkuman (R1, R2) dari komentar itu. "
            "Pilih rangkuman yang lebih baik: (1) setia ke isi komentar, tidak mengarang; (2) tema spesifik dan tidak tumpang tindih; "
            "(3) nada kesimpulan dan judul tema cocok dengan sentimen " + sent.upper() + "; (4) bahasa Indonesia jelas. "
            'Balas HANYA JSON: {"alasan": "1-2 kalimat", "pilihan": "R1" atau "R2" atau "seri"}')
    user = "Komentar:\n" + "\n".join(f"[{i+1}] {k}" for i, k in enumerate(komentar)) + f"\n\nR1:\n{r1}\n\nR2:\n{r2}"
    b = {"model": JURI, "stream": False, "format": "json", "keep_alive": "10m",
         "options": {"temperature": 0, "num_ctx": 16384}, "messages": [{"role": "system", "content": sys_}, {"role": "user", "content": user}]}
    r = json.load(urllib.request.urlopen(urllib.request.Request("http://127.0.0.1:11434/api/chat", json.dumps(b).encode(),
                                                                {"Content-Type": "application/json"}), timeout=900))
    return json.loads(r["message"]["content"]).get("pilihan", "seri")


skor = {A: 0.0, B: 0.0}; tot = {A: {}, B: {}}; waktu = {A: [], B: []}
for f in FILES:
    d = json.load(open(f, encoding="utf-8"))
    for m in (A, B):
        waktu[m].append(d[m]["detik_total"])
        for p in d[m]["per_sentimen"]:
            for k, v in metrik(p).items():
                tot[m].setdefault(k, []).append(v)
    for pa, pb in zip(d[A]["per_sentimen"], d[B]["per_sentimen"]):
        if pa.get("gagal") or pb.get("gagal"):
            continue
        s, kom = pa["sentimen"], pa["teks_sampel"]
        for r1, r2, m1, m2 in ((teks(pa), teks(pb), A, B), (teks(pb), teks(pa), B, A)):
            v = juri(s, kom, r1, r2)
            if v == "R1": skor[m1] += 1
            elif v == "R2": skor[m2] += 1
            else: skor[m1] += .5; skor[m2] += .5
            print(f"{f.split('/')[-1]} {s}: R1={m1} R2={m2} → {v}", flush=True)
print()
for m in (A, B):
    t = tot[m]; avg = lambda k: sum(t.get(k, [0])) / max(1, len(t.get(k, [])))
    print(f"{m}: waktu total {waktu[m]} dtk | gagal {sum(t['gagal'])} | tema rata2 {avg('tema'):.1f} | tema 2-5 {avg('tema_ok'):.0%} | "
          f"cakupan {avg('cakupan'):.0%} | nomor ganda {sum(t.get('ganda', []))} | di luar {sum(t.get('luar', []))} | "
          f"judul >6 kata {sum(t.get('judul_panjang', []))} | juri {skor[m]:.1f}")
