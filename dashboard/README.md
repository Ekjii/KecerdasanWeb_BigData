# Dashboard Sentimen Krisis RAM (lokal)

Dashboard dibuat dengan [Streamlit](https://streamlit.io) (open-source, Apache 2.0) dan berjalan **lokal** di
`http://localhost:8501`. Telemetry Streamlit dan tombol Deploy (cloud) dimatikan lewat `../.streamlit/config.toml`.

## Isi dashboard

**Tab "Komentar asli (utama)"**, data dari `database/krisis_ram_komentar.csv` (YouTube, Hacker News Comments, Bluesky, Mastodon)
- Kartu ringkasan: total komentar, % Negatif / Netral / Positif
- **Chart distribusi sentimen** (Positif / Netral / Negatif) ← output wajib 1
- Sentimen per source, sentimen per aspek, tren komentar per bulan
- **Tabel `Nomor, Judul berita, Isi Komentar, Sentimen Komentar, Source`** ← output wajib 2, bisa diunduh sebagai CSV

**Tab "Berita (acuan)"**, data dari `database/krisis_ram_berita.csv` (Google News + Hacker News Stories)
- Sentimen judul berita sebagai pembanding. Bukan komentar, jadi dipisah dari tabel utama.

**Filter (sidebar):** source komentar, aspek, rentang tanggal.

## Menjalankan

```bash
python3 -m venv ~/.venvs/krisis-ram
~/.venvs/krisis-ram/bin/pip install -r requirements.txt
~/.venvs/krisis-ram/bin/streamlit run dashboard/app.py
```
(dijalankan dari root repo). Atau lewat Docker: `docker compose up -d dashboard`.

## Screenshot

| File | Isi |
|---|---|
| `screenshots/01_komentar_asli.png` | Tab utama: chart sentimen + tabel 5 kolom wajib |
| `screenshots/02_berita_acuan.png` | Tab berita acuan |
