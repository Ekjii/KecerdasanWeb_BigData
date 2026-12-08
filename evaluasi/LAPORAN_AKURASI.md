# Evaluasi Akurasi Klasifikasi Sentimen (Ollama lokal)

> **Ringkasan terbaru ada di [Uji 5](#uji-5-uji-ulang-pipeline-multi-model-di-dataset-tugas-final-7-des-2026)**: pipeline multi-model lokal di dataset tugas final, dibandingkan dengan Claude dan Gemini. [Uji 6](#uji-6-qwen2514b-biasa-vs-model-trained-dari-run-app-8-des-2026) membandingkan `qwen2.5:14b` biasa dengan model trained. [Uji 7](#uji-7-model-penilai-v3-menaikkan-recall-positif-8-des-2026) melatih ulang model penilai jadi **`qwen2.5:14b-krisis-ram-v3`** (recall Positif 65% → 81%). [Uji 8](#uji-8-model-penilai-v4-menyeimbangkan-positif-dan-negatif-9-des-2026) memperbaiki patokan berita harga naik dan melatih **`qwen2.5:14b-krisis-ram-v4`**, yang sekarang dipakai app dan workflow n8n (akurasi 84,5%, κ 0,73, macro-F1 83,4% vs konsensus).

## Uji 1: dataset tugas versi awal

**Data yang diuji:** seluruh `database/krisis_ram_komentar.csv` versi awal, yaitu 220 komentar asli (YouTube 140, Hacker News 80) hasil workflow n8n tugas. Dataset ini sudah diganti hasil run Lengkap (lihat Uji 5).
**Model yang diuji:** qwen2.5:14b lewat Ollama lokal (temperature 0, output JSON).
**Pembanding:** label independen dari Claude Opus 5.5.
- Claude melabeli 220 komentar yang sama **tanpa melihat label qwen** (blind).
- Panduan sentimennya sama persis dengan prompt di workflow (sudut pandang konsumen PC & gadget).

## Hasil

| Metrik | Nilai |
|---|---|
| Kesesuaian (accuracy terhadap label pembanding) | **69,5%** (153/220) |
| Cohen's kappa | **0,48** (kesepakatan *moderate*) |
| YouTube | 67,1% (94/140) |
| Hacker News | 73,8% (59/80) |

**Confusion matrix** (baris = label pembanding, kolom = qwen)

| | qwen Positif | qwen Netral | qwen Negatif |
|---|---:|---:|---:|
| **Positif** | 12 | 27 | 2 |
| **Netral** | 1 | 41 | 24 |
| **Negatif** | 2 | 11 | 100 |

| Kelas | Precision | Recall | F1 |
|---|---:|---:|---:|
| Positif | 80,0% | 29,3% | 42,9% |
| Netral | 51,9% | 62,1% | 56,6% |
| Negatif | 79,4% | 88,5% | 83,7% |

## Interpretasi

- **Negatif paling andal** (F1 84%). Kalau qwen bilang negatif, hampir selalu memang negatif. Ini kelas terbesar di dataset.
- **Positif sering terlewat** (recall 29%). Komentar bernada harapan atau optimis ("semoga harga turun", "sabar, nanti juga turun", "China bakal bikin murah") cenderung dilabeli Netral oleh qwen.
- **Netral vs Negatif sering tertukar**: komentar penjelasan sebab (mis. "RAM mahal karena demand AI tinggi") dan candaan (mis. perbandingan dengan MBG) dilabeli Negatif oleh qwen.
- Hampir semua ketidaksesuaian terjadi di **kelas yang bertetangga** (Positif↔Netral, Netral↔Negatif). Positif↔Negatif hanya 4 dari 220. Jadi model jarang salah arah, yang sering beda adalah batas "netral".

## Uji 2: run app Sentimen Lab ±30 menit (6 Des 2026)

**Run:** preset Krisis RAM, skala Demo dengan batas 150 komentar unik per sumber, crawl lewat n8n.
- Durasi total 27,5 menit (1.649 detik), mencakup crawling, klasifikasi, dan ringkasan.
- 558 item terkumpul, 32 dinilai tidak relevan, 0 gagal.
- Yang tersimpan 526 item, terdiri dari 462 komentar dan 64 berita acuan.
- Komentar per sumber: HN Comment 144, YouTube 142, Bluesky 124, Mastodon 52.

**Sampel:** 200 komentar, diambil acak berlapis 50 per sumber (seed 30). Claude melabeli tanpa melihat label qwen, memakai panduan sentimen yang sama dengan prompt app.

| Metrik | Uji 1 (CSV tugas) | Uji 2 (run app 30 menit) |
|---|---|---|
| Jumlah komentar diuji | 220 | 200 |
| Kesesuaian | 69,5% | **78,5%** (157/200, CI 95% kira-kira ±5,7%) |
| Cohen's kappa | 0,48 | **0,59** |
| Macro-F1 | – | 71,2% |
| Hacker News | 73,8% | 74,0% |
| YouTube | 67,1% | 74,0% |
| Bluesky | – | 80,0% |
| Mastodon | – | 86,0% |

**Confusion matrix Uji 2** (baris = label pembanding, kolom = qwen)

| | qwen Positif | qwen Netral | qwen Negatif |
|---|---:|---:|---:|
| **Positif** | 14 | 10 | 2 |
| **Netral** | 2 | 31 | 24 |
| **Negatif** | 1 | 4 | 112 |

| Kelas | Precision | Recall | F1 |
|---|---:|---:|---:|
| Positif | 82,4% | 53,8% | 65,1% |
| Netral | 68,9% | 54,4% | 60,8% |
| Negatif | 81,2% | 95,7% | 87,8% |

**Kenapa Uji 2 lebih tinggi:**
- Bluesky dan Mastodon banyak berisi judul berita atau postingan yang nadanya jelas, misalnya "harga naik" atau "stok langka". Teks seperti ini gampang diklasifikasi.
- Pola kesalahannya tetap sama dengan Uji 1:
  - Kesalahan terbanyak (24 dari 43) adalah komentar yang menurut pembanding Netral, tapi dilabeli Negatif oleh qwen. Contohnya penjelasan sebab, pertanyaan, dan candaan.
  - Positif masih sering dianggap Netral, terutama komentar berisi harapan atau "silver lining".
  - Salah arah (Positif↔Negatif) hanya 3 dari 200.
- qwen cenderung lebih "pesimis": 69% sampel dilabeli Negatif, sedangkan pembanding 58,5%.

**Yang tidak diuji:** filter relevansi. Ada 32 item yang dibuang sebagai tidak relevan, dan item itu tidak masuk sampel ini.

**Angka yang bisa disampaikan:** kesesuaian qwen2.5:14b dengan anotator pembanding berada di kisaran **70–79%**, dengan kappa 0,48–0,59 (*moderate*). Angka per dataset: 69,5% di dataset tugas dan 78,5% di run app 30 menit.

## Uji 3: fine-tuning LoRA → `qwen2.5:14b-krisis-ram` (6–7 Des 2026)

Tujuan: membuat versi qwen2.5:14b yang khusus untuk komentar Krisis RAM. Model `qwen2.5:14b` biasa tetap dipakai untuk topik lain.

**Data latih**
- 766 teks berlabel, dibagi 690 latih dan 76 validasi.
- Asal data: 191 dari dataset tugas, 255 dari run app 30 menit, 320 dari crawl lengkap.
- Distribusi label: Negatif 383, Netral 280, Positif 103.
- Label dibuat oleh Claude dengan panduan sentimen versi baru (yang sekarang ada di preset app). Isi jawaban latih sama persis dengan format JSON app (`sentimen, aspek_utama, teks_ringkas, relevan`).
- **Tidak ada satu pun dari 200 komentar uji yang masuk data latih.** Sudah dicek berdasarkan ID dan teks.

**Proses**
- Training memakai LoRA dengan `mlx-lm` 0.32 di GPU Mac (Apple M4 Pro, RAM 24 GB). Base model: `mlx-community/Qwen2.5-14B-Instruct-4bit`.
- Setting: rank 8, scale 20, 16 layer terakhir (11,5 juta parameter dilatih), learning rate 2e-5, batch 1, loss hanya di bagian jawaban.
- Epoch 1 = 700 iterasi, sekitar 1,5 jam. Val loss turun dari 0,876 ke 0,139.
- Epoch 2 dilanjutkan dari checkpoint epoch 1 sampai iterasi 1380.
- Ollama 0.40 sudah tidak mendukung adapter LoRA terpisah. Karena itu adapter **digabung langsung ke GGUF qwen2.5:14b milik Ollama** dengan `finetune/skrip/merge_lora_gguf.py`. Layer yang kena LoRA disimpan Q8_0 supaya efek training tidak hilang karena pembulatan 4-bit. Hasilnya model 10 GB.
- Bobot versi MLX dan versi Ollama sudah dicek berurutan identik (korelasi 0,993).

**Hasil: 200 komentar uji yang sama dengan Uji 2, prompt app versi baru**

| Model | vs Claude: Akurasi | κ | Macro-F1 | vs Gemini: Akurasi | Macro-F1 | vs konsensus (n=165): Akurasi | Macro-F1 |
|---|---|---|---|---|---|---|---|
| qwen2.5:14b asli, prompt lama | 78,5% | 0,59 | 71,2% | 75,5% | 64,8% | 83,6% | 74,8% |
| qwen2.5:14b asli, prompt baru | 75,5% | 0,54 | 69,6% | 73,5% | 65,4% | 80,6% | 73,3% |
| **qwen2.5:14b-krisis-ram (epoch 1)** | **79,0%** | **0,62** | **74,9%** | **76,0%** | **69,5%** | **84,2%** | **80,1%** |
| qwen2.5:14b-krisis-ram (epoch 2) | 77,5% | 0,61 | 74,7% | 73,0% | 68,5% | 81,2% | 78,0% |
| Gemini (pembanding) | 82,5% | 0,69 | 77,6% | – | – | – | – |

Konsensus = 165 komentar yang label Claude dan Gemini-nya sama.

Per kelas, epoch 1 terhadap konsensus:
- F1 Positif: 70% → 84% (recall 58% → 75%)
- F1 Netral: 62% → 67%
- F1 Negatif: 92% → 90%

**Interpretasi**
- Fine-tuning paling membantu di kelas yang tadinya paling lemah, yaitu **Positif**. Contohnya komentar "untung sudah beli RAM sebelum harga naik", yang dulu sering dilabel Negatif. Macro-F1 naik sekitar 4–5 poin di ketiga acuan.
- Kenaikan akurasi total kecil (+0,5 poin vs Claude). Sebabnya, model asli sudah kuat di Negatif, kelas terbanyak, jadi ruang naiknya ada di kelas minoritas.
- **Epoch 2 lebih buruk dari epoch 1** karena mulai *overfit*: terlalu sering memberi label Netral, dan recall Negatif turun dari 90% ke 80%. Yang dipakai sebagai model final adalah **epoch 1**.
- Label latih berasal dari Claude, jadi perbandingan "vs Claude" sedikit menguntungkan model latih. Acuan **Gemini dan konsensus lebih adil**, dan di keduanya model latih tetap naik: macro-F1 +4,7 vs Gemini dan +5,3 vs konsensus.
- Gemini masih sedikit di atas model latih. Ini wajar, karena Gemini model cloud yang jauh lebih besar, sedangkan `qwen2.5:14b-krisis-ram` jalan 100% lokal di Mac.

**Pemakaian di app**
- Untuk topik Krisis RAM, app Sentimen Lab otomatis memakai `qwen2.5:14b-krisis-ram` saat klasifikasi sentimen, selama model itu terpasang di Ollama. Kalau belum terpasang, app memakai `qwen2.5:14b`.
- Ringkasan, chat, dan topik lain tetap memakai `qwen2.5:14b`.
- Model yang dipakai tercatat di halaman hasil.

## Uji 4: percepatan, model penilai + multi-model (7 Des 2026)

Tujuan: klasifikasi lebih cepat tanpa akurasi turun. App sendiri yang memilih model untuk tiap tugas, user tidak perlu memilih apa pun.

**Perubahan**
- **Format "penilai" (judge).** Model spesialis dilatih ulang supaya hanya menjawab `sentimen`, `aspek_utama`, dan `relevan`, tanpa `teks_ringkas`. Output turun dari ±53 token ke ±27 token per komentar.
- **Data latih lebih banyak.** 1.766 teks berlabel (1.590 latih, 176 validasi), naik dari 766. Tambahan 1.000 label baru dibuat Claude dengan panduan yang sama. 200 komentar uji tetap tidak masuk data latih.
- **Training.** LoRA `mlx-lm`, 1 epoch (1.590 iterasi), setting sama dengan Uji 3. Adapter digabung ke GGUF Ollama dengan `merge_lora_gguf.py`. Hasilnya menggantikan `qwen2.5:14b-krisis-ram` versi Uji 3.
- **Kandidat 7B.** Qwen2.5-7B dilatih dengan data yang sama. Ollama 0.40 menolak impor safetensors Qwen2, jadi hasil fuse dikonversi sendiri ke GGUF (`skrip/hf_ke_gguf_qwen2.py`: Q4_1, embedding/output Q8_0).
- **Paralel.** Ollama `OLLAMA_NUM_PARALLEL=4`, dan app mengirim 4 komentar sekaligus.
- **teks_ringkas.** Komentar ≤25 kata dipakai utuh. Komentar yang lebih panjang diringkas `qwen2.5:3b` (model kecil, 1,9 GB).

**Akurasi: 200 komentar uji yang sama**

| Model | vs Claude: Macro-F1 | vs Gemini: Macro-F1 | vs konsensus (n=165): Akurasi | κ | Macro-F1 | Detik/item (4 paralel) |
|---|---|---|---|---|---|---|
| qwen2.5:14b-krisis-ram Uji 3 (format lengkap) | 74,9% | 69,5% | 84,2% | 0,69 | 80,1% | 1,76 |
| **qwen2.5:14b-krisis-ram Uji 4 (penilai)** | **75,9%** | **69,8%** | **85,5%** | **0,71** | **80,3%** | **1,16** |
| qwen2.5:7b-krisis-ram (penilai) | 72,1% | 66,5% | 82,4% | 0,64 | 74,6% | 0,53 |

- Model penilai 14B sedikit lebih akurat dari Uji 3 di ketiga acuan, dan 34% lebih cepat.
- 7B jauh lebih cepat, tapi macro-F1-nya 5,7 poin di bawah 14B. Syarat yang disepakati adalah maksimal 2 poin di bawah 14B, jadi **7B tidak dipakai**. Penurunan terbesarnya di kelas Positif (F1 81% → 72%) dan Netral (69% → 61%).

**Ringkasan: 12 komentar panjang yang sama**

| Model peringkas | Detik/item | Rata-rata panjang | Catatan |
|---|---|---|---|
| qwen2.5:14b | 1,88 | ±18 kata | lebih rinci |
| **qwen2.5:3b (dipakai)** | **0,33** | ±9 kata | lebih singkat, isi tetap sesuai komentar |

**End-to-end: alur klasifikasi app (`skrip/ujung_ke_ujung.py`)**

| Alur | Detik/item |
|---|---|
| Lama: `qwen2.5:14b` prompt lengkap, satu per satu (60 komentar) | 3,13 |
| **Baru: judge 14B + ringkas 3B, 4 paralel (200 komentar)** | **1,55** |

Klasifikasi jadi sekitar **2× lebih cepat**, dan akurasinya naik. Pada 200 komentar uji, 112 komentar diringkas 3B; sisanya ≤25 kata dan dipakai utuh.

**Yang belum dikerjakan**
- Requant layer Q8_0 di model 14B ke Q4_K_M. Butuh `llama-quantize`, yang tidak terpasang. Efek yang diharapkan: model 10 → 9 GB, sedikit lebih cepat.
- `OLLAMA_NUM_PARALLEL=4` dipasang lewat `launchctl setenv`, jadi hilang setelah restart Mac. Tanpa setting ini, app tetap jalan, hanya lebih lambat karena Ollama mengantrekan permintaan.

## Uji 5: uji ulang pipeline multi-model di dataset tugas final (7 Des 2026)

**Yang diuji:** label yang benar-benar tersimpan di `database/krisis_ram_komentar.csv` (run Lengkap 7 Des siang, 2.663 komentar). Dataset di repo kemudian diganti run Lengkap 7–8 Des (2.674 komentar, alur & model sama): 176 dari 200 sampel Uji 5 ada di dataset baru dan labelnya 100% sama, jadi hasil Uji 5 tetap berlaku. Label yang diuji disimpan di `uji5/kunci_qwen.csv`.
Label itu dibuat pipeline **multi-model lokal**:
- penilai `qwen2.5:14b-krisis-ram` (model Uji 4) untuk sentimen, aspek, dan relevansi;
- peringkas `qwen2.5:3b` untuk `teks_ringkas`.

Alur yang sama sekarang juga dipakai workflow n8n tugas.

**Sampel:** 200 komentar acak berlapis per sumber (`uji5/buat_sampel.py`, seed 5).
- Komentar yang pernah masuk data latih fine-tune atau sampel uji lama **dibuang dulu**, dicek dari teksnya. Ada 791 komentar yang dibuang, sisanya 1.872 komentar.
- Mastodon hanya punya 41 komentar yang belum pernah dipakai, jadi semuanya diambil. Kekurangannya dibagi rata ke sumber lain: YouTube 53, HN 53, Bluesky 53, Mastodon 41.

**Pembanding**
- Claude Opus 5.5 dan Gemini melabeli sampel yang sama **tanpa melihat label qwen**.
- Panduannya sama persis dengan prompt pipeline (`uji5/PROMPT-GEMINI.md`).
- Konsensus = komentar yang label Claude dan Gemini-nya sama.

| Acuan | n | Akurasi qwen | κ | Macro-F1 (CI 95% bootstrap) |
|---|---:|---:|---:|---:|
| Claude | 200 | 78,5% (157/200, ±5,7%) | 0,63 | 75,3% (66,9–82,1%) |
| Gemini | 200 | 77,5% (155/200, ±5,8%) | 0,61 | 72,9% (63,9–80,5%) |
| **Konsensus Claude+Gemini** | **179** | **81,6%** (146/179, ±5,7%) | **0,68** | **77,5%** (68,7–84,8%) |
| *Gemini vs Claude (sesama pembanding)* | 200 | 89,5% | 0,82 | 89,3% |

Distribusi label di sampel:
- qwen: Negatif 95, Netral 93, Positif 12.
- Claude: Negatif 93, Netral 83, Positif 24.
- Gemini: Negatif 88, Netral 91, Positif 21.

**Per kelas vs konsensus**

| Kelas | Precision | Recall | F1 |
|---|---:|---:|---:|
| Positif | 100,0% | 50,0% | 66,7% |
| Netral | 77,6% | 85,7% | 81,5% |
| Negatif | 83,3% | 85,4% | 84,3% |

**Confusion matrix vs konsensus** (baris = konsensus, kolom = qwen)

| | qwen Positif | qwen Netral | qwen Negatif |
|---|---:|---:|---:|
| **Positif** | 10 | 7 | 3 |
| **Netral** | 0 | 66 | 11 |
| **Negatif** | 0 | 12 | 70 |

Akurasi per sumber:
- vs konsensus: YouTube 83,0%, Hacker News 80,4%, Bluesky 87,0%, Mastodon 75,0%.
- vs Gemini: YouTube 83,0%, Hacker News 69,8%, Bluesky 83,0%, Mastodon 73,2%.

**Per kelas vs Claude**

| Kelas | Precision | Recall | F1 |
|---|---:|---:|---:|
| Positif | 100,0% | 50,0% | 66,7% |
| Netral | 74,2% | 83,1% | 78,4% |
| Negatif | 80,0% | 81,7% | 80,9% |

**Confusion matrix vs Claude** (baris = Claude, kolom = qwen)

| | qwen Positif | qwen Netral | qwen Negatif |
|---|---:|---:|---:|
| **Positif** | 12 | 7 | 5 |
| **Netral** | 0 | 69 | 14 |
| **Negatif** | 0 | 17 | 76 |

Akurasi per sumber vs Claude: YouTube 73,6%, Hacker News 83,0%, Bluesky 81,1%, Mastodon 75,6%.

**Pola ketidaksesuaian dengan Claude (43 komentar)**. Polanya sama dengan Gemini.
- **Berita faktual soal harga naik → qwen Netral, Claude Negatif (±10 kasus).** Contohnya postingan berita "Nanya raising DRAM contract prices 20%" dan "HBM4 prices could triple". Panduannya menyebut "harga naik" sebagai Negatif, tapi model membacanya sebagai informasi faktual.
- **Kalimat harapan/saran → qwen Negatif, Claude Positif (5 kasus).** Contohnya "semoga lekas normal lagi harga RAM" dan "ada saatnya gelembung itu pecah". Model menangkap keluhan di baliknya, sedangkan panduan menghitung harapan sebagai Positif.
- **Candaan dan komentar di luar topik → qwen Negatif, Claude Netral (±6 kasus).**
- **Positif tidak pernah salah tebak** (precision 100%). Kalau qwen bilang Positif, Claude selalu setuju. Kelemahannya ada di recall: setengah komentar Positif terbaca Netral/Negatif.
- Salah arah (Positif↔Negatif) hanya 5 dari 200, semuanya kalimat harapan/saran di atas.

**Dibanding Uji 4** (model penilai sama, sampel beda)

| Model penilai `qwen2.5:14b-krisis-ram` | vs Claude macro-F1 | vs Gemini macro-F1 | vs konsensus akurasi | κ | macro-F1 |
|---|---:|---:|---:|---:|---:|
| Uji 4: 200 komentar sampel lama | 75,9% | 69,8% | 85,5% | 0,71 | 80,3% |
| **Uji 5: 200 komentar dataset final** | **75,3%** | **72,9%** | **81,6%** | **0,68** | **77,5%** |

Ringkasnya:
- Terhadap Claude dan Gemini, angkanya **stabil**: selisihnya masih di dalam rentang CI.
- Terhadap konsensus, akurasinya turun 3,9 poin. Kemungkinan karena konsensus Uji 5 mencakup lebih banyak komentar (179 vs 165), termasuk kasus perbatasan yang di Uji 4 tersaring karena Claude dan Gemini tidak sepakat.
- Claude dan Gemini lebih sering sepakat di Uji 5: 89,5% (κ 0,82), naik dari 82,5% (κ 0,69) di Uji 4.
- Jadi performa model penilai tetap terjaga di data baru yang tidak pernah dilihat saat training.
- Selisihnya dengan dua model cloud masih ada, tapi pipeline ini **100% lokal**.

**Kecepatan pipeline multi-model:** run Lengkap 2.812 item selesai dalam 81,5 menit, termasuk crawling, klasifikasi, ringkasan, dan kesimpulan. Rata-ratanya 1,74 detik/item, 100% lokal di Mac.

**File Uji 5** (`evaluasi/uji5/`)
- `buat_sampel.py`: membuat sampel.
- `komentar_uji5_200.csv`: teks tanpa label, untuk pembanding.
- `kunci_qwen.csv`: label pipeline.
- `label_claude.csv`, `hasil_gemini.csv`: label pembanding.
- `PROMPT-GEMINI.md`: prompt untuk Gemini.
- `hitung_uji5.py`: menghitung semua metrik di atas.

## Uji 6: `qwen2.5:14b` biasa vs model trained, dari run app (8 Des 2026)

**Tujuan:** melihat seberapa beda hasil kalau seluruh proses pakai `qwen2.5:14b` biasa (tanpa fine-tuning, tanpa peringkas `qwen2.5:3b`), dibanding pipeline yang dipakai dataset tugas.

**Run yang dibandingkan** (ID = ID run di app Sentimen Lab)

| ID | Model klasifikasi | Panduan & kata kunci | Komentar | Negatif | Netral | Positif | Kecepatan |
|---|---|---|---:|---:|---:|---:|---:|
| `E2748A5A` | `qwen2.5:14b` biasa (penilai + ringkasan) | umum, 4 EN + 4 ID (lewat chat) | 260 | 62,7% | 32,7% | 4,6% | 3,67 dtk/item |
| `5297504E` | `qwen2.5:14b-krisis-ram` + `qwen2.5:3b` | Krisis RAM, preset Demo | 269 | 60,6% | 31,6% | 7,8% | 2,73 dtk/item |
| `DD6234EF` | `qwen2.5:14b-krisis-ram` + `qwen2.5:3b` | Krisis RAM, preset Lengkap (dataset tugas) | 2.674 | 47,6% | 43,1% | 9,3% | 2,04 dtk/item |

Beda distribusi antar-run sebagian besar karena sampelnya beda (skala Demo vs Lengkap, kata kunci beda). Yang adil dibandingkan adalah label **pada komentar yang sama** (dicocokkan lewat `id_post`).

**Label pada komentar yang sama**

| `E2748A5A` (biasa) dibanding | Komentar sama | Sentimen sama | Aspek sama |
|---|---:|---:|---:|
| `DD6234EF` (trained, Lengkap) | 216 | **84,3%** (182) | 83,8% |
| `5297504E` (trained, Demo) | 104 | **85,6%** (89) | 92,3% |

Confusion matrix terhadap `DD6234EF` (baris = trained, kolom = biasa)

| | biasa Negatif | biasa Netral | biasa Positif |
|---|---:|---:|---:|
| **trained Negatif** | 119 | 5 | 1 |
| **trained Netral** | 15 | 53 | 0 |
| **trained Positif** | 2 | 11 | 10 |

Per sumber (sentimen sama): YouTube 86/95, Hacker News 20/24, Mastodon 19/23, Bluesky 57/74.

**Pola beda**
- **Netral → Negatif (15):** berita/info datar soal kelangkaan dianggap negatif oleh model biasa, misalnya kutipan prediksi kelangkaan berlanjut.
- **Positif → Netral (11):** kabar yang menguntungkan konsumen (SSD murah dirilis lagi, prediksi harga DRAM turun, kapasitas HBM bertambah) dianggap faktual saja.
- **"Untung sudah beli duluan" → Negatif (2):** di panduan Krisis RAM ini Positif (merasa beruntung/lega), model biasa fokus ke keluhan harganya.
- **Aspek:** model biasa tidak pernah memakai aspek Performa/Teknis (0 dari 260), padahal aspeknya ada di konfigurasi.
- **Kecepatan:** model biasa ±35% lebih lambat dari pipeline trained di skala yang mirip (3,67 vs 2,73 dtk/item), karena menilai dan meringkas sekaligus dengan model 14B.

**Akurasi:** hanya 18 sampel berlabel Uji 5 yang ikut ter-crawl di run `E2748A5A`. Hasilnya campur (vs Claude: biasa 13, trained 14; vs Gemini: biasa 15, trained 12; vs konsensus n=12: biasa 11, trained 10), jadi **terlalu sedikit untuk menyimpulkan mana yang lebih akurat**. Bukti akurasi yang kuat tetap Uji 3: di data yang sama persis, macro-F1 vs konsensus naik dari 74,8% (biasa) ke 80,1% (trained).

**Batasan:** run `E2748A5A` dibuat lewat menu chat, jadi memakai panduan sentimen umum dan kata kunci hasil susunan AI. Perbedaan di atas adalah gabungan efek **model + prompt**, bukan efek model saja.

**File Uji 6** (`evaluasi/uji6/`)
- `ekspor_label.py`: mengambil label dari riwayat app (butuh file run lokal di `~/Library/Application Support/SentimenLab/runs`).
- `ringkasan_run.csv`: konfigurasi & statistik ketiga run.
- `label_banding.csv`: label sentimen & aspek tiap model untuk 234 komentar yang muncul di run biasa dan salah satu run trained (tanpa teks; teks ada di `database/`).
- `hitung_uji6.py`: menghitung semua angka di atas, cukup dari file CSV di repo.

## Uji 7: model penilai v3, menaikkan recall Positif (8 Des 2026)

**Riwayat versi model penilai**

| Versi | Nama di Ollama | Dibuat di | Data latih | Catatan |
|---|---|---|---|---|
| v1 | `qwen2.5:14b-krisis-ram` (lama) | Uji 3 | 766 teks, format lengkap (dengan `teks_ringkas`) | sudah digantikan v2 |
| v2 | `qwen2.5:14b-krisis-ram` | Uji 4 | 1.766 teks, format penilai | dipakai untuk dataset tugas 7–8 Des (`DD6234EF`); sekarang jadi cadangan |
| **v3** | **`qwen2.5:14b-krisis-ram-v3`** | **Uji 7** | **2.450 teks, format penilai** | **dipakai app & workflow n8n mulai 8 Des malam** |

**Masalah yang mau diperbaiki.** Di Uji 5, Positif dari v2 hampir tidak pernah salah (precision 100%), tapi setengah komentar Positif terbaca Netral/Negatif. Di 400 komentar uji gabungan (Uji 2–4 + Uji 5), recall Positif v2 vs konsensus cuma 63,6% (28/44). Penyebabnya: kelas Positif paling sedikit di data latih v2 (254 dari 1.766), dan kalimat harapan, rasa lega sudah beli duluan, atau kabar harga turun sering dianggap Netral.

**Data latih tambahan**
- 703 label baru oleh Claude Opus 5.5 dengan panduan sentimen preset Krisis RAM, dari komentar di riwayat run app Sentimen Lab (`75A4BAF0` 555, `DD6234EF` 144, `E2748A5A` 4) yang belum pernah dipakai untuk latih maupun uji (dicek dari teks). Per sumber: YouTube 334, HN Comment 235, Bluesky 133, Mastodon 1. **Data Reddit tidak dipakai.**
- Kandidatnya 2.008 komentar. Supaya Positif lebih banyak, yang dipilih: semua 183 komentar yang dilabeli Positif oleh v2, 400 komentar acak yang mengandung kata harapan/harga turun/kapasitas baru (mis. *hope, cheap, drop, glut, new fab, semoga, turun, murah, untung*), dan 120 komentar acak lainnya (seed 7). Semuanya dilabeli ulang satu per satu tanpa melihat label v2. Hasil: Positif 238, Netral 276, Negatif 189; 29 ditandai tidak relevan.
- Patokan label (sama dengan panduan preset): harapan & doa harga normal, merasa beruntung sudah beli, prediksi harga turun, kapasitas pabrik baru/pesaing Tiongkok, efisiensi software sebagai hikmah → **Positif**. Iklan biasa, berita saham, penjelasan faktual, campuran seimbang → **Netral**. Marah, kartel, harga naik, pesimis → **Negatif**.
- Label (tanpa teks komentar) ada di `uji7/label_tambahan.csv`; data latih lengkapnya di `finetune/data_judge_v3/`.
- Total data v3: 2.205 latih + 245 validasi (Positif 491, Netral 1.102, Negatif 857). Positif naik dari 14% ke 20% data.

**Temuan kebocoran data uji.** Saat menyusun data v3 ketahuan **19 komentar sampel Uji 5 ternyata sama persis dengan teks di data latih v2**. Pengecekan di `uji5/buat_sampel.py` hanya membandingkan 150 karakter pertama dengan format yang harus persis sama, jadi 19 komentar itu lolos. Akibatnya angka v2 di Uji 5 sedikit terlalu bagus. Di v3, ke-19 komentar itu **dibuang** dari data latih. Supaya perbandingan adil, `hitung_uji7.py --bersih` membuang 21 komentar uji yang cocok dengan data latih v2 (19 sama persis + 2 tumpang-tindih sebagian), sisa **379 komentar bersih**. Pencocokan longgar yang sama menemukan 3 tumpang-tindih parsial di data v3 (balasan HN yang mengutip komentar lain, dan satu postingan mirip dari akun yang sama), bukan komentar yang sama.

**Training.** Setting sama dengan Uji 4 (LoRA `mlx-lm`, rank 8, scale 20, 16 layer, lr 2e-5, batch 1, `mask_prompt`, seed 30), 1 epoch = 2.205 iterasi, ±3 jam di Mac (±5 dtk/iterasi). Val loss 1,356 → 0,049 (iter 500) → 0,037 (akhir). Adapter digabung ke GGUF dan dipasang sebagai model Ollama baru `qwen2.5:14b-krisis-ram-v3`, jadi v2 tetap ada.

**Hasil: 379 komentar uji bersih** (temperature 0, prompt preset sama dengan app, 4 paralel)

| Acuan | Metrik | v2 `qwen2.5:14b-krisis-ram` | **v3 `qwen2.5:14b-krisis-ram-v3`** |
|---|---|---:|---:|
| Konsensus Claude+Gemini (n=323) | Recall Positif | 65,1% (28/43) | **81,4% (35/43)** |
| | Precision Positif | **96,6%** | 89,7% |
| | F1 Positif | 77,8% | **85,4%** |
| | Macro-F1 | 81,8% | **82,6%** |
| | Akurasi / κ | **84,2% / 0,72** | 82,4% / 0,70 |
| Claude (n=379) | Macro-F1 | 77,9% | 77,9% |
| | Akurasi | **80,2%** | 78,1% |
| Gemini (n=379) | Macro-F1 | 73,4% | **75,4%** |
| | Akurasi | **77,3%** | 76,3% |
| | Detik/item | 1,21 | 1,23 |

Confusion matrix vs konsensus (baris = konsensus, kolom = model; urutan Positif / Netral / Negatif)

| | v2 | v3 |
|---|---|---|
| **Positif** | 28 / 10 / 5 | **35 / 6 / 2** |
| **Netral** | 0 / 85 / 19 | 3 / **90** / 11 |
| **Negatif** | 1 / 16 / **159** | 1 / 34 / 141 |

**Interpretasi**
- **Target tercapai:** recall Positif naik 16 poin, F1 Positif naik 7,6 poin, dan macro-F1 tidak turun di ketiga acuan (konsensus +0,8, Gemini +2,0, Claude sama).
- **Harganya:** akurasi turun 1–2 poin karena v3 lebih sering memberi Netral ke komentar yang konsensus anggap Negatif (16 → 34). Hampir semuanya **berita faktual soal harga naik/kelangkaan** ("AMD naikkan harga GDDR6", "SK hynix: kelangkaan 2027 terparah", "Crucial berhenti jual RAM ke konsumen"). Di label tambahan, berita faktual diberi Netral, sedangkan Claude & Gemini menganggap kabar buruk untuk konsumen itu Negatif. Jadi sumbernya patokan label berita di data tambahan, bukan modelnya.
- Netral → Negatif (salah tebak lama v2 di komentar datar) turun dari 19 ke 11.
- **Keputusan:** v3 dipasang di app & workflow n8n, v2 jadi cadangan otomatis kalau v3 belum terpasang. Dataset tugas di `database/` tetap hasil v2 (run 7–8 Des) dan tidak dilabel ulang.
- **Langkah berikutnya:** samakan patokan berita harga naik/kelangkaan (→ Negatif, sesuai panduan "harga naik") di label tambahan, lalu latih ulang supaya recall Negatif kembali tanpa kehilangan kenaikan Positif.

Angka tanpa membuang komentar yang bocor (400 komentar) ada di `uji7/metrik.txt`; polanya sama (macro-F1 konsensus 81,1 vs 81,1, recall Positif 63,6% → 79,5%).

**File Uji 7** (`evaluasi/uji7/`)
- `config_preset.json`: konfigurasi preset Krisis RAM yang dipakai untuk prompt.
- `jalankan_model.py`: menjalankan satu model Ollama di 400 komentar uji (set Uji 2–4 dibaca dari `~/.cache/krisis-ram-ft/uji.json` di mesin training, set Uji 5 dari `uji5/`).
- `pred_sekarang.json` (v2) dan `pred_v3.json`: prediksi tiap model.
- `hitung_uji7.py`: menghitung semua angka di atas (`--bersih` untuk 379 komentar bersih, `--salah` untuk daftar Positif yang meleset).
- `metrik.txt`: output lengkap, 400 komentar dan 379 bersih.
- `label_tambahan.csv`: 703 label tambahan (`id, source, sentimen, aspek_utama, relevan`).
- `finetune/adapter_judge14_v3/`: adapter LoRA v3. `finetune/data_judge_v3/`: data latih v3. `finetune/skrip/lora_judge14_v3.yaml`, `finetune/skrip/lanjut_v3.sh`: config dan skrip train → merge → `ollama create` → uji. `finetune/log/train_judge14_v3.log`, `finetune/log/lanjut_v3.log`: log.

## Uji 8: model penilai v4, menyeimbangkan Positif dan Negatif (9 Des 2026)

| Versi | Nama di Ollama | Dibuat di | Data latih | Catatan |
|---|---|---|---|---|
| v2 | `qwen2.5:14b-krisis-ram` | Uji 4 | 1.766 teks | dataset tugas di `database/` dilabeli versi ini; sudah dihapus dari Ollama (adapter tetap di `finetune/adapter_judge14/`) |
| v3 | `qwen2.5:14b-krisis-ram-v3` | Uji 7 | 2.450 teks | jadi cadangan |
| **v4** | **`qwen2.5:14b-krisis-ram-v4`** | **Uji 8** | **2.570 teks** | **dipakai app & workflow n8n mulai 9 Des** |

**Masalah yang mau diperbaiki.** v3 menaikkan recall Positif, tapi 34 komentar Negatif (konsensus) terbaca Netral. Hampir semuanya berita faktual soal harga naik atau kelangkaan, yang di label tambahan Uji 7 diberi Netral. Panduan preset sendiri bilang harga naik = Negatif.

**Perubahan data**
- **12 label v3 diperbaiki** Netral → Negatif (berita/info harga naik atau kelangkaan): `uji8/label_diubah_v4.csv` (`id, sentimen_v3, sentimen_v4, alasan`).
- **120 teks berita baru** dilabeli Claude Opus 5.5 dengan panduan preset, dari riwayat run app yang belum dipakai untuk latih maupun uji. Hasil: Negatif 84, Netral 27, Positif 9. Labelnya di `uji8/label_berita_tambahan.csv` (`id, source, sentimen, aspek_utama, relevan`). **Data Reddit tidak dipakai.**
- Total data v4: 2.313 latih + 257 validasi (Positif 500, Netral 1.117, Negatif 953).
- Cek kebocoran: tidak ada komentar uji yang sama persis dengan data v4. Pencocokan longgar menemukan 3 tumpang-tindih parsial yang sama dengan di v3 (u5_91, u5_162, u5_169: balasan HN yang mengutip, dan postingan mirip).

**Training.** Setting sama dengan Uji 7, 1 epoch = 2.313 iterasi, ±3 jam (±4,7 dtk/iterasi). Val loss 1,317 → 0,048 (iter 500) → 0,027 (iter 2000) → 0,045 (akhir). Dipasang sebagai model Ollama baru `qwen2.5:14b-krisis-ram-v4`.

**Hasil: 379 komentar uji bersih** (cara sama dengan Uji 7)

| Acuan | Metrik | v2 | v3 | **v4** |
|---|---|---:|---:|---:|
| Konsensus Claude+Gemini (n=323) | Akurasi | 84,2% | 82,4% | **84,5%** |
| | κ | 0,722 | 0,703 | **0,733** |
| | Macro-F1 | 81,8% | 82,6% | **83,4%** |
| | Recall Positif | 65,1% (28/43) | **81,4% (35/43)** | 72,1% (31/43) |
| | Precision Positif | 96,6% | 89,7% | **96,9%** |
| | F1 Positif | 77,8% | **85,4%** | 82,7% |
| | Recall Negatif | **90,3%** | 80,1% | 86,9% |
| | Recall Netral | 81,7% | **86,5%** | 85,6% |
| Claude (n=379) | Akurasi / macro-F1 | **80,2%** / 77,9% | 78,1% / 77,9% | **80,2% / 78,9%** |
| Gemini (n=379) | Akurasi / macro-F1 | 77,3% / 73,4% | 76,3% / 75,4% | **78,1% / 75,5%** |

Confusion matrix vs konsensus (baris = konsensus, kolom = model; Positif / Netral / Negatif)

| | v2 | v3 | v4 |
|---|---|---|---|
| **Positif** | 28 / 10 / 5 | 35 / 6 / 2 | 31 / 9 / 3 |
| **Netral** | 0 / 85 / 19 | 3 / 90 / 11 | 0 / 89 / 15 |
| **Negatif** | 1 / 16 / 159 | 1 / 34 / 141 | 1 / 22 / 153 |

**Kecepatan.** Saat eval penuh v4 tercatat 2,04 dtk/item, lebih lambat dari angka v3 di Uji 7 (1,23). Supaya adil, v3 dan v4 dijalankan bergantian di 80 komentar yang sama, kondisi mesin sama: v3 1,89 / 1,98, v4 1,93 / 2,04 dtk/item. Jadi kecepatan kedua versi sama; yang berubah kondisi Mac saat diuji (habis training 3 jam).

**Interpretasi**
- v4 terbaik di akurasi, κ, dan macro-F1 untuk **ketiga acuan** (konsensus, Claude, Gemini).
- Negatif → Netral turun dari 34 (v3) ke 22, jadi perbaikan patokan berita harga naik berhasil. Recall Negatif naik 80,1% → 86,9%.
- Harganya: recall Positif turun dari 81,4% ke 72,1% (masih di atas v2 65,1%), dengan precision Positif kembali ke 96,9%. v4 ada di tengah: lebih hati-hati memberi Positif daripada v3, tapi tidak sekaku v2.
- **Keputusan:** v4 dipasang di app & workflow n8n; v3 lalu v2 jadi cadangan otomatis. Dataset tugas di `database/` tetap hasil v2 dan tidak dilabel ulang.

Angka 400 komentar (tanpa membuang yang bocor) dan 379 bersih ada di `uji8/metrik.txt`.

**File Uji 8**
- `uji8/label_diubah_v4.csv`, `uji8/label_berita_tambahan.csv`: perubahan label dan label baru.
- `uji8/metrik.txt`: output `hitung_uji7.py` untuk v2, v3, v4 (400 dan 379 bersih).
- `uji7/pred_v4.json`: prediksi v4 di 400 komentar uji.
- `finetune/adapter_judge14_v4/`: adapter LoRA v4. `finetune/data_judge_v4/`: data latih v4. `finetune/skrip/lora_judge14_v4.yaml`, `finetune/skrip/lanjut_v4.sh`: config dan skrip train → merge → `ollama create` → uji. `finetune/log/train_judge14_v4.log`, `finetune/log/lanjut_v4.log`: log.

## Catatan metodologi (penting disampaikan)

- Ini **kesesuaian dengan anotator pembanding**, bukan akurasi terhadap *ground truth* manusia. Claude juga bisa keliru, terutama di komentar sarkas, candaan, atau campuran.
- Sebagai pembanding: pada sentimen 3 kelas, kesepakatan antar-anotator manusia umumnya juga tidak sempurna, karena kelas netral memang ambigu.
- Untuk angka akurasi yang lebih kuat: manusia (penulis) memeriksa 67 komentar yang labelnya berbeda di `perbandingan_qwen_vs_claude.csv` (kolom `sama = tidak`), lalu akurasi dihitung ulang terhadap label manusia.

## Verifikasi manusia (langkah berikutnya)

1. Buka `lembar_cek_sentimen.xlsx`. Isinya 67 komentar yang labelnya beda, dan label model sengaja disembunyikan.
2. Isi kolom **Label kamu** (Positif/Netral/Negatif) sesuai panduan di sheet Petunjuk.
3. Di Numbers: File > Export To > Excel…, timpa file yang sama.
4. Jalankan `~/.venvs/krisis-ram/bin/python evaluasi/hitung_akurasi.py`.

Skrip menghitung akurasi, precision/recall/F1, macro-F1, dan confusion matrix untuk qwen (dan Claude sebagai pembanding) terhadap label manusia. Asumsinya: 153 komentar yang labelnya sama antara qwen dan Claude dianggap benar.

## File

- `perbandingan_qwen_vs_claude.csv`: 220 baris, berisi `nomor, source, isi_komentar, sentimen_qwen, sentimen_claude, sama`. Jangan dibuka sebelum lembar cek selesai diisi.
- `lembar_cek_sentimen.xlsx`: lembar cek buta, 67 komentar.
- `hitung_akurasi.py`: menghitung akurasi terhadap label manusia.
- `perbandingan_run30menit_qwen_vs_claude.csv`: 200 komentar sampel Uji 2, berisi `no, source, judul, isi_komentar, sentimen_qwen, sentimen_claude, sama`.
- `gemini/`: berisi `komentar_uji_200.csv`, `PROMPT-GEMINI.md`, dan `hasil_gemini.csv` (label Gemini untuk 200 komentar uji).
- `finetune/` (Uji 3):
  - `adapter_epoch1/`: adapter LoRA final, 45 MB. `adapter_epoch2/` untuk pembanding.
  - `data/`: `train.jsonl` (690) dan `valid.jsonl` (76).
  - `skrip/`: `prompt.py`, `build_train.py`, config `lora_config*.yaml`, `merge_lora_gguf.py`, `Modelfile`, `eval_ollama.py`, `metrics.py`.
  - `hasil/`: prediksi tiap model dan `metrik_perbandingan.txt`.
  - `log/`: loss training.
- `finetune/` (Uji 4):
  - `adapter_judge14/`: adapter final model penilai 14B (dipakai). `adapter_judge7/`: kandidat 7B (tidak dipakai).
  - `data_judge/`: `train.jsonl` (1.590) dan `valid.jsonl` (176). `label_tambahan/`: label baru dan `uji.json`.
  - `skrip/`: `lora_judge14.yaml`, `lora_judge7.yaml`, `eval_uji.py`, `metrik_uji.py`, `tes_ringkas.py`, `ujung_ke_ujung.py`, `hf_ke_gguf_qwen2.py`, `lanjut.sh`.
  - `hasil_v2/`: prediksi tiap model, `metrik.txt`, dan hasil ukur end-to-end (`ujung_baru.json`, `ujung_lama.json`).
  - `log/`: `train_judge14.log`, `train_judge7.log`, `lanjut.log`.

Cara membangun ulang model dari adapter (contoh v1; untuk v4 pakai `adapter_judge14_v4/` dan nama `qwen2.5:14b-krisis-ram-v4`, lihat `skrip/lanjut_v4.sh`). Jalankan dari folder `evaluasi/finetune`, dengan venv yang sudah berisi mlx-lm dan gguf:

```bash
python skrip/merge_lora_gguf.py <GGUF qwen2.5:14b di ~/.ollama/models/blobs> adapter_epoch1/adapters.safetensors adapter_epoch1/adapter_config.json skrip/qwen2.5-14b-krisis-ram-merged.gguf
ollama create qwen2.5:14b-krisis-ram -f skrip/Modelfile
```

Path blob GGUF bisa dilihat dari baris `FROM` di `ollama show qwen2.5:14b --modelfile`. File `.gguf` hasil merge ukurannya sekitar 11 GB. Setelah `ollama create` selesai, file itu boleh dihapus.

Catatan: `build_train.py`, `eval_ollama.py`, dan `metrics.py` masih memakai path folder kerja sementara saat training. Ganti dulu variabel path di bagian atas skrip sebelum menjalankannya ulang.
