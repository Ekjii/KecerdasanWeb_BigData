import AppKit
import Foundation

// MARK: - Runner (crawl → klasifikasi → simpan) dengan progres live

@MainActor
final class PipelineRunner: ObservableObject {
    enum StepID: String, CaseIterable, Identifiable {
        case n8n = "n8n · workflow crawler"
        case hnStories = "Hacker News · Stories"
        case hnComments = "Hacker News · Komentar"
        case gnEN = "Google News · English"
        case gnID = "Google News · Indonesia"
        case youtube = "YouTube · Komentar"
        case bluesky = "Bluesky · Postingan"
        case mastodon = "Mastodon · Postingan"
        case reddit = "Reddit · Komentar"
        case dedup = "Gabung komentar mirip"
        case classify = "Klasifikasi sentimen (Ollama)"
        case summary = "Menyusun kesimpulan"
        case save = "Simpan hasil"

        var id: String { rawValue }

        var symbol: String {
            switch self {
            case .n8n: "point.3.connected.trianglepath.dotted"
            case .hnStories: "flame"
            case .hnComments: "bubble.left.and.bubble.right"
            case .gnEN, .gnID: "newspaper"
            case .youtube: "play.rectangle"
            case .bluesky: "cloud"
            case .mastodon: "bubble.left.and.bubble.right"
            case .reddit: "r.circle"
            case .dedup: "square.on.square"
            case .classify: "brain"
            case .summary: "text.badge.star"
            case .save: "externaldrive"
            }
        }
    }

    enum StepState: Equatable { case pending, running, done, skipped, failed }

    struct Step: Identifiable {
        let id: StepID
        var state: StepState = .pending
        var detail: String = ""
        var count: Int?
    }

    @Published var steps: [Step] = []
    @Published var isRunning = false
    @Published var config: RunConfig?
    @Published var startedAt: Date?
    @Published var finishedAt: Date?
    @Published var total = 0
    @Published var done = 0
    @Published var analyzed: [AnalyzedItem] = []
    @Published var current: RawItem?
    @Published var tidakRelevan = 0
    @Published var gagal = 0
    @Published var avgSeconds: Double = 0
    @Published var finishedRunID: UUID?
    /// ID run yang sedang berjalan (dibuat saat mulai, dipakai lagi saat hasil disimpan)
    @Published var runID: UUID?
    @Published var cancelled = false
    @Published var question: String?
    /// model yang benar-benar dipakai klasifikasi (dipilih otomatis, bisa beda dari config.model)
    @Published var modelKlasifikasi: String?

    private var task: Task<Void, Never>?
    /// mencegah Mac tidur selama crawling & klasifikasi (run Lengkap bisa berjam-jam)
    private var sleepGuard: NSObjectProtocol?
    private var energiAwal: EnergyMeter.Baca?

    var hasSession: Bool { !steps.isEmpty }
    var fraction: Double { total == 0 ? 0 : Double(done) / Double(total) }
    var eta: TimeInterval? { (isRunning && total > 0 && avgSeconds > 0) ? Double(total - done) * avgSeconds : nil }

