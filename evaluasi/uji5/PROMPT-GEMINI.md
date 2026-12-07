# Prompt untuk Gemini: label sentimen 200 komentar Uji 5

Prompt-nya sama persis dengan Uji 2–4 (`evaluasi/gemini/PROMPT-GEMINI.md`). Yang beda cuma file komentarnya.

Langkah:
1. Buka Gemini (gemini.google.com). Mulai **chat baru** supaya Gemini tidak terpengaruh chat lama, lalu lampirkan file `komentar_uji5_200.csv` dari folder ini.
2. Copy-paste seluruh teks di blok bawah ini, lalu kirim.
3. Kalau jawabannya terpotong, ketik: `lanjutkan dari nomor terakhir, format sama`.
4. Simpan semua baris jawaban (mulai dari `no,label`) ke file `hasil_gemini.csv` di folder ini, lalu kabari Claude.

```text
Kamu adalah anotator sentimen untuk penelitian kuliah tentang "Krisis RAM & Memory" (lonjakan harga DRAM/NAND, kelangkaan stok karena serapan server AI/HBM, dampak ke rakitan PC dan gadget).

File CSV terlampir berisi 200 komentar publik (kolom: no, sumber, judul, komentar). Beri label sentimen untuk SETIAP komentar dari sudut pandang konsumen/pembeli PC & gadget. Nilai isi KOMENTAR-nya, bukan judul beritanya.

Panduan label:
- Negatif: harga naik, stok langka, kartel/price fixing, produk jadi mahal/spek turun, krisis berlanjut, kekecewaan/kemarahan/keluhan, sindiran atau pesimisme tentang kondisi ini.
- Positif: harga turun/diskon, pasokan membaik, kapasitas produksi bertambah, solusi/alternatif yang menguntungkan konsumen, harapan atau optimisme bahwa kondisi akan membaik, merasa beruntung/lega karena sudah membeli lebih dulu.
- Netral: informasi faktual/teknis atau penjelasan sebab tanpa penilaian, pertanyaan, candaan yang tidak menilai, iklan biasa, komentar di luar topik, atau campuran positif dan negatif yang seimbang.

Aturan:
- Hanya boleh salah satu dari: Positif, Netral, Negatif.
- Jangan melewatkan nomor. Harus ada 200 baris.
- Jangan menulis penjelasan apa pun.

Format jawaban (CSV, persis seperti ini, satu baris per komentar):
no,label
1,Negatif
2,Positif
...
200,Netral
```
