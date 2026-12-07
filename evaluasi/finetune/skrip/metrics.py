import json,csv,os,collections as C
S='/private/tmp/claude-501/s/807917444443/scratchpad'
R='/Users/xsmac/Library/Mobile Documents/com~apple~CloudDocs/ITS/S9/KecerdasanWeb_BigData'
K=['Positif','Netral','Negatif']
samp=json.load(open(f'{S}/akurasi30/sampel.json')); ids=[s['id'] for s in samp]
m={'+':'Positif','0':'Netral','-':'Negatif'}; claude={}
for f in range(4):
    t=open(f'{S}/akurasi30/label_{f}.txt').read().split()
    for i in range(0,len(t),2): claude[ids[int(t[i])]]=m[t[i+1]]
sys_={}
sys_['qwen asli (prompt lama)']={s['id']:s['sentimen'] for s in samp}
def norm(v):
    v=str(v or '').strip().capitalize()
    return v if v in K else 'Netral'
for name,f in [('qwen asli (prompt baru)','pred_base_promptbaru.json'),('qwen latih epoch 1','pred_e1.json'),('qwen latih epoch 2','pred_e2.json')]:
    if os.path.exists(f): sys_[name]={k:norm(v.get('sentimen')) for k,v in json.load(open(f)).items()}
gem=None; gf=f'{R}/evaluasi/gemini/hasil_gemini.csv'
if os.path.exists(gf):
    gem={}
    for r in csv.DictReader(open(gf,encoding='utf-8-sig')):
        try: gem[ids[int(r['no'])-1]]=norm(r['label'])
        except Exception: pass
    sys_['Gemini']=gem
sys_['Claude']=claude
def score(pred,ref):
    ks=[i for i in ids if i in pred and i in ref]; n=len(ks)
    a=sum(pred[i]==ref[i] for i in ks)
    pc=C.Counter(ref[i] for i in ks); pq=C.Counter(pred[i] for i in ks)
    pe=sum(pc[k]*pq[k] for k in K)/n/n; po=a/n; kap=(po-pe)/(1-pe)
    cm=C.Counter((ref[i],pred[i]) for i in ks); f1=[]; per={}
    for k in K:
        tp=cm[(k,k)]; P=tp/max(1,sum(cm[(r,k)] for r in K)); Rc=tp/max(1,sum(cm[(k,c)] for c in K))
        f=2*P*Rc/max(1e-9,P+Rc); f1.append(f); per[k]=(P,Rc,f)
    return dict(n=n,acc=po,kappa=kap,macro=sum(f1)/3,per=per,cm=cm)
refs={'Claude':claude}
if gem:
    refs['Gemini']=gem
    refs['Mayoritas (Claude+Gemini sepakat)']={i:claude[i] for i in ids if i in gem and gem[i]==claude[i]}
out={}
for rn,ref in refs.items():
    print(f'\n== Acuan: {rn} (n={len(ref)})')
    for sn,pred in sys_.items():
        if sn==rn or (rn.startswith('Mayoritas') and sn in ('Claude','Gemini')): continue
        s=score(pred,ref); out[(rn,sn)]=s
        print(f"{sn:26s} n={s['n']:3d} acc={s['acc']*100:5.1f}% kappa={s['kappa']:.2f} macroF1={s['macro']*100:5.1f}% | "+
              ' '.join(f"{k[:3]} P{v[0]*100:.0f}/R{v[1]*100:.0f}/F{v[2]*100:.0f}" for k,v in s['per'].items()))
