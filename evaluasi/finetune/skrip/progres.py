"""Tampilan progres training LoRA di terminal. Pakai: python3 progres.py <log> <total_iter> <judul>"""
import re, sys, time, os, subprocess, datetime as dt
LOG, TOTAL, JUDUL = sys.argv[1], int(sys.argv[2]), sys.argv[3]
ANSI = re.compile(r'\x1b\[[0-9;]*[A-Za-z]')
G, Y, R, C, B, D, X = '\033[32m', '\033[33m', '\033[31m', '\033[36m', '\033[1m', '\033[2m', '\033[0m'
SPARK = '▁▂▃▄▅▆▇█'
t0 = os.stat(LOG).st_birthtime if os.path.exists(LOG) else time.time()
def jalan():
    return subprocess.run(['pgrep', '-f', 'mlx_lm lora'], capture_output=True, text=True).stdout.strip() != ''
def fmt(s):
    s = int(s); return f'{s//3600}j {s%3600//60:02d}m' if s >= 3600 else f'{s//60}m {s%60:02d}d'
while True:
    text = ANSI.sub('', open(LOG, errors='ignore').read()) if os.path.exists(LOG) else ''
    tr, va = [], []
    for ln in text.splitlines():
        m = re.match(r'^\s+(\d+)\s+val\s+([\d.]+)', ln)
        if m: va.append((int(m.group(1)), float(m.group(2)))); continue
        m = re.match(r'^\s+(\d+)\s+([\d.]+)\s', ln)
        if m: tr.append((int(m.group(1)), float(m.group(2))))
    it = tr[-1][0] if tr else 0
    el = time.time() - t0
    print('\033[2J\033[H', end='')
    print(f'{B}{C}  TRAINING LoRA  {JUDUL}{X}\n{D}  ─────────────────────────────────────────{X}')
    full = int(it / TOTAL * 30)
    print(f'  {G}{"█"*full}{D}{"░"*(30-full)}{X} {B}{it*100/TOTAL:5.1f}%{X}   iter {it}/{TOTAL}')
    print(f'  jalan {fmt(el)}', end='')
    if it:
        eta = el * (TOTAL - it) / it
        print(f'   sisa {Y}~{fmt(eta)}{X} (selesai ~{(dt.datetime.now()+dt.timedelta(seconds=eta)):%H:%M})   {el/it:.1f} dtk/iter')
    else: print()
    if tr:
        v = [x for _, x in tr[-40:]]; lo, hi = min(v), max(v); sp = (hi - lo) or 1
        print(f'\n  train loss {B}{tr[-1][1]:.3f}{X}  {G}{"".join(SPARK[min(7,int((x-lo)/sp*7.999))] for x in v)}{X}')
    print(f'\n  {B}val loss{X}')
    for i, (k, x) in enumerate(va):
        t = '' if i == 0 else (f'{G} turun{X}' if x < va[i-1][1] else f'{R} naik{X}')
        print(f'    iter {k:>4}  {x:.3f}{t}')
    print(f'{D}\n  update {dt.datetime.now():%H:%M:%S}{X}')
    if not jalan() and it:
        print(f'\n  {B}Training berhenti.{X}\n  ' + '\n  '.join(text.strip().splitlines()[-3:])); break
    time.sleep(15)
