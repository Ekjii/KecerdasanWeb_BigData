#!/bin/zsh
# Progress bar + perkiraan sisa waktu tahap 2 percepatan (training 3B -> pasang -> uji -> simulasi cascade).
# Pakai: ./progres.sh        (sekali)      ./progres.sh -w   (diperbarui tiap 10 detik)
W=~/.cache/krisis-ram-ft
D="$(cd "$(dirname "$0")" && pwd)"
TOTAL_ITER=1300
# perkiraan durasi langkah setelah training (detik), dari pengalaman 7B/14B di Mac ini
typeset -A EST; EST=(fuse 150 gguf 180 create 60 uji 200 run 200 sim 30)
URUT=(fuse gguf create uji run sim)

bar() {  # bar <persen> <lebar>
  local p=$1 w=${2:-30} n; n=$(( p * w / 100 ))
  printf '['; printf '%*s' $n '' | tr ' ' '#'; printf '%*s' $(( w - n )) '' | tr ' ' '-'; printf '] %3d%%' $p
}
mmss() { printf '%d mnt %02d dtk' $(( $1 / 60 )) $(( $1 % 60 )); }

tampil() {
  local LOG=$W/train_judge3b.log L=$D/hasil/lanjut_3b.log now it=0 mulai el rate sisa_train=0 tahap="training" sisa_pasca=0 selesai_pasca=0
  now=$(date +%s)
  it=$(sed 's/\x1b\[[0-9;]*m//g' $LOG 2>/dev/null | grep -oE "^ +[0-9]+ +[0-9.]+ " | tail -1 | awk '{print $1}')
  it=${it:-0}
  mulai=$(stat -f %B $W/adapter_judge3b/adapter_config.json 2>/dev/null || stat -f %B $LOG)   # dibuat saat training mulai
  el=$(( now - mulai ))
  if grep -q "fuse" $L 2>/dev/null; then it=$TOTAL_ITER; fi
  if (( it > 0 && it < TOTAL_ITER )); then
    sisa_train=$(( el * (TOTAL_ITER - it) / it ))
  fi
  # langkah pasca-training yang sudah lewat
  local idx=0
  grep -q "\] fuse" $L 2>/dev/null && idx=1
  grep -q "konversi GGUF" $L 2>/dev/null && idx=2
  grep -q "Modelfile\|create\|model dibuat" $L 2>/dev/null && idx=3
  grep -q "model dibuat" $L 2>/dev/null && idx=4
  ls $D/hasil/uji_3b.json >/dev/null 2>&1 && idx=5
  ls $D/hasil/run_3b.json >/dev/null 2>&1 && idx=6
  grep -q "SELESAI" $L 2>/dev/null && idx=7
  local i=1 tot_pasca=0
  for k in $URUT; do tot_pasca=$(( tot_pasca + EST[$k] )); (( i < idx )) && selesai_pasca=$(( selesai_pasca + EST[$k] )); i=$(( i + 1 )); done
  sisa_pasca=$(( tot_pasca - selesai_pasca ))
  (( idx == 0 )) && sisa_pasca=$tot_pasca
  (( idx >= 7 )) && sisa_pasca=0

  local p_train=$(( it * 100 / TOTAL_ITER ))
  local beres=$(( it * 200 / TOTAL_ITER + selesai_pasca * 100 / tot_pasca )) ; (( idx >= 7 )) && beres=300
  local p_all=$(( beres * 100 / 300 ))   # bobot: training 2/3, langkah setelahnya 1/3
  local sisa=$(( sisa_train + sisa_pasca ))

  echo "== $(date '+%H:%M:%S')  Tahap 2: penilai 3B untuk cascade =="
  echo
  printf 'Training 3B   '; bar $p_train 30; printf '   langkah %d/%d\n' $it $TOTAL_ITER
  local nama=(gabung-adapter konversi-GGUF pasang-ke-Ollama uji-400-komentar uji-381-item simulasi-cascade)
  i=1
  for k in $URUT; do
    local s="   "; (( i < idx )) && s="[x]"; (( i == idx )) && s="[>]"; (( i > idx )) && s="[ ]"
    (( idx == 0 )) && s="[ ]"
    printf '  %s %s\n' "$s" "${nama[$i]}"; i=$(( i + 1 ))
  done
  echo
  printf 'Keseluruhan   '; bar $p_all 30; echo
  if (( sisa > 0 )); then
    printf 'Perkiraan sisa: %s  (selesai sekitar %s)\n' "$(mmss $sisa)" "$(date -r $(( now + sisa )) '+%H:%M')"
  else
    echo "Selesai. Hasil: hasil/simulasi_cascade.txt"
  fi
  local loss; loss=$(sed 's/\x1b\[[0-9;]*m//g' $LOG 2>/dev/null | grep -E "^ +[0-9]+ +val" | tail -1 | awk '{print $3}')
  [ -n "$loss" ] && echo "Val loss terakhir: $loss (awal 1,422)"
  grep -qi "gagal\|error" $L 2>/dev/null && { echo; echo "Catatan dari log:"; grep -i "gagal\|error" $L | tail -3; }
  return 0
}

if [ "${1:-}" = "-w" ]; then
  while true; do clear; tampil; sleep 10; done
else
  tampil
fi
