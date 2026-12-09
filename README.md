# Analisis Sentimen Krisis RAM — n8n + Ollama + Dashboard Lokal

Tugas Individu **Kecerdasan Web & Big Data**: mengekstrak data multi-source tentang krisis RAM & memory
(lonjakan harga DRAM/NAND, kelangkaan stok akibat serapan server AI/HBM, dampaknya ke PC & gadget),
mengklasifikasikan sentimen dan aspeknya pakai **LLM lokal**, menyimpan hasilnya sebagai **CSV lokal**, lalu
menampilkannya di **dashboard lokal**.

Semua proses berjalan di komputer sendiri (macOS). Internet hanya dipakai untuk mengambil data dari API/feed resmi.

## Arsitektur (1 workflow n8n, multi-model lokal)

```
Mulai ─► Konfigurasi Krisis RAM (kata kunci, filter, skala lengkap/demo)
            ▼
         Crawl HN Stories ─► Crawl HN Comments ─► Crawl Google News (EN + ID) ─► Crawl YouTube ─► Crawl Bluesky ─► Crawl Mastodon
            ▼                                    (semua lewat API/RSS resmi, filter kata kunci di tiap sumber)
         Data Inti: buang ID ganda, gabungkan komentar yang isinya mirip
            ▼
         Penilai Sentimen ─ Ollama qwen2.5:14b-krisis-ram-v4 (fine-tune LoRA v4, JSON, temperature 0, 4 paralel)
            │               → sentimen, aspek_utama, relevan   (teks tidak relevan dibuang)
            ▼
         Peringkas ──────── Ollama qwen2.5:3b, hanya untuk teks > 25 kata → teks_ringkas
            ▼               (teks ≤ 25 kata dipakai apa adanya)
         Gabungkan & validasi skema
            ┌──────────────────────┴──────────────────────┐
  Komentar asli (YouTube, HN, Bluesky, Mastodon)    Berita acuan (Google News, HN Story)
  database/krisis_ram_komentar.csv                  database/krisis_ram_berita.csv
            └─────────────────► dashboard/app.py ◄────────┘
```

Workflow ini dibangun dari node crawler yang sama dengan app Sentimen Lab (`n8n/bangun_workflow_tugas.py`), jadi hasil
workflow tugas dan app konsisten. Kenapa dua model: model penilai 14B yang sudah di-fine-tune paling akurat untuk
sentimen, sedangkan ringkasan cukup pakai model kecil 3B (5–6× lebih cepat). Hasil ukur di `evaluasi/LAPORAN_AKURASI.md`.

- **Sentimen:** `Positif` / `Netral` / `Negatif`, dinilai dari sudut pandang konsumen.
- **Aspek:** `Harga` / `Stok & Suplai` / `Dampak AI/HBM` / `Performa/Teknis`.
- **Komentar asli dipisah dari berita.** RSS dan HN Story hanya menyediakan judul, tidak ada komentar, jadi
  berita disimpan di file terpisah dan dipakai sebagai **acuan/pembanding**. Tabel wajib dan chart utama dashboard
  hanya memakai komentar asli.

## Struktur repo

| Path | Isi |
|---|---|
| `n8n/workflow_krisis_ram_multisource.json` | **Workflow utama**: 6 sumber → Ollama multi-model lokal → 2 CSV |
| `n8n/bangun_workflow_tugas.py` | Membangun workflow utama dari node crawler terbaru (jalankan ulang kalau crawler diubah) |
| `n8n/workflow_krisis_ram_youtube.json` | Versi awal: crawling komentar YouTube terpisah. Sekarang YouTube sudah di-crawl langsung di workflow utama |
| `n8n/workflow_sentimenlab_crawler.json` | Crawler multi-source (YouTube, Hacker News, Google News, Bluesky, Mastodon) yang dijalankan app Sentimen Lab untuk topik bebas; permintaan & API key lewat env, hasil mentah ke `database/sentimenlab_crawl/` |
| `mac-app/` | Source app macOS **Sentimen Lab** (SwiftUI): analisis sentimen topik bebas lewat chat, crawling via workflow n8n di atas, klasifikasi multi-model Ollama otomatis. Build: `mac-app/build.sh` |
| `evaluasi/` | Uji akurasi klasifikasi (vs label Claude & Gemini) + fine-tune LoRA model penilai `qwen2.5:14b-krisis-ram-v4` (v1 → v2 → v3 → v4); laporan di `evaluasi/LAPORAN_AKURASI.md`. Juga fine-tune LoRA model penyusun kesimpulan app `qwen3.5:4b-krisis-ram` (distilasi dari `gemma4:12b`); laporan di `evaluasi/kesimpulan/FINETUNE.md` |
| `database/krisis_ram_komentar.csv` | **Dataset utama**: 2.674 komentar asli + sentimen (YouTube, HN, Bluesky, Mastodon) |
| `database/krisis_ram_berita.csv` | Dataset acuan: 149 judul berita + sentimen (Google News, HN Stories) |
| `database/youtube/youtube_komentar_crawl.csv` | Versi awal: hasil workflow YouTube terpisah (tidak dipakai workflow utama lagi) |
| `dashboard/app.py` | Dashboard lokal (Streamlit) |
| `dashboard/screenshots/` | Screenshot dashboard |
| `jalankan_n8n.sh` | Menjalankan n8n lokal di macOS dengan setting yang benar |
| `restart_n8n.sh` | Mematikan n8n milik proyek ini yang masih jalan/menggantung, lalu menyalakannya lagi (dipanggil app Sentimen Lab tiap dibuka) |
| `docker-compose.yml` | Menjalankan n8n + dashboard via Docker |
| `requirements.txt` | Library Python untuk dashboard |
| `.streamlit/config.toml` | Setting dashboard lokal (telemetry & tombol Deploy dimatikan) |