    func start(config: RunConfig, store: RunStore, question: String? = nil) {
        guard !isRunning else { return }
        self.config = config
        self.question = question
        steps = StepID.allCases.map { Step(id: $0) }
        isRunning = true
        cancelled = false
        startedAt = .now
        finishedAt = nil
        total = 0; done = 0; tidakRelevan = 0; gagal = 0; avgSeconds = 0; modelKlasifikasi = nil
        analyzed = []
        current = nil
        finishedRunID = nil
        runID = UUID()
        sleepGuard = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleSystemSleepDisabled],
                                                           reason: "Sentimen Lab sedang crawling & analisis")
        energiAwal = EnergyMeter.baca()
        let meter = TokenMeter()
        task = Task { await TokenMeter.$current.withValue(meter) { await run(config: config, store: store) } }
    }

    func cancel() {
        cancelled = true
        task?.cancel()
    }

    private func set(_ id: StepID, _ state: StepState, _ detail: String? = nil, count: Int? = nil) {
        guard let i = steps.firstIndex(where: { $0.id == id }) else { return }
        steps[i].state = state
        if let detail { steps[i].detail = detail }
        if let count { steps[i].count = count }
    }

    private func progressHandler(_ id: StepID) -> @Sendable (String) -> Void {
        { [weak self] msg in Task { @MainActor in self?.set(id, .running, msg) } }
    }

    private func crawlStep(_ id: StepID, enabled: Bool, skipReason: String = "Tidak dipilih",
                           _ work: () async throws -> [RawItem]) async -> [RawItem] {
        guard enabled else { set(id, .skipped, skipReason); return [] }
        guard !Task.isCancelled else { set(id, .skipped, "Dibatalkan"); return [] }
        set(id, .running, "Mulai…")
        do {
            let items = try await work()
            set(id, .done, "\(items.count) item terkumpul", count: items.count)
            return items
        } catch is CancellationError {
            set(id, .skipped, "Dibatalkan")
        } catch {
            set(id, .failed, error.localizedDescription)
        }
        return []
    }

    private static let crawlSteps: [StepID] = [.hnStories, .hnComments, .gnEN, .gnID, .youtube, .bluesky, .mastodon, .reddit]

    private static func step(forSource s: String) -> StepID? {
        switch s {
        case "Hacker News (Story)": .hnStories
        case "Hacker News (Comment)": .hnComments
        case "Google News": .gnEN
        case "YouTube": .youtube
        case "Bluesky": .bluesky
        case "Mastodon": .mastodon
        case "Reddit": .reddit
        default: nil
        }
    }

    /// Crawling lewat workflow n8n. nil = gagal (lanjut pakai crawler bawaan).
    private func crawlViaN8n(_ config: RunConfig) async -> [RawItem]? {
        guard N8nCrawler.available else {
            set(.n8n, .skipped, "n8n tidak ditemukan, pakai crawler bawaan")
            return nil
        }
        set(.n8n, .running, "Menjalankan workflow “Sentimen Lab - Crawler Multi-Source”…")
        for id in Self.crawlSteps { set(id, .running, "dikerjakan n8n…") }
        do {
            let r = try await N8nCrawler.crawl(config)
            for id in Self.crawlSteps { set(id, .skipped, "tidak dipilih") }
            for entry in r.log {
                guard let id = Self.step(forSource: entry.sumber) else { continue }
                let catatan = entry.catatan.isEmpty ? "" : " · \(entry.catatan)"
                if entry.jumlah > 0 || !entry.catatan.lowercased().contains("tidak dipilih") {
                    set(id, entry.jumlah > 0 ? .done : .skipped, "\(entry.jumlah) item\(catatan)", count: entry.jumlah)
                }
            }
            if steps.first(where: { $0.id == .gnEN })?.state == .done {
                steps[steps.firstIndex { $0.id == .gnEN }!].detail += " (EN + ID)"
                set(.gnID, .done, "dihitung bersama Google News di atas")
            }
            set(.n8n, .done, "Eksekusi n8n selesai dalam \(Dates.durasi(r.durasi)) · \(r.items.count) item")
            set(.dedup, r.items.isEmpty ? .skipped : .done,
                r.digabung > 0 ? "\(r.digabung) komentar mirip digabung di n8n · \(r.items.count) item unik" : "\(r.items.count) item unik",
                count: r.items.count)
            return r.items
        } catch is CancellationError {
            for id in Self.crawlSteps { set(id, .skipped, "Dibatalkan") }
            set(.n8n, .skipped, "Dibatalkan")
            return []
        } catch {
            for id in Self.crawlSteps { set(id, .pending, "") }
            set(.n8n, .failed, "\(error.localizedDescription) · pakai crawler bawaan")
            return nil
        }
    }

    private func run(config: RunConfig, store: RunStore) async {
        var raw: [RawItem] = []
        var mesin = "bawaan"
        let viaN8n = await crawlViaN8n(config)
        if let viaN8n, !viaN8n.isEmpty || Task.isCancelled {
            raw = viaN8n
            mesin = "n8n"
        } else if !Task.isCancelled {
            if viaN8n != nil {   // n8n jalan tapi tidak dapat data sama sekali: coba crawler bawaan
                for id in Self.crawlSteps { set(id, .pending, "") }
                set(.n8n, .failed, "n8n tidak menemukan data · coba crawler bawaan")
            }
            raw = await crawlNative(config)
        }
        var perSumber: [String: Int] = [:]
        for r in raw { perSumber[r.source, default: 0] += 1 }
        await classifyAndSave(config: config, store: store, raw: raw, perSumber: perSumber, mesin: mesin)
    }

    /// Crawler bawaan (Swift) — cadangan kalau n8n tidak tersedia/gagal. Metodenya sama.
    private func crawlNative(_ config: RunConfig) async -> [RawItem] {
        let crawler = Crawler(config: config, youtubeKey: ApiKeys.youtubeKey)
        var raw: [RawItem] = []
        var stories: [Crawler.Story] = []

        // 1–2. Hacker News
        raw += await crawlStep(.hnStories, enabled: config.pakaiHNStories || config.pakaiHNComments) {
            stories = try await crawler.hnStories(progress: progressHandler(.hnStories))
            return config.pakaiHNStories ? crawler.storyItems(stories) : []
        }
        if !config.pakaiHNStories, let i = steps.firstIndex(where: { $0.id == .hnStories }), steps[i].state == .done {
            steps[i].detail = "\(stories.count) story dipakai untuk mencari komentar (tidak dianalisis)"
            steps[i].count = stories.count
        }
        raw += await crawlStep(.hnComments, enabled: config.pakaiHNComments) {
            try await crawler.hnComments(stories: stories, progress: progressHandler(.hnComments))
        }
        // 3–4. Google News
        raw += await crawlStep(.gnEN, enabled: config.pakaiGNEN && !config.keywordsEN.isEmpty) {
            try await crawler.googleNews(indonesia: false, progress: progressHandler(.gnEN))
        }
        raw += await crawlStep(.gnID, enabled: config.pakaiGNID && !config.keywordsID.isEmpty) {
            try await crawler.googleNews(indonesia: true, progress: progressHandler(.gnID))
        }
        // 5. YouTube
        let ytReady = ApiKeys.youtubeKey != nil
        raw += await crawlStep(.youtube, enabled: config.pakaiYouTube && ytReady,
                               skipReason: config.pakaiYouTube ? "API key YouTube belum diisi" : "Tidak dipilih") {
            try await crawler.youtube(progress: progressHandler(.youtube))
        }
        // 6–7. Media sosial
        raw += await crawlStep(.bluesky, enabled: config.bluesky) {
            try await crawler.bluesky(progress: progressHandler(.bluesky))
        }
        raw += await crawlStep(.mastodon, enabled: config.mastodon) {
            try await crawler.mastodon(progress: progressHandler(.mastodon))
        }
        set(.reddit, .skipped, config.reddit ? "hanya tersedia lewat n8n" : "tidak dipilih")

        // 8. Dedup: id sama dibuang, komentar yang isinya mirip antar-sumber digabung
        var seen = Set<String>()
        raw = raw.filter { seen.insert($0.id).inserted }
        let sebelum = raw.count
        var pool = DedupPool()
        pool.merge(raw.filter { $0.kategori == .komentar })
        raw = pool.items + raw.filter { $0.kategori == .berita }
        let digabung = sebelum - raw.count
        set(.dedup, raw.isEmpty ? .skipped : .done,
            digabung > 0 ? "\(digabung) komentar mirip digabung · \(raw.count) item unik" : "\(raw.count) item unik, tidak ada yang mirip",
            count: raw.count)
        return raw
    }

    private func classifyAndSave(config: RunConfig, store: RunStore, raw: [RawItem], perSumber: [String: Int], mesin: String) async {

        // 6. Klasifikasi
        total = raw.count
        let pilihan = await Classifier.pilihModel(config: config, baseURL: Pref.ollamaURL)
        let modelKlasifikasi = pilihan.deskripsi
        self.modelKlasifikasi = modelKlasifikasi
        let classifier = Classifier(baseURL: Pref.ollamaURL, config: config, pilihan: pilihan)
        if raw.isEmpty {
            set(.classify, .skipped, "Tidak ada item untuk dianalisis")
        } else if !Task.isCancelled {
            set(.classify, .running, "0 / \(raw.count)")
            let mulai = Date()
            // beberapa item dikirim bersamaan ke Ollama (OLLAMA_NUM_PARALLEL), hasil disusun lagi sesuai urutan asal
            var hasil = [Int: Classification]()
            await withTaskGroup(of: (Int, Classification?).self) { group in
                var berikut = 0
                while berikut < raw.count || !group.isEmpty {
                    // isi slot kosong sampai ada `paralel` permintaan yang berjalan
                    while berikut < raw.count && berikut - done < Classifier.paralel && !Task.isCancelled {
                        let i = berikut, item = raw[i]
                        berikut += 1
                        current = item
                        group.addTask {
                            var result: Classification?
                            for attempt in 0..<2 where result == nil && !Task.isCancelled {
                                result = try? await classifier.classify(item, strict: attempt > 0)
                            }
                            return (i, result)
                        }
                    }
                    guard let (i, result) = await group.next() else { break }
                    if Task.isCancelled { group.cancelAll(); continue }
                    done += 1
                    avgSeconds = Date().timeIntervalSince(mulai) / Double(done)
                    if let r = result {
                        hasil[i] = r
                        if r.relevan {
                            analyzed.append(AnalyzedItem(raw: raw[i], sentimen: r.sentimen, aspek: r.aspek, ringkas: r.ringkas))
                        } else {
                            tidakRelevan += 1
                        }
                    } else {
                        gagal += 1
                    }
                    set(.classify, .running, "\(done) / \(total) · \(analyzed.count) relevan")
                }
            }
            // urutkan lagi sesuai urutan crawling (selesainya paralel tidak berurutan)
            analyzed = raw.indices.compactMap { i in
                guard let r = hasil[i], r.relevan else { return nil }
                return AnalyzedItem(raw: raw[i], sentimen: r.sentimen, aspek: r.aspek, ringkas: r.ringkas)
            }
            current = nil
            set(.classify, Task.isCancelled ? .skipped : .done,
                "\(analyzed.count) relevan · \(tidakRelevan) tidak relevan · \(gagal) gagal", count: analyzed.count)
        }

        // 9–10. Kesimpulan & simpan
        if analyzed.isEmpty {
            set(.summary, .skipped, "Tidak ada data")
            set(.save, .skipped, cancelled ? "Dibatalkan sebelum ada hasil" : "Tidak ada hasil untuk disimpan")
        } else {
            var rec = RunRecord(
                id: runID ?? UUID(), judul: config.topik.isEmpty ? "Analisis tanpa judul" : config.topik, dibuat: .now,
                config: config, items: analyzed,
                stats: RunStats(dikumpulkan: raw.count, dianalisis: done, tidakRelevan: tidakRelevan, gagal: gagal, perSumber: perSumber, mesin: mesin,
                                modelKlasifikasi: modelKlasifikasi),
                durasi: 0, status: cancelled ? .dibatalkan : .selesai, pertanyaan: question)
            if Task.isCancelled {
                set(.summary, .skipped, "Dibatalkan, bisa dibuat nanti dari halaman hasil")
            } else {
                set(.summary, .running, "Merangkum…")
                do {
                    rec.ringkasan = try await Summarizer.full(run: rec, progress: progressHandler(.summary))
                    set(.summary, .done, "Kesimpulan positif, netral, negatif & umum siap")
                } catch is CancellationError {
                    set(.summary, .skipped, "Dibatalkan, bisa dibuat nanti dari halaman hasil")
                } catch {
                    set(.summary, .failed, "Gagal merangkum: \(error.localizedDescription). Bisa diulang dari halaman hasil.")
                }
            }
            rec.durasi = Date().timeIntervalSince(startedAt ?? .now)
            let energi = EnergyMeter.selisih(energiAwal, EnergyMeter.baca())
            rec.pemakaian = RunUsage(token: TokenMeter.current?.hasil ?? [:], energiSistemMJ: energi.sistem, energiDindingMJ: energi.dinding, detik: rec.durasi)
            store.save(rec)
            finishedRunID = rec.id
            set(.save, .done, cancelled ? "Hasil parsial disimpan" : "Tersimpan di riwayat", count: analyzed.count)
        }
        finishedAt = .now
        isRunning = false
        if let g = sleepGuard { ProcessInfo.processInfo.endActivity(g); sleepGuard = nil }
        NSApp.requestUserAttention(.informationalRequest)
    }
}

