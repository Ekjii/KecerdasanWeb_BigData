import SwiftUI

// MARK: - Sentimen & kategori

enum Sentimen: String, Codable, CaseIterable, Identifiable, Hashable {
    case positif = "Positif"
    case netral = "Netral"
    case negatif = "Negatif"

    var id: String { rawValue }

    /// Warna sentimen = satu-satunya warna "isi" di app: hijau, putih, merah (warna sistem Apple).
    /// Netral putih; di mode terang dibuat abu sangat muda supaya chart tetap kelihatan di atas latar putih.
    var color: Color {
        switch self {
        case .positif: Color(nsColor: .systemGreen)
        case .netral: Color(nsColor: NSColor(name: nil) { a in
            a.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? NSColor(white: 0.97, alpha: 1) : NSColor(white: 0.86, alpha: 1)
        })
        case .negatif: Color(nsColor: .systemRed)
        }
    }

    /// Kotak kesimpulan: hijau, putih, merah.
    var boxFill: Color {
        switch self {
        case .positif: Color(hex: 0x34C759, opacity: 0.12)
        case .netral: Color.white
        case .negatif: Color(hex: 0xFF3B30, opacity: 0.10)
        }
    }

    var boxStroke: Color {
        switch self {
        case .positif: Color(hex: 0x34C759, opacity: 0.6)
        case .netral: Color(hex: 0xC7C7CC)
        case .negatif: Color(hex: 0xFF3B30, opacity: 0.55)
        }
    }

    /// Warna teks/ikon yang tetap terbaca di atas putih.
    var ink: Color {
        switch self {
        case .positif: Color(hex: 0x248A3D)
        case .netral: Color(hex: 0x6E6E73)
        case .negatif: Color(hex: 0xD70015)
        }
    }

    var symbol: String {
        switch self {
        case .negatif: "square.fill"
        case .netral: "square"
        case .positif: "square.fill"
        }
    }

    static func parse(_ value: Any?) -> Sentimen? {
        guard let s = (value as? String)?.trimmingCharacters(in: .whitespaces).lowercased(), !s.isEmpty else { return nil }
        if s.hasPrefix("pos") { return .positif }
        if s.hasPrefix("neg") { return .negatif }
        if s.hasPrefix("net") || s.hasPrefix("neu") { return .netral }
        return nil
    }
}

enum Kategori: String, Codable, Hashable {
    case komentar = "Komentar"
    case berita = "Berita"
}

enum SourceKind {
    /// Nama file logo resmi di Resources/Logos (diunduh dari domain resmi tiap layanan).
    static func logoName(for source: String) -> String? {
        if source.contains("YouTube") { return "youtube" }
        if source.contains("Bluesky") { return "bluesky" }
        if source.contains("Mastodon") { return "mastodon" }
        if source.contains("Reddit") { return "reddit" }
        if source.contains("Google") { return "googlenews" }
        if source.contains("Hacker News") || source.hasPrefix("HN") { return "hackernews" }
        return nil
    }

    private static var cache: [String: NSImage] = [:]

    static func logo(for source: String) -> NSImage? {
        guard let name = logoName(for: source) else { return nil }
        if let img = cache[name] { return img }
        for ext in ["svg", "png"] {
            if let url = Bundle.main.url(forResource: name, withExtension: ext, subdirectory: "Logos"),
               let img = NSImage(contentsOf: url) {
                cache[name] = img
                return img
            }
        }
        return nil
    }
}

// MARK: - Item

/// Item mentah hasil crawling, sebelum dianalisis LLM.
struct RawItem: Codable, Identifiable, Hashable {
    var id: String
    var tanggal: String          // yyyy-MM-dd
    var kategori: Kategori
    var source: String
    var judul: String
    var isi: String
    var engagement: Int
    var url: String?
    /// jumlah komentar lain yang isinya mirip & digabung ke item ini
    var serupa: Int? = nil
}

/// Item setelah diklasifikasi Ollama.
struct AnalyzedItem: Codable, Identifiable, Hashable {
    var id: String
    var tanggal: String
    var kategori: Kategori
    var source: String
    var judul: String
    var isi: String
    var engagement: Int
    var url: String?
    var sentimen: Sentimen
    var aspek: String
    var ringkas: String
    var serupa: Int? = nil

