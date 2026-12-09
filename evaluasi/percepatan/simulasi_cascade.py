"""Simulasi penilai bertingkat (cascade): penilai kecil 3B dulu, yang ragu dioper ke v4.

Pakai: python3 simulasi_cascade.py <pred_3b_uji.json> <pred_3b_run.json>
  pred_3b_*  : hasil harness.py --judge qwen2.5:3b-krisis-ram --logprobs (berisi keyakinan sentimen)
  acuan v4   : evaluasi/uji7/pred_v4.json (400 komentar uji) dan hasil/run_base.json (381 item run 3D008D45)
Metrik vs konsensus Claude+Gemini memakai 379 komentar uji bersih (sama dengan Uji 8, hitung_uji7.py --bersih).
Aturan: item dioper ke v4 kalau keyakinan < ambang, kalau 3B bilang tidak relevan, atau kelasnya tidak termasuk
kelas yang boleh diputus 3B. Patokan lolos: macro-F1 & recall Positif vs konsensus tidak turun > 1 poin dari v4,
dan label sama dengan v4 >= 97% di 381 item run.
"""
import json, sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent / "uji7"))
import hitung_uji7 as h  # noqa: E402

K = ["Positif", "Netral", "Negatif"]
sen = lambda v: str(v.get("sentimen", "?")).strip().capitalize()  # noqa: E731


def gabung(p3, s3, pv4, kelas, ambang):
    out, oper = {}, 0
    for i, v in p3.items():
        y = (s3.get(i, {}).get("judge") or {}).get("yakin")
        ok = (sen(v) in kelas and v.get("relevan", True) is not False and y is not None and y >= ambang)
        if ok:
            out[i] = sen(v)
        else:
            out[i] = sen(pv4[i]); oper += 1
    return out, oper / len(p3)


def main():
    u3, r3 = json.load(open(sys.argv[1])), json.load(open(sys.argv[2]))
    v4u = json.load(open(HERE.parent / "uji7/pred_v4.json"))["pred"]
    v4r = json.load(open(HERE / "hasil/run_base.json"))["pred"]
    claude, gemini, teks = h.acuan()
    kons = {i: claude[i] for i in claude if claude[i] == gemini[i]}
    b = h.bocor(teks)
    ids = sorted(i for i in kons if i not in b)
    ref = h.metrik({i: sen(v) for i, v in v4u.items()}, kons, ids)
    rp = ref["kelas"]["Positif"][1]
    print(f"v4 sendiri : macroF1 {ref['macro']*100:.1f} acc {ref['acc']*100:.1f} kappa {ref['kappa']:.3f} recall Pos {rp*100:.1f} (n={len(ids)})")
    m3 = h.metrik({i: sen(v) for i, v in u3["pred"].items()}, kons, ids)
    print(f"3B sendiri : macroF1 {m3['macro']*100:.1f} acc {m3['acc']*100:.1f} kappa {m3['kappa']:.3f} "
          f"recall Pos {m3['kelas']['Positif'][1]*100:.1f}; sama dgn v4 di run: "
          f"{sum(sen(r3['pred'][i]) == sen(v4r[i]) for i in v4r)}/{len(v4r)}")
    print("\nkelas yang boleh diputus 3B | ambang | dioper uji/run | macroF1 | acc | rec Pos | sama v4 (run) | lolos")
    for kelas in (["Negatif"], ["Negatif", "Netral"], K):
        for amb in (0.5, 0.8, 0.9, 0.95, 0.98, 0.99, 0.995):
            gu, ou = gabung(u3["pred"], u3["stat"], v4u, kelas, amb)
            gr, orr = gabung(r3["pred"], r3["stat"], v4r, kelas, amb)
            m = h.metrik(gu, kons, ids)
            sama = sum(gr[i] == sen(v4r[i]) for i in v4r) / len(v4r)
            rpos = m["kelas"]["Positif"][1]
            lolos = m["macro"] >= ref["macro"] - 0.01 and rpos >= rp - 0.01 and sama >= 0.97
            print(f"{'+'.join(k[:3] for k in kelas):11} | {amb:5} | {ou*100:4.0f}% / {orr*100:4.0f}% | {m['macro']*100:5.1f} | "
                  f"{m['acc']*100:5.1f} | {rpos*100:5.1f} | {sama*100:5.1f}% | {'YA' if lolos else '-'}")


if __name__ == "__main__":
    main()
