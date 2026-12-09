# Sentimen Lab (app macOS)

App native macOS (SwiftUI + Swift Charts) untuk crawling opini publik dan analisis sentimen dengan LLM lokal,
untuk **topik apa pun**. Metodenya sama dengan pipeline n8n tugas Krisis RAM.

> Pengembangan lanjutan dari tugas: pipeline yang sama (n8n → Ollama → CSV) dalam bentuk app macOS untuk topik bebas.

## Fitur
- **Mode chat (layar utama)**: tulis masalah yang mau dicari tahu → qwen2.5:14b memahami maksudnya dan membalas kartu “Maksud kamu: …” (topik, sudut pandang, aspek, kata kunci, sumber, rentang) → setelah kamu setujui (atau koreksi lewat chat) analisis langsung jalan → hasil tampil di chat (rasio %, kotak hijau = positif, putih = netral, merah = negatif) → bisa tanya lanjut, dijawab dari data hasil crawl.
- **Kesimpulan per sentimen**: Ollama (`qwen3.5:4b-krisis-ram` hasil fine-tune, lihat `evaluasi/kesimpulan/FINETUNE.md`; cadangan `qwen3.5:4b`, lalu model bawaan; thinking dimatikan) mengelompokkan komentar tiap sentimen ke 2–5 tema (dengan jumlah komentar & contoh kutipan asli) + kesimpulan umum. Rasio dihitung dari komentar unik + komentar serupa yang digabung.
- **Jumlah data: Demo / Lengkap**: pilih di kartu "Maksud kamu…" atau form analisis. Demo = maks 100 komentar unik per sumber (beberapa menit). Lengkap = maks 1.000 per sumber dengan pagination (YouTube `nextPageToken`, Bluesky `cursor`, Mastodon `max_id`, HN termasuk balasan). Tes krisis RAM: 3.124 item ter-crawl dalam 131 detik; klasifikasi ±2,4 detik/item di qwen2.5:14b (M4 Pro), jadi ±2 jam. Selama proses app mencegah Mac tidur. Kalau di chat pengguna menyebut "ribuan"/"lengkap", rencana otomatis memakai mode Lengkap.
- **Data inti**: komentar yang isinya mirip digabung (“+N serupa”), YouTube berhenti lebih awal kalau komentar barunya sudah jenuh, batas komentar unik per sumber bisa diatur.
- **Sumber**: YouTube (API key dari file konfigurasi lokal), Hacker News Comments, Bluesky, Mastodon, + berita acuan Google News EN/ID & HN Stories.
- **Pemakaian per run**: dari klik Mulai analisis sampai selesai, app mencatat token Ollama (prompt + keluaran, per model) dan energi seluruh Mac (kWh, dari penghitung energi baterai MacBook lewat IOKit, tanpa sudo; diperbarui macOS ±1 menit sekali). Tampil di tab Metode; totalnya di Beranda.
- **Auto-start layanan** saat app dibuka (Ollama dan n8n disiapkan bersamaan):
  - Ollama: app memasang `OLLAMA_NUM_PARALLEL=4`, `OLLAMA_FLASH_ATTENTION=1`, `OLLAMA_KV_CACHE_TYPE=q8_0` lewat `launchctl setenv`, menyalakan Ollama kalau mati, lalu membaca env proses `ollama serve` yang sedang jalan. Kalau setelan itu belum terpakai (misalnya Ollama keburu dinyalakan macOS saat login), Ollama.app dimatikan dan dinyalakan ulang. Tanpa setelan ini penilai ±1,9 detik/item, dengan setelan ±1,3 (48 item, 4 paralel). Status "Setelan cepat aktif" tampil di kartu Ollama di Beranda, plus tombol restart kalau belum aktif.
  - Workflow `n8n/workflow_sentimenlab_crawler.json` dan `n8n/workflow_krisis_ram_multisource.json` di-import ulang ke n8n tiap app dibuka, karena `n8n execute` memakai versi di database n8n, bukan file di repo.
  - n8n (lewat `restart_n8n.sh` di folder proyek: n8n lama milik proyek ini, termasuk yang menggantung, dimatikan dulu lalu dinyalakan ulang dengan `jalankan_n8n.sh`). Saat app ditutup, n8n yang dinyalakan app ikut dimatikan (dipaksa kalau 3 detik belum berhenti). Status tampil live di sidebar & beranda, log n8n bisa dilihat, model yang belum ada bisa diunduh dari app.
- **Analisis baru untuk topik bebas**: topik, konteks, kata kunci EN/ID, kata filter judul, aspek (chip editor), sudut pandang, panduan sentimen, model, sumber & batas jumlah, tanggal mulai.
  - **Saran AI**: Ollama mengisi konteks, kata kunci, filter, dan 4 aspek dari topik.
  - Preset **Krisis RAM & Memory** identik dengan workflow n8n tugas.
  - Estimasi jumlah item & waktu, plus daftar hal yang belum siap.