## Asal dataset di `database/`

Dataset yang ada di repo adalah hasil **run Lengkap** tanggal 7–8 Des 2026 (durasi ±106 menit), dijalankan dari app Sentimen Lab dengan preset Krisis RAM:

- **Crawling lewat n8n**, dengan node crawler yang sama dengan workflow tugas di atas. Sumbernya YouTube, Hacker News, Bluesky, Mastodon, dan Google News.
- 3.119 item unik terkumpul, 299 dibuang karena dinilai tidak relevan, 2.820 dianalisis (2.674 komentar + 146 berita), 0 gagal.
- **Klasifikasi multi-model Ollama lokal:** `qwen2.5:14b-krisis-ram` (hasil fine-tune sendiri, versi 2) menilai sentimen & aspek, `qwen2.5:3b` meringkas komentar > 25 kata. Workflow & app sekarang memakai versi 4 (`qwen2.5:14b-krisis-ram-v4`, lihat Uji 8); dataset ini belum dilabel ulang.
- Komentar per sumber: YouTube 937, Hacker News 827, Bluesky 732, Mastodon 178.
- Hasil: Negatif 1.272 (48%), Netral 1.152 (43%), Positif 250 (9%).
- Cek konsistensi dengan run Lengkap sebelumnya (7 Des siang, 2.663 komentar): 2.341 komentar muncul di kedua run, dan 99,9% label sentimen & aspeknya sama. Bedanya terutama dari 317 komentar YouTube baru (video yang terpilih berbeda).

Menjalankan `./jalankan_n8n.sh execute` memakai alur yang sama dan **menimpa** kedua CSV dengan hasil crawling terbaru
(jumlahnya bisa beda karena komentar di internet terus bertambah). Untuk uji cepat tanpa menimpa dataset, arahkan
`KRISIS_DATA_DIR` ke folder lain dan pakai `KRISIS_SKALA=demo`.

## Skema CSV

**`krisis_ram_komentar.csv`** (dataset utama)

| Kolom | Keterangan |
|---|---|
| `nomor` | Nomor urut |
| `id_post` | ID unik (`yt_…` YouTube, `hn_c_…` HN Comment, `bs_…` Bluesky, `md_…` Mastodon) |
| `tanggal` | `YYYY-MM-DD` |
| `source` | `YouTube` / `Hacker News (Comment)` / `Bluesky` / `Mastodon` |
| `judul_berita` | Judul video YouTube / judul story HN yang dikomentari. Bluesky & Mastodon tidak punya "berita induk", jadi diisi kata kunci/hashtag pencariannya (mis. `Postingan Mastodon #ramshortage`) |
| `isi_komentar` | Teks komentar asli |
| `sentimen_komentar` | `Positif` / `Netral` / `Negatif` |
| `aspek_utama` | `Harga` / `Stok & Suplai` / `Dampak AI/HBM` / `Performa/Teknis` |
| `engagement` | YouTube = likes + balasan, HN Comment = jumlah balasan langsung, Bluesky = likes + repost + balasan, Mastodon = favourites + boost + balasan |
| `teks_ringkas` | Ringkasan 1 kalimat Bahasa Indonesia dari LLM |

**`krisis_ram_berita.csv`** (acuan): `nomor, id_post, tanggal, source, judul_berita, sentimen_berita, aspek_utama, engagement, teks_ringkas`
(engagement HN Story = points + jumlah komentar, Google News = 0 karena RSS tidak punya metrik).

Tabel wajib di dashboard = `Nomor, Judul berita, Isi Komentar, Sentimen Komentar, Source`.

## Cara menjalankan (macOS, lokal)

Prasyarat: [Ollama](https://ollama.com) dengan model `qwen2.5:14b-krisis-ram-v4` (dibangun dari adapter di `evaluasi/finetune/adapter_judge14_v4/`, lihat
`evaluasi/LAPORAN_AKURASI.md`) dan `qwen2.5:3b` (`ollama pull qwen2.5:3b`), Node.js 20 + `npm i -g n8n`, Python 3,
dan API key YouTube Data API v3. Kalau model fine-tune belum ada, cukup `ollama pull qwen2.5:14b`.

Setting Ollama yang dipakai. App Sentimen Lab memasangnya sendiri tiap dibuka (lihat `mac-app/README.md`), dan di Mac ini juga dipasang tiap login lewat LaunchAgent:

