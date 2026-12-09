import Foundation

/// Menjalankan workflow n8n "Sentimen Lab - Crawler Multi-Source" (ID SentimenLabCrawl) lewat `n8n execute`.
/// Permintaan dikirim lewat env SENTIMENLAB_REQUEST, API key lewat env (tidak ditulis ke file/workflow),
/// hasil dibaca dari output JSON eksekusi (node "Data Inti").
enum N8nCrawler {
    static let workflowID = "SentimenLabCrawl"
    static let resultNode = "Data Inti (gabung komentar mirip)"

    struct LogEntry { let sumber: String; let jumlah: Int; let catatan: String }

    struct Result {
        let items: [RawItem]
        let log: [LogEntry]
        let digabung: Int
        let durasi: TimeInterval
    }

    static var workflowFile: URL { Pref.repoURL.appendingPathComponent("n8n/workflow_sentimenlab_crawler.json") }

    static var available: Bool {
        ServiceManager.findExecutable("n8n") != nil && FileManager.default.fileExists(atPath: workflowFile.path)
    }

    private static var imported = false

    // MARK: Proses n8n

    private static func environment(extra: [String: String]) -> [String: String] {
        var env = ProcessInfo.processInfo.environment
        let bin = ServiceManager.findExecutable("n8n") ?? "/usr/local/bin/n8n"
        env["PATH"] = "\((bin as NSString).deletingLastPathComponent):/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        let data = Pref.repoURL.appendingPathComponent("database").path
        env["KRISIS_DATA_DIR"] = data
        env["N8N_RESTRICT_FILE_ACCESS_TO"] = data
        env["N8N_BLOCK_ENV_ACCESS_IN_NODE"] = "false"
        env["N8N_RUNNERS_BROKER_PORT"] = "5693"   // beda dari n8n yang sedang menyala (5679)
        env["GENERIC_TIMEZONE"] = "Asia/Jakarta"   // sama dengan jalankan_n8n.sh (default n8n: New York)
        env["N8N_DIAGNOSTICS_ENABLED"] = "false"
        env["N8N_VERSION_NOTIFICATIONS_ENABLED"] = "false"
        for (k, v) in extra { env[k] = v }
        return env
    }

