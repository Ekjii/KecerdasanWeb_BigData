import Foundation

/// Saran pertanyaan di layar chat, dibuat dari topik yang sedang tren
/// (Google Trends Indonesia + Google News Indonesia: utama, bisnis, teknologi) lalu dipilih & ditulis ulang oleh qwen.
struct TrendSuggestion: Codable, Hashable, Identifiable {
    var pertanyaan: String
    var topik: String
    var sumber: String      // contoh: "Google Trends" / "Google News · Bisnis"
    var judul: String       // judul berita/pencarian aslinya
    var id: String { pertanyaan }
}

private struct TrendCache: Codable {
    var dibuat: Date
    var saran: [TrendSuggestion]
}

@MainActor
final class TrendService: ObservableObject {
    @Published var suggestions: [TrendSuggestion] = []
    @Published var updatedAt: Date?
    @Published var loading = false
    @Published var failed = false

    static let fallback: [TrendSuggestion] = [
        .init(pertanyaan: "Gimana tanggapan orang soal kenaikan harga RAM?", topik: "Harga RAM", sumber: "Contoh", judul: ""),
        .init(pertanyaan: "Orang Indonesia sebenarnya pro atau kontra mobil listrik?", topik: "Mobil listrik", sumber: "Contoh", judul: ""),
        .init(pertanyaan: "Apa keluhan warga soal PPN 12%?", topik: "PPN 12%", sumber: "Contoh", judul: ""),
        .init(pertanyaan: "Bagaimana opini publik tentang AI menggantikan pekerjaan?", topik: "AI & pekerjaan", sumber: "Contoh", judul: ""),
    ]

