#!/bin/zsh
# Matriks uji speculative decoding (llama-server bawaan Ollama.app) pada 120 item pertama run 3D008D45.
# Tiap konfigurasi: nyalakan llama-server di port 8090, jalankan harness (penilai lewat llama-server,
# ringkasan tetap lewat Ollama, paralel), matikan. Terakhir pembanding: v4 lewat Ollama (alur app sekarang).
set -u
D="$(cd "$(dirname "$0")" && pwd)"; cd "$D"
B=/Users/xsmac/.ollama/models/blobs
V4=$B/sha256-b2b68b2611ae068c9cb8107e26b9bd77c9182be81a948bb5bff5645c531a2064
D3=$B/sha256-12e360c671c2fd7e68fc779682636ca86def7c8fdb14ff78a72a6b829444148b
LS=/Applications/Ollama.app/Contents/Resources/llama-server
LOG=${TMPDIR:-/tmp}/spec_server_uji.log
N=120
nyala() {  # nyala <np> <ctx> <argumen draft...>
  local np=$1 ctx=$2; shift 2
  pkill -f "llama-server --host 127.0.0.1 --port 8090" ; sleep 2
  $LS --host 127.0.0.1 --port 8090 -m $V4 -ngl 99 -c $ctx -np $np -fa on -ctk q8_0 -ctv q8_0 --chat-template chatml --no-webui "$@" > $LOG 2>&1 &
  for i in $(seq 1 120); do curl -s -m 2 127.0.0.1:8090/health | grep -q ok && return 0; sleep 2; done
  echo "server gagal nyala"; tail -5 $LOG; return 1
}
uji() {  # uji <nama> <conc>
  python3 harness.py --set run --batas $N --judge-url http://127.0.0.1:8090 --ringkas par --conc $2 --out hasil/spec_$1.json | tail -1
  echo "== $1"; python3 banding.py hasil/run_base.json hasil/spec_$1.json 2>/dev/null | sed 's/sentimen sama.*(\(.*\))/sentimen sama \1/'
}
for m in $(curl -s localhost:11434/api/ps | python3 -c "import json,sys;print(' '.join(x['name'] for x in json.load(sys.stdin)['models']))"); do ollama stop $m; done
nyala 4 16384 && uji tanpa_draft_np4 4
nyala 1 4096 -md $D3 -ngld 99 --spec-type draft-simple --spec-draft-n-max 16 && uji draft_np1 1
nyala 1 4096 -md $D3 -ngld 99 --spec-type draft-simple --spec-draft-n-max 16 && uji draft_np1_conc2 2
nyala 2 8192 -md $D3 -ngld 99 --spec-type draft-simple --spec-draft-n-max 16 && uji draft_np2 2
nyala 4 16384 --spec-type ngram-simple && uji ngram_np4 4
pkill -f "llama-server --host 127.0.0.1 --port 8090"; sleep 3
python3 harness.py --set run --batas $N --ringkas par --out hasil/spec_pembanding_ollama.json | tail -1
echo "== pembanding ollama"; python3 banding.py hasil/run_base.json hasil/spec_pembanding_ollama.json
echo SELESAI
