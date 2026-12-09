#!/bin/sh
# Pantau progres percepatan: proses yang jalan, model di Ollama, jumlah permintaan ke Ollama per menit, log training 3B.
cd "$(dirname "$0")"
while true; do
  clear
  echo "== $(date '+%H:%M:%S')  progres percepatan Sentimen Lab =="
  echo; echo "-- proses uji/training yang jalan --"
  ps -axo etime=,command= | grep -E "harness.py|mlx_lm|lora|fuse|hf_ke_gguf|ollama create" | grep -v grep | cut -c1-150
  echo; echo "-- model di Ollama --"; ollama ps 2>/dev/null
  echo; echo "-- permintaan klasifikasi selesai (menit terakhir) --"
  M=$(date -v-1M '+%Y/%m/%d - %H:%M'); N=$(date '+%Y/%m/%d - %H:%M')
  grep -c -E "\[GIN\] ($M|$N).*POST +\"/api/chat\"" ~/.ollama/logs/server.log
  echo; echo "-- hasil uji yang sudah ada --"; ls -1t hasil/ 2>/dev/null | head -8
  if [ -f ~/.cache/krisis-ram-ft/train_judge3b.log ]; then
    echo; echo "-- training 3B (5 baris terakhir) --"; sed 's/\x1b\[[0-9;]*m//g' ~/.cache/krisis-ram-ft/train_judge3b.log | grep -E "^ +[0-9]+ " | tail -6
    echo "   (kolom: iterasi dari 700, loss latih / val, token/dtk, token)"
  fi
  sleep 10
done
