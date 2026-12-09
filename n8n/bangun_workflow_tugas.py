"""Membangun n8n/workflow_krisis_ram_multisource.json (workflow tugas) dari node crawler terbaru.

Node crawling (HN Stories, HN Comments, Google News, YouTube, Bluesky, Mastodon, Data Inti) disalin apa adanya dari
n8n/workflow_sentimenlab_crawler.json, jadi crawling workflow tugas selalu sama dengan yang dipakai app Sentimen Lab.
Setelah itu ditambah klasifikasi multi-model lokal (sama dengan app):
  - penilai  : qwen2.5:14b-krisis-ram-v4 (fine-tune LoRA versi 4, format penilai: sentimen + aspek + relevan), 16 permintaan per putaran
    (kalau v4 belum terpasang: v3, lalu qwen2.5:14b-krisis-ram versi 2, lalu qwen2.5:14b)
    (Ollama mengerjakan 4 sekaligus, sisanya antre, jadi slot Ollama tidak menganggur menunggu yang paling lambat)
  - peringkas: qwen2.5:3b, hanya untuk teks > 25 kata (teks pendek dipakai apa adanya)
lalu ditulis ke database/krisis_ram_komentar.csv dan database/krisis_ram_berita.csv.

Jalankan ulang skrip ini setiap kali workflow crawler diubah:
    python3 n8n/bangun_workflow_tugas.py
"""
import copy
import json
from pathlib import Path

N8N = Path(__file__).resolve().parent
crawler = json.loads((N8N / "workflow_sentimenlab_crawler.json").read_text(encoding="utf-8"))
by_name = {n["name"]: n for n in crawler["nodes"]}

KONFIGURASI = "Konfigurasi Krisis RAM"
PENILAI_PREP = "Siapkan Penilaian"
PENILAI = "Penilai Sentimen (Ollama qwen2.5:14b-krisis-ram-v4)"
BACA = "Baca Jawaban Penilai"
PILIH = "Pilih Teks Panjang"
PERINGKAS = "Peringkas (Ollama qwen2.5:3b)"
GABUNG = "Gabungkan & Validasi Skema"
PER_PUTARAN = 16
LOOP_PENILAI = f"Loop Penilai ({PER_PUTARAN} per putaran)"
CATAT_PENILAI = "Catat Jawaban Penilai"
LOOP_PERINGKAS = f"Loop Peringkas ({PER_PUTARAN} per putaran)"
CATAT_PERINGKAS = "Catat Ringkasan"

