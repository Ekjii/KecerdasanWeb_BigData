# Analisis Sentimen Krisis RAM — n8n + Ollama + Dashboard Lokal

Tugas Individu **Kecerdasan Web & Big Data**: mengekstrak data multi-source tentang krisis RAM & memory
(lonjakan harga DRAM/NAND, kelangkaan stok akibat serapan server AI/HBM, dampaknya ke PC & gadget),
mengklasifikasikan sentimen dan aspeknya pakai **LLM lokal**, menyimpan hasilnya sebagai **CSV lokal**, lalu
menampilkannya di **dashboard lokal**.

Semua proses berjalan di komputer sendiri (macOS). Internet hanya dipakai untuk mengambil data dari API/feed resmi.

## Arsitektur (1 workflow n8n)

```
             ┌─ HN Search API: Stories ─► Normalisasi ─┬───────────────────────────────┐
             │                                          └► Pilih story ─► HN Comments ─┤
Mulai ─► Konfigurasi ─ Google News RSS (EN + ID) ─► Parse RSS ─────────────────────────┤
             └─ Baca CSV YouTube ─► Extract CSV ─► Normalisasi ────────────────────────┤
                                                                                         ▼
                                                                     Gabung 4 Sumber (Merge)
                                                                                         ▼
                                                     Ollama qwen2.5:14b (format JSON, temperature 0)
                                                     → sentimen, aspek_utama, teks_ringkas, relevan
                                                                                         ▼
                                                                        Validasi skema
                                                       ┌─────────────────────┴─────────────────────┐
                                           Komentar asli (YouTube, HN)                 Berita acuan (Google News, HN Story)
                                    database/krisis_ram_komentar.csv              database/krisis_ram_berita.csv
                                                       └──────────────► dashboard/app.py ◄──────────┘
```

- **Sentimen:** `Positif` / `Netral` / `Negatif`, dinilai dari sudut pandang konsumen.
- **Aspek:** `Harga` / `Stok & Suplai` / `Dampak AI/HBM` / `Performa/Teknis`.
- **Komentar asli dipisah dari berita.** RSS dan HN Story hanya menyediakan judul, tidak ada komentar, jadi
  berita disimpan di file terpisah dan dipakai sebagai **acuan/pembanding**. Tabel wajib dan chart utama dashboard
  hanya memakai komentar asli.

## Struktur repo

| Path | Isi |
|---|---|
| `n8n/workflow_krisis_ram_multisource.json` | **Workflow utama** (4 sumber → Ollama → 2 CSV) |
| `n8n/workflow_krisis_ram_youtube.json` | Workflow crawling komentar YouTube (YouTube Data API v3, butuh API key sendiri) |
| `n8n/workflow_sentimenlab_crawler.json` | Crawler multi-source (YouTube, Hacker News, Google News, Bluesky, Mastodon; Reddit menunggu persetujuan Reddit for Researchers) yang dijalankan app Sentimen Lab untuk topik bebas; permintaan & API key lewat env, hasil mentah ke `database/sentimenlab_crawl/` |
| `mac-app/` | Source app macOS **Sentimen Lab** (SwiftUI): analisis sentimen topik bebas lewat chat, crawling via workflow n8n di atas, klasifikasi multi-model Ollama otomatis. Build: `mac-app/build.sh` |
| `evaluasi/` | Uji akurasi klasifikasi (vs label Claude & Gemini) + fine-tune LoRA model penilai `qwen2.5:14b-krisis-ram`; laporan di `evaluasi/LAPORAN_AKURASI.md` |
| `database/krisis_ram_komentar.csv` | **Dataset utama**: 2.663 komentar asli + sentimen (YouTube, HN, Bluesky, Mastodon) |
| `database/krisis_ram_berita.csv` | Dataset acuan: 149 judul berita + sentimen (Google News, HN Stories) |
| `database/youtube/youtube_komentar_crawl.csv` | Hasil crawling komentar YouTube (input workflow utama) |
| `dashboard/app.py` | Dashboard lokal (Streamlit) |
| `dashboard/screenshots/` | Screenshot dashboard |
| `jalankan_n8n.sh` | Menjalankan n8n lokal di macOS dengan setting yang benar |
| `docker-compose.yml` | Menjalankan n8n + dashboard via Docker |
| `requirements.txt` | Library Python untuk dashboard |
| `.streamlit/config.toml` | Setting dashboard lokal (telemetry & tombol Deploy dimatikan) |

## Asal dataset di `database/`

Dataset yang ada di repo adalah hasil **run Lengkap** tanggal 7 Des 2026 (durasi 81,5 menit):

- **Crawling lewat n8n**, workflow `n8n/workflow_sentimenlab_crawler.json`, dipanggil oleh app Sentimen Lab. Sumbernya YouTube, Hacker News, Bluesky, Mastodon, dan Google News.
- 3.125 item terkumpul, 313 dibuang karena dinilai tidak relevan, 2.812 dianalisis (2.663 komentar + 149 berita), 0 gagal.
- **Klasifikasi pakai Ollama lokal**, model `qwen2.5:14b-krisis-ram` (fine-tune LoRA dari `qwen2.5:14b`, lihat `evaluasi/`). `teks_ringkas`: komentar ≤25 kata memakai teks aslinya, yang lebih panjang diringkas `qwen2.5:3b`.
- Hasil: Negatif 1.293 (49%), Netral 1.160 (44%), Positif 210 (8%).

Workflow `n8n/workflow_krisis_ram_multisource.json` (diagram di atas) tetap bisa dijalankan sendiri. **Perhatian:** run itu
menimpa kedua CSV di `database/` dengan hasil yang lebih kecil (versi awal tugas, 220 komentar dari YouTube + HN).
Uji akurasi di `evaluasi/` memakai 220 komentar versi awal tersebut.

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

Prasyarat: [Ollama](https://ollama.com) (`ollama pull qwen2.5:14b`), Node.js 20 + `npm i -g n8n`, Python 3.

```bash
# 1. import workflow ke n8n lokal
./jalankan_n8n.sh import

# 2a. jalankan lewat UI: buka http://localhost:5678 lalu klik "Execute workflow"
./jalankan_n8n.sh

# 2b. atau tanpa UI (CLI)
./jalankan_n8n.sh execute

# 3. dashboard
python3 -m venv ~/.venvs/krisis-ram
~/.venvs/krisis-ram/bin/pip install -r requirements.txt
~/.venvs/krisis-ram/bin/streamlit run dashboard/app.py     # buka http://localhost:8501
```

`jalankan_n8n.sh` mengatur `KRISIS_DATA_DIR`, `OLLAMA_URL`, `N8N_RESTRICT_FILE_ACCESS_TO`, dan
`N8N_BLOCK_ENV_ACCESS_IN_NODE`, sehingga n8n bisa membaca dan menulis CSV langsung di folder `database/`.

## Cara menjalankan (Docker Compose)

```bash
docker compose up -d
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
- Kalau balasan LLM gagal di-parse, workflow memakai fallback rule-based (kata kunci) supaya baris tetap valid.
- Request ke Ollama diberi jeda 1,5 detik dan timeout 30 menit. Node HTTP Request n8n mengirim semua item secara paralel, jadi tanpa jeda dan timeout panjang Ollama bisa kewalahan.
