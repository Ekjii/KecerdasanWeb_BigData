"""Tes manual model qwen2.5:14b-krisis-ram (opsional dibandingkan dengan qwen2.5:14b asli).
Prompt sama persis dengan yang dipakai app Sentimen Lab untuk preset Krisis RAM.
Jalankan: python3 tes_manual.py   (butuh Ollama jalan di localhost:11434)"""
import json, time, urllib.request

OLLAMA = 'http://localhost:11434/api/chat'
SPESIALIS, ASLI = 'qwen2.5:14b-krisis-ram', 'qwen2.5:14b'
TOPIK = 'Krisis RAM & Memory'
KONTEKS = 'lonjakan harga DRAM/NAND, kelangkaan stok karena serapan server AI/HBM, dampak ke rakitan PC dan gadget'
PERSPEKTIF = 'konsumen/pembeli PC & gadget'
PANDUAN = """- Negatif: harga naik, stok langka, kartel/price fixing, produk jadi mahal/spek turun, krisis berlanjut, kekecewaan/kemarahan/keluhan, sindiran atau pesimisme tentang kondisi ini.
- Positif: harga turun/diskon, pasokan membaik, kapasitas produksi bertambah, solusi/alternatif yang menguntungkan konsumen, harapan atau optimisme bahwa kondisi akan membaik, merasa beruntung/lega karena sudah membeli lebih dulu.
- Netral: informasi faktual/teknis atau penjelasan sebab tanpa penilaian, pertanyaan, candaan yang tidak menilai, iklan biasa, komentar di luar topik, atau campuran positif dan negatif yang seimbang."""
ASPEK = ['Harga', 'Stok & Suplai', 'Dampak AI/HBM', 'Performa/Teknis']

SYSTEM = f'''Kamu analis sentimen untuk riset "{TOPIK}" ({KONTEKS}).
Nilai teks dari sudut pandang {PERSPEKTIF}:
{PANDUAN}
Untuk komentar, nilai sentimen KOMENTARNYA (bukan judul beritanya).
aspek_utama WAJIB salah satu dari: {", ".join(f'"{a}"' for a in ASPEK)}.
teks_ringkas: ringkasan 1 kalimat Bahasa Indonesia, maksimal 25 kata, tanpa baris baru.
relevan: true jika teks membahas {TOPIK} atau dampaknya; false jika melenceng dari topik itu.
Balas HANYA objek JSON: {{"sentimen":"Positif|Netral|Negatif","aspek_utama":"...","teks_ringkas":"...","relevan":true}}'''

WARNA = {'Positif': '\033[32m', 'Netral': '\033[33m', 'Negatif': '\033[31m'}
B, D, X = '\033[1m', '\033[2m', '\033[0m'


def klasifikasi(model, judul, komentar):
    user = f"Sumber: YouTube (komentar)\nJudul berita/video: {judul}\nKomentar: {komentar[:1200]}"
    body = {"model": model, "stream": False, "format": "json", "keep_alive": "10m",
            "options": {"temperature": 0, "num_ctx": 4096},
            "messages": [{"role": "system", "content": SYSTEM}, {"role": "user", "content": user}]}
    req = urllib.request.Request(OLLAMA, json.dumps(body).encode(), {"Content-Type": "application/json"})
    t0 = time.time()
    r = json.load(urllib.request.urlopen(req, timeout=300))
    return json.loads(r['message']['content']), time.time() - t0


def tampil(nama, hasil, detik):
    s = str(hasil.get('sentimen', '?'))
    rel = '' if hasil.get('relevan', True) not in (False, 'false') else f'  {D}(tidak relevan){X}'
    print(f"  {nama:<24} {WARNA.get(s, '')}{B}{s:<8}{X} aspek: {hasil.get('aspek_utama', '?')}{rel}  {D}{detik:.1f} dtk{X}")
    print(f"  {'':<24} {D}{hasil.get('teks_ringkas', '')}{X}")


print(f"{B}Tes manual sentimen Krisis RAM{X}")
banding = input("Bandingin juga sama qwen2.5:14b asli? (y/n, default n): ").strip().lower() == 'y'
if banding:
    print(f"{D}Catatan: RAM tidak cukup untuk 2 model sekaligus, jadi Ollama gantian memuat model (lebih lambat).{X}")
judul = 'Harga RAM naik gila-gilaan'
print(f"{D}Ketik komentar lalu Enter. Ketik /judul untuk ganti judul video/berita, /keluar untuk berhenti.{X}")
while True:
    try:
        teks = input(f"\n{B}Komentar>{X} ").strip()
    except (EOFError, KeyboardInterrupt):
        print(); break
    if not teks:
        continue
    if teks == '/keluar':
        break
    if teks == '/judul':
        judul = input('Judul baru: ').strip() or judul
        print(f"{D}Judul sekarang: {judul}{X}")
        continue
    try:
        tampil('qwen2.5:14b-krisis-ram', *klasifikasi(SPESIALIS, judul, teks))
        if banding:
            tampil('qwen2.5:14b (asli)', *klasifikasi(ASLI, judul, teks))
    except Exception as e:
        print(f"  Gagal: {e}. Pastikan Ollama jalan dan model {SPESIALIS} terpasang.")
