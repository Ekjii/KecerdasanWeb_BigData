# Uji 9 — Percepatan klasifikasi tanpa mengurangi akurasi (9 Des 2026)

Tujuan: mempercepat tahap klasifikasi app Sentimen Lab (preset Krisis RAM) tanpa menurunkan akurasi.

Patokan lolos (ditetapkan sebelum uji):
- di 400 komentar uji (379 bersih, 323 konsensus Claude+Gemini), macro-F1 vs konsensus tidak turun lebih dari 1 poin dan recall Positif tidak turun;
- di 381 item run `3D008D45`, label sentimen sama dengan v4 minimal 97%.

Semua angka berasal dari eksekusi nyata di MacBook ini (Ollama 0.40.21, `OLLAMA_NUM_PARALLEL=4`, flash attention, KV q8_0). File hasil ada di `hasil/`; file itu hanya berisi id dan label, tanpa teks komentar.

## Tahap 1 — tanpa training (381 item run 3D008D45)

| Varian | dtk/item | Sentimen sama dengan baseline |
|---|---|---|
| Baseline: alur app (penilai v4, lalu ringkasan 3B berurutan) | 1,25 | – |
| Grammar JSON dimatikan | 1,13 | 381/381 |
| Ringkasan 3B jalan bersamaan dengan penilai | 1,10 | 381/381 |
| Dua-duanya, 4 paralel | 1,15 | 381/381 |
| Dua-duanya, 8 paralel | 1,05 | 381/381 |

Profil baseline:
- Prompt penilai rata-rata 495 token. Output rata-rata 28 token.
- Per permintaan (4 paralel), prefill 0,72 dtk dan decode 3,52 dtk. Jadi sekitar 83% waktu habis di decode model 14B, sehingga memangkas prompt hampir tidak berpengaruh.
- Antar percobaan angkanya bergeser sekitar ±5%.

Yang dipasang ke app adalah **ringkasan paralel** (`Crawler.swift`, `async let`). Alasannya: label tidak berubah sama sekali, dan perubahannya paling kecil. Dua varian lain tidak dipasang:
- Grammar JSON tetap dipakai. Selisihnya masih dalam rentang noise, dan tanpa grammar ada risiko balasan gagal di-parse.
- Paralel 8 tidak dipakai, karena butuh setelan Ollama yang lebih boros memori.

## Tahap 2 — penilai 3B hasil fine-tuning + cascade

Model `qwen2.5:3b-krisis-ram`:
- LoRA pada Qwen2.5-3B-Instruct (mlx-lm), 24 layer, rank 16, batch 2, 1.300 langkah (sekitar 1 epoch).
- Data latih 2.468 dan validasi 257. Isinya data v4 ditambah 155 item berlabel v4 dari run lain. Data latih tidak memuat 400 komentar uji, item run 3D008D45, maupun Reddit.
- Val loss turun dari 1,422 ke 0,036.
- Model disimpan sebagai GGUF Q8_0 (3,1 GB).

### 3B sendiri vs v4 (400 komentar uji, bersih)

| Acuan | Model | Akurasi | κ | Macro-F1 | Recall Pos | Presisi Pos |
|---|---|---|---|---|---|---|
| Konsensus (n=323) | v4 14B | 84,5 | 0,733 | 83,4 | 72,1 | 96,9 |
| Konsensus (n=323) | 3B | **87,3** | **0,779** | **85,8** | **76,7** | 91,7 |
| Claude (n=379) | v4 14B | 80,2 | 0,662 | 78,9 | 67,3 | 89,2 |
| Claude (n=379) | 3B | 84,7 | 0,740 | 83,2 | 79,6 | 81,2 |
| Gemini (n=379) | v4 14B | 78,1 | 0,630 | 75,5 | 57,9 | 89,2 |
| Gemini (n=379) | 3B | 78,4 | 0,636 | 75,6 | 64,9 | 77,1 |

Kecepatan 3B tanpa ringkasan: 0,28–0,29 dtk/item. Dengan ringkasan paralel di 381 item run: **0,41 dtk/item**, sekitar 3x lebih cepat dari baseline.

Tapi di 381 item run, label 3B hanya **85,0%** sama dengan v4 (324/381), jadi **tidak lolos** patokan 97%. Perbedaan terbesar:
- Netral menurut v4 jadi Negatif menurut 3B: 29 item.
- Negatif jadi Netral: 12 item.
- Netral jadi Positif: 11 item.

Data run tidak punya label acuan, jadi tidak bisa dipastikan mana yang benar. Karena itu 3B tidak dipasang sebagai pengganti v4 tanpa keputusan user.

### Simulasi cascade

Cara kerjanya:
1. 3B menilai semua item dulu.
2. Hasil 3B dipakai kalau kelasnya Negatif/Netral, item relevan, dan keyakinan token sentimen (dari logprobs) ≥ ambang.
3. Sisanya dioper ke v4.

Hasil lengkapnya ada di `hasil/simulasi_cascade.txt`. Pada ambang 0,9:
- 400 komentar uji: macro-F1 84,6, recall Pos 72,1.
- 381 item run: sama dengan v4 98,2%.
- Item yang dioper ke v4: 64% di set uji, 48% di set run.

Jadi patokan akurasi lolos.

### Cascade diukur nyata

Ketiga model tidak muat bersamaan di memori GPU yang tersedia untuk Ollama (17,8 GiB): v4 dengan 4 paralel butuh 13,2 GiB, penilai 3B 3,7 GiB, peringkas 3B 2,4 GiB. Saat dicoba berjalan bersamaan, eviction otomatis Ollama macet. Karena itu cascade diukur dua tahap (`cascade_dua_tahap.py`): tahap A semua item ke 3B, model dilepas, lalu tahap B item ragu ke v4.

