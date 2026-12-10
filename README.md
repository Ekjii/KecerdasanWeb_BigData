# Analisis Sentimen Krisis RAM

Ini tugas individu mata kuliah Kecerdasan Web & Big Data. Topik yang saya ambil krisis RAM: harga DRAM/NAND naik dan stoknya susah karena banyak diserap server AI (HBM), dan dampaknya kerasa sampai ke orang yang mau rakit PC atau beli gadget.

Saya pengen tau reaksi orang soal ini, jadi komentarnya dikumpulin dari beberapa sumber pakai n8n, dinilai sentimennya pakai LLM lokal di Ollama, disimpan ke CSV, terus ditampilin di dashboard Streamlit. Semuanya jalan di laptop sendiri (macOS), internet dipakai buat ambil datanya.

![Dashboard komentar](dashboard/screenshots/01_komentar_asli.png)

## Hasilnya

Dari 2.674 komentar:

| Sentimen | Jumlah | Persen |
|---|---:|---:|
| Negatif | 1.272 | 48% |
| Netral | 1.152 | 43% |
| Positif | 250 | 9% |

Yang paling banyak dibahas soal harga. Komentarnya dari YouTube 937, Hacker News 827, Bluesky 732, dan Mastodon 178.

## Yang dikumpulkan

| Komponen | Lokasi |
|---|---|
| Workflow n8n | `n8n/workflow_krisis_ram_multisource.json` |
| Database | `database/krisis_ram_komentar.csv` dan `database/krisis_ram_berita.csv` |
| Dashboard | `dashboard/app.py`, screenshot di `dashboard/screenshots/` |
| Docker Compose | `docker-compose.yml` |

Sisanya pendukung:

- `mac-app/`: app macOS Sentimen Lab, alurnya sama tapi topiknya bisa bebas
- `evaluasi/`: uji akurasi, data latih, dan catatan fine-tuning model
- `n8n/workflow_sentimenlab_crawler.json`: crawler yang dipakai app
- `n8n/bangun_workflow_tugas.py`: script buat nyusun workflow utama dari node crawler
- `n8n/workflow_krisis_ram_youtube.json` dan `database/youtube/`: versi awal waktu YouTube masih di-crawl terpisah, sekarang udah nggak dipakai
- `jalankan_n8n.sh` dan `restart_n8n.sh`: buat nyalain n8n dengan setting yang pas

## Alurnya

```
Crawling di n8n (YouTube, Hacker News, Google News, Bluesky, Mastodon)
        |
Filter kata kunci, buang yang dobel, gabung komentar yang mirip
        |
qwen2.5:14b-krisis-ram-v4  -> sentimen, aspek, relevan atau nggak
        |
qwen2.5:3b                 -> ringkasan, khusus teks di atas 25 kata
        |
krisis_ram_komentar.csv + krisis_ram_berita.csv
        |
Dashboard Streamlit
```

Modelnya saya pisah jadi dua karena tugasnya beda. Nilai sentimen lebih susah, jadi pakai model 14B yang udah di-fine-tune. Kalau ringkasan cukup model 3B, jauh lebih cepat.

Sentimennya Positif, Netral, atau Negatif, dilihat dari sudut pandang konsumen. Aspeknya ada empat: Harga, Stok & Suplai, Dampak AI/HBM, dan Performa/Teknis.

Berita saya pisah dari komentar. Google News RSS dan HN Stories cuma ngasih judul, nggak ada isi komentarnya, jadi dipakai buat pembanding. Chart dan tabel utama di dashboard isinya komentar asli semua.

## Soal datanya

Data di folder `database/` hasil run tanggal 7-8 Desember 2026, sekitar 106 menit, dijalankan dari app Sentimen Lab pakai preset Krisis RAM. Node crawler-nya sama dengan workflow n8n tugas. Yang terkumpul 3.119 item, 299 dibuang karena nggak relevan, sisanya 2.674 komentar dan 146 berita.

Catatan: waktu itu model penilainya masih versi 2 (`qwen2.5:14b-krisis-ram`). Workflow yang sekarang udah pakai versi 4, tapi datanya belum saya label ulang.

Isi kolom `krisis_ram_komentar.csv`:

| Kolom | Isi |
|---|---|
| `nomor` | nomor urut |
| `id_post` | ID unik, awalannya sesuai sumber (`yt_`, `hn_c_`, `bs_`, `md_`) |
| `tanggal` | format `YYYY-MM-DD` |
| `source` | YouTube, Hacker News (Comment), Bluesky, atau Mastodon |
| `judul_berita` | judul video atau story yang dikomentari. Bluesky dan Mastodon nggak punya judul, jadi diisi kata kunci atau hashtag pencariannya |
| `isi_komentar` | komentar aslinya |
| `sentimen_komentar` | Positif, Netral, atau Negatif |
| `aspek_utama` | salah satu dari empat aspek di atas |
| `engagement` | YouTube: like + balasan. HN: jumlah balasan. Bluesky dan Mastodon: like + repost + balasan |
| `teks_ringkas` | ringkasan satu kalimat dari LLM |

