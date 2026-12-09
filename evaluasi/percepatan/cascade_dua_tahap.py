"""Cascade dua tahap, seperti yang akan dipasang di app.

Memori GPU Mac ini (17,8 GiB untuk Ollama) tidak cukup memuat v4 (13,2 GiB dengan 4 paralel) + penilai 3B
(3,7 GiB) + peringkas 3B (2,4 GiB) sekaligus, dan eviction otomatis Ollama sempat macet. Jadi:
  tahap A: semua item dinilai penilai 3B (logprobs); model lain dilepas dulu secara eksplisit
  tahap B: penilai 3B dilepas; item yang ragu dinilai v4, ringkasan 3B jalan bersamaan
Waktu total MENGHITUNG waktu muat/lepas model (berbeda dengan harness.py yang memanaskan model dulu).

Pakai: python3 cascade_dua_tahap.py --set run|uji [--ambang 0.9] [--kelas Negatif,Netral] --out hasil/xxx.json
"""
import argparse, json, time, urllib.request
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

import harness as h

KECIL = "qwen2.5:3b-krisis-ram"
BESAR = "qwen2.5:14b-krisis-ram-v4"


def lepas(model):
    b = json.dumps({"model": model, "keep_alive": 0}).encode()
    urllib.request.urlopen(urllib.request.Request("http://localhost:11434/api/generate", b,
                                                  {"Content-Type": "application/json"}), timeout=120).read()


def dimuat():
    r = json.load(urllib.request.urlopen("http://localhost:11434/api/ps", timeout=10))
    return [m["name"] for m in r.get("models", [])]


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--set", default="run")
    ap.add_argument("--ambang", type=float, default=0.9)
    ap.add_argument("--kelas", default="Negatif,Netral")
    ap.add_argument("--conc", type=int, default=4)
    ap.add_argument("--ringkas", default="par", choices=["par", "none"])
    ap.add_argument("--ringkas-di-a", action="store_true", help="ringkasan dibuat di tahap A (bareng penilai 3B)")
    ap.add_argument("--out", required=True)
    a = ap.parse_args()
    items = h.muat(a.set)
    kelas = set(a.kelas.split(","))
    sp = h.SP_APP

    t0 = time.time()
    for m in dimuat():
        if m != KECIL:
            lepas(m)
    # tahap A
    rk_a = {}

    def a_satu(it):
        if a.ringkas_di_a:
            with ThreadPoolExecutor(1) as ex:
                f = ex.submit(h.ringkas, it)
                c, st = h.chat(KECIL, sp, h.user_msg(it), True, logprobs=True)
                rk_a[it["id"]] = f.result()
        else:
            c, st = h.chat(KECIL, sp, h.user_msg(it), True, logprobs=True)
        return it["id"], h.parse(c), st
    with ThreadPoolExecutor(a.conc) as ex:
        tA = list(ex.map(a_satu, items))
    t1 = time.time()
    putus = {}
    for i, p, st in tA:
        if (str(p.get("sentimen", "")).capitalize() in kelas and p.get("relevan", True) is not False
                and (st.get("yakin") or 0) >= a.ambang):
            putus[i] = (p, st)
    lepas(KECIL)

    # tahap B
    def b_satu(it):
        if a.ringkas_di_a:
            if it["id"] in putus:
                p, st = putus[it["id"]]
                return it["id"], p, dict(st, oleh="kecil"), rk_a.get(it["id"])
            c, st = h.chat(BESAR, sp, h.user_msg(it), True)
            st["oleh"] = "besar"
            return it["id"], h.parse(c), st, rk_a.get(it["id"])
        rk = None
        if it["id"] in putus:
            p, st = putus[it["id"]]
            st = dict(st, oleh="kecil")
            if a.ringkas == "par" and p.get("relevan", True) is not False:
                rk = h.ringkas(it)
            return it["id"], p, st, rk
        with ThreadPoolExecutor(1) as ex:
            f = ex.submit(h.ringkas, it) if a.ringkas == "par" else None
            c, st = h.chat(BESAR, sp, h.user_msg(it), True)
            rk = f.result() if f else None
        st["oleh"] = "besar"
        return it["id"], h.parse(c), st, rk
    with ThreadPoolExecutor(a.conc) as ex:
        hasil = list(ex.map(b_satu, items))
    t2 = time.time()
    ring = {"item": len(items), "dtk_total": t2 - t0, "dtk_per_item": (t2 - t0) / len(items),
            "tahap_a_dtk": t1 - t0, "tahap_b_dtk": t2 - t1, "diputus_kecil": len(putus),
            "dioper_ke_besar": len(items) - len(putus),
            "ringkas_panggilan": sum(1 for x in hasil if x[3])}
    out = {"args": vars(a), "ringkasan": ring, "pred": {x[0]: x[1] for x in hasil},
           "stat": {x[0]: {"judge": x[2], "ringkas": x[3]} for x in hasil}}
    Path(a.out).parent.mkdir(parents=True, exist_ok=True)
    json.dump(out, open(a.out, "w"), ensure_ascii=False, indent=1)
    print(json.dumps({k: round(v, 3) if isinstance(v, float) else v for k, v in ring.items()}))


if __name__ == "__main__":
    main()
