"""Bandingkan prediksi varian vs baseline (run_base.json): kecocokan sentimen, aspek, relevan.
Pakai: python3 banding.py hasil/run_base.json hasil/varian.json [...]"""
import json, sys
base = json.load(open(sys.argv[1]))["pred"]
for f in sys.argv[2:]:
    d = json.load(open(f)); p = d["pred"]; r = d["ringkasan"]
    ids = [i for i in base if i in p]
    s = sum(p[i].get("sentimen") == base[i].get("sentimen") for i in ids)
    a = sum(p[i].get("aspek_utama") == base[i].get("aspek_utama") for i in ids)
    rl = sum((p[i].get("relevan") is not False) == (base[i].get("relevan") is not False) for i in ids)
    err = sum("error" in p[i] for i in ids)
    ext = (f" | output {r['judge_output_tok_rata']:.1f} tok, decode {r['judge_output_dtk_rata']:.2f}s, prefill {r['judge_prompt_dtk_rata']:.2f}s"
           if "judge_output_tok_rata" in r else f" | dioper ke v4 {r.get('dioper_ke_besar')}")
    print(f"{f}: {r['dtk_per_item']:.3f} dtk/item | sentimen sama {s}/{len(ids)} ({s/len(ids)*100:.1f}%) | aspek {a} | relevan {rl} | gagal parse {err}" + ext)
