#!/bin/zsh
# Uji 8: train LoRA judge 14B v4 (data v3 + label berita harga naik diperbaiki + 120 berita baru) -> merge GGUF -> model Ollama -> uji 400 komentar
set -u
W=~/.cache/krisis-ram-ft; cd $W
PY=~/.venvs/krisis-ram/bin/python; MLX=~/.venvs/krisis-ram/bin/mlx_lm
REPO="/Users/xsmac/Library/Mobile Documents/com~apple~CloudDocs/ITS/S9/KecerdasanWeb_BigData"
log(){ echo "[$(date +%H:%M:%S)] $*"; }
ollama stop qwen2.5:14b-krisis-ram 2>/dev/null; ollama stop qwen2.5:14b-krisis-ram-v3 2>/dev/null
log "train v4 mulai"
$MLX lora -c lora_judge14_v4.yaml > train_judge14_v4.log 2>&1
log "train selesai"; tail -c 800 train_judge14_v4.log | sed 's/\x1b\[[0-9;]*m//g'
[ -f adapter_judge14_v4/adapters.safetensors ] || { log "adapter tidak ada, berhenti"; exit 1; }
BASE=$(ollama show qwen2.5:14b --modelfile | awk '/^FROM /{print $2}')
log "merge"
$PY skrip/merge_lora_gguf.py "$BASE" adapter_judge14_v4/adapters.safetensors adapter_judge14_v4/adapter_config.json judge14_v4.gguf || exit 1
ollama show qwen2.5:14b --modelfile | sed "s#^FROM .*#FROM $W/judge14_v4.gguf#" > Modelfile.judge14_v4
ollama create qwen2.5:14b-krisis-ram-v4 -f Modelfile.judge14_v4 || exit 1
rm -f judge14_v4.gguf; log "model qwen2.5:14b-krisis-ram-v4 dibuat"
cd "$REPO"
python3 evaluasi/uji7/jalankan_model.py qwen2.5:14b-krisis-ram-v4 evaluasi/uji7/pred_v4.json
python3 evaluasi/uji7/hitung_uji7.py evaluasi/uji7/pred_sekarang.json evaluasi/uji7/pred_v3.json evaluasi/uji7/pred_v4.json --bersih
ollama stop qwen2.5:14b-krisis-ram-v4
log "SEMUA SELESAI"