// MARK: - Penyimpanan riwayat & CSV

@MainActor
final class RunStore: ObservableObject {
    @Published private(set) var runs: [RunRecord] = []
    let folder: URL

    init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        folder = base.appendingPathComponent("SentimenLab/runs", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        load()
    }

    private var decoder: JSONDecoder { let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601; return d }
    private var encoder: JSONEncoder { let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; return e }

    func load() {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        runs = files.filter { $0.pathExtension == "json" }
            .compactMap { try? decoder.decode(RunRecord.self, from: Data(contentsOf: $0)) }
            .sorted { $0.dibuat > $1.dibuat }
    }

    func save(_ r: RunRecord) {
        if let data = try? encoder.encode(r) {
            try? data.write(to: folder.appendingPathComponent("\(r.id.uuidString).json"), options: .atomic)
        }
        runs.removeAll { $0.id == r.id }
        runs.insert(r, at: 0)
        runs.sort { $0.dibuat > $1.dibuat }
    }

    func delete(_ id: UUID) {
        try? FileManager.default.removeItem(at: folder.appendingPathComponent("\(id.uuidString).json"))
        runs.removeAll { $0.id == id }
    }

    @Published var summarizing: [UUID: String] = [:]

    func summarize(_ id: UUID) async {
        guard var r = runs.first(where: { $0.id == id }), summarizing[id] == nil else { return }
        summarizing[id] = "Menyiapkan…"
        defer { summarizing[id] = nil }
        do {
            r.ringkasan = try await Summarizer.full(run: r) { [weak self] msg in
                Task { @MainActor in self?.summarizing[id] = msg }
            }
            save(r)
        } catch {
            summarizing[id] = nil
            AppModel.shared.flash("Gagal membuat kesimpulan: \(error.localizedDescription)")
        }
    }

