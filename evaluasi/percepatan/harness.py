"""Percepatan klasifikasi: tiru alur app Sentimen Lab (penilai + peringkas) dan ukur waktu + label.

Pakai:
  python3 harness.py --set run|uji --judge MODEL [--ringkas seq|par|none] [--conc 4] [--format json|none]
                     [--sp app|pendek] [--batas N] --out hasil/xxx.json

--set run : 381 item hasil crawl run 3D008D45 (database/sentimenlab_crawl/krisis_ram_memory_20261209_181701.json)
--set uji : 400 komentar uji Uji 7/8 (evaluasi/uji7/jalankan_model.py), acuan Claude/Gemini/konsensus
--ringkas : seq = seperti app (penilai dulu, lalu ringkasan 3B untuk teks > 25 kata);
            par = ringkasan 3B dijalankan bersamaan dengan penilai; none = tanpa ringkasan
--format  : json = format:"json" seperti app (grammar); none = tanpa grammar (model tetap diminta JSON)
--sp      : app = system prompt app persis; pendek = system prompt dipadatkan (lihat SP_PENDEK)
Hasil: prediksi per id (tanpa teks komentar) + statistik waktu per panggilan dari Ollama.
"""
import argparse, json, math, re, sys, time, urllib.request
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent.parent
sys.path.insert(0, str(ROOT / "evaluasi/uji7"))
import jalankan_model as uji7  # noqa: E402  (SP app + set uji 400)

CRAWL_RUN = ROOT / "database/sentimenlab_crawl/krisis_ram_memory_20261209_181701.json"
PERINGKAS = "qwen2.5:3b"
BATAS_KATA = 25

SP_APP = uji7.SP
cfg = uji7.cfg
SP_PENDEK = (f'Analis sentimen riset "{cfg["topik"]}", sudut pandang {cfg["perspektif"]}.\n{cfg["panduan"]}\n'
             'Nilai komentarnya, bukan judulnya. aspek_utama: ' + ", ".join(cfg["aspek"]) + '.\n'
             f'relevan=false jika tidak membahas {cfg["topik"]}.\n'
             'Balas JSON: {"sentimen":"Positif|Netral|Negatif","aspek_utama":"...","relevan":true}')


def user_msg(it):
    if it.get("kategori", "Komentar") == "Komentar":
        return f"Sumber: {it['source']} (komentar)\nJudul berita/video: {it['judul']}\nKomentar: {it['isi'][:1200]}"
    s = f"Sumber: {it['source']}\nJudul: {it['judul']}"
    if it["isi"] != it["judul"] and not it["isi"].startswith(it["judul"]):
        s += f"\nIsi: {it['isi'][:800]}"
    return s


def yakin(lp):
    """Peluang token pertama nilai "sentimen" (keyakinan model) + alternatifnya, dari logprobs Ollama."""
    teks = ""
    for t in lp or []:
        if re.search(r'"sentimen"\s*:\s*"$', teks):
            return math.exp(t["logprob"]), {a["token"]: round(math.exp(a["logprob"]), 4) for a in t.get("top_logprobs", [])}
        teks += t["token"]
    return None, {}


JUDGE_URL = ""  # diisi --judge-url: penilai lewat llama-server (speculative decoding), API OpenAI


def chat_llama(system, user, fmt_json):
    b = {"messages": [{"role": "system", "content": system}, {"role": "user", "content": user}],
         "temperature": 0, "cache_prompt": True}
    if fmt_json:
        b["response_format"] = {"type": "json_object"}
    for i in range(3):
        try:
            t = time.time()
            r = json.load(urllib.request.urlopen(urllib.request.Request(
                JUDGE_URL + "/v1/chat/completions", json.dumps(b).encode(), {"Content-Type": "application/json"}), timeout=600))
            tm = r.get("timings", {})
            st = {"prompt_eval_count": tm.get("prompt_n", 0), "prompt_eval_duration": tm.get("prompt_ms", 0) * 1e6,
                  "eval_count": tm.get("predicted_n", 0), "eval_duration": tm.get("predicted_ms", 0) * 1e6,
                  "total_duration": (tm.get("prompt_ms", 0) + tm.get("predicted_ms", 0)) * 1e6, "load_duration": 0,
                  "cache_n": tm.get("cache_n", 0), "draft_n": tm.get("draft_n", 0),
                  "draft_n_accepted": tm.get("draft_n_accepted", 0), "wall": time.time() - t}
            return r["choices"][0]["message"]["content"], st
        except Exception as e:  # noqa: BLE001
            err = e
            time.sleep(1 + i)
    raise RuntimeError(str(err))


