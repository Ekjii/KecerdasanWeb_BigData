"""Bandingkan hasil eval_uji.py terhadap acuan Claude, Gemini, dan konsensus (Claude=Gemini).
Pakai: metrik_uji.py hasil1.json hasil2.json ..."""
import json, sys, os, collections as C
W = os.path.expanduser('~/.cache/krisis-ram-ft')
K = ['Positif', 'Netral', 'Negatif']
uji = json.load(open(f'{W}/uji.json')); ids = [u['id'] for u in uji]
def norm(v):
    v = str(v or '').strip().capitalize(); return v if v in K else 'Netral'
claude = {u['id']: norm(u['claude']) for u in uji}
gemini = {u['id']: norm(u['gemini']) for u in uji if u.get('gemini')}
kons = {i: claude[i] for i in ids if i in gemini and gemini[i] == claude[i]}
refs = {'Claude': claude, 'Gemini': gemini, 'Konsensus': kons}
def score(pred, ref):
    ks = [i for i in ids if i in pred and i in ref]; n = len(ks)
    a = sum(pred[i] == ref[i] for i in ks)
    pc = C.Counter(ref[i] for i in ks); pq = C.Counter(pred[i] for i in ks)
    pe = sum(pc[k] * pq[k] for k in K) / n / n; po = a / n
    cm = C.Counter((ref[i], pred[i]) for i in ks); f1 = {}
    for k in K:
        tp = cm[(k, k)]; P = tp / max(1, sum(cm[(r, k)] for r in K)); R = tp / max(1, sum(cm[(k, c)] for c in K))
        f1[k] = 2 * P * R / max(1e-9, P + R)
    return dict(n=n, acc=po, kappa=(po - pe) / (1 - pe), mf1=sum(f1.values()) / 3, f1=f1)
sistem = {'qwen asli (run 30 mnt)': {u['id']: norm(u['qwen_lama']) for u in uji}}
info = {}
for f in sys.argv[1:]:
    d = json.load(open(f)); nm = f"{d['model']} [{d['mode']}]"
    sistem[nm] = {k: norm(v.get('sentimen')) for k, v in d['pred'].items()}
    info[nm] = d
hasil = {}
for rn, ref in refs.items():
    print(f'\n== Acuan {rn} (n={len(ref)})')
    for sn, pred in sistem.items():
        s = score(pred, ref); hasil[(rn, sn)] = s
        print(f"  {sn:42s} acc {s['acc']*100:5.1f}%  kappa {s['kappa']:.2f}  macroF1 {s['mf1']*100:5.1f}  "
              + ' '.join(f"{k[:3]}F1 {v*100:.0f}" for k, v in s['f1'].items()))
print('\n== Kecepatan (konkurensi 4)')
for nm, d in info.items():
    print(f"  {nm:42s} {d['detik_per_item']:.2f} dtk/item, output rata {d['rata_token_output']:.0f} tok")
