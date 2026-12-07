"""Prompt yang sama persis dengan app Sentimen Lab (preset Krisis RAM).
system_prompt()       : format lama (sentimen + aspek + teks_ringkas + relevan) -> dipakai model umum / fallback
system_prompt_judge() : format penilai (sentimen + aspek + relevan, tanpa ringkasan) -> model spesialis krisis-ram v2"""
import json, os

W = os.path.expanduser('~/.cache/krisis-ram-ft')
RUN = os.path.expanduser('~/Library/Application Support/SentimenLab/runs/C801C676-C70E-426D-8CA3-BCF0318309C3.json')
cfg = json.load(open(RUN))['config']
PANDUAN_BARU = '''- Negatif: harga naik, stok langka, kartel/price fixing, produk jadi mahal/spek turun, krisis berlanjut, kekecewaan/kemarahan/keluhan, sindiran atau pesimisme tentang kondisi ini.
- Positif: harga turun/diskon, pasokan membaik, kapasitas produksi bertambah, solusi/alternatif yang menguntungkan konsumen, harapan atau optimisme bahwa kondisi akan membaik, merasa beruntung/lega karena sudah membeli lebih dulu.
- Netral: informasi faktual/teknis atau penjelasan sebab tanpa penilaian, pertanyaan, candaan yang tidak menilai, iklan biasa, komentar di luar topik, atau campuran positif dan negatif yang seimbang.'''
if os.environ.get('PANDUAN', 'baru') == 'baru':
    cfg = dict(cfg, panduan=PANDUAN_BARU)


def _kepala(c):
    k = c['konteks'].strip(); kt = f" ({k})" if k else ""
    asp = ", ".join(f'"{a}"' for a in c['aspek'])
    return (f'Kamu analis sentimen untuk riset "{c["topik"]}"{kt}.\n'
            f'Nilai teks dari sudut pandang {c["perspektif"]}:\n{c["panduan"]}\n'
            f'Untuk komentar, nilai sentimen KOMENTARNYA (bukan judul beritanya).\n'
            f'aspek_utama WAJIB salah satu dari: {asp}.\n')


def system_prompt(c=None):
    c = c or cfg
    return (_kepala(c) +
            'teks_ringkas: ringkasan 1 kalimat Bahasa Indonesia, maksimal 25 kata, tanpa baris baru.\n'
            f'relevan: true jika teks membahas {c["topik"]} atau dampaknya; false jika melenceng dari topik itu.\n'
            'Balas HANYA objek JSON: {"sentimen":"Positif|Netral|Negatif","aspek_utama":"...","teks_ringkas":"...","relevan":true}')


def system_prompt_judge(c=None):
    c = c or cfg
    return (_kepala(c) +
            f'relevan: true jika teks membahas {c["topik"]} atau dampaknya; false jika melenceng dari topik itu.\n'
            'Balas HANYA objek JSON: {"sentimen":"Positif|Netral|Negatif","aspek_utama":"...","relevan":true}')


def user_msg(it):
    if it.get('kategori', 'Komentar') == 'Komentar':
        return f"Sumber: {it['source']} (komentar)\nJudul berita/video: {it['judul']}\nKomentar: {it['isi'][:1200]}"
    s = f"Sumber: {it['source']}\nJudul: {it['judul']}"
    if it['isi'] != it['judul'] and not it['isi'].startswith(it['judul']):
        s += f"\nIsi: {it['isi'][:800]}"
    return s