def chat(model, system, user, fmt_json, max_tok=None, logprobs=False):
    if JUDGE_URL and model == "@llama":
        return chat_llama(system, user, fmt_json)
    opt = {"temperature": 0, "num_ctx": 4096}
    if max_tok:
        opt["num_predict"] = max_tok
    b = {"model": model, "stream": False, "keep_alive": "30m", "options": opt,
         "messages": [{"role": "system", "content": system}, {"role": "user", "content": user}]}
    if fmt_json:
        b["format"] = "json"
    if logprobs:
        b["logprobs"] = True
        b["top_logprobs"] = 3
    for i in range(3):
        try:
            t = time.time()
            r = json.load(urllib.request.urlopen(urllib.request.Request(
                "http://localhost:11434/api/chat", json.dumps(b).encode(), {"Content-Type": "application/json"}), timeout=600))
            st = {k: r.get(k, 0) for k in ("prompt_eval_count", "prompt_eval_duration", "eval_count", "eval_duration",
                                            "total_duration", "load_duration")}
            st["wall"] = time.time() - t
            if logprobs:
                st["yakin"], st["alternatif"] = yakin(r.get("logprobs"))
            return r["message"]["content"], st
        except Exception as e:  # noqa: BLE001
            err = e
            time.sleep(1 + i)
    raise RuntimeError(str(err))


def parse(content):
    m = re.search(r"\{.*\}", content, re.S)
    try:
        return json.loads(m.group(0) if m else content)
    except Exception:  # noqa: BLE001
        return {"error": content[:200]}


def ringkas(it):
    isi = it["isi"] if it.get("kategori", "Komentar") == "Komentar" else it["judul"]
    if len(isi.split()) <= BATAS_KATA:
        return None
    sys_ = ("Kamu meringkas komentar internet ke Bahasa Indonesia. "
            "Selalu jawab dalam Bahasa Indonesia, walaupun komentarnya berbahasa Inggris.")
    user = (f"Komentar:\n{isi[:1500]}\n\nTulis ringkasan komentar di atas dalam 1 kalimat Bahasa Indonesia sepanjang 10 sampai 25 kata. "
            "Hanya pakai informasi yang ada di komentar, pertahankan pendapat penulisnya. Balas hanya kalimat ringkasannya.")
    _, st = chat(PERINGKAS, sys_, user, False, 90)
    return st