# ---------------------------------------------------------------- kode node
KODE_KONFIGURASI = r"""// Konfigurasi topik Krisis RAM, sama dengan preset "Krisis RAM" di app Sentimen Lab.
// KRISIS_SKALA=lengkap (default, ribuan komentar, ±1–1,5 jam) atau demo (ratusan komentar, ±8 menit).
const skala = String($env.KRISIS_SKALA || 'lengkap').toLowerCase() === 'demo' ? 'demo' : 'lengkap';
const lengkap = skala === 'lengkap';
const cfg = {
  topik: 'Krisis RAM & Memory',
  konteks: 'lonjakan harga DRAM/NAND, kelangkaan stok karena serapan server AI/HBM, dampak ke rakitan PC dan gadget',
  perspektif: 'konsumen/pembeli PC & gadget',
  panduan: [
    '- Negatif: harga naik, stok langka, kartel/price fixing, produk jadi mahal/spek turun, krisis berlanjut, kekecewaan/kemarahan/keluhan, sindiran atau pesimisme tentang kondisi ini.',
    '- Positif: harga turun/diskon, pasokan membaik, kapasitas produksi bertambah, solusi/alternatif yang menguntungkan konsumen, harapan atau optimisme bahwa kondisi akan membaik, merasa beruntung/lega karena sudah membeli lebih dulu.',
    '- Netral: informasi faktual/teknis atau penjelasan sebab tanpa penilaian, pertanyaan, candaan yang tidak menilai, iklan biasa, komentar di luar topik, atau campuran positif dan negatif yang seimbang.',
  ].join('\n'),
  aspek: ['Harga', 'Stok & Suplai', 'Dampak AI/HBM', 'Performa/Teknis'],
  keywordsEN: ['RAM shortage', 'RAM prices', 'DRAM price', 'DRAM shortage', 'memory prices', 'memory shortage',
               'memory crisis', 'HBM memory', 'DDR5 price', 'NAND price', 'SSD prices'],
  keywordsID: ['harga RAM', 'krisis RAM', 'kelangkaan memori', 'harga SSD naik', 'HBM AI memori'],
  filterTerms: ['ram', 'dram', 'nand', 'hbm', 'ddr', 'lpddr', 'gddr', 'ssd', 'micron', 'hynix', 'cxmt', 'ymtc',
                'memori', 'memory chip', 'memory price', 'memory shortage', 'memory crisis', 'memory market', 'memory supply'],
  sejak: '2025-01-01T00:00:00.000Z',
  // Reddit tidak dipakai: riset dengan data Reddit wajib lewat program Reddit for Researchers (khusus riset pascasarjana/dosen; tugas S1 tidak memenuhi syarat)
  sumber: { hnStories: true, hnComments: true, gnEN: true, gnID: true, youtube: true, bluesky: true, mastodon: true, reddit: false },
  lengkap,
  ...(lengkap
    ? { maxStories: 60, commentStories: 40, commentsPerStory: 40, newsPerLang: 50, ytVideosPerQuery: 10, ytCommentsPerVideo: 300, batas: 1000, halaman: 6, ytKandidat: 25 }
    : { maxStories: 30, commentStories: 8, commentsPerStory: 6, newsPerLang: 20, ytVideosPerQuery: 4, ytCommentsPerVideo: 60, batas: 100, halaman: 1, ytKandidat: 15 }),
};
const setting = {
  skala,
  OLLAMA_URL: String($env.OLLAMA_URL || 'http://127.0.0.1:11434').replace(/\/+$/, ''),
  DATA_DIR: $env.KRISIS_DATA_DIR || 'database',
  // fine-tune LoRA (lihat evaluasi/LAPORAN_AKURASI.md Uji 8): v4 dulu, kalau belum terpasang pakai versi sebelumnya
  MODEL_PENILAI: ['qwen2.5:14b-krisis-ram-v4', 'qwen2.5:14b-krisis-ram-v3', 'qwen2.5:14b-krisis-ram'],
  MODEL_PERINGKAS: 'qwen2.5:3b',
  MODEL_CADANGAN: 'qwen2.5:14b',            // dipakai kalau model di atas belum terpasang di Ollama
  BATAS_KATA_ASLI: 25,
};
return [{ json: { cfg, setting, items: [], log: [], stories: [], mulai: new Date().toISOString() } }];
"""

