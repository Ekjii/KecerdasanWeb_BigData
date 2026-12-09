"""contoh_guru.json (buat_data_latih.py) → train.jsonl / valid.jsonl format chat untuk mlx-lm.
Valid = set dengan seed % 10 == 0 (satu set utuh: 3 rangkuman + 1 umum masuk bagian yang sama).
Pakai: python3 siapkan_data.py <contoh_guru.json> <folder data>
"""
import json, sys
from pathlib import Path
contoh = json.load(open(sys.argv[1], encoding="utf-8"))
out = Path(sys.argv[2]); out.mkdir(parents=True, exist_ok=True)
tr = [c for c in contoh if c["set"] % 10 != 0]; va = [c for c in contoh if c["set"] % 10 == 0]
for nama, isi in [("train", tr), ("valid", va)]:
    with open(out / f"{nama}.jsonl", "w", encoding="utf-8") as f:
        for c in isi:
            f.write(json.dumps({"messages": c["messages"]}, ensure_ascii=False) + "\n")
print(f"train {len(tr)}, valid {len(va)}")
