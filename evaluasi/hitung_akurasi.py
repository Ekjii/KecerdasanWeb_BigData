"""Hitung akurasi qwen2.5:14b terhadap label manusia.

Label manusia = isian "Label kamu" di lembar_cek_sentimen.xlsx (67 komentar yang labelnya beda antara qwen & Claude).
Untuk 153 komentar yang labelnya SAMA antara qwen & Claude, label itu dianggap benar (asumsi, disebut di laporan).

Jalankan:  ~/.venvs/krisis-ram/bin/python evaluasi/hitung_akurasi.py  (butuh openpyxl)
"""
import csv
import sys
from pathlib import Path

from openpyxl import load_workbook

HERE = Path(__file__).resolve().parent
K = ["Positif", "Netral", "Negatif"]


def norm(v):
    s = str(v or "").strip().lower()
    if s.startswith("pos"):
        return "Positif"
    if s.startswith("neg"):
        return "Negatif"
    if s.startswith("net") or s.startswith("neu"):
        return "Netral"
    return None


rows = list(csv.DictReader(open(HERE / "perbandingan_qwen_vs_claude.csv", encoding="utf-8")))
ws = load_workbook(HERE / "lembar_cek_sentimen.xlsx", data_only=True)["Lembar Cek"]
manusia = {}
kosong = []
for r in ws.iter_rows(min_row=2, values_only=True):
    if r[1] is None:
        continue
    lab = norm(r[5])
    if lab:
        manusia[str(r[1])] = lab
    else:
        kosong.append(r[0])
if kosong:
    print(f"Belum diisi/tidak valid: {len(kosong)} baris (No {kosong[:15]}{'…' if len(kosong) > 15 else ''})")
    if len(manusia) == 0:
        sys.exit(1)

gold, qwen, claude = [], [], []
for r in rows:
    if r["sama"] == "ya":
        g = r["sentimen_qwen"]
    elif r["nomor"] in manusia:
        g = manusia[r["nomor"]]
    else:
        continue  # belum dinilai
    gold.append(g)
    qwen.append(r["sentimen_qwen"])
    claude.append(r["sentimen_claude"])

n = len(gold)


def laporan(nama, pred):
    benar = sum(a == b for a, b in zip(gold, pred))
    print(f"\n{nama}: akurasi {benar}/{n} = {benar * 100 / n:.1f}%")
    f1s = []
    for k in K:
        tp = sum(g == k and p == k for g, p in zip(gold, pred))
        prec = tp / max(1, sum(p == k for p in pred))
        rec = tp / max(1, sum(g == k for g in gold))
        f1 = 2 * prec * rec / max(1e-9, prec + rec)
        f1s.append(f1)
        print(f"  {k:8s} precision {prec * 100:5.1f}%  recall {rec * 100:5.1f}%  F1 {f1 * 100:5.1f}%")
    print(f"  macro-F1 {sum(f1s) / 3 * 100:.1f}%")
    print("  confusion (baris = label manusia, kolom = prediksi):")
    print("            " + "".join(f"{k:>10}" for k in K))
    for a in K:
        print(f"  {a:>8}  " + "".join(f"{sum(g == a and p == b for g, p in zip(gold, pred)):10d}" for b in K))


print(f"Dinilai: {n}/220 komentar ({len(manusia)} dari lembar cek + {sum(r['sama'] == 'ya' for r in rows)} yang qwen & Claude sepakat)")
laporan("qwen2.5:14b", qwen)
laporan("Claude (pembanding)", claude)
