#!/bin/zsh
cd ~/.cache/krisis-ram-ft
PY=~/.venvs/krisis-ram/bin/python
log(){ echo "[$(date +%H:%M:%S)] $*"; }
log "konversi GGUF"
$PY hf_ke_gguf_qwen2.py fused7b "/Users/xsmac/.ollama/models/blobs/sha256-2049f5674b1e92b4464e5729975c9689fcfbf0b0e4443ccf10b5339f370f9a54" judge7.gguf || exit 1
ls -lh judge7.gguf
{ echo "FROM $PWD/judge7.gguf"; cat Modelfile.tail; } > Modelfile.judge7
ollama create qwen2.5:7b-krisis-ram -f Modelfile.judge7 2>&1 | tr '\r' '\n' | grep -v '%' | tail -3
ollama list | grep -q '7b-krisis-ram' || { log "GAGAL create"; exit 1; }
rm -f judge7.gguf; log "model dibuat"
$PY eval_uji.py qwen2.5:7b-krisis-ram judge hasil_v2/v2_7b_judge.json || exit 1
ollama stop qwen2.5:7b-krisis-ram
$PY metrik_uji.py hasil_v2/v1_14b_full.json hasil_v2/v2_14b_judge.json hasil_v2/v2_7b_judge.json > hasil_v2/metrik.txt
log "SEMUA SELESAI"