| Varian | dtk/item | Sama dengan v4 |
|---|---|---|
| Cascade, ringkasan di tahap B | 1,06 | 98,2% |
| Cascade, ringkasan di tahap A | 1,01 | 97,9% |
| Pembanding: v4 + ringkasan paralel (yang dipasang) | 1,10 | 100% |

Cascade hanya sekitar 8% lebih cepat dari ringkasan paralel, masih dalam rentang noise. Penyebabnya, tahap A menambah sekitar 0,27 dtk/item untuk semua item, dan v4 tetap menilai sekitar separuh item. Ditambah perlu pengaturan muat/lepas model, jadi cascade **tidak dipasang**.

## Speculative decoding (9 Des 2026 malam)

Idenya "big.LITTLE" versi LLM. Model kecil menebak beberapa token sekaligus, lalu v4 memeriksa semuanya dalam satu langkah. Karena temperature 0, jawaban akhir tetap jawaban v4.

Uji ini memakai `llama-server` bawaan Ollama.app (`/Applications/Ollama.app/Contents/Resources/llama-server`, opsi `-md` / `--spec-type`), sehingga tidak ada yang perlu diunduh. Penebaknya `qwen2.5:3b-krisis-ram` (Q8). Penilai dipanggil lewat API OpenAI llama-server di port 8090, sedangkan peringkas tetap lewat Ollama dan jalan paralel. Skripnya `uji_spec.sh` dan `harness.py --judge-url`.

Uji pada 120 item pertama run 3D008D45. Item awal ini lebih banyak komentar panjang, jadi angkanya lebih tinggi daripada angka 381 item:

| Setelan | dtk/item | Token tebakan diterima | Sentimen sama dengan v4 |
|---|---|---|---|
| Pembanding: v4 lewat Ollama (alur app) | 1,54 | – | 120/120 |
| llama-server tanpa penebak, 4 slot | 1,48 | – | 120/120 |
| llama-server + penebak n-gram dari prompt, 4 slot | 1,42 | – | 120/120 |
| llama-server + penebak 3B, 2 slot | 1,78 | 70% | 120/120 |
| llama-server + penebak 3B, 1 slot | 1,98 | 70% | 120/120 |
| (381 item) llama-server + penebak 3B, 4 slot | 1,73 (vs 1,10) | 76% | 380/381 |

Penjelasannya:
- Satu permintaan memang jadi jauh lebih cepat. Dengan 1 slot, menulis 28 token turun dari sekitar 3,5 dtk menjadi 1,3 dtk.
- Tapi app menilai 4 komentar bersamaan. Dalam mode ini GPU sudah penuh terpakai, jadi throughput lebih tinggi daripada speculative satu per satu.
- Kalau speculative digabung dengan 4 slot, pekerjaan menebak hanya menambah beban dan memori (v4 + penebak + peringkas).
- Penebak n-gram dan llama-server tanpa penebak hanya 4–8% lebih cepat, masih dalam rentang noise. Untung sekecil itu tidak sebanding dengan menjalankan server terpisah di luar Ollama.

Kesimpulannya: speculative decoding **tidak dipasang**.

## Keputusan

- **Dipasang:** ringkasan 3B berjalan bersamaan dengan penilai v4. Label sama 381/381, waktu klasifikasi turun sekitar 12% (1,25 → 1,10 dtk/item di uji ini).
- **Tidak dipasang:** cascade (untungnya kecil), speculative decoding (lebih lambat kalau 4 komentar dinilai bersamaan), dan 3B sebagai penilai tunggal (hanya 85% sama dengan v4). App tetap memakai `qwen2.5:14b-krisis-ram-v4`.
- **Opsi terbuka untuk user:** 3B sebagai penilai tunggal sekitar 3x lebih cepat, dan skornya lebih tinggi atau setara di ketiga acuan set uji. Kekurangannya, presisi Positif lebih rendah dan 15% label berbeda dari v4 di data nyata.

## Tes di app (build terpasang, 9 Des 2026 21:28)

Run preset Krisis RAM `11294B5E`, data hasil crawl baru (bukan data yang sama dengan 3D008D45):
- 381/381 item dinilai: 368 relevan, 13 tidak relevan, 0 gagal.
- Waktu klasifikasi 1,2 dtk/item di layar app; total run 9 mnt 2 dtk (542 dtk). Run 3D008D45 sebelumnya 9 mnt 47 dtk dengan 1,3 dtk/item.
- Semua item punya ringkasan; tidak ada yang jatuh ke cadangan (potongan 25 kata).
- Komentar: Negatif 208, Netral 131, Positif 29.

## File

| File | Isi |
|---|---|
| `harness.py` | Tiru alur app dan ukur waktu/label; opsi `--ringkas`, `--format`, `--conc`, `--logprobs`, `--cascade` |
| `banding.py` | Kecocokan label varian vs baseline |
| `cascade_dua_tahap.py` | Cascade dua tahap dengan muat/lepas model eksplisit |
| `simulasi_cascade.py` | Sapuan ambang keyakinan dan cek patokan |
| `siapkan_data_3b.py`, `lora_judge3b.yaml`, `hf_ke_gguf_qwen2_3b.py`, `lanjut_3b.sh` | Data, training, konversi GGUF, dan pipeline sesudah training penilai 3B |
| `uji_spec.sh` | Matriks uji speculative decoding lewat llama-server bawaan Ollama.app |
| `restart_ollama.sh`, `pantau.sh`, `progres.sh` | Utilitas restart Ollama dengan N paralel, pemantau, dan progress bar |
| `hasil/` | Prediksi (id dan label) serta ringkasan waktu tiap varian |
