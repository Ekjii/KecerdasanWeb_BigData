"""Uji 7: bandingkan prediksi model penilai (hasil jalankan_model.py) di 400 komentar uji vs Claude, Gemini, konsensus.
Set u4 = sampel Uji 2-4 (evaluasi/gemini/ + perbandingan_run30menit_qwen_vs_claude.csv), set u5 = sampel Uji 5 (evaluasi/uji5/).
Pakai: python3 evaluasi/uji7/hitung_uji7.py pred_a.json [pred_b.json ...] [--bersih] [--salah]
  --bersih : buang komentar uji yang ternyata ikut di data latih model sebelumnya (evaluasi/finetune/data_judge),
             supaya perbandingan antar-versi adil. Data latih v3 (data_judge_v3) sudah bersih dari 400 komentar uji.
"""
import csv, json, re, sys
from collections import Counter
from pathlib import Path

HERE = Path(__file__).resolve().parent
EV = HERE.parent
K = ["Positif", "Netral", "Negatif"]


def baca(p, kolom="label"):
    return {r["no"]: r[kolom].strip().capitalize() for r in csv.DictReader(open(p, encoding="utf-8-sig"))}


def acuan():
    claude, gemini, teks = {}, {}, {}
    c4 = baca(EV / "perbandingan_run30menit_qwen_vs_claude.csv", "sentimen_claude")
    g4 = baca(EV / "gemini/hasil_gemini.csv")
    for r in csv.DictReader(open(EV / "gemini/komentar_uji_200.csv", encoding="utf-8-sig")):
        i = "u4_uji-" + r["no"]; claude[i] = c4[r["no"]]; gemini[i] = g4[r["no"]]; teks[i] = r["komentar"]
    c5 = baca(EV / "uji5/label_claude.csv"); g5 = baca(EV / "uji5/hasil_gemini.csv")
    for r in csv.DictReader(open(EV / "uji5/komentar_uji5_200.csv", encoding="utf-8-sig")):
        i = "u5_" + r["no"]; claude[i] = c5[r["no"]]; gemini[i] = g5[r["no"]]; teks[i] = r["komentar"]
    return claude, gemini, teks


def bocor(teks):
    """ID komentar uji yang teksnya muncul di data latih versi sebelumnya (cocok 60 karakter alfanumerik)."""
    n = lambda s: re.sub(r"[^a-z0-9]", "", s.lower())
    latih = "|".join(n(" ".join(m["content"] for m in json.loads(l)["messages"] if m["role"] == "user"))
                     for f in ["train.jsonl", "valid.jsonl"] for l in open(EV / "finetune/data_judge" / f, encoding="utf-8"))
    hasil = set()
    for i, t in teks.items():
        s = n(t)
        if len(s) >= 20 and (s[:40] if len(s) < 80 else s[20:80]) in latih:
            hasil.add(i)
    return hasil


def metrik(pred, ref, ids):
    n = len(ids); benar = sum(pred[i] == ref[i] for i in ids); acc = benar / n
    pa = Counter(pred[i] for i in ids); aa = Counter(ref[i] for i in ids)
    pe = sum(pa[k] * aa[k] for k in K) / (n * n)
    kelas = {}
    for k in K:
        tp = sum(pred[i] == k and ref[i] == k for i in ids)
        p = tp / pa[k] if pa[k] else 0.0; r = tp / aa[k] if aa[k] else 0.0
        kelas[k] = (p, r, 2 * p * r / (p + r) if p + r else 0.0, tp, pa[k], aa[k])
    return {"n": n, "acc": acc, "kappa": (acc - pe) / (1 - pe), "macro": sum(v[2] for v in kelas.values()) / 3, "kelas": kelas}


if __name__ == "__main__":
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    claude, gemini, teks = acuan()
    kons = {i: claude[i] for i in claude if claude[i] == gemini[i]}
    if "--bersih" in sys.argv:
        b = bocor(teks)
        print(f"Mode bersih: {len(b)} komentar uji ada di data latih versi sebelumnya, dibuang: {sorted(b)}")
        claude, gemini, kons = ({i: v for i, v in d.items() if i not in b} for d in (claude, gemini, kons))
    for f in args:
        d = json.load(open(f, encoding="utf-8"))
        pred = {i: str(v.get("sentimen", "?")).strip().capitalize() for i, v in d["pred"].items()}
        print(f"\n== {d['model']} ({d['detik_per_item']:.2f} dtk/item, {sum(v not in K for v in pred.values())} gagal)")
        print(f"   distribusi: {dict(Counter(pred.values()))}")
        for nama, ref in [("Claude", claude), ("Gemini", gemini), ("Konsensus", kons)]:
            for set_ in ["u4", "u5", "semua"]:
                ids = sorted(i for i in ref if set_ == "semua" or i.startswith(set_))
                m = metrik(pred, ref, ids)
                kp = m["kelas"]["Positif"]
                print(f"   {nama:9} {set_:5} n={m['n']:3} acc={m['acc']*100:5.1f} kappa={m['kappa']:.3f} macroF1={m['macro']*100:5.1f}"
                      f" | Pos P={kp[0]*100:5.1f} R={kp[1]*100:5.1f} ({kp[3]}/{kp[5]}, prediksi {kp[4]})"
                      f" | Neg R={m['kelas']['Negatif'][1]*100:5.1f} Net R={m['kelas']['Netral'][1]*100:5.1f}")
        if "--salah" in sys.argv:
            print("\n   Positif konsensus yang meleset:")
            for i in sorted(kons):
                if kons[i] == "Positif" and pred[i] != "Positif":
                    print(f"   [{i}] -> {pred[i]}: {teks[i][:220]!r}")