KODE_SIAPKAN_PENILAIAN = r"""// Satu item per teks + body permintaan ke model penilai. Prompt identik dengan app Sentimen Lab
// (Models.swift systemPromptJudge, Crawler.swift userMessage) dan data latih fine-tune.
const { cfg, setting } = $(KONFIGURASI).first().json;
const inti = $input.first().json;
let tersedia = [];
try {
  const tags = await this.helpers.httpRequest({ url: setting.OLLAMA_URL + '/api/tags', json: true, timeout: 15000 });
  tersedia = (tags.models || []).map(m => m.name);
} catch (e) {
  throw new Error('Ollama tidak bisa dihubungi di ' + setting.OLLAMA_URL + ': ' + e.message);
}
const penilai = setting.MODEL_PENILAI.find(m => tersedia.includes(m)) || setting.MODEL_CADANGAN;
const peringkas = tersedia.includes(setting.MODEL_PERINGKAS) ? setting.MODEL_PERINGKAS : setting.MODEL_CADANGAN;
if (!tersedia.includes(penilai)) throw new Error('Model ' + penilai + ' belum ada di Ollama (ollama pull ' + penilai + ')');

const aspekList = cfg.aspek.map(a => '"' + a + '"').join(', ');
const system = 'Kamu analis sentimen untuk riset "' + cfg.topik + '" (' + cfg.konteks + ').\n'
  + 'Nilai teks dari sudut pandang ' + cfg.perspektif + ':\n' + cfg.panduan + '\n'
  + 'Untuk komentar, nilai sentimen KOMENTARNYA (bukan judul beritanya).\n'
  + 'aspek_utama WAJIB salah satu dari: ' + aspekList + '.\n'
  + 'relevan: true jika teks membahas ' + cfg.topik + ' atau dampaknya; false jika melenceng dari topik itu.\n'
  + 'Balas HANYA objek JSON: {"sentimen":"Positif|Netral|Negatif","aspek_utama":"...","relevan":true}';
const potong = (s, n) => Array.from(String(s)).slice(0, n).join('');
const pesan = it => {
  if (it.kategori === 'Komentar') return 'Sumber: ' + it.source + ' (komentar)\nJudul berita/video: ' + it.judul + '\nKomentar: ' + potong(it.isi, 1200);
  let s = 'Sumber: ' + it.source + '\nJudul: ' + it.judul;
  if (it.isi !== it.judul && !String(it.isi).startsWith(it.judul)) s += '\nIsi: ' + potong(it.isi, 800);
  return s;
};
return (inti.items || []).map((it, idx) => ({ json: {
  idx, item: it, penilai, peringkas,
  body: { model: penilai, stream: false, keep_alive: '20m', format: 'json', options: { temperature: 0, num_ctx: 4096 },
          messages: [{ role: 'system', content: system }, { role: 'user', content: pesan(it) }] },
} }));
""".replace("KONFIGURASI", json.dumps(KONFIGURASI))

KODE_BACA = r"""// Baca jawaban JSON model penilai. Teks tidak relevan dibuang; jawaban rusak/timeout dihitung gagal.
const { cfg, setting } = $(KONFIGURASI).first().json;
const sumber = $(PENILAI_PREP).all().map(x => x.json);
const catatan = $input.all().map(x => x.json);
const sentimen = v => { const s = String(v || '').trim().toLowerCase();
  if (s.startsWith('pos')) return 'Positif'; if (s.startsWith('neg')) return 'Negatif';
  if (s.startsWith('net') || s.startsWith('neu')) return 'Netral'; return null; };
const aspek = v => { const s = String(v || '').trim().toLowerCase(); if (!s) return null;
  return cfg.aspek.find(a => a.toLowerCase() === s) || cfg.aspek.find(a => s.includes(a.toLowerCase()) || a.toLowerCase().includes(s)) || null; };
const noEmoji = s => { let o = ''; for (const ch of String(s || '')) { const cp = ch.codePointAt(0);
  if (cp === 0xFE0F || cp === 0x200D || (cp >= 0x1F3FB && cp <= 0x1F3FF)) continue;
  if (/\p{Emoji_Presentation}/u.test(ch) || (/\p{Emoji}/u.test(ch) && cp >= 0x2190)) continue; o += ch; } return o; };
const bersih = s => noEmoji(s).replace(/\s+/g, ' ').trim();
let tidakRelevan = 0, gagal = 0;
const contohGagal = [];
const out = [];
catatan.sort((a, b) => a.idx - b.idx);
for (const c of catatan) {
  const src = sumber[c.idx];
  let p = null;
  try { p = JSON.parse(c.jawaban); } catch (e) { p = null; }
  if (!src || !p) { gagal++; if (contohGagal.length < 3) contohGagal.push(c.error || String(c.jawaban).slice(0, 80)); continue; }
  const rel = p.relevan;
  if (rel === false || String(rel).toLowerCase() === 'false') { tidakRelevan++; continue; }
  const s = sentimen(p.sentimen), a = aspek(p.aspek_utama);
  if (!s || !a) { gagal++; continue; }
  const it = src.item;
  const teks = bersih(it.kategori === 'Komentar' ? it.isi : it.judul);
  const kata = teks.split(/\s+/).filter(Boolean).length;
  out.push({ json: { idx: src.idx, item: it, sentimen: s, aspek: a, teks, perluRingkas: kata > setting.BATAS_KATA_ASLI,
                     penilai: src.penilai, peringkas: src.peringkas } });
}
// statistik total di item terakhir (dibaca node Gabungkan)
if (out.length) Object.assign(out[out.length - 1].json, { tidakRelevan, gagal, contohGagal, dinilai: catatan.length });
return out;
""".replace("KONFIGURASI", json.dumps(KONFIGURASI)).replace("PENILAI_PREP", json.dumps(PENILAI_PREP))

