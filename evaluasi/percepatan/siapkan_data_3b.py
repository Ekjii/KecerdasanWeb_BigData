"""Data latih penilai kecil qwen2.5:3b-krisis-ram (tahap 2 percepatan).

Isi: data latih v4 persis (finetune/data_judge_v4, label Claude, format penilai = prompt app)
     + item dari run app yang dinilai v4 (8772F24C, 53F2738D, 599DC17E, 881BAC9A) yang belum ada di data v4.
Dibuang: 400 komentar uji (Uji 7/8), item run 3D008D45 (dipakai untuk uji kecepatan & kecocokan dengan v4),
         dan semua data Reddit (tidak ada di run ini).
Keluaran: ~/.cache/krisis-ram-ft/data_judge3b/{train,valid}.jsonl
"""
import glob, json, os, random, re, sys
from collections import Counter
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent / "uji7"))
import jalankan_model as uji7  # noqa: E402
sys.path.insert(0, str(HERE))
from harness import SP_APP, user_msg  # noqa: E402

W = Path.home() / ".cache/krisis-ram-ft"
RUNS = Path.home() / "Library/Application Support/SentimenLab/runs"
n = lambda s: re.sub(r"[^a-z0-9]", "", s.lower())[:80]  # noqa: E731

uji = {n(x["isi"]) for x in uji7.set_uji()}
tes = {n(x["isi"]) for x in json.load(open(next(RUNS.glob("3D008D45*.json"))))["items"]}

train = [json.loads(l) for l in open(W / "data_judge_v4/train.jsonl")]
valid = [json.loads(l) for l in open(W / "data_judge_v4/valid.jsonl")]
sudah = set()
for ex in train + valid:
    u = ex["messages"][1]["content"]
    sudah.add(n(re.split(r"\nKomentar: |\nIsi: ", u)[-1]))
    assert ex["messages"][0]["content"] == SP_APP, "system prompt data v4 beda dengan prompt app"

tambah = {}
for pre in ["8772F24C", "53F2738D", "599DC17E", "881BAC9A"]:
    for it in json.load(open(next(RUNS.glob(pre + "*.json"))))["items"]:
        k = n(it["isi"])
        if len(k) < 10 or k in uji or k in tes or k in sudah or "reddit" in it["source"].lower():
            continue
        tambah.setdefault(k, it)

for it in tambah.values():
    jawab = json.dumps({"sentimen": it["sentimen"], "aspek_utama": it["aspek"], "relevan": True}, ensure_ascii=False)
    train.append({"messages": [{"role": "system", "content": SP_APP}, {"role": "user", "content": user_msg(it)},
                               {"role": "assistant", "content": jawab}]})

bocor = sum(n(re.split(r"\nKomentar: |\nIsi: ", ex["messages"][1]["content"])[-1]) in uji for ex in train + valid)
random.Random(3).shuffle(train)
out = W / "data_judge3b"
out.mkdir(exist_ok=True)
for nama, data in [("train", train), ("valid", valid)]:
    with open(out / f"{nama}.jsonl", "w") as f:
        for ex in data:
            f.write(json.dumps(ex, ensure_ascii=False) + "\n")
lab = Counter(json.loads(ex["messages"][2]["content"])["sentimen"] for ex in train)
print(f"train {len(train)} (tambahan v4 {len(tambah)}), valid {len(valid)}, label train {dict(lab)}, cocok teks uji: {bocor}")
