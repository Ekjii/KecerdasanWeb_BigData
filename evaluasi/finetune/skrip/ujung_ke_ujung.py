"""Ukur alur klasifikasi app versi baru secara end-to-end di 200 komentar uji:
judge qwen2.5:14b-krisis-ram (format penilai) -> jika relevan & >25 kata, ringkas pakai qwen2.5:3b. Konkurensi 4 seperti app.
Pembanding: alur lama app = model umum qwen2.5:14b prompt lengkap, satu per satu (konkurensi 1).
Pakai: ujung_ke_ujung.py baru|lama [n]"""
import json, sys, time, urllib.request, os
from concurrent.futures import ThreadPoolExecutor
sys.path.insert(0, os.path.expanduser('~/.cache/krisis-ram-ft'))
from prompt import system_prompt, system_prompt_judge, user_msg, W
from tes_ringkas_prompt import SYS, USER
mode = sys.argv[1]; n = int(sys.argv[2]) if len(sys.argv) > 2 else 200
uji = json.load(open(f'{W}/uji.json'))[:n]
def chat(model, system, user, js, maxtok=None):
    o = {"temperature": 0, "num_ctx": 4096}
    if maxtok: o["num_predict"] = maxtok
    b = {"model": model, "stream": False, "keep_alive": "20m", "options": o,
         "messages": [{"role": "system", "content": system}, {"role": "user", "content": user}]}
    if js: b["format"] = "json"
    r = json.load(urllib.request.urlopen(urllib.request.Request("http://localhost:11434/api/chat", json.dumps(b).encode(),
                                         {"Content-Type": "application/json"}), timeout=600))
    return r['message']['content']
def baru(it):
    p = json.loads(chat("qwen2.5:14b-krisis-ram", system_prompt_judge(), user_msg(it), True))
    if p.get('relevan') is not False and len(it['isi'].split()) > 25:
        p['teks_ringkas'] = chat("qwen2.5:3b", SYS, USER(it['isi'][:1500]), False, 90).strip()
    return p
def lama(it):
    return json.loads(chat("qwen2.5:14b", system_prompt(), user_msg(it), True))
f, par = (baru, 4) if mode == 'baru' else (lama, 1)
f(uji[0])  # muat model
t = time.time()
with ThreadPoolExecutor(par) as ex: hasil = list(ex.map(f, uji))
dt = time.time() - t
print(f'{mode}: {len(uji)} item {dt:.0f}s = {dt/len(uji):.2f} dtk/item (konkurensi {par})')
json.dump({'mode': mode, 'detik_total': dt, 'detik_per_item': dt/len(uji), 'hasil': hasil},
          open(f'{W}/hasil_v2/ujung_{mode}.json', 'w'), ensure_ascii=False, indent=1)
