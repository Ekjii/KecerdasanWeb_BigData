# Sentimen Lab

App macOS buat analisis sentimen, dibuat pakai SwiftUI. Ini lanjutan dari tugas Krisis RAM. Alurnya sama (n8n, Ollama, CSV), bedanya topiknya bisa diganti apa aja.

## Yang bisa dilakuin

- Tulis topik lewat chat. App nampilin dulu maksud yang dia tangkap, kalau udah cocok baru analisisnya jalan. Hasilnya bisa ditanya lanjut.
- Bisa juga isi sendiri lewat form: kata kunci, aspek, sumber, sama jumlah data. Preset Krisis RAM udah disiapin.
- Pilih jumlah data Demo (maksimal 100 komentar per sumber) atau Lengkap (maksimal 1.000 per sumber).
- Lihat progresnya langsung waktu analisis jalan. Kalau dibatalin, hasil yang udah ada tetap kesimpan.
- Lihat hasilnya dalam bentuk chart, kesimpulan per sentimen, dan tabel komentar, terus ekspor ke CSV.
- Cek pemakaian token dan listrik tiap run.

## Waktu app dibuka

App nyalain Ollama dan n8n sendiri, jadi nggak perlu buka terminal. Setting Ollama biar cepat (4 paralel, flash attention, KV cache q8_0) juga dipasang otomatis. Kalau Ollama udah nyala tapi belum pakai setting itu, app restart dulu. Workflow n8n di-import ulang dari folder `n8n/` biar selalu versi terbaru.

## Waktu analisis jalan

1. App manggil workflow n8n `workflow_sentimenlab_crawler.json` buat ambil data. Kalau n8n bermasalah, app pakai crawler bawaannya.
2. Komentar yang isinya mirip digabung.
3. Tiap komentar dinilai `qwen2.5:14b-krisis-ram-v4`. Barengan sama itu, komentar yang panjang diringkas `qwen2.5:3b`.
4. `qwen3.5:4b-krisis-ram` nyusun kesimpulan per sentimen.
5. Hasilnya masuk riwayat di `~/Library/Application Support/SentimenLab/runs/`.

Chat dan saran topik pakai `qwen2.5:14b`. Model `krisis-ram` itu hasil fine-tune, catatannya ada di `evaluasi/`.

## Sumber data

YouTube, Hacker News, Google News, Bluesky, dan Mastodon, semuanya lewat API atau RSS resmi.

Reddit nggak dipakai karena tugas kuliah S1 nggak masuk syarat program Reddit for Researchers. X, Instagram, dan TikTok juga nggak dipakai karena nggak ada API resmi gratis buat baca komentar publik.

API key YouTube diisi di Pengaturan. Nyimpennya di laptop (`~/Library/Application Support/SentimenLab/config.json`), nggak masuk repo.

## Cara build

Butuh Xcode.

```bash
./build.sh
open "/Applications/Sentimen Lab.app"
```

Kalau mau langsung jalanin preset Krisis RAM tanpa klik:

```bash
open -a "Sentimen Lab" --args --mulai-preset-ram
```

## Isi kodenya

| File | Isi |
|---|---|
| `Models.swift` | bentuk data, konfigurasi, dan prompt |
| `Crawler.swift` | crawler bawaan dan klasifikasi lewat Ollama |
| `Pipeline.swift` | urutan proses, riwayat, dan CSV |
| `Services.swift` | nyalain dan mantau Ollama dan n8n |
| `Usage.swift` | hitung token dan energi |
| `Support.swift` | pengaturan, API key, dan fungsi bantuan |
| `Views/` | semua tampilan |

Logo YouTube, Hacker News, Google News, Bluesky, dan Mastodon di `Resources/Logos/` milik pemiliknya masing-masing, dipakai cuma buat nandain asal data.