def muat(nama):
    if nama == "run":
        return json.load(open(CRAWL_RUN, encoding="utf-8"))[0]["items"]
    return [dict(it, kategori="Komentar") for it in uji7.set_uji()]


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--set", default="run")
    ap.add_argument("--judge", default="qwen2.5:14b-krisis-ram-v4")
    ap.add_argument("--ringkas", default="seq", choices=["seq", "par", "none"])
    ap.add_argument("--conc", type=int, default=4)
    ap.add_argument("--format", default="json", choices=["json", "none"])
    ap.add_argument("--sp", default="app", choices=["app", "pendek"])
    ap.add_argument("--batas", type=int, default=0)
    ap.add_argument("--logprobs", action="store_true", help="catat keyakinan sentimen (untuk simulasi cascade)")
    ap.add_argument("--cascade", default="", help="penilai kecil dulu (mis. qwen2.5:3b-krisis-ram); yang ragu ke --judge")
    ap.add_argument("--ambang", type=float, default=0.9)
    ap.add_argument("--kelas", default="Negatif,Netral", help="kelas yang boleh diputus penilai kecil")
    ap.add_argument("--judge-url", default="", help="penilai lewat llama-server di URL ini (mis. http://127.0.0.1:8090)")
    ap.add_argument("--out", required=True)
    a = ap.parse_args()
    global JUDGE_URL
    if a.judge_url:
        JUDGE_URL = a.judge_url.rstrip("/")
        a.judge = "@llama"
    items = muat(a.set)
    if a.batas:
        items = items[:a.batas]
    sp = SP_APP if a.sp == "app" else SP_PENDEK
    fmt = a.format == "json"

    kelas = set(a.kelas.split(","))

    def nilai(it):
        """Satu penilaian: langsung --judge, atau cascade (3B dulu, oper ke --judge kalau ragu)."""
        if not a.cascade:
            c, st = chat(a.judge, sp, user_msg(it), fmt, logprobs=a.logprobs)
            return c, st
        c3, s3 = chat(a.cascade, sp, user_msg(it), True, logprobs=True)
        p3 = parse(c3)
        if (str(p3.get("sentimen", "")).capitalize() in kelas and p3.get("relevan", True) is not False
                and (s3.get("yakin") or 0) >= a.ambang):
            s3["oleh"] = "kecil"
            return c3, s3
        c, st = chat(a.judge, sp, user_msg(it), fmt)
        st["oleh"] = "besar"; st["kecil"] = s3
        return c, st

    def satu(it):
        t = time.time()
        rk = None
        if a.ringkas == "par":
            with ThreadPoolExecutor(1) as ex:
                f = ex.submit(ringkas, it)
                c, st = nilai(it)
                rk = f.result()
        else:
            c, st = nilai(it)
            p = parse(c)
            if a.ringkas == "seq" and p.get("relevan", True) is not False:
                rk = ringkas(it)
        return it["id"], parse(c), st, rk, time.time() - t

    # pemanasan: muat model ke memori dulu (tidak dihitung)
    chat(a.judge, sp, "Sumber: tes (komentar)\nJudul berita/video: tes\nKomentar: tes", fmt)
    if a.cascade:
        chat(a.cascade, sp, "Sumber: tes (komentar)\nJudul berita/video: tes\nKomentar: tes", True)
    if a.ringkas != "none":
        chat(PERINGKAS, "Balas singkat.", "tes", False, 5)
    t0 = time.time()
    with ThreadPoolExecutor(a.conc) as ex:
        hasil = list(ex.map(satu, items))
    dt = time.time() - t0
    js = [h[2] for h in hasil]
    rs = [h[3] for h in hasil if h[3]]
    tot = lambda xs, k: sum(x[k] for x in xs)  # noqa: E731
    ring = {
        "item": len(items), "dtk_total": dt, "dtk_per_item": dt / len(items),
        "judge_prompt_tok_rata": tot(js, "prompt_eval_count") / len(js),
        "judge_output_tok_rata": tot(js, "eval_count") / len(js),
        "judge_prompt_dtk_rata": tot(js, "prompt_eval_duration") / 1e9 / len(js),
        "judge_output_dtk_rata": tot(js, "eval_duration") / 1e9 / len(js),
        "judge_total_dtk_rata": tot(js, "total_duration") / 1e9 / len(js),
        "draft_diterima": (sum(x.get("draft_n_accepted", 0) for x in js) / max(1, sum(x.get("draft_n", 0) for x in js))),
        "prompt_tok_dari_cache_rata": sum(x.get("cache_n", 0) for x in js) / len(js),
        "dioper_ke_besar": sum(1 for x in js if x.get("oleh") == "besar"),
        "ringkas_panggilan": len(rs),
        "ringkas_total_dtk_rata": (tot(rs, "total_duration") / 1e9 / len(rs)) if rs else 0,
    }
    out = {"args": vars(a), "ringkasan": ring,
           "pred": {h[0]: h[1] for h in hasil},
           "stat": {h[0]: {"judge": h[2], "ringkas": h[3], "item_dtk": h[4]} for h in hasil}}
    Path(a.out).parent.mkdir(parents=True, exist_ok=True)
    json.dump(out, open(a.out, "w"), ensure_ascii=False, indent=1)
    print(json.dumps({k: round(v, 3) if isinstance(v, float) else v for k, v in ring.items()}))


if __name__ == "__main__":
    main()