    /// bobot = item ini + komentar serupa yang digabung
    var bobot: Int { 1 + (serupa ?? 0) }

    init(raw: RawItem, sentimen: Sentimen, aspek: String, ringkas: String) {
        id = raw.id; tanggal = raw.tanggal; kategori = raw.kategori; source = raw.source
        judul = raw.judul; isi = raw.isi; engagement = raw.engagement; url = raw.url; serupa = raw.serupa
        self.sentimen = sentimen; self.aspek = aspek; self.ringkas = ringkas
    }

    init(id: String, tanggal: String, kategori: Kategori, source: String, judul: String, isi: String,
         engagement: Int, url: String?, sentimen: Sentimen, aspek: String, ringkas: String) {
        self.id = id; self.tanggal = tanggal; self.kategori = kategori; self.source = source
        self.judul = judul; self.isi = isi; self.engagement = engagement; self.url = url
        self.sentimen = sentimen; self.aspek = aspek; self.ringkas = ringkas
    }

    var bulan: String { String(tanggal.prefix(7)) }
}

/// Baris tabel bernomor (dipakai tabel & ekspor CSV).
struct NumberedItem: Identifiable, Hashable {
    let nomor: Int
    let item: AnalyzedItem
    var id: String { item.id }
    var judul: String { item.judul }
    var isi: String { item.isi }
    var sentimenText: String { item.sentimen.rawValue }
    var source: String { item.source }
    var aspek: String { item.aspek }
    var tanggal: String { item.tanggal }
    var engagement: Int { item.engagement }
}

// MARK: - Konfigurasi analisis

struct RunConfig: Codable, Hashable {
    var topik: String
    var konteks: String
    var perspektif: String
    var panduan: String
    var keywordsEN: [String]
    var keywordsID: [String]
    var filterTerms: [String]
    var aspek: [String]
    var sejak: Date
    var model: String
    var pakaiHNStories: Bool
    var pakaiHNComments: Bool
    var pakaiGNEN: Bool
    var pakaiGNID: Bool
    var pakaiYouTube: Bool
    var maxStories: Int
    var commentStories: Int
    var commentsPerStory: Int
    var newsPerLang: Int
    var ytVideosPerQuery: Int
    var ytCommentsPerVideo: Int
    var pakaiBluesky: Bool? = nil
    var pakaiMastodon: Bool? = nil
    var pakaiReddit: Bool? = nil
    /// batas atas komentar unik per sumber (pengaman saturasi)
    var batasPerSumber: Int? = nil
    /// skala data: false/nil = Demo (ratusan, beberapa menit), true = Lengkap (ribuan, 1-3 jam)
    var lengkap: Bool? = nil

    var isLengkap: Bool { lengkap ?? false }
    /// jumlah halaman yang diambil per kata kunci di Bluesky/Mastodon (pagination)
    var halaman: Int { isLengkap ? 6 : 1 }
    /// jumlah kandidat video per kata kunci yang dicek jumlah komentarnya
    var ytKandidat: Int { isLengkap ? 25 : 15 }
    /// hasil ukur 4 paralel di Mac ini: judge 14B + ringkas 3B ±1,55 detik/item (+ cadangan retry)
    static let detikPerItem = 1.6

    /// Atur semua batas sekaligus sesuai skala.
    mutating func setSkala(lengkap l: Bool) {
        lengkap = l
        if l {
            maxStories = 60; commentStories = 40; commentsPerStory = 40; newsPerLang = 50
            ytVideosPerQuery = 10; ytCommentsPerVideo = 300; batasPerSumber = 1000
        } else {
            maxStories = 30; commentStories = 8; commentsPerStory = 6; newsPerLang = 20
            ytVideosPerQuery = 4; ytCommentsPerVideo = 60; batasPerSumber = 100
        }
    }

    var bluesky: Bool { pakaiBluesky ?? false }
    var mastodon: Bool { pakaiMastodon ?? false }
    var reddit: Bool { pakaiReddit ?? false }
    var batas: Int { batasPerSumber ?? 80 }

