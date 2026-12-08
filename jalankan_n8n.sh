#!/usr/bin/env bash
# Menjalankan n8n secara lokal di macOS untuk pipeline sentimen Krisis RAM.
#
#   ./jalankan_n8n.sh                 → buka UI n8n di http://localhost:5678
#   ./jalankan_n8n.sh import          → import workflow dari folder n8n/
#   ./jalankan_n8n.sh execute         → jalankan workflow utama tanpa UI (CLI)
#   KRISIS_SKALA=demo ./jalankan_n8n.sh execute   → uji cepat (ratusan komentar, ±8 menit)
#
# Prasyarat: n8n terpasang (npm i -g n8n) dan aplikasi Ollama menyala dengan model
# qwen2.5:14b-krisis-ram-v4 (penilai) + qwen2.5:3b (peringkas). Kalau v4 belum ada, workflow memakai
# v3, lalu qwen2.5:14b-krisis-ram (versi 2), lalu qwen2.5:14b.
# API key YouTube dibaca dari env SENTIMENLAB_YT_KEY, atau dari config lokal app Sentimen Lab
# (~/Library/Application Support/SentimenLab/config.json). Key tidak pernah ditulis ke repo/workflow.
set -euo pipefail
cd "$(dirname "$0")"

export KRISIS_DATA_DIR="$PWD/database"            # dibaca node "Konfigurasi" ($env.KRISIS_DATA_DIR)
export OLLAMA_URL="${OLLAMA_URL:-http://127.0.0.1:11434}"
export N8N_RESTRICT_FILE_ACCESS_TO="$KRISIS_DATA_DIR"  # n8n hanya boleh baca/tulis file di database/
export N8N_BLOCK_ENV_ACCESS_IN_NODE=false          # supaya workflow bisa membaca 2 variabel di atas
export N8N_SECURE_COOKIE=false                  # UI dibuka lewat http://localhost (bukan HTTPS); tanpa ini Safari memblokir login editor
export GENERIC_TIMEZONE="Asia/Jakarta"
export N8N_DIAGNOSTICS_ENABLED=false            # matikan telemetry n8n
export N8N_VERSION_NOTIFICATIONS_ENABLED=false
export N8N_TEMPLATES_ENABLED=false
export KRISIS_SKALA="${KRISIS_SKALA:-lengkap}"   # lengkap (default) | demo

if [ -z "${SENTIMENLAB_YT_KEY:-}" ]; then
  CFG="$HOME/Library/Application Support/SentimenLab/config.json"
  if [ -f "$CFG" ]; then
    SENTIMENLAB_YT_KEY="$(plutil -extract youtubeApiKey raw -o - "$CFG" 2>/dev/null || true)"
  fi
fi
export SENTIMENLAB_YT_KEY="${SENTIMENLAB_YT_KEY:-}"
[ -n "$SENTIMENLAB_YT_KEY" ] || echo "Peringatan: API key YouTube kosong, sumber YouTube dilewati." >&2

case "${1:-start}" in
  start)
    exec n8n start
    ;;
  import)
    n8n import:workflow --input=n8n/workflow_krisis_ram_multisource.json
    ;;
  execute)
    # port broker task-runner dibedakan supaya tidak bentrok kalau UI n8n sedang menyala
    N8N_RUNNERS_BROKER_PORT="${N8N_RUNNERS_BROKER_PORT:-5691}" n8n execute --id=KrsRamMultiSrc01
    ;;
  *)
    echo "pakai: $0 [start|import|execute]" >&2
    exit 1
    ;;
esac
