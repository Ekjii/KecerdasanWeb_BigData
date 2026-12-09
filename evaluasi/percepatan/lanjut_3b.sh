#!/bin/zsh
# Tahap 2 percepatan, setelah training 3B selesai: fuse -> GGUF Q8_0 -> ollama create -> uji 400 + run 381 -> simulasi cascade.
# Tiap langkah dicoba ulang sekali kalau gagal.
set -u
D="$(cd "$(dirname "$0")" && pwd)"; W=~/.cache/krisis-ram-ft; PY=~/.venvs/krisis-ram/bin/python
REF=/Users/xsmac/.ollama/models/blobs/sha256-5ee4f07cdb9beadbbb293e85803c569b01bd37ed059d2715faa7bb405f31caa6   # GGUF qwen2.5:3b (tokenizer sama)
log(){ echo "[$(date +%H:%M:%S)] $*"; }
coba(){ "$@" || { log "gagal, ulang sekali: $*"; sleep 10; "$@"; }; }
cd $W
until ! pgrep -f "mlx_lm lora" >/dev/null; do sleep 20; done
[ -f adapter_judge3b/adapters.safetensors ] && sed 's/\x1b\[[0-9;]*m//g' train_judge3b.log | grep -q "1,300/1,300" || { log "training belum selesai dengan benar"; tail -5 train_judge3b.log; exit 1; }
log "fuse"
rm -rf fused3b; coba $PY -m mlx_lm fuse --model mlx-community/Qwen2.5-3B-Instruct-bf16 --adapter-path adapter_judge3b --save-path fused3b || exit 1
log "konversi GGUF"
coba $PY "$D/hf_ke_gguf_qwen2_3b.py" fused3b $REF judge3b.gguf || exit 1
ls -lh judge3b.gguf
{ echo "FROM $W/judge3b.gguf"; cat Modelfile.tail; } > Modelfile.judge3b
coba ollama create qwen2.5:3b-krisis-ram -f Modelfile.judge3b 2>&1 | tr '\r' '\n' | grep -v '%' | tail -2
ollama list | grep -q '3b-krisis-ram' || { log "GAGAL create"; exit 1; }
rm -rf fused3b judge3b.gguf; log "model dibuat"
cd "$D"
coba python3 harness.py --set uji --judge qwen2.5:3b-krisis-ram --ringkas none --logprobs --out hasil/uji_3b.json || exit 1
coba python3 harness.py --set run --judge qwen2.5:3b-krisis-ram --ringkas none --logprobs --out hasil/run_3b.json || exit 1
python3 simulasi_cascade.py hasil/uji_3b.json hasil/run_3b.json | tee hasil/simulasi_cascade.txt
log "SELESAI"