KODE_PILIH = r"""// Hanya teks > 25 kata yang diringkas model kecil; teks pendek dipakai apa adanya.
// Instruksi ditaruh di pesan user (model kecil lebih patuh), sama dengan app (Crawler.swift ringkasan).
const sys = 'Kamu meringkas komentar internet ke Bahasa Indonesia. Selalu jawab dalam Bahasa Indonesia, walaupun komentarnya berbahasa Inggris.';
const potong = (s, n) => Array.from(String(s)).slice(0, n).join('');
const out = $input.all().filter(x => x.json.perluRingkas).map(x => {
  const it = x.json.item;
  const isi = it.kategori === 'Komentar' ? potong(it.isi, 1500) : it.judul;
  const user = 'Komentar:\n' + isi + '\n\nTulis ringkasan komentar di atas dalam 1 kalimat Bahasa Indonesia sepanjang 10 sampai 25 kata. '
    + 'Hanya pakai informasi yang ada di komentar, pertahankan pendapat penulisnya. Balas hanya kalimat ringkasannya.';
  return { json: { idx: x.json.idx, body: { model: x.json.peringkas, stream: false, keep_alive: '20m',
    options: { temperature: 0, num_ctx: 4096, num_predict: 90 },
    messages: [{ role: 'system', content: sys }, { role: 'user', content: user }] } } };
});
// selalu keluarkan minimal 1 item supaya alur tetap lanjut walau tidak ada teks panjang
return out.length ? out : [{ json: { idx: -1, kosong: true } }];
"""