    func rename(_ id: UUID, to name: String) {
        guard var r = runs.first(where: { $0.id == id }) else { return }
        r.judul = name
        save(r)
    }

    // MARK: Impor dataset tugas (hasil n8n)

    func importDataset(repo: URL) throws -> RunRecord {
        let db = repo.appendingPathComponent("database")
        let kom = try CSV.read(db.appendingPathComponent("krisis_ram_komentar.csv"))
        let ber = (try? CSV.read(db.appendingPathComponent("krisis_ram_berita.csv"))) ?? []
        var items: [AnalyzedItem] = []
        for r in kom {
            guard let s = Sentimen.parse(r["sentimen_komentar"]), let id = r["id_post"] else { continue }
            items.append(AnalyzedItem(id: id, tanggal: r["tanggal"] ?? "", kategori: .komentar, source: r["source"] ?? "",
                                      judul: r["judul_berita"] ?? "", isi: r["isi_komentar"] ?? "",
                                      engagement: Int(r["engagement"] ?? "") ?? 0, url: nil, sentimen: s,
                                      aspek: r["aspek_utama"] ?? "", ringkas: r["teks_ringkas"] ?? ""))
        }
        for r in ber {
            guard let s = Sentimen.parse(r["sentimen_berita"]), let id = r["id_post"] else { continue }
            items.append(AnalyzedItem(id: id, tanggal: r["tanggal"] ?? "", kategori: .berita, source: r["source"] ?? "",
                                      judul: r["judul_berita"] ?? "", isi: r["judul_berita"] ?? "",
                                      engagement: Int(r["engagement"] ?? "") ?? 0, url: nil, sentimen: s,
                                      aspek: r["aspek_utama"] ?? "", ringkas: r["teks_ringkas"] ?? ""))
        }
        guard !items.isEmpty else { throw NetError.invalid("CSV dataset tugas kosong atau tidak ditemukan") }
        var perSumber: [String: Int] = [:]
        for i in items { perSumber[i.source, default: 0] += 1 }
        let modified = (try? db.appendingPathComponent("krisis_ram_komentar.csv").resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .now
        let rec = RunRecord(id: UUID(), judul: "Dataset tugas · Krisis RAM (n8n)", dibuat: modified, config: .krisisRAM,
                            items: items, stats: RunStats(dikumpulkan: items.count, dianalisis: items.count, perSumber: perSumber),
                            durasi: 0, status: .impor)
        save(rec)
        return rec
    }

    // MARK: Ekspor CSV (skema sama dengan workflow n8n)

    @discardableResult
    func exportCSV(_ r: RunRecord, to folder: URL) throws -> [URL] {
        let slug = r.judul.lowercased().replacingOccurrences(of: "[^a-z0-9]+", with: "_", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: "_"))
        let kom = folder.appendingPathComponent("\(slug)_komentar.csv")
        let ber = folder.appendingPathComponent("\(slug)_berita.csv")
        try CSV.write(kom, header: ["nomor", "id_post", "tanggal", "source", "judul_berita", "isi_komentar",
                                    "sentimen_komentar", "aspek_utama", "engagement", "teks_ringkas"],
                      rows: r.komentarBernomor.map { n in
                          [String(n.nomor), n.item.id, n.item.tanggal, n.item.source, n.item.judul, n.item.isi,
                           n.item.sentimen.rawValue, n.item.aspek, String(n.item.engagement), n.item.ringkas]
                      })
        try CSV.write(ber, header: ["nomor", "id_post", "tanggal", "source", "judul_berita", "sentimen_berita",
                                    "aspek_utama", "engagement", "teks_ringkas"],
                      rows: r.beritaBernomor.map { n in
                          [String(n.nomor), n.item.id, n.item.tanggal, n.item.source, n.item.judul,
                           n.item.sentimen.rawValue, n.item.aspek, String(n.item.engagement), n.item.ringkas]
                      })
        return [kom, ber]
    }
}

