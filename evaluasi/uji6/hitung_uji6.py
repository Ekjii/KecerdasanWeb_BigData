"""Uji 6: qwen2.5:14b biasa vs qwen2.5:14b-krisis-ram (trained) pada komentar yang sama.
Jalankan: python3 evaluasi/uji6/hitung_uji6.py   (hanya butuh file CSV di repo)
"""
import csv
from collections import Counter
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent.parent
K = ["Negatif", "Netral", "Positif"]
rows = list(csv.DictReader(open(HERE / "label_banding.csv", encoding="utf-8-sig")))
teks = {r["id_post"]: r["isi_komentar"] for r in csv.DictReader(open(ROOT / "database/krisis_ram_komentar.csv", encoding="utf-8-sig"))}
pct = lambda a, b: f"{a / b * 100:.1f}%".replace(".", ",") if b else "–"

print("# Uji 6: qwen2.5:14b biasa vs model trained\n")
for r in csv.DictReader(open(HERE / "ringkasan_run.csv", encoding="utf-8-sig")):
    n = int(r["komentar"])
    dtk = f"{float(r['durasi_detik']) / int(r['dikumpulkan']):.2f}".replace(".", ",")
    print(f"- {r['id_run']} ({r['peran']}): {r['model_klasifikasi']}, panduan {r['panduan']}, "
          f"{n} komentar (Neg {pct(int(r['negatif']), n)}, Net {pct(int(r['netral']), n)}, Pos {pct(int(r['positif']), n)}), "
          f"{dtk} dtk/item; aspek: {r['aspek_dipakai']}")

for t in ["lengkap", "demo"]:
    rs = [r for r in rows if r[f"sentimen_{t}"]]
    n = len(rs)
    sama = sum(r["sentimen_biasa"] == r[f"sentimen_{t}"] for r in rs)
    asp = sum(r["aspek_biasa"] == r[f"aspek_{t}"] for r in rs)
    print(f"\n## biasa vs trained ({t}): {n} komentar sama\n")
    print(f"Sentimen sama {pct(sama, n)} ({sama}/{n}), aspek sama {pct(asp, n)}\n")
    print("| trained \\ biasa | " + " | ".join(K) + " |\n|---|---:|---:|---:|")
    for a in K:
        print(f"| **{a}** | " + " | ".join(str(sum(r[f'sentimen_{t}'] == a and r['sentimen_biasa'] == b for r in rs)) for b in K) + " |")
    per = Counter(r["source"] for r in rs)
    print("\nPer sumber: " + ", ".join(f"{s} {sum(r['sentimen_biasa'] == r[f'sentimen_{t}'] for r in rs if r['source'] == s)}/{c}"
                                     for s, c in per.most_common()))

# sampel Uji 5 yang ikut ter-crawl di run biasa
kunci = {r["id_post"]: r for r in csv.DictReader(open(HERE.parent / "uji5/kunci_qwen.csv", encoding="utf-8-sig"))}
cl = {r["no"]: r["label"].strip().capitalize() for r in csv.DictReader(open(HERE.parent / "uji5/label_claude.csv", encoding="utf-8-sig"))}
ge = {r["no"]: r["label"].strip().capitalize() for r in csv.DictReader(open(HERE.parent / "uji5/hasil_gemini.csv", encoding="utf-8-sig"))}
g = [(kunci[r["id_post"]], r) for r in rows if r["id_post"] in kunci]
print(f"\n## Sampel Uji 5 yang ikut ter-crawl di run biasa: {len(g)} komentar\n")
for nama, acu in [("Claude", cl), ("Gemini", ge)]:
    print(f"- vs {nama}: biasa {sum(r['sentimen_biasa'] == acu[k['no']] for k, r in g)}/{len(g)}, "
          f"trained {sum(k['sentimen_qwen'] == acu[k['no']] for k, r in g)}/{len(g)}")
ks = [(k, r) for k, r in g if cl[k["no"]] == ge[k["no"]]]
print(f"- vs konsensus (n={len(ks)}): biasa {sum(r['sentimen_biasa'] == cl[k['no']] for k, r in ks)}, "
      f"trained {sum(k['sentimen_qwen'] == cl[k['no']] for k, r in ks)}")

print("\n## Contoh beda (trained lengkap -> biasa)\n")
c = Counter()
for r in rows:
    a, b = r["sentimen_lengkap"], r["sentimen_biasa"]
    if a and a != b:
        c[(a, b)] += 1
        if c[(a, b)] <= 2 and r["id_post"] in teks:
            print(f"- {a} -> {b} ({r['source']}): {teks[r['id_post']][:140]}")
print("\nJumlah per arah: " + ", ".join(f"{a}->{b} {n}" for (a, b), n in c.most_common()))
