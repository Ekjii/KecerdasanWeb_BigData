# Fine-tune `qwen3.5:4b` untuk "Menyusun kesimpulan" (9 Des 2026)

Hasilnya model Ollama `qwen3.5:4b-krisis-ram`, sekarang dipakai app (cadangan: `qwen3.5:4b`, lalu model bawaan).

## Kenapa

Benchmark pagi ini (`HASIL.md`): `qwen3.5:4b` ±4,5× lebih cepat dari `qwen2.5:14b`, tapi kualitasnya masih di bawah
`gemma4:12b`. Di run uji 8772F24C (v4 + qwen3.5:4b), tema Positif pertama "Harga & Monopoli" isinya justru keluhan
("Pengguna mengeluhkan kenaikan harga…"), dan satu komentar sering masuk ke beberapa tema sekaligus.
Tujuannya: kualitas mendekati `gemma4:12b` dengan kecepatan tetap `qwen3.5:4b`.

## Data (distilasi dari guru `gemma4:12b`)

- Skrip `buat_data_latih.py`. Prompt sistem dan pesan user **disalin persis dari app** (`Summarizer.summarize` / `overall`),
  jadi yang dipelajari model sama dengan yang diminta app.
- Sumber: riwayat run app (YouTube, Bluesky, HN Comment, Mastodon; **tanpa Reddit**). Run 75A4BAF0, DD6234EF, E2748A5A.
  Run lain yang tinggal < 50 komentar setelah disaring tidak dipakai.
- **Run uji 0D1B5767 dan 8772F24C tidak dipakai.** Komentar yang teksnya sama dengan komentar run uji juga dibuang,
  supaya benchmark adil.
- 72 "set" (run + seed acak). Tiap set: sampel 12–60 komentar per sentimen → 3 rangkuman guru + 1 kesimpulan umum guru.
  Guru: think off, temperature 0.1. Jawaban guru dicek dulu: nomor komentar 1..n, tanpa nomor ganda, 2–5 tema.
- Hasilnya **278 contoh** (206 rangkuman + 72 umum), 0 ditolak, makan waktu 58 menit.
  Split per set: 247 latih, 31 validasi (`evaluasi/finetune/data_kesimpulan/`).
- Panjang prompt: median 1.691 token, maks 4.031. Panjang jawaban: median 310 token, maks 490.

## Latih (LoRA, mlx-lm 0.32.2)

- Basis: `mlx-community/Qwen3.5-4B-8bit` (revisi `1704583a8667`). Dipilih ini, bukan bf16 9,1 GB, karena jaringan
  cuma ±1,2 MB/s, dan modelnya nanti dikuantisasi ke nvfp4 juga.
- Config `skrip/lora_kesimpulan.yaml`:
  - LoRA rank 16, scale 20, dropout 0.05, di 16 lapisan teratas.
  - lr 5e-5 cosine (warmup 20).
  - batch 1, 494 iterasi (2 epoch).
  - `mask_prompt` (loss hanya di jawaban), grad checkpoint.
- Wrapper `skrip/latih.py`:
  1. **Format prompt = Ollama `think: false`.** mlx-lm bawaan merender chat tanpa `enable_thinking=False`. Di sini prompt
     diakhiri `<|im_start|>assistant\n<think>\n\n</think>\n\n`, persis seperti yang dikirim Ollama.
  2. **Loss hemat memori.** Logit hanya dihitung untuk ekor 640 posisi (target selalu di ujung). Loss bawaan
     menghitung logit untuk ±4.500 posisi × 248 ribu kosakata.
  3. **Gated DeltaNet versi chunk (`skrip/deltanet_chunk.py`).** Saat training, mlx-lm menjalankan lapisan linear_attention
     Qwen3.5 sebagai loop per token, sehingga Mac 24 GB kehabisan memori GPU (2× OOM) dan kena batas buffer Metal.
     Diganti dengan algoritma chunk 64 token, rujukannya `torch_chunk_gated_delta_rule` di HF transformers.
     `skrip/uji_deltanet.py` membuktikan hasilnya identik dengan loop aslinya: selisih keluaran ≤1,3e-6, selisih
     gradien q/k/v/a ≤4,8e-6.
- Waktu: 1 jam 40 menit (±10 dtk/iterasi), puncak memori ±20 GB. Log: `evaluasi/finetune/log/train_kesimpulan_qwen35.log`.

| Iterasi | 1 | 100 | 200 | 300 | 400 | 494 |
|---|---:|---:|---:|---:|---:|---:|
| Val loss | 0,781 | 0,571 | 0,483 | 0,436 | 0,419 | **0,408** |

## Impor ke Ollama

1. `mlx_lm fuse --dequantize` (bf16).
2. `skrip/ke_hf.py` balik ke format Hugging Face: penamaan `model.language_model.*`, sumbu conv1d, bobot RMSNorm −1.
   Kunci `vision_config` juga dibuang, karena runner mlx Ollama menolak config dengan vision tower tanpa bobot visi.
   Model ini khusus teks.
