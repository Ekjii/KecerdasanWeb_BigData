"""Uji 7: jalankan satu model penilai Ollama di 400 komentar uji (set Uji 2-4 + set Uji 5), 4 paralel.
Prompt penilai = prompt app untuk preset Krisis RAM. Tidak ada komentar uji yang masuk data latih.
Pakai: python3 evaluasi/uji7/jalankan_model.py <model> <out.json>
Set Uji 2-4 dibaca dari ~/.cache/krisis-ram-ft/uji.json (ada di mesin training), set Uji 5 dari evaluasi/uji5/.
"""
import csv, json, sys, time, urllib.request
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent.parent
cfg = json.load(open(HERE / "config_preset.json", encoding="utf-8"))
k = cfg["konteks"].strip(); asp = ", ".join(f'"{a}"' for a in cfg["aspek"])
SP = (f'Kamu analis sentimen untuk riset "{cfg["topik"]}" ({k}).\nNilai teks dari sudut pandang {cfg["perspektif"]}:\n{cfg["panduan"]}\n'
      f'Untuk komentar, nilai sentimen KOMENTARNYA (bukan judul beritanya).\naspek_utama WAJIB salah satu dari: {asp}.\n'
      f'relevan: true jika teks membahas {cfg["topik"]} atau dampaknya; false jika melenceng dari topik itu.\n'
      'Balas HANYA objek JSON: {"sentimen":"Positif|Netral|Negatif","aspek_utama":"...","relevan":true}')


def set_uji():
    items = []
    for u in json.load(open(Path.home() / ".cache/krisis-ram-ft/uji.json", encoding="utf-8")):
        items.append({"id": "u4_" + str(u["id"]), "source": u["source"], "judul": u["judul"], "isi": u["isi"]})
    for r in csv.DictReader(open(ROOT / "evaluasi/uji5/komentar_uji5_200.csv", encoding="utf-8-sig")):
        items.append({"id": "u5_" + r["no"], "source": r["sumber"], "judul": r["judul"], "isi": r["komentar"]})
    return items


def satu(model, it):
    b = {"model": model, "stream": False, "format": "json", "keep_alive": "20m", "options": {"temperature": 0, "num_ctx": 4096},
         "messages": [{"role": "system", "content": SP},
                      {"role": "user", "content": f"Sumber: {it['source']} (komentar)\nJudul berita/video: {it['judul']}\nKomentar: {it['isi'][:1200]}"}]}
    for _ in range(3):
        try:
            r = json.load(urllib.request.urlopen(urllib.request.Request("http://localhost:11434/api/chat", json.dumps(b).encode(),
                                                                        {"Content-Type": "application/json"}), timeout=600))
            return it["id"], json.loads(r["message"]["content"])
        except Exception as e:
            err = str(e)
    return it["id"], {"error": err}


if __name__ == "__main__":
    model, out = sys.argv[1], sys.argv[2]
    items = set_uji()
    satu(model, items[0])
    t = time.time()
    with ThreadPoolExecutor(4) as ex:
        pred = dict(ex.map(lambda it: satu(model, it), items))
    dt = time.time() - t
    json.dump({"model": model, "detik_per_item": dt / len(items), "pred": pred}, open(out, "w"), ensure_ascii=False, indent=1)
    print(f"{model}: {len(items)} item, {dt / len(items):.2f} dtk/item")