KODE_GABUNG = r"""// Pasang teks_ringkas, lalu cek skema setiap baris sebelum ditulis ke CSV.
const { setting } = $(KONFIGURASI).first().json;
const dinilai = $(BACA).all().map(x => x.json);
const jawab = $input.all().map(x => x.json);
const noEmoji = s => { let o = ''; for (const ch of String(s || '')) { const cp = ch.codePointAt(0);
  if (cp === 0xFE0F || cp === 0x200D || (cp >= 0x1F3FB && cp <= 0x1F3FF)) continue;
  if (/\p{Emoji_Presentation}/u.test(ch) || (/\p{Emoji}/u.test(ch) && cp >= 0x2190)) continue; o += ch; } return o; };
const bersih = s => noEmoji(s).replace(/\s+/g, ' ').trim();
const ringkasan = new Map();
for (const j of jawab) {
  if (j.idx < 0) continue;
  const r = bersih(j.jawaban || '').replace(/^["']+|["']+$/g, '');
  if (r) ringkasan.set(j.idx, r);
}
let cadangan = 0;
const SENTIMEN = ['Positif', 'Netral', 'Negatif'];
const rows = dinilai.map(d => {
  const it = d.item;
  let ringkas = d.teks || it.judul;
  if (d.perluRingkas) {
    ringkas = ringkasan.get(d.idx);
    if (!ringkas) { cadangan++; ringkas = d.teks.split(/\s+/).slice(0, setting.BATAS_KATA_ASLI).join(' ') + ' …'; }
  }
  return { kategori: it.kategori, id_post: it.id, tanggal: String(it.tanggal || '').slice(0, 10), source: it.source,
           judul_berita: bersih(it.judul), isi: String(it.isi || '').replace(/\s+/g, ' ').trim(),
           sentimen: d.sentimen, aspek_utama: d.aspek, engagement: Number(it.engagement) || 0, teks_ringkas: ringkas };
});
const salah = rows.filter(r => !r.id_post || !/^\d{4}-\d{2}-\d{2}$/.test(r.tanggal) || !SENTIMEN.includes(r.sentimen) || !r.teks_ringkas);
if (salah.length) throw new Error(salah.length + ' baris tidak sesuai skema, contoh id: ' + salah[0].id_post);
const akhir = dinilai[dinilai.length - 1] || {};
const info = { penilai: (dinilai[0] || {}).penilai, peringkas: (dinilai[0] || {}).peringkas,
               dinilai: akhir.dinilai || 0, relevan: rows.length, tidakRelevan: akhir.tidakRelevan || 0, gagal: akhir.gagal || 0,
               contohGagal: akhir.contohGagal || [],
               diringkas: ringkasan.size, ringkasCadangan: cadangan };
return rows.map((r, i) => ({ json: i === 0 ? Object.assign({}, r, { _info: info }) : r }));
""".replace("KONFIGURASI", json.dumps(KONFIGURASI)).replace("BACA", json.dumps(BACA))

KODE_DATASET_KOMENTAR = r"""// Komentar asli: urutan sama dengan ekspor app (YouTube, HN, lainnya; engagement terbesar dulu)
const urut = { 'YouTube': 0, 'Hacker News (Comment)': 1 };
const rows = $input.all().map(x => x.json).filter(r => r.kategori === 'Komentar');
rows.sort((a, b) => ((urut[a.source] ?? 9) - (urut[b.source] ?? 9)) || (b.engagement - a.engagement) || (a.id_post < b.id_post ? -1 : a.id_post > b.id_post ? 1 : 0));
return rows.map((r, i) => ({ json: { nomor: i + 1, id_post: r.id_post, tanggal: r.tanggal, source: r.source,
  judul_berita: r.judul_berita, isi_komentar: r.isi, sentimen_komentar: r.sentimen, aspek_utama: r.aspek_utama,
  engagement: r.engagement, teks_ringkas: r.teks_ringkas } }));
"""

KODE_DATASET_BERITA = r"""// Berita acuan (judul saja): Google News dulu, lalu HN Story; terbaru dulu
const urut = { 'Google News': 0, 'Hacker News (Story)': 1 };
const rows = $input.all().map(x => x.json).filter(r => r.kategori !== 'Komentar');
rows.sort((a, b) => ((urut[a.source] ?? 9) - (urut[b.source] ?? 9)) || (a.tanggal !== b.tanggal ? (a.tanggal > b.tanggal ? -1 : 1) : (a.id_post < b.id_post ? -1 : 1)));
return rows.map((r, i) => ({ json: { nomor: i + 1, id_post: r.id_post, tanggal: r.tanggal, source: r.source,
  judul_berita: r.judul_berita, sentimen_berita: r.sentimen, aspek_utama: r.aspek_utama,
  engagement: r.engagement, teks_ringkas: r.teks_ringkas } }));
"""

# ---------------------------------------------------------------- susun node
def code(name, js, pos, **extra):
    n = {"parameters": {"jsCode": js}, "name": name, "type": "n8n-nodes-base.code", "typeVersion": 2, "position": pos}
    n.update(extra)
    return n