3. `ollama create qwen3.5:4b-krisis-ram -q nvfp4` (`skrip/Modelfile.kesimpulan`: renderer/parser dan parameter
   sama dengan `qwen3.5:4b`). Hasilnya 3,7 GB.

Semua langkah di atas dijalankan oleh `skrip/lanjut.sh`.

## Hasil di 2 run uji (tidak dipakai saat latih)

Skrip `bench_kesimpulan.py` (setelan app), lalu `skrip/nilai_bench.py`. Keluaran lengkap: `bench_ft_0D1B5767.json`,
`bench_ft_8772F24C.json`, `nilai_ft.txt`.

| Run | Model | Total (dtk) | Cakupan Pos / Net / Neg | Nomor ganda | Tema per sentimen |
|---|---|---:|---|---:|---|
| 0D1B5767 | `qwen3.5:4b` | 26,7 | 22/34, 52/60, 49/60 | 13 | 3, 4, 4 |
| 0D1B5767 | **`qwen3.5:4b-krisis-ram`** | 26,5 | **33/34**, 49/60, 49/60 | **0** | 4, 4, 4 |
| 8772F24C | `qwen3.5:4b` | 27,0 | 28/28, 54/60, 53/60 | 4 | 3, 4, 4 |
| 8772F24C | **`qwen3.5:4b-krisis-ram`** | 27,9 | 25/28, **57/60**, **54/60** | **2** | 4, 5, 4 |

Rata-rata cakupan: 89% (tuned) vs 85% (base). Total nomor ganda: 2 vs 17. Gagal/JSON rusak: 0 vs 0.
Tidak ada nomor di luar sampel, dan tidak ada judul > 6 kata.

**Dibaca manual (rangkuman lengkap ada di file bench):**
- **Masalah nada Positif hilang.** Base di 8772F24C memasang tema Positif "Harga & Monopoli (19 komentar): Pengguna
  mengeluhkan kenaikan harga…". Tuned: "Keberuntungan Membeli Sebelum Harga Naik", "Harapan Kompetisi dan Regulasi",
  "Penurunan Harga dan Alternatif". Semuanya memang alasan bernada positif.
- Kalimat kesimpulan lebih mirip guru ("Publik merasa lega dan beruntung karena…", "Poin utamanya adalah…").
  Kesimpulan umum ringkas dan persentasenya benar (58/31/10% dan 54/34/13%).
- Tema lebih spesifik, misalnya "Dampak ke Produk Konsumen: … smartphone dan laptop budget", "Steam Deck dan kartu memori".
  Base menulis typo "Percayaan" dan memakai judul seperti label aspek ("Harga & Monopoli").
- Kekurangan kecil: di 8772F24C tuned membuat tema Netral "Lain-lain (5)" untuk komentar di luar topik. Itu jujur, tapi
  kurang informatif.

**Juri LLM tidak dipakai sebagai bukti.** Juri buta `qwen2.5:14b` (urutan R1/R2 ditukar) **selalu memilih R2** di 12 dari
12 perbandingan. Itu bias posisi, jadi skornya (6–6) tidak bermakna. Penilaian di atas memakai metrik otomatis + baca manual.

## Keputusan

Tuned lebih baik di kualitas dengan kecepatan sama (±27 dtk untuk 3 rangkuman + kesimpulan umum), jadi dipasang di app:
`Summarizer.kandidatKesimpulan = ["qwen3.5:4b-krisis-ram", "qwen3.5:4b"]` (yang pertama terpasang dipakai, think off).

## Tes di app (run sungguhan)

Run `53F2738D` (9 Des 09:46–10:00 WIB), preset Krisis RAM, dijalankan dari app (`--mulai-preset-ram`), masuk riwayat:
- Mesin n8n: 381 dikumpulkan, 381 dianalisis, 18 tidak relevan, 0 gagal, durasi 862 dtk.
- Klasifikasi `qwen2.5:14b-krisis-ram-v4` + `qwen2.5:3b`. Komentar 269: Negatif 55% / Netral 36% / Positif 9%.
- Kesimpulan oleh **`qwen3.5:4b-krisis-ram`**, selesai ±40 dtk setelah klasifikasi. Tema Positif: "Prediksi Penurunan Harga
  Masa Depan", "Keberuntungan Membeli Sebelum Harga Naik", "Solusi Teknis dan Suplai Global", "Apresiasi Konten Edukasi".
  Semuanya bernada positif.
- Pemakaian yang tercatat app:
  - Token: v4 189.053 prompt + 10.477 keluaran (381 panggilan); qwen2.5:3b 34.365 + 3.377 (151);
    qwen3.5:4b-krisis-ram 10.190 + 1.267 (4).
  - Energi seluruh Mac: 13,1 kJ = 0,0036 kWh. Dari stopkontak (termasuk adaptor): 14,4 kJ = 0,0040 kWh.
