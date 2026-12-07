"""Ukur throughput klasifikasi Ollama dengan beberapa request bersamaan.
Pakai: bench_paralel.py <model> <full|judge> <n_item> <konkurensi...>"""
import json, sys, time, urllib.request, os
from concurrent.futures import ThreadPoolExecutor
sys.path.insert(0, os.path.expanduser('~/.cache/krisis-ram-ft'))
from prompt import system_prompt, system_prompt_judge, user_msg, W

model, mode, n = sys.argv[1], sys.argv[2], int(sys.argv[3])
konk = [int(x) for x in sys.argv[4:]] or [1, 2, 4]
uji = json.load(open(f'{W}/uji.json'))
sp = system_prompt_judge() if mode == 'judge' else system_prompt()


def satu(it):
    b = {"model": model, "stream": False, "format": "json", "keep_alive": "10m",
         "options": {"temperature": 0, "num_ctx": 4096},
         "messages": [{"role": "system", "content": sp}, {"role": "user", "content": user_msg(it)}]}
    r = json.load(urllib.request.urlopen(urllib.request.Request("http://localhost:11434/api/chat", json.dumps(b).encode(),
                                                                {"Content-Type": "application/json"}), timeout=600))
    return r['eval_count']


satu(uji[0])  # pemanasan / load model
for k in konk:
    items = uji[1:1 + n]
    t = time.time()
    with ThreadPoolExecutor(k) as ex:
        toks = list(ex.map(satu, items))
    dt = time.time() - t
    print(f'{model} {mode} konkurensi {k}: {n} item {dt:.1f}s -> {dt / n:.2f} dtk/item, rata output {sum(toks) / n:.0f} tok', flush=True)