def ollama(name, pos):
    return {
        "parameters": {
            "method": "POST",
            "url": "={{ $('" + KONFIGURASI + "').first().json.setting.OLLAMA_URL }}/api/chat",
            "sendBody": True, "specifyBody": "json", "jsonBody": "={{ JSON.stringify($json.body) }}",
            # dipanggil di dalam loop 16 item: ke-16 permintaan dikirim bersamaan, Ollama mengerjakan 4 sekaligus
            # (OLLAMA_NUM_PARALLEL=4) dan sisanya antre; putaran berikutnya dikirim setelah semuanya dijawab
            "options": {"timeout": 600000},
        },
        "name": name, "type": "n8n-nodes-base.httpRequest", "typeVersion": 4.2, "position": pos,
        "retryOnFail": True, "maxTries": 2, "waitBetweenTries": 2000, "onError": "continueRegularOutput",
    }


def loop(name, pos):
    return {"parameters": {"batchSize": PER_PUTARAN, "options": {}}, "name": name, "type": "n8n-nodes-base.splitInBatches",
            "typeVersion": 3, "position": pos}


def catat(name, loop_name, pos):
    v = lambda i, n, e, t: {"id": i, "name": n, "value": e, "type": t}
    return {"parameters": {"mode": "manual", "assignments": {"assignments": [
                v("c1", "idx", "={{ $('" + loop_name + "').item.json.idx }}", "number"),
                v("c2", "jawaban", "={{ $json.message ? $json.message.content : '' }}", "string"),
                v("c3", "error", "={{ $json.error ? ($json.error.message || 'error') : '' }}", "string")]},
            "options": {}},
            "name": name, "type": "n8n-nodes-base.set", "typeVersion": 3.4, "position": pos}


def csv_nodes(label, berkas, y):
    return [
        {"parameters": {"operation": "csv", "binaryPropertyName": "data", "options": {"fileName": berkas, "headerRow": True}},
         "name": "CSV " + label, "type": "n8n-nodes-base.convertToFile", "typeVersion": 1.1, "position": [4180, y]},
        {"parameters": {"operation": "write", "fileName": "={{ $('" + KONFIGURASI + "').first().json.setting.DATA_DIR }}/" + berkas,
                        "dataPropertyName": "data", "options": {}},
         "name": "Simpan " + berkas, "type": "n8n-nodes-base.readWriteFile", "typeVersion": 1.1, "position": [4400, y]},
    ]


CRAWL = ["Crawl HN Stories", "Crawl HN Comments", "Crawl Google News", "Crawl YouTube", "Crawl Bluesky", "Crawl Mastodon",
         "Data Inti (gabung komentar mirip)"]
nodes = [
    {"parameters": {}, "name": "Mulai", "type": "n8n-nodes-base.manualTrigger", "typeVersion": 1, "position": [0, 300]},
    code(KONFIGURASI, KODE_KONFIGURASI, [220, 300]),
]
for i, name in enumerate(CRAWL):
    n = copy.deepcopy(by_name[name])
    n.pop("id", None)
    n["position"] = [440 + i * 220, 300]
    nodes.append(n)
