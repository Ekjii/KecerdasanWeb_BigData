#!/bin/zsh
# Orkestrasi setelah training judge 14B: merge -> model Ollama -> eval -> train 7B -> fuse -> model Ollama -> eval
set -u
W=~/.cache/krisis-ram-ft; cd $W
PY=~/.venvs/krisis-ram/bin/python; MLX=~/.venvs/krisis-ram/bin/mlx_lm
log(){ echo "[$(date +%H:%M:%S)] $*"; }
while pgrep -f "mlx_lm lora -c lora_judge14" >/dev/null; do sleep 30; done
log "training 14B selesai"; tail -c 600 train_judge14.log | sed 's/\x1b\[[0-9;]*m//g'
[ -f adapter_judge14/adapters.safetensors ] || { log "adapter 14B tidak ada, berhenti"; exit 1; }

# 1. merge 14B ke GGUF Ollama
BASE=$(ollama show qwen2.5:14b --modelfile | awk '/^FROM /{print $2}')
log "merge 14B"
$PY skrip/merge_lora_gguf.py "$BASE" adapter_judge14/adapters.safetensors adapter_judge14/adapter_config.json judge14.gguf || exit 1
ollama show qwen2.5:14b --modelfile | sed "s#^FROM .*#FROM $W/judge14.gguf#" > Modelfile.judge14
ollama create qwen2.5:14b-krisis-ram-v2 -f Modelfile.judge14 || exit 1
rm -f judge14.gguf; log "model qwen2.5:14b-krisis-ram-v2 dibuat"

# 2. eval 14B v2 (judge) dan v1 (format lengkap) sebagai pembanding, termasuk kecepatan
mkdir -p hasil_v2
$PY eval_uji.py qwen2.5:14b-krisis-ram-v2 judge hasil_v2/v2_14b_judge.json
$PY eval_uji.py qwen2.5:14b-krisis-ram full hasil_v2/v1_14b_full.json
ollama stop qwen2.5:14b-krisis-ram-v2; ollama stop qwen2.5:14b-krisis-ram

# 3. train judge 7B
log "train 7B"
$MLX lora -c lora_judge7.yaml > train_judge7.log 2>&1
[ -f adapter_judge7/adapters.safetensors ] || { log "adapter 7B tidak ada, berhenti"; exit 1; }
log "fuse 7B"
rm -rf fused7b
$MLX fuse --model qwen7b-mlx-4bit --adapter-path adapter_judge7 --save-path fused7b --dequantize || exit 1
ollama show qwen2.5:14b --modelfile | awk 'mulai || !/^#/ {mulai=1; if (!/^FROM /) print}' > Modelfile.tail
{ echo "FROM $W/fused7b"; cat Modelfile.tail; } > Modelfile.judge7
ollama create qwen2.5:7b-krisis-ram -f Modelfile.judge7 --quantize q4_K_M || exit 1
rm -rf fused7b; log "model qwen2.5:7b-krisis-ram dibuat"
$PY eval_uji.py qwen2.5:7b-krisis-ram judge hasil_v2/v2_7b_judge.json
$PY metrik_uji.py hasil_v2/v1_14b_full.json hasil_v2/v2_14b_judge.json hasil_v2/v2_7b_judge.json | tee hasil_v2/metrik.txt
log "SEMUA SELESAI"
