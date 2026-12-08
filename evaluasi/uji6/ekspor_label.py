"""Uji 6: ambil label dari riwayat app Sentimen Lab untuk membandingkan qwen2.5:14b biasa vs model trained.
Butuh file run di ~/Library/Application Support/SentimenLab/runs (tidak ada di repo). Hasilnya sudah disimpan di folder ini.
Jalankan: python3 evaluasi/uji6/ekspor_label.py
"""
import csv
import json
from pathlib import Path

HERE = Path(__file__).resolve().parent
RUNS = Path.home() / "Library/Application Support/SentimenLab/runs"
RUN = {"biasa": "E2748A5A", "lengkap": "DD6234EF", "demo": "5297504E"}  # ID pendek di app


def muat(kode):
    f = next(RUNS.glob(kode + "*.json"))
    return json.load(open(f, encoding="utf-8"))


data = {k: muat(v) for k, v in RUN.items()}
kom = {k: {i["id"]: i for i in d["items"] if i["kategori"] == "Komentar"} for k, d in data.items()}

with open(HERE / "ringkasan_run.csv", "w", newline="", encoding="utf-8-sig") as f:
    w = csv.writer(f)
    w.writerow(["peran", "id_run", "judul", "model_klasifikasi", "panduan", "keyword_en", "keyword_id", "filter",
                "dikumpulkan", "tidak_relevan", "gagal", "durasi_detik", "komentar", "negatif", "netral", "positif", "aspek_dipakai"])
    for k, d in data.items():
        c, s = d["config"], d["stats"]
        n = {x: sum(i["sentimen"] == x for i in kom[k].values()) for x in ["Negatif", "Netral", "Positif"]}
        w.writerow([k, RUN[k], d["judul"], s.get("modelKlasifikasi"),
                    "Krisis RAM" if "kartel" in c["panduan"] else "umum",
                    len(c["keywordsEN"]), len(c["keywordsID"]), len(c["filterTerms"]),
                    s["dikumpulkan"], s["tidakRelevan"], s["gagal"], round(d["durasi"], 1),
                    len(kom[k]), n["Negatif"], n["Netral"], n["Positif"],
                    "; ".join(f"{a} {sum(i['aspek'] == a for i in kom[k].values())}" for a in c["aspek"])])

ids = sorted(set(kom["biasa"]) & (set(kom["lengkap"]) | set(kom["demo"])))
with open(HERE / "label_banding.csv", "w", newline="", encoding="utf-8-sig") as f:
    w = csv.writer(f)
    w.writerow(["id_post", "source", "sentimen_biasa", "aspek_biasa", "sentimen_lengkap", "aspek_lengkap",
                "sentimen_demo", "aspek_demo"])
    for i in ids:
        b, l, d = kom["biasa"][i], kom["lengkap"].get(i), kom["demo"].get(i)
        w.writerow([i, b["source"], b["sentimen"], b["aspek"], l["sentimen"] if l else "", l["aspek"] if l else "",
                    d["sentimen"] if d else "", d["aspek"] if d else ""])
print(f"{len(ids)} komentar ditulis ke label_banding.csv")