x = 440 + len(CRAWL) * 220
nodes += [
    code(PENILAI_PREP, KODE_SIAPKAN_PENILAIAN, [x, 300]),
    loop(LOOP_PENILAI, [x + 220, 300]),
    ollama(PENILAI, [x + 440, 480]),
    catat(CATAT_PENILAI, LOOP_PENILAI, [x + 660, 480]),
    code(BACA, KODE_BACA, [x + 440, 120]),
    code(PILIH, KODE_PILIH, [x + 660, 120]),
    loop(LOOP_PERINGKAS, [x + 880, 120]),
    ollama(PERINGKAS, [x + 1100, 300]),
    catat(CATAT_PERINGKAS, LOOP_PERINGKAS, [x + 1320, 300]),
    code(GABUNG, KODE_GABUNG, [x + 1100, -60]),
    code("Dataset Komentar Asli", KODE_DATASET_KOMENTAR, [x + 1320, -160]),
    code("Dataset Berita (Acuan)", KODE_DATASET_BERITA, [x + 1320, 40]),
]
nodes += csv_nodes("Komentar", "krisis_ram_komentar.csv", -160) + csv_nodes("Berita", "krisis_ram_berita.csv", 40)
nodes.append({
    "parameters": {
        "content": "## Krisis RAM — Pipeline Sentimen Multi-Source\n"
        "**Crawling (API/RSS resmi):** YouTube Data API v3, HN Search API (Stories & Comments), Google News RSS (EN+ID), "
        "Bluesky & Mastodon (API publik). Node crawling sama dengan crawler app Sentimen Lab.\n"
        "**Klasifikasi lokal multi-model (Ollama):** `qwen2.5:14b-krisis-ram-v4` (fine-tune LoRA v4) menilai sentimen, aspek & relevansi "
        "(4 paralel); `qwen2.5:3b` meringkas teks > 25 kata.\n"
        "**Output:** `krisis_ram_komentar.csv` (komentar asli) & `krisis_ram_berita.csv` (berita acuan).\n\n"
        "Jalankan lewat `./jalankan_n8n.sh` (Mac) atau `docker compose` supaya `OLLAMA_URL`, `KRISIS_DATA_DIR` & "
        "`SENTIMENLAB_YT_KEY` terisi. `KRISIS_SKALA=demo` untuk uji cepat.",
        "height": 300, "width": 640},
    "name": "Catatan", "type": "n8n-nodes-base.stickyNote", "typeVersion": 1, "position": [160, -60],
})
for i, n in enumerate(nodes):
    n["id"] = f"krs-{i:02d}"

ke = lambda *names: [{"node": n, "type": "main", "index": 0} for n in names]
urutan = ["Mulai", KONFIGURASI] + CRAWL + [PENILAI_PREP, LOOP_PENILAI]
conn = {a: {"main": [ke(b)]} for a, b in zip(urutan, urutan[1:])}
# splitInBatches v3: output 0 = selesai (semua hasil), output 1 = putaran berikutnya
conn[LOOP_PENILAI] = {"main": [ke(BACA), ke(PENILAI)]}
conn[PENILAI] = {"main": [ke(CATAT_PENILAI)]}
conn[CATAT_PENILAI] = {"main": [ke(LOOP_PENILAI)]}
conn[BACA] = {"main": [ke(PILIH)]}
conn[PILIH] = {"main": [ke(LOOP_PERINGKAS)]}
conn[LOOP_PERINGKAS] = {"main": [ke(GABUNG), ke(PERINGKAS)]}
conn[PERINGKAS] = {"main": [ke(CATAT_PERINGKAS)]}
conn[CATAT_PERINGKAS] = {"main": [ke(LOOP_PERINGKAS)]}
conn[GABUNG] = {"main": [[{"node": "Dataset Komentar Asli", "type": "main", "index": 0},
                          {"node": "Dataset Berita (Acuan)", "type": "main", "index": 0}]]}
for label, sumber, berkas in [("Komentar", "Dataset Komentar Asli", "krisis_ram_komentar.csv"),
                              ("Berita", "Dataset Berita (Acuan)", "krisis_ram_berita.csv")]:
    conn[sumber] = {"main": [[{"node": "CSV " + label, "type": "main", "index": 0}]]}
    conn["CSV " + label] = {"main": [[{"node": "Simpan " + berkas, "type": "main", "index": 0}]]}

wf = {
    "id": "KrsRamMultiSrc01",
    "name": "Krisis RAM - Pipeline Sentimen Multi-Source (Ollama multi-model lokal)",
    "nodes": nodes, "connections": conn,
    "settings": {"executionOrder": "v1"}, "pinData": {}, "active": False, "tags": [],
    "meta": {"templateCredsSetupCompleted": True},
}
(N8N / "workflow_krisis_ram_multisource.json").write_text(json.dumps(wf, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
print(f"{len(nodes)} node ditulis ke n8n/workflow_krisis_ram_multisource.json")