    private let maxAge: TimeInterval = 3 * 3600
    private var cacheURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("SentimenLab/trending.json")
    }

    init() {
        if let data = try? Data(contentsOf: cacheURL),
           let c = try? Self.decoder.decode(TrendCache.self, from: data), !c.saran.isEmpty {
            suggestions = c.saran
            updatedAt = c.dibuat
        }
    }

    var isFresh: Bool { updatedAt.map { Date().timeIntervalSince($0) < maxAge } ?? false }

    /// Muat tren kalau cache sudah basi (atau dipaksa).
    func refresh(force: Bool = false) async {
        guard !loading, force || !isFresh else { return }
        loading = true
        failed = false
        defer { loading = false }
        do {
            let headlines = try await Self.collectHeadlines()
            guard headlines.count >= 4 else { throw NetError.invalid("Topik tren tidak cukup") }
            let saran = try await Self.generate(from: headlines)
            guard !saran.isEmpty else { throw NetError.invalid("Model tidak menghasilkan saran") }
            suggestions = saran
            updatedAt = .now
            if let data = try? Self.encoder.encode(TrendCache(dibuat: .now, saran: saran)) {
                try? FileManager.default.createDirectory(at: cacheURL.deletingLastPathComponent(), withIntermediateDirectories: true)
                try? data.write(to: cacheURL, options: .atomic)
            }
        } catch {
            failed = true
        }
    }

    // MARK: Ambil judul tren

    private struct Headline { let teks: String; let sumber: String }

    private static func collectHeadlines() async throws -> [Headline] {
        var out: [Headline] = []
        // Google Trends: kata kunci yang sedang naik + judul berita pendampingnya
        if let xml = try? await Net.text(URL(string: "https://trends.google.com/trending/rss?geo=ID")!) {
            for it in Crawler.matches(xml, pattern: "<item>([\\s\\S]*?)</item>").prefix(15) {
                let kw = Text_.stripHTML(Crawler.tag(it, "title"))
                let news = Text_.stripHTML(Crawler.tag(it, "ht:news_item_title"))
                if !kw.isEmpty { out.append(Headline(teks: news.isEmpty ? kw : "\(kw): \(news)", sumber: "Google Trends")) }
            }
        }
        // Google News Indonesia: berita utama, bisnis, teknologi
        let feeds: [(String, String)] = [
            ("https://news.google.com/rss?hl=id&gl=ID&ceid=ID:id", "Google News"),
            ("https://news.google.com/rss/headlines/section/topic/BUSINESS?hl=id&gl=ID&ceid=ID:id", "Google News · Bisnis"),
            ("https://news.google.com/rss/headlines/section/topic/TECHNOLOGY?hl=id&gl=ID&ceid=ID:id", "Google News · Teknologi"),
        ]
        for (url, label) in feeds {
            guard let xml = try? await Net.text(URL(string: url)!) else { continue }
            for it in Crawler.matches(xml, pattern: "<item>([\\s\\S]*?)</item>").prefix(12) {
                let raw = Text_.stripHTML(Crawler.tag(it, "title"))
                let pub = Text_.stripHTML(Crawler.tag(it, "source"))
                let title = (!pub.isEmpty && raw.hasSuffix(" - " + pub)) ? String(raw.dropLast(pub.count + 3)) : raw
                if !title.isEmpty { out.append(Headline(teks: title, sumber: label)) }
            }
        }
        return out
    }

    // MARK: qwen memilih & menulis pertanyaan

    private static func generate(from headlines: [Headline]) async throws -> [TrendSuggestion] {
        let list = headlines.enumerated().map { "[\($0.offset + 1)] (\($0.element.sumber)) \($0.element.teks)" }.joined(separator: "\n")
        let system = """
        Kamu editor aplikasi analisis opini publik. Dari daftar topik yang sedang tren di Indonesia hari ini,
        pilih 6 topik BERBEDA (dari judul yang berbeda-beda) yang paling menarik untuk dianalisis sentimen opini publiknya (pro/kontra, keluhan, harapan warga),
        misalnya ekonomi, harga, kebijakan, teknologi, layanan publik, lingkungan, hiburan yang memancing perdebatan.
        HINDARI: berita kriminal/kekerasan/korban, kasus hukum pidana & keamanan (makar, separatis, terorisme, kerusuhan),
        bencana & duka, isu SARA, jadwal/skor pertandingan, gosip pribadi.
        Usahakan beragam: campur topik dari Google Trends, berita utama, bisnis, dan teknologi (maks 2 dari sumber yang sama).
        Untuk tiap topik tulis satu pertanyaan Bahasa Indonesia santai (maks 12 kata, tanpa emoji) tentang OPINI PUBLIK/warga,
        bukan pendapat si pembaca (jangan pakai kata "kamu"). Sebut hal yang spesifik dari judulnya (nama kebijakan, produk, angka), bukan topik umum.
        Contoh gaya: "Gimana tanggapan warga soal impor bawang putih?", "Netizen pro atau kontra tarif PPN batal naik?", "Apa keluhan orang soal rupiah tembus 18 ribu?".
        Balas HANYA JSON: {"saran": [{"pertanyaan": "...", "topik": "maks 4 kata", "nomor": nomor sumber dari daftar}]}
        """
        let j = try await Ollama.chatJSON(system: system, user: "Topik tren hari ini:\n" + list,
                                          model: Pref.defaultModel, numCtx: 8192, temperature: 0.3, timeout: 240)
        var out: [TrendSuggestion] = []
        for s in j["saran"] as? [[String: Any]] ?? [] {
            let q = Text_.ai(s["pertanyaan"] as? String ?? "")
            guard !q.isEmpty, !out.contains(where: { $0.pertanyaan == q }) else { continue }
            let n = (s["nomor"] as? Int) ?? Int(String(describing: s["nomor"] ?? "")) ?? 0
            let h = (1...headlines.count).contains(n) ? headlines[n - 1] : nil
            if sensitive(q + " " + (h?.teks ?? "")) { continue }
            if let h, out.contains(where: { $0.judul == h.teks }) { continue } // satu berita = satu pertanyaan
            out.append(TrendSuggestion(pertanyaan: q, topik: Text_.ai(s["topik"] as? String ?? ""),
                                       sumber: h?.sumber ?? "Tren hari ini", judul: h?.teks ?? ""))
        }
        // keragaman: maks 2 saran per sumber, lalu ambil 4
        var perSumber: [String: Int] = [:]
        var beragam: [TrendSuggestion] = []
        for s in out where perSumber[s.sumber, default: 0] < 2 {
            beragam.append(s)
            perSumber[s.sumber, default: 0] += 1
        }
        for s in out where beragam.count < 4 && !beragam.contains(s) { beragam.append(s) }
        return Array(beragam.prefix(4))
    }

    /// Penyaring cadangan untuk topik yang tidak cocok didemokan.
    private static let sensitiveTerms = ["makar", "separatis", "teroris", "bom", "bunuh", "tewas", "korban", "pembunuhan",
                                         "kekerasan", "kerusuhan", "pengeroyok", "kkb", "senjata", "peluru", "bencana", "gempa",
                                         "banjir", "longsor", "meninggal", "duka", "narkoba", "pemerkosaan", "sara"]

    private static func sensitive(_ text: String) -> Bool {
        let t = " " + text.lowercased().replacingOccurrences(of: "[^a-z0-9]+", with: " ", options: .regularExpression) + " "
        return sensitiveTerms.contains { t.contains(" \($0) ") || t.contains(" \($0)") && $0.count >= 5 }
    }

    private static let encoder: JSONEncoder = { let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; return e }()
    private static let decoder: JSONDecoder = { let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601; return d }()
}
