# Dashboard Krisis RAM

Dashboard-nya dibuat pakai Streamlit dan jalan lokal di http://localhost:8501.

Ada dua tab:

- **Komentar asli**: isinya chart sentimen, sentimen per source, sentimen per aspek, jumlah komentar per bulan, dan tabel komentar (Nomor, Judul berita, Isi Komentar, Sentimen Komentar, Source). Tabelnya bisa diunduh jadi CSV.
- **Berita**: sentimen dari judul berita Google News dan Hacker News, buat pembanding aja.

Di sebelah kiri ada filter source, aspek, dan tanggal.

## Cara jalanin

Dari folder utama repo:

```bash
python3 -m venv ~/.venvs/krisis-ram
~/.venvs/krisis-ram/bin/pip install -r requirements.txt
~/.venvs/krisis-ram/bin/streamlit run dashboard/app.py
```

Atau pakai Docker: `docker compose up -d dashboard`

## Tampilannya

![Tab komentar](screenshots/01_komentar_asli.png)

![Tab berita](screenshots/02_berita_acuan.png)
