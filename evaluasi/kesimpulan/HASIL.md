# Benchmark model "Menyusun kesimpulan" (9 Des 2026)

Tahap "Menyusun kesimpulan" di app Sentimen Lab: 3 rangkuman per sentimen (paralel) + 1 kesimpulan umum.
Prompt, sampel (maks 60 komentar per sentimen), `num_ctx` 16384, temperature 0.1, `format: json` disalin dari
`mac-app/Sources/SentimenLab/Intelligence.swift`. Thinking dimatikan (`think: false`).
Data: run app `0D1B5767` (363 item; HN Comment, YouTube, Bluesky, Google News, Mastodon, HN Story; tanpa Reddit).
Skrip: `bench_kesimpulan.py`. Keluaran lengkap: `hasil_bench.json`.

## Kecepatan

| Model | Ukuran | Total (dtk) | Ulangan | Gagal |
|---|---:|---:|---|---|
| `qwen2.5:14b` (dipakai app sekarang) | 9,0 GB | 130,9 | 1× | 0 |
| `gemma4:12b` | 7,7 GB | 74,4 | 1× | 0 |
| `qwen3.5:4b` | 4,0 GB | 28,7 | 4×: 28,7 / 28,7 / 27,8 / 28,8 | 0 dari 16 panggilan |
| `gemma4:e4b` | 9,5 GB | 24,5 | 4×: 24,5 / 24,1 / 23,8 / 24,5 | **1 dari 19 panggilan macet** |

Total = 3 rangkuman paralel + kesimpulan umum, tanpa waktu muat model (1,6–5,2 dtk).

**`gemma4:e4b` macet sekali.** Di percobaan pertama, satu rangkuman terus menulis keluaran berulang (±97 ribu token)
sampai timeout 15 menit. Log Ollama mencatat peringatan grammar matcher (`format: json`) di runner `mlx`.
Di 4 percobaan berikutnya tidak terulang. App tidak membatasi panjang keluaran, jadi kalau ini terjadi di app,
pengguna menunggu sampai timeout. Skrip sekarang membatasi keluaran 3.000 token (`num_predict`) supaya benchmark tidak ikut macet.

## Kualitas (dicek ke teks komentar sampel)

Cakupan = komentar sampel yang masuk ke salah satu tema; ganda = nomor yang dipakai lebih dari satu tema.

| Model | Cakupan Pos / Net / Neg | Ganda | Catatan |
|---|---|---|---|
| `qwen2.5:14b` | 21/34, 26/60, 60/60 | 60 | Malas: tema Negatif pertama berisi **semua** nomor 1–60, tema lain juga hampir semua. Tema Netral generik (Harga / Stok / Dampak AI). |
| `gemma4:12b` | 28/34, 55/60, 49/60 | 6 | Paling rapi. Tema spesifik dan cocok dengan teks, mis. "Sinyal Penurunan Harga" [21, 28, 29] memang berita harga RAM melandai; "Steam Deck & kartu memori" sesuai. |
| `qwen3.5:4b` | 21/34, 55/60, 52/60 | 21 | Bahasa rapi, kesimpulan umum benar (54/34/13%). Satu tema Positif keliru: "Kenaikan Permintaan AI ... menurunkan harga" [4, 11, 20, 22] mencampur komentar beli duluan, harga software, dan prediksi kapasitas baru. Tema Negatif banyak tumpang-tindih. |
| `gemma4:e4b` | 31/34, 46/60, 44/60 | 3 | Tema paling banyak (5 per sentimen) dan sebagian besar tepat. Ada sedikit melebih-lebihkan: "puluhan tahun" (sumbernya "lebih dari 10 tahun"), "Samsung dan Apple" (sampelnya SK hynix dan Apple). Satu tema Positif ("Kondisi Pasar") campuran. |

## Kesimpulan

- Keempat model memberi persentase yang benar di kesimpulan umum dan tidak ada nomor komentar di luar sampel.
- **Kualitas:** `gemma4:12b` > `gemma4:e4b` ≈ `qwen3.5:4b` > `qwen2.5:14b`.
- **Kecepatan:** `gemma4:e4b` dan `qwen3.5:4b` sekitar 4,5–5× lebih cepat dari `qwen2.5:14b`.
- **Keandalan:** `qwen3.5:4b` tidak pernah gagal; `gemma4:e4b` sekali macet 15 menit.
- **Keputusan User (9 Des 2026): `qwen3.5:4b`.** App memakainya untuk "Menyusun kesimpulan" di semua topik kalau terpasang (cadangan: model bawaan), dengan `think: false` dan batas 3.000 token. Tes di app (run 363 item): kesimpulan selesai dalam 31 dtk, 4 tema per sentimen.

## Lanjutan: fine-tune

`qwen3.5:4b` sudah di-fine-tune dari jawaban `gemma4:12b`, jadi `qwen3.5:4b-krisis-ram`. Kecepatannya sama, nomor komentar
ganda turun dari 17 jadi 2, dan tema Positif tidak lagi berisi keluhan. App sekarang memakai model itu. Detailnya di `FINETUNE.md`.