    static let panduanUmum = """
    - Negatif: kondisi memburuk atau merugikan, kritik, kekecewaan, kemarahan, kekhawatiran.
    - Positif: kondisi membaik atau menguntungkan, pujian, optimisme, solusi yang membantu.
    - Netral: informasi faktual/teknis tanpa penilaian jelas, pertanyaan, atau campuran seimbang.
    """

    static var kosong: RunConfig {
        RunConfig(
            topik: "", konteks: "", perspektif: "masyarakat umum", panduan: panduanUmum,
            keywordsEN: [], keywordsID: [], filterTerms: [],
            aspek: ["Harga", "Kualitas", "Kebijakan", "Dampak Sosial"],
            sejak: Calendar.current.date(byAdding: .year, value: -1, to: .now) ?? .now,
            model: "qwen2.5:14b",
            pakaiHNStories: true, pakaiHNComments: true, pakaiGNEN: true, pakaiGNID: true, pakaiYouTube: true,
            maxStories: 30, commentStories: 8, commentsPerStory: 6, newsPerLang: 20,
            ytVideosPerQuery: 4, ytCommentsPerVideo: 40,
            pakaiBluesky: true, pakaiMastodon: true, batasPerSumber: 80
        )
    }

    /// Preset identik dengan workflow n8n tugas Krisis RAM.
    static var krisisRAM: RunConfig {
        RunConfig(
            topik: "Krisis RAM & Memory",
            konteks: "lonjakan harga DRAM/NAND, kelangkaan stok karena serapan server AI/HBM, dampak ke rakitan PC dan gadget",
            perspektif: "konsumen/pembeli PC & gadget",
            panduan: """
            - Negatif: harga naik, stok langka, kartel/price fixing, produk jadi mahal/spek turun, krisis berlanjut, kekecewaan/kemarahan/keluhan, sindiran atau pesimisme tentang kondisi ini.
            - Positif: harga turun/diskon, pasokan membaik, kapasitas produksi bertambah, solusi/alternatif yang menguntungkan konsumen, harapan atau optimisme bahwa kondisi akan membaik, merasa beruntung/lega karena sudah membeli lebih dulu.
            - Netral: informasi faktual/teknis atau penjelasan sebab tanpa penilaian, pertanyaan, candaan yang tidak menilai, iklan biasa, komentar di luar topik, atau campuran positif dan negatif yang seimbang.
            """,
            keywordsEN: ["RAM shortage", "RAM prices", "DRAM price", "DRAM shortage", "memory prices", "memory shortage",
                         "memory crisis", "HBM memory", "DDR5 price", "NAND price", "SSD prices"],
            keywordsID: ["harga RAM", "krisis RAM", "kelangkaan memori", "harga SSD naik", "HBM AI memori"],
            filterTerms: ["ram", "dram", "nand", "hbm", "ddr", "lpddr", "gddr", "ssd", "micron", "hynix", "cxmt", "ymtc",
                          "memori", "memory chip", "memory price", "memory shortage", "memory crisis", "memory market", "memory supply"],
            aspek: ["Harga", "Stok & Suplai", "Dampak AI/HBM", "Performa/Teknis"],
            sejak: ISO8601DateFormatter().date(from: "2025-01-01T00:00:00Z") ?? .now,
            model: "qwen2.5:14b",
            pakaiHNStories: true, pakaiHNComments: true, pakaiGNEN: true, pakaiGNID: true, pakaiYouTube: true,
            maxStories: 40, commentStories: 12, commentsPerStory: 7, newsPerLang: 30,
            ytVideosPerQuery: 3, ytCommentsPerVideo: 50,
            pakaiBluesky: true, pakaiMastodon: true, batasPerSumber: 80
        )
    }

    var sumberAktif: [String] {
        var s: [String] = []
        if pakaiHNStories { s.append("HN Stories") }
        if pakaiHNComments { s.append("HN Comments") }
        if pakaiGNEN { s.append("Google News EN") }
        if pakaiGNID { s.append("Google News ID") }
        if pakaiYouTube { s.append("YouTube") }
        if bluesky { s.append("Bluesky") }
        if mastodon { s.append("Mastodon") }
        if reddit { s.append("Reddit") }
        return s
    }

