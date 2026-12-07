import json,sys,urllib.request,collections as C,os
sys.path.insert(0,os.path.dirname(__file__))
from prompt import system_prompt,user_msg
S='/private/tmp/claude-501/s/807917444443/scratchpad'
model,out=sys.argv[1],sys.argv[2]
samp=json.load(open(f'{S}/akurasi30/sampel.json')); sp=system_prompt()
res={}
try: res=json.load(open(out))
except Exception: pass
for it in samp:
    if it['id'] in res: continue
    body={"model":model,"stream":False,"format":"json","keep_alive":"20m","options":{"temperature":0,"num_ctx":4096},
          "messages":[{"role":"system","content":sp},{"role":"user","content":user_msg(dict(it,kategori='Komentar'))}]}
    for t in range(3):
        try:
            r=json.load(urllib.request.urlopen(urllib.request.Request("http://localhost:11434/api/chat",json.dumps(body).encode(),{"Content-Type":"application/json"}),timeout=300))
            res[it['id']]=json.loads(r['message']['content']); break
        except Exception as e: print('err',e,flush=True)
    json.dump(res,open(out,'w'),ensure_ascii=False)
print('done',len(res))
