"""Uji 5: label pipeline multi-model lokal (qwen2.5:14b-krisis-ram + qwen2.5:3b) vs Claude, Gemini, dan konsensus.
Label qwen = label yang tersimpan di dataset tugas saat sampel diambil (run Lengkap 7 Des siang), disalin ke kunci_qwen.csv.
Jalankan: ~/.venvs/krisis-ram/bin/python evaluasi/uji5/hitung_uji5.py
"""
import csv
import math
import random
from collections import Counter
from pathlib import Path

HERE = Path(__file__).resolve().parent
K = ["Positif", "Netral", "Negatif"]


def baca(nama, kolom="label"):
    p = HERE / nama
    if not p.exists():
        return None
    return {int(r["no"]): r[kolom].strip().capitalize() for r in csv.DictReader(open(p, encoding="utf-8-sig"))}


kunci = list(csv.DictReader(open(HERE / "kunci_qwen.csv", encoding="utf-8-sig")))
qwen = {int(r["no"]): r["sentimen_qwen"] for r in kunci}
sumber = {int(r["no"]): r["source"] for r in kunci}
claude = baca("label_claude.csv")
gemini = baca("hasil_gemini.csv")
for nama, d in [("Claude", claude), ("Gemini", gemini)]:
    if d is not None:
        salah = {k: v for k, v in d.items() if v not in K}
        assert not salah, f"label {nama} tidak valid: {salah}"
        assert set(d) == set(qwen), f"nomor {nama} tidak lengkap: {len(d)} dari {len(qwen)}"


def metrik(pred, acuan, nos):
    n = len(nos)
    benar = sum(pred[i] == acuan[i] for i in nos)
    acc = benar / n
    pa = Counter(pred[i] for i in nos)
    aa = Counter(acuan[i] for i in nos)
    pe = sum(pa[k] * aa[k] for k in K) / (n * n)
    kappa = (acc - pe) / (1 - pe) if pe < 1 else 1.0
    kelas = {}
    for k in K:
        tp = sum(pred[i] == k and acuan[i] == k for i in nos)
        p = tp / pa[k] if pa[k] else 0.0
        r = tp / aa[k] if aa[k] else 0.0
        kelas[k] = (p, r, 2 * p * r / (p + r) if p + r else 0.0)
    cm = {a: {p: sum(acuan[i] == a and pred[i] == p for i in nos) for p in K} for a in K}
    return {"n": n, "benar": benar, "acc": acc, "kappa": kappa, "macro": sum(v[2] for v in kelas.values()) / 3,
            "kelas": kelas, "cm": cm, "ci": 1.96 * math.sqrt(acc * (1 - acc) / n)}


def bootstrap_macro(pred, acuan, nos, ulang=2000):
    rng = random.Random(5)
    hasil = sorted(metrik(pred, acuan, [rng.choice(nos) for _ in nos])["macro"] for _ in range(ulang))
    return hasil[int(0.025 * ulang)], hasil[int(0.975 * ulang)]


pct = lambda x: f"{x * 100:.1f}%".replace(".", ",")
semua = sorted(qwen)
acuan = [("Claude", claude), ("Gemini", gemini)]
if claude and gemini:
    sepakat = [i for i in semua if claude[i] == gemini[i]]
    acuan.append((f"Konsensus Claude+Gemini (n={len(sepakat)})", {i: claude[i] for i in sepakat}))

print("# Uji 5: pipeline multi-model lokal vs pembanding\n")
print(f"Sampel: {len(semua)} komentar; per sumber {dict(Counter(sumber.values()))}")
print(f"Distribusi label qwen  : {dict(Counter(qwen.values()))}")
for nama, d in acuan:
    if d:
        print(f"Distribusi label {nama.split(' (')[0]:<7}: {dict(Counter(d.values()))}")
print()
print("| Acuan | n | Akurasi qwen | CI 95% | Cohen's κ | Macro-F1 (CI 95% bootstrap) |")
print("|---|---:|---:|---:|---:|---:|")
hasil = {}
for nama, d in acuan:
    if not d:
        continue
    nos = sorted(d)
    m = metrik(qwen, d, nos)
    lo, hi = bootstrap_macro(qwen, d, nos)
    hasil[nama] = m
    print(f"| {nama} | {m['n']} | {pct(m['acc'])} ({m['benar']}/{m['n']}) | ±{pct(m['ci'])} | "
          f"{m['kappa']:.2f}".replace(".", ",") + f" | {pct(m['macro'])} ({pct(lo)}–{pct(hi)}) |")
if claude and gemini:
    m = metrik(gemini, claude, semua)
    print(f"| *Gemini vs Claude (antar-pembanding)* | {m['n']} | {pct(m['acc'])} | ±{pct(m['ci'])} | "
          f"{m['kappa']:.2f}".replace(".", ",") + f" | {pct(m['macro'])} |")

for nama, m in hasil.items():
    print(f"\n## qwen vs {nama}\n")
    print("| Kelas | Precision | Recall | F1 |\n|---|---:|---:|---:|")
    for k in K:
        p, r, f = m["kelas"][k]
        print(f"| {k} | {pct(p)} | {pct(r)} | {pct(f)} |")
    print("\nConfusion matrix (baris = acuan, kolom = qwen)\n")
    print("| | qwen Positif | qwen Netral | qwen Negatif |\n|---|---:|---:|---:|")
    for a in K:
        print(f"| **{a}** | " + " | ".join(str(m["cm"][a][p]) for p in K) + " |")
    d = dict(acuan)[nama]
    print("\nPer sumber: " + ", ".join(
        f"{s} {pct(metrik(qwen, d, [i for i in sorted(d) if sumber[i] == s])['acc'])}"
        for s in ["YouTube", "Hacker News (Comment)", "Bluesky", "Mastodon"]))