// MARK: - CSV (RFC 4180, UTF-8 BOM)

enum CSV {
    static func write(_ url: URL, header: [String], rows: [[String]]) throws {
        func esc(_ s: String) -> String {
            let clean = s.replacingOccurrences(of: "\r\n", with: " ").replacingOccurrences(of: "\n", with: " ")
            return clean.contains(where: { $0 == "," || $0 == "\"" }) ? "\"" + clean.replacingOccurrences(of: "\"", with: "\"\"") + "\"" : clean
        }
        var out = "\u{FEFF}" + header.map(esc).joined(separator: ",") + "\n"
        for r in rows { out += r.map(esc).joined(separator: ",") + "\n" }
        try out.write(to: url, atomically: true, encoding: .utf8)
    }

    static func read(_ url: URL) throws -> [[String: String]] {
        var text = try String(contentsOf: url, encoding: .utf8)
        if text.hasPrefix("\u{FEFF}") { text.removeFirst() }
        var rows: [[String]] = []
        var row: [String] = []
        var field = ""
        var quoted = false
        var it = Array(text).makeIterator()
        var pending: Character? = nil
        func next() -> Character? { if let p = pending { pending = nil; return p }; return it.next() }
        while let c = next() {
            if quoted {
                if c == "\"" {
                    if let n = next() {
                        if n == "\"" { field.append("\"") } else { quoted = false; pending = n }
                    } else { quoted = false }
                } else { field.append(c) }
            } else {
                switch c {
                case "\"": quoted = true
                case ",": row.append(field); field = ""
                case "\n", "\r\n":
                    row.append(field); field = ""
                    rows.append(row); row = []
                case "\r": continue
                default: field.append(c)
                }
            }
        }
        if !field.isEmpty || !row.isEmpty { row.append(field); rows.append(row) }
        guard let header = rows.first else { return [] }
        return rows.dropFirst().filter { $0.count == header.count }.map { Dictionary(uniqueKeysWithValues: zip(header, $0)) }
    }
}