    /// Jalankan n8n CLI, kembalikan stdout. Proses dihentikan kalau Task dibatalkan.
    private static func runN8n(_ args: [String], env extra: [String: String] = [:], timeout: TimeInterval = 900) async throws -> Data {
        guard let bin = ServiceManager.findExecutable("n8n") else { throw NetError.invalid("n8n belum ter-install") }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: bin)
        p.arguments = args
        p.currentDirectoryURL = Pref.repoURL
        p.environment = environment(extra: extra)
        let out = Pipe(), err = Pipe()
        p.standardOutput = out
        p.standardError = err
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Data, Error>) in
                DispatchQueue.global(qos: .userInitiated).async {
                    do { try p.run() } catch { cont.resume(throwing: error); return }
                    let timer = DispatchWorkItem { if p.isRunning { p.terminate() } }
                    DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: timer)
                    let errBuf = NSMutableData()
                    let lock = NSLock()
                    err.fileHandleForReading.readabilityHandler = { h in
                        let d = h.availableData
                        if d.isEmpty { h.readabilityHandler = nil } else { lock.lock(); errBuf.append(d); lock.unlock() }
                    }
                    let data = out.fileHandleForReading.readDataToEndOfFile()   // dibaca sambil jalan (hindari pipe penuh)
                    err.fileHandleForReading.readabilityHandler = nil
                    let sisaErr = err.fileHandleForReading.readDataToEndOfFile()   // sisa stderr setelah stdout tutup
                    lock.lock(); errBuf.append(sisaErr); let errData = errBuf as Data; lock.unlock()
                    p.waitUntilExit()
                    timer.cancel()
                    if p.terminationStatus != 0 && data.isEmpty {
                        let msg = String(decoding: errData, as: UTF8.self).split(separator: "\n").suffix(3).joined(separator: " ")
                        cont.resume(throwing: NetError.invalid("n8n keluar dengan kode \(p.terminationStatus): \(msg)"))
                    } else {
                        cont.resume(returning: data)
                    }
                }
            }
        } onCancel: {
            if p.isRunning { p.terminate() }
        }
    }

    /// Workflow tugas (n8n/workflow_krisis_ram_multisource.json), ikut di-import supaya editor n8n sama dengan repo.
    static var workflowTugas: URL { Pref.repoURL.appendingPathComponent("n8n/workflow_krisis_ram_multisource.json") }

    /// Import ulang workflow dari repo ke database n8n (sekali per sesi app). `n8n execute` memakai versi
    /// di database, jadi tanpa import ulang perubahan file workflow tidak ikut terpakai. Import dengan ID
    /// yang sama menimpa versi lama.
    static func ensureImported() async throws {
        if imported { return }
        _ = try await runN8n(["import:workflow", "--input=\(workflowFile.path)"], timeout: 120)
        if FileManager.default.fileExists(atPath: workflowTugas.path) {
            _ = try? await runN8n(["import:workflow", "--input=\(workflowTugas.path)"], timeout: 120)
        }
        imported = true
    }

    // MARK: Crawl

    static func crawl(_ c: RunConfig) async throws -> Result {
        try await ensureImported()
        let request: [String: Any] = [
            "topik": c.topik,
            "keywordsEN": c.keywordsEN, "keywordsID": c.keywordsID, "filterTerms": c.filterTerms,
            "sejak": Dates.iso.string(from: c.sejak),
            "sumber": ["hnStories": c.pakaiHNStories, "hnComments": c.pakaiHNComments, "gnEN": c.pakaiGNEN, "gnID": c.pakaiGNID,
                       "youtube": c.pakaiYouTube, "bluesky": c.bluesky, "mastodon": c.mastodon],
            "maxStories": c.maxStories, "commentStories": c.commentStories, "commentsPerStory": c.commentsPerStory,
            "newsPerLang": c.newsPerLang, "ytVideosPerQuery": c.ytVideosPerQuery, "ytCommentsPerVideo": c.ytCommentsPerVideo,
            "batas": c.batas, "halaman": c.halaman, "ytKandidat": c.ytKandidat, "lengkap": c.isLengkap,
        ]
        var env = ["SENTIMENLAB_REQUEST": String(decoding: try JSONSerialization.data(withJSONObject: request), as: UTF8.self)]
        if let k = ApiKeys.youtubeKey { env["SENTIMENLAB_YT_KEY"] = k }

        // n8n tidak membuat folder sendiri saat menulis file; siapkan folder hasil crawl mentah
        try? FileManager.default.createDirectory(at: Pref.repoURL.appendingPathComponent("database/sentimenlab_crawl"),
                                                 withIntermediateDirectories: true)
        let t0 = Date()
        let data = try await runN8n(["execute", "--id=\(workflowID)", "--rawOutput"], env: env, timeout: c.isLengkap ? 3600 : 900)
        guard let start = data.firstIndex(of: UInt8(ascii: "{")),
              let root = try JSONSerialization.jsonObject(with: data[start...]) as? [String: Any],
              let result = (root["data"] as? [String: Any])?["resultData"] as? [String: Any] else {
            throw NetError.invalid("Output n8n tidak bisa dibaca")
        }
        if let e = result["error"] as? [String: Any] {
            throw NetError.invalid("Workflow n8n error: \(e["message"] as? String ?? "tidak diketahui")")
        }
        guard let run = ((result["runData"] as? [String: Any])?[resultNode] as? [[String: Any]])?.first,
              let json = ((((run["data"] as? [String: Any])?["main"] as? [[Any]])?.first)?.first as? [String: Any])?["json"] as? [String: Any] else {
            throw NetError.invalid("Node hasil n8n tidak ditemukan")
        }
        let items: [RawItem] = (json["items"] as? [[String: Any]] ?? []).compactMap { d in
            guard let id = d["id"] as? String, let isi = d["isi"] as? String else { return nil }
            return RawItem(id: id, tanggal: d["tanggal"] as? String ?? "",
                           kategori: (d["kategori"] as? String) == "Berita" ? .berita : .komentar,
                           source: d["source"] as? String ?? "", judul: d["judul"] as? String ?? "", isi: isi,
                           engagement: d["engagement"] as? Int ?? 0, url: d["url"] as? String,
                           serupa: (d["serupa"] as? Int).flatMap { $0 > 0 ? $0 : nil })
        }
        let log = (json["log"] as? [[String: Any]] ?? []).map {
            LogEntry(sumber: $0["sumber"] as? String ?? "", jumlah: $0["jumlah"] as? Int ?? 0, catatan: $0["catatan"] as? String ?? "")
        }
        return Result(items: items, log: log, digabung: json["digabung"] as? Int ?? 0, durasi: Date().timeIntervalSince(t0))
    }
}
