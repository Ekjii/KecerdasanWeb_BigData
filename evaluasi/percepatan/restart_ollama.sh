#!/bin/sh
# Restart Ollama.app dengan OLLAMA_NUM_PARALLEL=$1 (flash attention + KV q8_0 tetap). Dipakai uji percepatan.
launchctl setenv OLLAMA_NUM_PARALLEL "$1"; launchctl setenv OLLAMA_FLASH_ATTENTION 1; launchctl setenv OLLAMA_KV_CACHE_TYPE q8_0
pkill -x Ollama; sleep 2; pkill -f "^/Applications/Ollama.app/Contents/Resources/ollama serve"; sleep 2
pkill -9 -f "^/Applications/Ollama.app/Contents/Resources/" 2>/dev/null; sleep 1
open -a Ollama
until curl -s -m 2 localhost:11434/api/version >/dev/null; do sleep 1; done
P=$(pgrep -f "^/Applications/Ollama.app/Contents/Resources/ollama serve" | head -1)
ps eww -o command= -p "$P" | grep -o "OLLAMA_NUM_PARALLEL=[0-9]*"