- **Progres live**: tahapan crawl per sumber, progres klasifikasi + ETA + detik/item, item yang sedang dianalisis, chart sentimen sementara, feed hasil terbaru, tombol batal (hasil parsial tetap disimpan).
- **Dashboard hasil**:
  - Ringkasan: kartu KPI, donut interaktif (klik → tabel terfilter), sentimen per source/aspek (jumlah ↔ %), tren bulanan dengan tooltip hover, komentar paling ramai, perbandingan komentar vs berita.
  - Tabel komentar asli (Nomor, Judul berita, Isi Komentar, Sentimen Komentar, Source) dengan pencarian, filter sentimen/aspek/source, sort, panel detail (ringkasan LLM, link sumber).
  - Tabel berita acuan, tab Metode (konfigurasi, alur data, prompt lengkap).
  - Ekspor CSV dengan skema yang sama seperti output n8n.
- **Riwayat** tersimpan di `~/Library/Application Support/SentimenLab/runs/`, bisa diganti nama/dihapus. Dataset tugas (`database/krisis_ram_*.csv`) bisa dibuka langsung.

## Arsitektur: n8n = mesin crawling, Sentimen Lab = otak & dashboard
Saat analisis dimulai, app menjalankan workflow n8n **“Sentimen Lab - Crawler Multi-Source”** (`n8n/workflow_sentimenlab_crawler.json`, ID `SentimenLabCrawl`) lewat `n8n execute`:
- Permintaan (topik, kata kunci, sumber, batas) dikirim lewat env `SENTIMENLAB_REQUEST`; API key lewat env (`SENTIMENLAB_YT_KEY`), tidak pernah ditulis ke workflow/output.
- Node: Crawl HN Stories → HN Comments → Google News → YouTube (pilih video dengan komentar terbanyak, berhenti saat jenuh) → Bluesky → Mastodon → Data Inti (gabung komentar mirip) → simpan JSON mentah ke `database/sentimenlab_crawl/`.
- Eksekusi tercatat di n8n (menu Executions). App lalu mengklasifikasi (qwen2.5:14b), merangkum, dan menampilkan dashboard.
- Kalau n8n tidak tersedia/gagal, app memakai crawler bawaan (Swift) dengan metode yang sama.

## Sumber data (resmi, tanpa scraping)
HN Search API (Algolia) untuk Stories & Comments · Google News RSS (EN & ID) · YouTube Data API v3 · Bluesky AppView API · Mastodon API. Reddit sudah dihapus dari app dan workflow: riset dengan data Reddit wajib lewat program Reddit for Researchers, dan menurut balasan Reddit Support 8 Des 2026 program itu khusus riset pascasarjana/dosen, sedangkan tugas kuliah S1 tidak memenuhi syarat. X, Instagram, TikTok, dan kolom komentar situs berita tidak dipakai karena tidak punya API resmi gratis untuk membaca komentar publik. API key disimpan di `~/Library/Application Support/SentimenLab/config.json` (izin 0600, tidak masuk repo), diisi lewat Pengaturan, tab YouTube.

## Build
Butuh Xcode (Command Line Tools saja tidak cukup untuk SDK terbaru).
```bash
./build.sh
open "/Applications/Sentimen Lab.app"
```
Hasil build ditaruh di `/Applications` (di luar iCloud, karena metadata iCloud membuat codesign gagal), jadi bisa dibuka lewat Spotlight/Launchpad.
Build di-cache di `~/Library/Caches/SentimenLab-build` (di luar iCloud). Ikon dibuat oleh `Resources/make_icon.swift`.

Untuk run otomatis tanpa klik: `open -a "Sentimen Lab" --args --mulai-preset-ram`. Begitu Ollama dan n8n siap, app langsung
menjalankan analisis preset Krisis RAM, sama seperti klik "Preset: Krisis RAM" lalu "Mulai". Hasilnya masuk riwayat.

## Struktur kode
| File | Isi |
|---|---|
| `Models.swift` | Sentimen, item, konfigurasi (+ prompt sistem), riwayat |
| `Crawler.swift` | Crawler HN/Google News/YouTube, klasifikasi Ollama, saran AI |
| `Pipeline.swift` | Runner progres live, penyimpanan riwayat, CSV |
| `Services.swift` | Start & monitor Ollama, n8n, koneksi internet |
| `Usage.swift` | Pencatat token (task-local per run) dan energi (IOKit AppleSmartBattery) |
| `Support.swift` | Preferensi, API key (file lokal), HTTP retry, util teks/tanggal |
| `Views/` | Beranda, form analisis, progres, dashboard, pengaturan, komponen |

## Logo sumber

`Resources/Logos/` berisi logo resmi YouTube, Hacker News, Google News, Bluesky, dan Mastodon, diambil dari situs masing-masing. Logo cuma dipakai buat menandai asal data di app. Semua merek dan logo milik pemiliknya masing-masing.
