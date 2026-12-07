"""Uji 5: sampel acak berlapis 200 komentar (target 50 per sumber) dari dataset tugas (run Lengkap 7 Des 2026).
Komentar yang pernah masuk data latih fine-tune atau sampel uji lama dibuang dulu, supaya ujinya adil.
Kalau satu sumber sisanya kurang dari 50 (Mastodon), semua diambil dan kekurangannya dibagi rata ke sumber lain.
Output:
  komentar_uji5_200.csv  -> no, sumber, judul, komentar (TANPA label; untuk Claude & Gemini)
  kunci_qwen.csv         -> no, id_post, source, sentimen_qwen, aspek_qwen (jangan dibuka sebelum label pembanding selesai)
"""
import csv, json, random, re, glob
from pathlib import Path

HERE = Path(__file__).resolve().parent
EV = HERE.parent
DATA = EV.parent / "database" / "krisis_ram_komentar.csv"
SEED, TOTAL = 5, 200
SUMBER = ["YouTube", "Hacker News (Comment)", "Bluesky", "Mastodon"]

norm = lambda s: re.sub(r"\s+", " ", str(s)).strip().lower()[:150]

def teks_latih():
    seen = set()
    for f in glob.glob(str(EV / "finetune" / "data*" / "*.jsonl")):
        for line in open(f, encoding="utf-8"):
            for m in json.loads(line)["messages"]:
                if m["role"] != "user":
                    continue
                k = re.search(r"\nKomentar: (.*)", m["content"], re.S)
                j = re.search(r"\nJudul: (.*?)(\n|$)", m["content"], re.S)
                seen.add(norm(k.group(1) if k else (j.group(1) if j else m["content"])))
    for f in ["label_pool.json", "uji.json"]:
        p = EV / "finetune" / "label_tambahan" / f
        if p.exists():
            for it in json.load(open(p, encoding="utf-8")):
                if isinstance(it, dict) and it.get("isi"):
                    seen.add(norm(it["isi"]))
    for r in csv.DictReader(open(EV / "gemini" / "komentar_uji_200.csv", encoding="utf-8-sig")):
        seen.add(norm(r["komentar"]))
    return seen

seen = teks_latih()
rows = list(csv.DictReader(open(DATA, encoding="utf-8-sig")))
bersih = [r for r in rows if norm(r["isi_komentar"]) not in seen]
rng = random.Random(SEED)
pools = {s: [r for r in bersih if r["source"] == s] for s in SUMBER}
kuota = {s: min(TOTAL // len(SUMBER), len(pools[s])) for s in SUMBER}
while sum(kuota.values()) < TOTAL:   # bagi rata kekurangan ke sumber yang masih punya sisa
    for s in SUMBER:
        if sum(kuota.values()) < TOTAL and kuota[s] < len(pools[s]) and len(pools[s]) > TOTAL // len(SUMBER):
            kuota[s] += 1
sampel = []
for s in SUMBER:
    sampel += rng.sample(pools[s], kuota[s])
rng.shuffle(sampel)

with open(HERE / "komentar_uji5_200.csv", "w", encoding="utf-8-sig", newline="") as f:
    w = csv.writer(f)
    w.writerow(["no", "sumber", "judul", "komentar"])
    for i, r in enumerate(sampel, 1):
        w.writerow([i, r["source"], r["judul_berita"], r["isi_komentar"]])
with open(HERE / "kunci_qwen.csv", "w", encoding="utf-8-sig", newline="") as f:
    w = csv.writer(f)
    w.writerow(["no", "id_post", "source", "sentimen_qwen", "aspek_qwen"])
    for i, r in enumerate(sampel, 1):
        w.writerow([i, r["id_post"], r["source"], r["sentimen_komentar"], r["aspek_utama"]])

print(f"dataset {len(rows)} komentar, {len(rows) - len(bersih)} dibuang karena pernah dipakai latih/uji, "
      f"sisa {len(bersih)}; sampel {len(sampel)} {kuota} seed {SEED}")
