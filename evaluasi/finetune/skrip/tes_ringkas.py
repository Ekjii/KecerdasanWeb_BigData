"""Uji kualitas & kecepatan teks_ringkas: komentar <=25 kata pakai teks asli, sisanya diringkas model kecil.
Prompt sama persis dengan Classifier.ringkasan di app. Pakai: tes_ringkas.py <model> <n>"""
import json, sys, time, re, urllib.request, os
from concurrent.futures import ThreadPoolExecutor
W = os.path.expanduser('~/.cache/krisis-ram-ft')
model, n = sys.argv[1], int(sys.argv[2])
SYS = "Kamu meringkas komentar internet ke Bahasa Indonesia. Selalu jawab dalam Bahasa Indonesia, walaupun komentarnya berbahasa Inggris."
def USER(isi):
    return (f"Komentar:\n{isi}\n\nTulis ringkasan komentar di atas dalam 1 kalimat Bahasa Indonesia sepanjang 10 sampai 25 kata. "
            "Hanya pakai informasi yang ada di komentar, pertahankan pendapat penulisnya. Balas hanya kalimat ringkasannya.")
uji = json.load(open(f'{W}/uji.json'))
panjang = [u for u in uji if len(u['isi'].split()) > 25][:n]
print('komentar uji', len(uji), '| >25 kata:', sum(len(u['isi'].split()) > 25 for u in uji))
def satu(u):
    b = {"model": model, "stream": False, "keep_alive": "10m", "options": {"temperature": 0, "num_ctx": 4096, "num_predict": 90},
         "messages": [{"role": "system", "content": SYS}, {"role": "user", "content": USER(u['isi'][:1500])}]}
    t = time.time()
    r = json.load(urllib.request.urlopen(urllib.request.Request("http://localhost:11434/api/chat", json.dumps(b).encode(),
                                         {"Content-Type": "application/json"}), timeout=300))
    return u, re.sub(r'\s+', ' ', r['message']['content']).strip(), time.time() - t
satu(panjang[0])
t = time.time()
with ThreadPoolExecutor(4) as ex: hasil = list(ex.map(satu, panjang))
dt = time.time() - t
for u, r, _ in hasil:
    print(f"\n- ASLI ({len(u['isi'].split())} kata): {u['isi'][:220]}\n  RINGKAS ({len(r.split())} kata): {r}")
print(f'\n{len(hasil)} ringkasan {dt:.1f}s = {dt/len(hasil):.2f} dtk/item (konkurensi 4)')
