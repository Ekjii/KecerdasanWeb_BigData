#!/usr/bin/env bash
# Matikan n8n milik proyek ini yang masih berjalan, lalu nyalakan ulang lewat jalankan_n8n.sh.
# Dipanggil app Sentimen Lab setiap kali app dibuka (kalau "nyalakan n8n otomatis" aktif), bisa juga manual:
#
#   ./restart_n8n.sh
#
# Yang dimatikan HANYA proses n8n yang folder kerjanya folder proyek ini:
#   - server n8n (`n8n start`, dari jalankan_n8n.sh atau app), dan
#   - sisa crawl app (`n8n execute --id=SentimenLabCrawl`) yang tertinggal dari sesi app sebelumnya.
# Tidak disentuh: n8n proyek lain, n8n di Docker, dan run workflow tugas (`./jalankan_n8n.sh execute`).
# Proses diberi SIGTERM dulu, lalu SIGKILL kalau 15 detik belum berhenti (n8n kadang menggantung saat shutdown).
set -uo pipefail
cd "$(dirname "$0")"
REPO="$(pwd -P)"

log() { echo "[restart] $*"; }

# semua turunan (anak, cucu, ...) satu PID
turunan() { local c; for c in $(pgrep -P "$1" 2>/dev/null); do turunan "$c"; echo "$c"; done; }
folder_kerja() { lsof -a -p "$1" -d cwd -Fn 2>/dev/null | sed -n 's/^n//p'; }
masih_hidup() { local p; for p in "$@"; do kill -0 "$p" 2>/dev/null && return 0; done; return 1; }

target=()
for pid in $(pgrep -f 'bin/n8n start$'; pgrep -f 'bin/n8n execute --id=SentimenLabCrawl'); do
  [ "$pid" = "$$" ] && continue
  [ "$(folder_kerja "$pid")" = "$REPO" ] || continue
  for c in $(turunan "$pid"); do target+=("$c"); done
  target+=("$pid")
done

if [ ${#target[@]} -gt 0 ]; then
  log "Mematikan n8n lama proyek ini (PID ${target[*]}) …"
  kill -TERM "${target[@]}" 2>/dev/null
  for _ in $(seq 1 30); do masih_hidup "${target[@]}" || break; sleep 0.5; done
  if masih_hidup "${target[@]}"; then
    log "Belum berhenti setelah 15 detik, dipaksa (SIGKILL)."
    kill -KILL "${target[@]}" 2>/dev/null
    sleep 1
  fi
else
  log "Tidak ada n8n lama proyek ini yang berjalan."
fi

# tunggu port editor (5678) dilepas
for _ in $(seq 1 20); do lsof -nP -iTCP:5678 -sTCP:LISTEN -t >/dev/null 2>&1 || break; sleep 0.5; done
if lsof -nP -iTCP:5678 -sTCP:LISTEN -t >/dev/null 2>&1; then
  log "Port 5678 dipakai proses lain (bukan n8n proyek ini, mis. Docker). n8n tidak dinyalakan ulang; yang itu dipakai apa adanya."
  exit 0
fi

log "Menyalakan n8n …"
exec ./jalankan_n8n.sh start