    /// Perkiraan kasar jumlah item (sebelum disaring relevansi).
    var estimasiItem: Int {
        var n = 0
        if pakaiHNStories { n += maxStories }
        if pakaiHNComments { n += min(batas, commentStories * commentsPerStory / 2) }
        if pakaiGNEN { n += min(newsPerLang, keywordsEN.count * 30) }
        if pakaiGNID { n += min(newsPerLang, keywordsID.count * 30) }
        if pakaiYouTube { n += min(batas, (keywordsID.isEmpty ? keywordsEN : keywordsID).count * ytVideosPerQuery * ytCommentsPerVideo / 2) }
        if bluesky { n += min(batas, (keywordsEN.count + keywordsID.count) * 10 * halaman) }
        if mastodon { n += min(batas / 2, 20 * halaman) }
        if reddit { n += min(batas, 40) }
        return n
    }

    /// Perkiraan durasi total (crawling + klasifikasi + ringkasan).
    var estimasiDetik: Double { Double(estimasiItem) * Self.detikPerItem + (isLengkap ? 600 : 120) }

    /// Bagian awal prompt yang sama untuk format lengkap dan format penilai (judge).
    private func kepalaPrompt() -> String {
        let k = konteks.trimmingCharacters(in: .whitespacesAndNewlines)
        let konteksText = k.isEmpty ? "" : " (\(k))"
        let aspekList = aspek.map { "\"\($0)\"" }.joined(separator: ", ")
        return "Kamu analis sentimen untuk riset \"\(topik)\"\(konteksText).\n"
            + "Nilai teks dari sudut pandang \(perspektif):\n\(panduan)\n"
            + "Untuk komentar, nilai sentimen KOMENTARNYA (bukan judul beritanya).\n"
            + "aspek_utama WAJIB salah satu dari: \(aspekList).\n"
    }

    /// Format lengkap (sentimen + aspek + ringkasan + relevan) untuk model umum.
    func systemPrompt() -> String {
        kepalaPrompt()
            + "teks_ringkas: ringkasan 1 kalimat Bahasa Indonesia, maksimal 25 kata, tanpa baris baru.\n"
            + "relevan: true jika teks membahas \(topik) atau dampaknya; false jika melenceng dari topik itu.\n"
            + "Balas HANYA objek JSON: {\"sentimen\":\"Positif|Netral|Negatif\",\"aspek_utama\":\"...\",\"teks_ringkas\":\"...\",\"relevan\":true}"
    }

    /// Format penilai (tanpa ringkasan) untuk model spesialis hasil fine-tuning.
    /// Harus identik dengan system_prompt_judge() di evaluasi/finetune/skrip/prompt.py yang dipakai saat training.
    func systemPromptJudge() -> String {
        kepalaPrompt()
            + "relevan: true jika teks membahas \(topik) atau dampaknya; false jika melenceng dari topik itu.\n"
            + "Balas HANYA objek JSON: {\"sentimen\":\"Positif|Netral|Negatif\",\"aspek_utama\":\"...\",\"relevan\":true}"
    }
}

// MARK: - Kesimpulan (hasil rangkuman LLM)

struct Theme: Codable, Hashable, Identifiable {
    var judul: String
    var penjelasan: String
    var jumlah: Int
    var contohIDs: [String]
    var id: String { judul }
}

struct SentimentSummary: Codable, Hashable {
    var kesimpulan: String
    var tema: [Theme]
    /// berapa item yang dibaca LLM saat merangkum
    var dasar: Int
}

struct RunSummary: Codable, Hashable {
    var kesimpulanUmum: String
    var perSentimen: [String: SentimentSummary]
    var dibuat: Date
    /// Model yang menyusun kesimpulan (nil untuk kesimpulan lama, dibuat sebelum 9 Des 2026 dengan model umum).
    var model: String? = nil

    func of(_ s: Sentimen) -> SentimentSummary? { perSentimen[s.rawValue] }
}

// MARK: - Riwayat analisis