`krisis_ram_berita.csv` mirip, cuma nggak ada `isi_komentar` dan kolom sentimennya bernama `sentimen_berita`. Engagement Google News isinya 0 karena RSS-nya nggak nyediain.

## Akurasi model

Model penilai saya uji pakai 379 komentar yang udah dibersihkan dari data latih. Pembandingnya label dari Claude dan Gemini. Di 323 komentar yang label keduanya sama, hasil versi 4:

- akurasi 84,5%
- kappa 0,733
- macro-F1 83,4%

Pembandingnya label AI, bukan label manusia, jadi angka ini lebih tepat dibaca sebagai seberapa cocok model lokal dengan dua model itu. Label buat data latihnya juga dari Claude. Detail tiap pengujian ada di `evaluasi/LAPORAN_AKURASI.md`.

## Cara jalanin di Mac

Yang perlu disiapin: [Ollama](https://ollama.com), Node.js 20, n8n (`npm i -g n8n`), Python 3, dan API key YouTube Data API v3.

Modelnya:

```bash
ollama pull qwen2.5:3b
ollama pull qwen2.5:14b
```

`qwen2.5:14b` ini cadangan. Model hasil fine-tune nggak bisa di-pull karena saya buat sendiri, adapter-nya ada di `evaluasi/finetune/adapter_judge14_v4/`. Kalau belum ada, workflow otomatis pakai `qwen2.5:14b`.

Biar Ollama lebih cepat, jalanin ini dulu terus buka ulang Ollama:

```bash
launchctl setenv OLLAMA_NUM_PARALLEL 4
launchctl setenv OLLAMA_FLASH_ATTENTION 1
launchctl setenv OLLAMA_KV_CACHE_TYPE q8_0
```

API key YouTube diisi lewat environment, jangan ditulis di file:

```bash
export SENTIMENLAB_YT_KEY=<api key>
```

Jalanin workflow:

```bash
./jalankan_n8n.sh import      # masukin workflow ke n8n
./jalankan_n8n.sh             # buka http://localhost:5678, klik Execute workflow
```

Bisa juga langsung dari terminal tanpa buka n8n:

```bash
./jalankan_n8n.sh execute                      # data lengkap, sekitar 1-1,5 jam
KRISIS_SKALA=demo ./jalankan_n8n.sh execute    # versi demo, sekitar 8 menit
```

Hati-hati, dua-duanya nimpa CSV di `database/`. Kalau cuma mau nyoba, salin dulu CSV-nya. Buat balikin ke data awal: `git checkout database/`.

Jalanin dashboard:

```bash
python3 -m venv ~/.venvs/krisis-ram
~/.venvs/krisis-ram/bin/pip install -r requirements.txt
~/.venvs/krisis-ram/bin/streamlit run dashboard/app.py
```

Habis itu buka http://localhost:8501.

## Cara jalanin pakai Docker

```bash
SENTIMENLAB_YT_KEY=<api key> docker compose up -d
docker compose exec n8n n8n import:workflow --input=/workflows/workflow_krisis_ram_multisource.json
docker compose exec -e N8N_RUNNERS_BROKER_PORT=5691 n8n n8n execute --id=KrsRamMultiSrc01
```

n8n ada di port 5678, dashboard di 8501. Ollama tetap jalan di laptop, nggak ikut masuk container.

Kalau cuma mau lihat dashboard, cukup `docker compose up -d dashboard`.

## Sumber data

Semua diambil lewat API atau RSS resmi, nggak ada scraping halaman web.

| Sumber | Aksesnya |
|---|---|
| YouTube | [YouTube Data API v3](https://developers.google.com/youtube/v3) |
| Hacker News | [HN Search API](https://hn.algolia.com/api) |
| Google News | RSS, yang diambil judul, tanggal, dan nama media |
| Bluesky | [API publik Bluesky](https://docs.bsky.app) |
| Mastodon | [API publik Mastodon](https://docs.joinmastodon.org/methods/timelines/) |

Username penulis komentar nggak disimpan. Datanya dipakai buat tugas kuliah aja, bukan komersial.

Waktu workflow jalan, komentar cuma diproses model lokal. Yang dikirim ke Claude dan Gemini cuma komentar buat data latih dan pengujian akurasi.
