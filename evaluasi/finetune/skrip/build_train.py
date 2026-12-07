import json,random,os,collections as C
os.environ['PANDUAN']='baru'
from prompt import system_prompt,user_msg
ASP=["Harga","Stok & Suplai","Dampak AI/HBM","Performa/Teknis"]
p=json.load(open('pool.json')); q=json.load(open('qwen_crawl.json')); sp=system_prompt()
def fix_asp(a):
    a=(a or '').strip()
    for x in ASP:
        if x.lower()==a.lower() or x.lower() in a.lower() or a.lower() in x.lower() and a: return x
    return 'Harga'
rows=[]; rel=C.Counter()
for it in p:
    if it['origin']=='crawl_lengkap':
        o=q.get(it['id'])
        if not o: continue
        asp,ring,relevan=o.get('aspek_utama'),o.get('teks_ringkas',''),o.get('relevan',True)
        relevan=not (relevan is False or str(relevan).lower()=='false')
    else:
        asp,ring,relevan=it['aspek'],it['ringkas'],True
    ring=' '.join(str(ring).split()) or it['judul'][:120]
    ans=json.dumps({"sentimen":it['gold'],"aspek_utama":fix_asp(asp),"teks_ringkas":ring,"relevan":relevan},ensure_ascii=False)
    rel[relevan]+=1
    rows.append({"messages":[{"role":"system","content":sp},{"role":"user","content":user_msg(it)},{"role":"assistant","content":ans}]})
random.seed(1); random.shuffle(rows)
nv=max(40,len(rows)//10)
os.makedirs('data',exist_ok=True)
with open('data/valid.jsonl','w') as f:
    for r in rows[:nv]: f.write(json.dumps(r,ensure_ascii=False)+'\n')
with open('data/train.jsonl','w') as f:
    for r in rows[nv:]: f.write(json.dumps(r,ensure_ascii=False)+'\n')
print('train',len(rows)-nv,'valid',nv,'relevan',dict(rel))
print(rows[0]['messages'][2]['content'])
