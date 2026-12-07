"""Jalankan model Ollama di 200 komentar uji (uji.json), konkurensi 4, catat waktu.
Pakai: eval_uji.py <model> <judge|full> <out.json>"""
import json, sys, time, urllib.request, os
from concurrent.futures import ThreadPoolExecutor
sys.path.insert(0, os.path.expanduser('~/.cache/krisis-ram-ft'))
from prompt import system_prompt, system_prompt_judge, user_msg, W
model, mode, out = sys.argv[1], sys.argv[2], sys.argv[3]
uji = json.load(open(f'{W}/uji.json'))
sp = system_prompt_judge() if mode == 'judge' else system_prompt()
def satu(it):
    b = {"model": model, "stream": False, "format": "json", "keep_alive": "10m",
         "options": {"temperature": 0, "num_ctx": 4096},
         "messages": [{"role": "system", "content": sp}, {"role": "user", "content": user_msg(it)}]}
    for _ in range(3):
        try:
            r = json.load(urllib.request.urlopen(urllib.request.Request("http://localhost:11434/api/chat", json.dumps(b).encode(),
                                                 {"Content-Type": "application/json"}), timeout=600))
            return it['id'], json.loads(r['message']['content']), r.get('eval_count', 0)
        except Exception as e:
            err = e
    return it['id'], {'error': str(err)}, 0
satu(uji[0])  # load model
t = time.time()
with ThreadPoolExecutor(4) as ex:
    hasil = list(ex.map(satu, uji))
dt = time.time() - t
json.dump({'model': model, 'mode': mode, 'detik_total': dt, 'detik_per_item': dt / len(uji),
           'rata_token_output': sum(h[2] for h in hasil) / len(hasil),
           'pred': {h[0]: h[1] for h in hasil}}, open(out, 'w'), ensure_ascii=False, indent=1)
print(f'{model} {mode}: {len(uji)} item {dt:.0f}s = {dt/len(uji):.2f} dtk/item, output {sum(h[2] for h in hasil)/len(hasil):.0f} tok')