```bash
launchctl setenv OLLAMA_NUM_PARALLEL 4        # 4 komentar dinilai bersamaan
launchctl setenv OLLAMA_FLASH_ATTENTION 1     # lebih cepat
launchctl setenv OLLAMA_KV_CACHE_TYPE q8_0    # cache lebih hemat memori
```

Setelah itu buka ulang aplikasi Ollama (app Sentimen Lab melakukannya otomatis kalau server Ollama yang jalan belum memakai setelan ini). Dengan flash attention + KV cache q8_0, model penilai ±30% lebih cepat
(1,87 → 1,29 detik/komentar) dan labelnya tetap sama (200/200 sampel Uji 5 identik).
Diuji lewat `docker compose` (skala demo, 8 Des 2026): 357 item dinilai, 0 gagal, selesai 7,9 menit.
Sebelum percepatan, run demo yang sama butuh 12,6 menit.

```bash
# 1. import workflow ke n8n lokal
./jalankan_n8n.sh import

# 2a. jalankan lewat UI: buka http://localhost:5678 lalu klik "Execute workflow"
./jalankan_n8n.sh

# 2b. atau tanpa UI (CLI), skala lengkap (±1–1,5 jam)
./jalankan_n8n.sh execute

# 2c. uji cepat (±8 menit, ratusan komentar)
KRISIS_SKALA=demo ./jalankan_n8n.sh execute

# 3. dashboard
python3 -m venv ~/.venvs/krisis-ram
~/.venvs/krisis-ram/bin/pip install -r requirements.txt
~/.venvs/krisis-ram/bin/streamlit run dashboard/app.py     # buka http://localhost:8501
```

`jalankan_n8n.sh` mengatur `KRISIS_DATA_DIR`, `OLLAMA_URL`, `KRISIS_SKALA`, `N8N_RESTRICT_FILE_ACCESS_TO`, dan
`N8N_BLOCK_ENV_ACCESS_IN_NODE`, sehingga n8n bisa menulis CSV langsung di folder `database/`. API key YouTube dibaca dari
env `SENTIMENLAB_YT_KEY` atau dari config lokal app Sentimen Lab, dan tidak pernah ditulis ke repo.

## Cara menjalankan (Docker Compose)

```bash
SENTIMENLAB_YT_KEY=<api key> docker compose up -d
docker compose exec n8n n8n import:workflow --input=/workflows/workflow_krisis_ram_multisource.json
docker compose exec -e N8N_RUNNERS_BROKER_PORT=5691 n8n n8n execute --id=KrsRamMultiSrc01
```
n8n di http://localhost:5678, dashboard di http://localhost:8501. Ollama tetap jalan di host dan diakses container
lewat `host.docker.internal:11434`.

## Sumber data & legalitas

| Sumber | Cara akses | Ketentuan |
|---|---|---|
| Hacker News (Stories & Comments) | [HN Search API by Algolia](https://hn.algolia.com/api), API publik resmi, tanpa auth | Konten milik masing-masing penulis di HN. Dipakai untuk riset akademik, tidak dipublikasikan ulang untuk komersial |
| Google News | Feed RSS resmi `news.google.com/rss/search` | Hanya judul, tanggal, dan nama media yang disimpan. Isi artikel tidak diambil |
| YouTube | [YouTube Data API v3](https://developers.google.com/youtube/v3) (`search`, `commentThreads`) dengan API key sendiri | Mengikuti YouTube API Services Terms. API key tidak disimpan di repo |
| Bluesky | [AT Protocol public API](https://docs.bsky.app) (`app.bsky.feed.searchPosts`), tanpa auth | Postingan publik. Handle penulis tidak disimpan |
| Mastodon | [Mastodon REST API](https://docs.joinmastodon.org/methods/timelines/) (timeline hashtag publik), tanpa auth | Postingan publik. Akun penulis tidak disimpan |

- **Tidak ada scraping halaman web.** Semua data diambil lewat API atau RSS resmi.
- **Nama/username penulis komentar tidak disimpan.** Dataset hanya berisi teks, tanggal, dan metrik engagement.
- Model `qwen2.5:14b` berlisensi Apache 2.0 dan dijalankan lokal lewat Ollama. Tidak ada data yang dikirim ke layanan AI cloud.
- Data dipakai untuk keperluan tugas kuliah (non-komersial).

## Catatan metode
- Item yang dinilai LLM **tidak relevan** (`relevan: false`) dibuang.
- Jawaban model yang tidak bisa dibaca (bukan JSON, sentimen/aspek di luar pilihan) dihitung **gagal** dan tidak ditulis ke CSV.
- Node HTTP Request Ollama mengirim 16 permintaan per putaran. Ollama mengerjakan 4 sekaligus (`OLLAMA_NUM_PARALLEL=4`) dan sisanya antre, jadi slot Ollama tidak menganggur. Timeout 10 menit per permintaan, dicoba ulang sekali kalau gagal.
- Kalau `qwen2.5:14b-krisis-ram-v4` belum terpasang, workflow memakai v3, lalu versi 2 `qwen2.5:14b-krisis-ram`; kalau itu juga belum ada (atau `qwen2.5:3b` belum ada), workflow otomatis memakai `qwen2.5:14b`.