struct RunStats: Codable, Hashable {
    var dikumpulkan = 0
    var dianalisis = 0
    var tidakRelevan = 0
    var gagal = 0
    var perSumber: [String: Int] = [:]
    /// "n8n" atau "bawaan"
    var mesin: String? = nil
    /// model Ollama yang dipakai saat klasifikasi sentimen (nil = sama dengan config.model)
    var modelKlasifikasi: String? = nil
}

enum RunStatus: String, Codable {
    case selesai = "Selesai"
    case dibatalkan = "Dibatalkan"
    case impor = "Impor n8n"
}

extension UUID {
    /// ID pendek untuk disebut saat ngobrol: 8 karakter pertama UUID, mis. DD6234EF.
    var kode: String { String(uuidString.prefix(8)) }
}

struct RunRecord: Codable, Identifiable, Hashable {
    var id: UUID
    var judul: String
    var dibuat: Date
    var config: RunConfig
    var items: [AnalyzedItem]
    var stats: RunStats
    var durasi: TimeInterval
    var status: RunStatus
    var ringkasan: RunSummary? = nil
    var pertanyaan: String? = nil
    /// Token & energi dari "Mulai analisis" sampai selesai (nil untuk run sebelum 9 Des 2026 dan dataset impor).
    var pemakaian: RunUsage? = nil

    var kode: String { id.kode }
    var komentar: [AnalyzedItem] { items.filter { $0.kategori == .komentar } }
    var berita: [AnalyzedItem] { items.filter { $0.kategori == .berita } }

    /// Urutan sama dengan workflow n8n: YouTube dulu, lalu HN Comment, engagement terbesar dulu.
    var komentarBernomor: [NumberedItem] {
        let order = ["YouTube": 0, "Hacker News (Comment)": 1]
        return komentar
            .sorted { (order[$0.source] ?? 9, -$0.engagement, $0.id) < (order[$1.source] ?? 9, -$1.engagement, $1.id) }
            .enumerated().map { NumberedItem(nomor: $0.offset + 1, item: $0.element) }
    }

    var beritaBernomor: [NumberedItem] {
        let order = ["Google News": 0, "Hacker News (Story)": 1]
        return berita
            .sorted { a, b in
                let ka = order[a.source] ?? 9, kb = order[b.source] ?? 9
                if ka != kb { return ka < kb }
                if a.tanggal != b.tanggal { return a.tanggal > b.tanggal }
                return a.id < b.id
            }
            .enumerated().map { NumberedItem(nomor: $0.offset + 1, item: $0.element) }
    }
}

extension Array where Element == AnalyzedItem {
    func count(_ s: Sentimen) -> Int { filter { $0.sentimen == s }.count }

    func share(_ s: Sentimen) -> Double {
        isEmpty ? 0 : Double(count(s)) / Double(count)
    }

    /// jumlah suara (komentar unik + komentar serupa yang digabung)
    var totalBobot: Int { reduce(0) { $0 + $1.bobot } }
    func bobot(_ s: Sentimen) -> Int { filter { $0.sentimen == s }.reduce(0) { $0 + $1.bobot } }
    func shareBobot(_ s: Sentimen) -> Double { totalBobot == 0 ? 0 : Double(bobot(s)) / Double(totalBobot) }

    /// persen bulat yang totalnya pasti 100 (metode sisa terbesar)
    func persenBulat() -> [Sentimen: Int] {
        let raw = Sentimen.allCases.map { ($0, shareBobot($0) * 100) }
        var res = Dictionary(uniqueKeysWithValues: raw.map { ($0.0, Int($0.1.rounded(.down))) })
        guard totalBobot > 0 else { return res }
        var sisa = 100 - res.values.reduce(0, +)
        for (s, _) in raw.sorted(by: { ($0.1 - $0.1.rounded(.down)) > ($1.1 - $1.1.rounded(.down)) }) where sisa > 0 {
            res[s, default: 0] += 1; sisa -= 1
        }
        return res
    }

    var dominantAspek: String? {
        Dictionary(grouping: self, by: \.aspek).max { $0.value.count < $1.value.count }?.key
    }
}

// MARK: - Warna

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: opacity)
    }
}
