#!/bin/bash
# Fine-tune qwen3.5:4b "Menyusun kesimpulan": siapkan data → LoRA → fuse → format HF → ollama create (nvfp4) → benchmark.
# Folder kerja ~/.cache/krisis-ram-ft/kesimpulan (berisi base_qwen35_4b_8bit, tok, data_guru/contoh_guru.json).
# Pakai: lanjut.sh [nama model ollama]
set -euo pipefail
S="$(cd "$(dirname "$0")" && pwd)"; K="$(dirname "$S")"
W=~/.cache/krisis-ram-ft/kesimpulan; PY=~/.venvs/krisis-ram/bin/python
NAMA="${1:-qwen3.5:4b-krisis-ram}"
RUNS=~/Library/Application\ Support/SentimenLab/runs
cd "$W"
log() { echo "[$(date +%H:%M:%S)] $*"; }

ollama stop gemma4:12b 2>/dev/null || true
python3 "$S/siapkan_data.py" data_guru/contoh_guru.json data
N=$(wc -l < data/train.jsonl | tr -d ' '); IT=$((N * 2)); echo $IT > iters.txt
log "training LoRA: $N contoh latih, $IT iterasi (2 epoch)"
rm -rf adapter
$PY "$S/latih.py" -c "$S/lora_kesimpulan.yaml" --iters $IT > train.log 2>&1
log "training selesai"

log "fuse (dequantize ke bf16)"
rm -rf fused hf
$PY -m mlx_lm fuse --model base_qwen35_4b_8bit --adapter-path adapter --save-path fused --dequantize > fuse.log 2>&1
$PY "$S/ke_hf.py" fused hf tok/config.json
rm -rf fused
cat > Modelfile <<MF
FROM $W/hf
RENDERER qwen3.5
PARSER qwen3.5
PARAMETER temperature 1
PARAMETER top_k 20
PARAMETER top_p 0.95
PARAMETER min_p 0
PARAMETER presence_penalty 1.5
PARAMETER repeat_penalty 1
MF
log "ollama create $NAMA (nvfp4)"
ollama create "$NAMA" -q nvfp4 -f Modelfile 2>&1 | tail -3 || ollama create "$NAMA" -q nvfp4 --force -f Modelfile 2>&1 | tail -3
log "benchmark run uji"
for r in 0D1B5767 8772F24C; do
  f=$(ls "$RUNS"/$r*.json)
  python3 "$K/bench_kesimpulan.py" "$f" "$W/bench_$r.json" qwen3.5:4b "$NAMA" 2>&1 | tail -2
done
log "SEMUA SELESAI"
