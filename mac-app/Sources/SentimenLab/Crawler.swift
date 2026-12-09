import Foundation

/// Crawler multi-source. Logika sama dengan workflow n8n `workflow_krisis_ram_multisource.json`:
/// HN Search API (Algolia) untuk Stories & Comments, Google News RSS (EN + ID), YouTube Data API v3.
struct Crawler {
    let config: RunConfig
    let youtubeKey: String?

    private var matcher: TermMatcher { TermMatcher(terms: config.filterTerms) }
    private var minUnix: Int { Int(config.sejak.timeIntervalSince1970) }
    private var minDate: String { Dates.ymd.string(from: config.sejak) }

    struct Story {
        let id: String
        let title: String
        let body: String
        let tanggal: String
        let engagement: Int
        let numComments: Int
    }

    // MARK: Hacker News — Stories

    func hnStories(progress: @escaping @Sendable (String) -> Void) async throws -> [Story] {
        var seen = Set<String>()
        var rows: [Story] = []
        for (i, q) in config.keywordsEN.enumerated() {
            try Task.checkCancellation()
            progress("Query \(i + 1)/\(config.keywordsEN.count): “\(q)”")
            var c = URLComponents(string: "https://hn.algolia.com/api/v1/search")!
            c.queryItems = [
                .init(name: "query", value: q),
                .init(name: "tags", value: "story"),
                .init(name: "hitsPerPage", value: "50"),
                .init(name: "numericFilters", value: "created_at_i>\(minUnix),points>=2"),
            ]
            let json = try await Net.json(c.url!)
            for h in json["hits"] as? [[String: Any]] ?? [] {
                guard let id = h["objectID"] as? String, !seen.contains(id) else { continue }
                seen.insert(id)
                let title = Text_.stripHTML(h["title"] as? String)
                guard !title.isEmpty, matcher.matches(title) else { continue }
                let points = h["points"] as? Int ?? 0
                let nc = h["num_comments"] as? Int ?? 0
                rows.append(Story(id: id, title: title, body: Text_.stripHTML(h["story_text"] as? String),
                                  tanggal: String((h["created_at"] as? String ?? "").prefix(10)),
                                  engagement: points + nc, numComments: nc))
            }
        }
        return Array(rows.sorted { $0.engagement > $1.engagement }.prefix(config.maxStories))
    }

    func storyItems(_ stories: [Story]) -> [RawItem] {
        stories.map {
            RawItem(id: "hn_s_\($0.id)", tanggal: $0.tanggal, kategori: .berita, source: "Hacker News (Story)",
                    judul: $0.title, isi: $0.body.isEmpty ? $0.title : String($0.body.prefix(1500)),
                    engagement: $0.engagement, url: "https://news.ycombinator.com/item?id=\($0.id)")
        }
    }

    // MARK: Hacker News — Comments

    func hnComments(stories: [Story], progress: @escaping @Sendable (String) -> Void) async throws -> [RawItem] {
        let picked = stories.filter { $0.numComments >= 10 }.prefix(config.commentStories)
        var out: [RawItem] = []
        for (i, s) in picked.enumerated() {
            try Task.checkCancellation()
            if out.count >= config.batas { break }
            progress("Story \(i + 1)/\(picked.count): \(s.title)")
            var c = URLComponents(string: "https://hn.algolia.com/api/v1/search")!
            c.queryItems = [.init(name: "tags", value: "comment,story_\(s.id)"),
                            .init(name: "hitsPerPage", value: config.isLengkap ? "1000" : "300")]
            let json = try await Net.json(c.url!)
            var cands: [RawItem] = []
            for h in json["hits"] as? [[String: Any]] ?? [] {
                // mode Demo: top-level saja; mode Lengkap: balasan ikut
                guard let raw = h["comment_text"] as? String,
                      config.isLengkap || String(describing: h["parent_id"] ?? "") == String(describing: h["story_id"] ?? "-") else { continue }
                let text = Text_.stripHTML(raw)
                guard text.count >= 80, text.count <= 2500,
                      text.range(of: "^(https?://\\S+\\s*)+$", options: .regularExpression) == nil,
                      let oid = h["objectID"] as? String else { continue }
                cands.append(RawItem(
                    id: "hn_c_\(oid)", tanggal: String((h["created_at"] as? String ?? "").prefix(10)),
                    kategori: .komentar, source: "Hacker News (Comment)",
                    judul: Text_.stripHTML(h["story_title"] as? String ?? s.title),
                    isi: text.count > 1500 ? String(text.prefix(1500)) + "…" : text,
                    engagement: (h["children"] as? [Any])?.count ?? 0,
                    url: "https://news.ycombinator.com/item?id=\(oid)"))
            }
            cands.sort { ($0.engagement, $0.isi.count) > ($1.engagement, $1.isi.count) }
            out.append(contentsOf: cands.prefix(min(config.commentsPerStory, config.batas - out.count)))
        }
        return out
    }

    // MARK: Google News RSS

    func googleNews(indonesia: Bool, progress: @escaping @Sendable (String) -> Void) async throws -> [RawItem] {
        let queries = indonesia ? config.keywordsID : config.keywordsEN
        var seen = Set<String>()
        var rows: [RawItem] = []
        for (i, q) in queries.enumerated() {
            try Task.checkCancellation()
            progress("Query \(i + 1)/\(queries.count): “\(q)”")
            var c = URLComponents(string: "https://news.google.com/rss/search")!
            c.queryItems = indonesia
                ? [.init(name: "q", value: "\(q) when:1y"), .init(name: "hl", value: "id"), .init(name: "gl", value: "ID"), .init(name: "ceid", value: "ID:id")]
                : [.init(name: "q", value: "\(q) when:1y"), .init(name: "hl", value: "en-US"), .init(name: "gl", value: "US"), .init(name: "ceid", value: "US:en")]
            let xml = try await Net.text(c.url!)
            for item in Self.matches(xml, pattern: "<item>([\\s\\S]*?)</item>") {
                let rawTitle = Text_.stripHTML(Self.tag(item, "title"))
                let publisher = Text_.stripHTML(Self.tag(item, "source"))
                var title = rawTitle
                if !publisher.isEmpty, rawTitle.hasSuffix(" - " + publisher) {
                    title = String(rawTitle.dropLast(publisher.count + 3)).trimmingCharacters(in: .whitespaces)
                }
                let key = title.lowercased().replacingOccurrences(of: "[^a-z0-9]+", with: " ", options: .regularExpression)
                guard !title.isEmpty, !seen.contains(key) else { continue }
                seen.insert(key)
                guard matcher.matches(title), let d = Dates.rfc822.date(from: Self.tag(item, "pubDate")) else { continue }
                let tanggal = Dates.ymd.string(from: d)
                guard tanggal >= minDate else { continue }
                let link = Self.tag(item, "link")
                rows.append(RawItem(
                    id: "gn_" + Text_.djb2(Self.tag(item, "guid").isEmpty ? title : Self.tag(item, "guid")),
                    tanggal: tanggal, kategori: .berita, source: "Google News", judul: title,
                    isi: publisher.isEmpty ? title : "\(title) (\(publisher))", engagement: 0,
                    url: link.isEmpty ? nil : link))
            }
        }
        // sebar merata sepanjang rentang waktu supaya tren tidak menumpuk di tanggal terbaru
        rows.sort { $0.tanggal < $1.tanggal }
        let n = config.newsPerLang
        guard rows.count > n, n > 1 else { return rows }
        let idx = Set((0..<n).map { Int((Double($0) * Double(rows.count - 1) / Double(n - 1)).rounded()) })
        return rows.enumerated().filter { idx.contains($0.offset) }.map(\.element)
    }

    // MARK: YouTube Data API v3 (dengan saturasi)

    func youtube(progress: @escaping @Sendable (String) -> Void) async throws -> [RawItem] {
        guard let key = youtubeKey, !key.isEmpty else { throw NetError.invalid("API key YouTube belum diisi di Pengaturan") }
        let queries = config.keywordsID.isEmpty ? config.keywordsEN : config.keywordsID
        var videos: [(id: String, title: String)] = []
        var seenVideo = Set<String>()
        for (i, q) in queries.enumerated() {
            try Task.checkCancellation()
            progress("Cari video \(i + 1)/\(queries.count): “\(q)”")
            var c = URLComponents(string: "https://www.googleapis.com/youtube/v3/search")!
            c.queryItems = [
                .init(name: "part", value: "snippet"), .init(name: "type", value: "video"), .init(name: "q", value: q),
                .init(name: "maxResults", value: String(config.ytKandidat)), .init(name: "order", value: "relevance"),
                .init(name: "publishedAfter", value: Dates.iso.string(from: config.sejak)),
                .init(name: "relevanceLanguage", value: config.keywordsID.isEmpty ? "en" : "id"),
                .init(name: "key", value: key),
            ]
            let json = try await Net.json(c.url!, retries: 1)
            var cands: [(id: String, title: String)] = []
            for it in json["items"] as? [[String: Any]] ?? [] {
                guard let vid = (it["id"] as? [String: Any])?["videoId"] as? String, !seenVideo.contains(vid) else { continue }
                seenVideo.insert(vid)
                cands.append((vid, Text_.decodeEntities(((it["snippet"] as? [String: Any])?["title"] as? String) ?? "")))
            }
            // banyak video kanal berita mematikan komentar → pilih yang komentarnya paling banyak (videos.list = 1 unit kuota)
            var counts: [String: Int] = [:]
            if !cands.isEmpty {
                var v = URLComponents(string: "https://www.googleapis.com/youtube/v3/videos")!
                v.queryItems = [.init(name: "part", value: "statistics"), .init(name: "id", value: cands.map(\.id).joined(separator: ",")),
                                .init(name: "key", value: key)]
                if let st = try? await Net.json(v.url!, retries: 1) {
                    for it in st["items"] as? [[String: Any]] ?? [] {
                        if let id = it["id"] as? String {
                            counts[id] = Int(((it["statistics"] as? [String: Any])?["commentCount"] as? String) ?? "") ?? 0
                        }
                    }
                }
            }
            let picked = cands.filter { (counts[$0.id] ?? 0) >= 5 }
                .sorted { (counts[$0.id] ?? 0) > (counts[$1.id] ?? 0) }
                .prefix(config.ytVideosPerQuery)
            progress("“\(q)”: \(picked.count) video berkomentar dari \(cands.count) kandidat")
            videos.append(contentsOf: picked)
        }
        var pool = DedupPool()
        var lowNovelty = 0
        for (i, v) in videos.enumerated() {
            try Task.checkCancellation()
            if pool.items.count >= config.batas { progress("Batas \(config.batas) komentar unik tercapai"); break }
            progress("Video \(i + 1)/\(videos.count) · \(pool.items.count) komentar unik: \(v.title)")
            var baru = 0, total = 0, diambil = 0
            var pageToken: String?
            repeat {   // pagination (nextPageToken) sampai jatah komentar per video terpenuhi
            var c = URLComponents(string: "https://www.googleapis.com/youtube/v3/commentThreads")!
            c.queryItems = [
                .init(name: "part", value: "snippet"), .init(name: "videoId", value: v.id),
                .init(name: "maxResults", value: String(min(100, config.ytCommentsPerVideo - diambil))),
                .init(name: "order", value: "relevance"), .init(name: "textFormat", value: "plainText"),
                .init(name: "key", value: key),
            ] + (pageToken.map { [URLQueryItem(name: "pageToken", value: $0)] } ?? [])
            guard let json = try? await Net.json(c.url!, retries: 1) else { break } // komentar dimatikan → lewati
            let page = json["items"] as? [[String: Any]] ?? []
            diambil += page.count
            pageToken = json["nextPageToken"] as? String
            for it in page {
                guard let cid = it["id"] as? String,
                      let sn = it["snippet"] as? [String: Any],
                      let top = (sn["topLevelComment"] as? [String: Any])?["snippet"] as? [String: Any] else { continue }
                let text = Text_.collapse(top["textDisplay"] as? String ?? "")
                guard text.count >= 15 else { continue }
                let tanggal = String((top["publishedAt"] as? String ?? "").prefix(10))
                guard tanggal >= minDate else { continue }
                total += 1
                let item = RawItem(
                    id: "yt_\(cid)", tanggal: tanggal, kategori: .komentar, source: "YouTube", judul: v.title,
                    isi: text.count > 1500 ? String(text.prefix(1500)) + "…" : text,
                    engagement: (top["likeCount"] as? Int ?? 0) + (sn["totalReplyCount"] as? Int ?? 0),
                    url: "https://www.youtube.com/watch?v=\(v.id)&lc=\(cid)")
                if pool.add(item) { baru += 1 }
                if pool.items.count >= config.batas { break }
            }
            } while pageToken != nil && diambil < config.ytCommentsPerVideo && pool.items.count < config.batas
            // saturasi: 2 video berturut-turut yang hampir tidak menambah komentar baru → pindah sumber
            if total >= 10, Double(baru) / Double(total) < 0.25 { lowNovelty += 1 } else { lowNovelty = 0 }
            if lowNovelty >= 2 { progress("Jenuh: komentar baru sudah banyak yang mirip, pindah sumber"); break }
        }
        return pool.items
    }

    // MARK: Bluesky (AppView API publik resmi)

    func bluesky(progress: @escaping @Sendable (String) -> Void) async throws -> [RawItem] {
        var pool = DedupPool()
        let queries: [(String, String)] = config.keywordsID.map { ($0, "id") } + config.keywordsEN.map { ($0, "en") }
        for (i, q) in queries.enumerated() {
            try Task.checkCancellation()
            if pool.items.count >= config.batas { break }
            progress("Query \(i + 1)/\(queries.count): “\(q.0)” · \(pool.items.count) post unik")
            var cursor: String?
            for _ in 0..<config.halaman where pool.items.count < config.batas {   // pagination lewat cursor
            var c = URLComponents(string: "https://api.bsky.app/xrpc/app.bsky.feed.searchPosts")!
            c.queryItems = [.init(name: "q", value: q.0), .init(name: "limit", value: config.isLengkap ? "100" : "50"), .init(name: "sort", value: "top"),
                            .init(name: "lang", value: q.1), .init(name: "since", value: Dates.iso.string(from: config.sejak))]
                + (cursor.map { [URLQueryItem(name: "cursor", value: $0)] } ?? [])
            guard let json = try? await Net.json(c.url!, retries: 2) else { break }
            cursor = json["cursor"] as? String
            for p in json["posts"] as? [[String: Any]] ?? [] {
                guard let uri = p["uri"] as? String, let rec = p["record"] as? [String: Any],
                      let text = (rec["text"] as? String).map(Text_.collapse), text.count >= 25, matcher.matches(text) else { continue }
                let tanggal = String((rec["createdAt"] as? String ?? "").prefix(10))
                guard tanggal >= minDate else { continue }
                let eng = (p["likeCount"] as? Int ?? 0) + (p["repostCount"] as? Int ?? 0) + (p["replyCount"] as? Int ?? 0)
                _ = pool.add(RawItem(id: "bs_" + Text_.djb2(uri), tanggal: tanggal, kategori: .komentar, source: "Bluesky",
                                     judul: "Postingan Bluesky tentang “\(q.0)”",
                                     isi: text.count > 1500 ? String(text.prefix(1500)) + "…" : text,
                                     engagement: eng, url: nil))
                if pool.items.count >= config.batas { break }
            }
            if cursor == nil { break }
            }
        }
        return pool.items
    }

    // MARK: Mastodon (API publik resmi, timeline hashtag mastodon.social)

    func mastodon(progress: @escaping @Sendable (String) -> Void) async throws -> [RawItem] {
        var tags: [String] = []
        for k in config.keywordsID + config.keywordsEN {
            let t = k.lowercased().replacingOccurrences(of: "[^a-z0-9]", with: "", options: .regularExpression)
            if t.count >= 3, !tags.contains(t) { tags.append(t) }
        }
        var pool = DedupPool()
        let maksTag = config.isLengkap ? 12 : 8
        for (i, t) in tags.prefix(maksTag).enumerated() {
            try Task.checkCancellation()
            progress("Hashtag \(i + 1)/\(min(maksTag, tags.count)): #\(t)")
            var maxID: String?
            for _ in 0..<config.halaman where pool.items.count < config.batas {   // pagination lewat max_id
            guard let url = URL(string: "https://mastodon.social/api/v1/timelines/tag/\(t)?limit=40" + (maxID.map { "&max_id=\($0)" } ?? "")),
                  let data = try? await Net.data(URLRequest(url: url), retries: 2),
                  let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]], !arr.isEmpty else { break }
            maxID = arr.last?["id"] as? String
            for st in arr {
                guard let sid = st["id"] as? String else { continue }
                let text = Text_.stripHTML(st["content"] as? String)
                guard text.count >= 25, matcher.matches(text), pool.items.count < config.batas else { continue }
                let tanggal = String((st["created_at"] as? String ?? "").prefix(10))
                guard tanggal >= minDate else { continue }
                let eng = (st["favourites_count"] as? Int ?? 0) + (st["reblogs_count"] as? Int ?? 0) + (st["replies_count"] as? Int ?? 0)
                _ = pool.add(RawItem(id: "md_\(sid)", tanggal: tanggal, kategori: .komentar, source: "Mastodon",
                                     judul: "Postingan Mastodon #\(t)",
                                     isi: text.count > 1500 ? String(text.prefix(1500)) + "…" : text,
                                     engagement: eng, url: nil))
            }
            if maxID == nil { break }
            }
        }
        return pool.items
    }

    // MARK: XML helper

    static func matches(_ s: String, pattern: String) -> [String] {
        guard let re = try? NSRegularExpression(pattern: pattern) else { return [] }
        return re.matches(in: s, range: NSRange(s.startIndex..., in: s)).compactMap {
            Range($0.range(at: 1), in: s).map { String(s[$0]) }
        }
    }

    static func tag(_ xml: String, _ name: String) -> String {
        let v = matches(xml, pattern: "<\(name)[^>]*>([\\s\\S]*?)</\(name)>").first ?? ""
        return v.replacingOccurrences(of: "<![CDATA[", with: "").replacingOccurrences(of: "]]>", with: "")
    }
}

// MARK: - Klasifikasi Ollama

struct Classification {
    let sentimen: Sentimen
    let aspek: String
    let ringkas: String
    let relevan: Bool
}

/// Pembagian kerja model yang dipilih otomatis oleh app (user tidak perlu memilih apa pun).
struct PilihanModel: Sendable {
    /// model yang menilai sentimen + aspek + relevan
    let penilai: String
    /// true = model spesialis fine-tuning yang dilatih format penilai (tanpa ringkasan, balasan lebih pendek)
    let formatPenilai: Bool
    /// model kecil untuk teks_ringkas komentar panjang; nil = ringkasan ikut dibuat model penilai (format lengkap)
    let peringkas: String?

    var deskripsi: String { peringkas.map { "\(penilai) + \($0) (ringkasan)" } ?? penilai }
}

struct Classifier {
    let baseURL: String
    let config: RunConfig
    let pilihan: PilihanModel
    private let system: String

    init(baseURL: String, config: RunConfig, pilihan: PilihanModel? = nil) {
        self.baseURL = baseURL
        self.config = config
        self.pilihan = pilihan ?? PilihanModel(penilai: config.model, formatPenilai: false, peringkas: nil)
        self.system = self.pilihan.formatPenilai ? config.systemPromptJudge() : config.systemPrompt()
    }

    var model: String { pilihan.penilai }

    /// Model spesialis hasil fine-tuning LoRA khusus Krisis RAM (lihat evaluasi/finetune), urut dari prioritas tertinggi.
    /// Semuanya dilatih dengan format penilai (Models.swift systemPromptJudge).
    /// Uji 4 (7 Des 2026): judge 14B macro-F1 80,3 vs konsensus, 1,16 dtk/item; judge 7B 74,6 (0,53 dtk/item)
    /// gagal syarat "maks 2 poin di bawah 14B", jadi tidak dipakai.
    /// Uji 7 (8 Des 2026): v3 dilatih ulang dengan 703 label tambahan; recall Positif 65 -> 81% vs konsensus,
    /// macro-F1 82,6 vs 81,8 (versi sebelumnya).
    /// Uji 8 (9 Des 2026): v4 = data v3 + 120 berita kenaikan harga + 12 label diperbaiki; vs konsensus (bersih)
    /// akurasi 84,5, kappa 0,733, macro-F1 83,4 (v3: 82,4 / 0,703 / 82,6), kecepatan sama.
    /// Versi sebelumnya tetap jadi cadangan kalau v4 belum terpasang.
    static let spesialisKrisisRAM = ["qwen2.5:14b-krisis-ram-v4", "qwen2.5:14b-krisis-ram-v3", "qwen2.5:14b-krisis-ram"]
    /// Model kecil untuk meringkas komentar panjang (komentar pendek dipakai apa adanya).
    /// Uji: 3B 0,33 dtk/item vs qwen2.5:14b 1,88 dtk/item; ringkasan 3B lebih pendek tapi isinya tetap sesuai.
    static let modelPeringkas = "qwen2.5:3b"
    /// Komentar dengan jumlah kata sebanyak ini atau kurang dipakai utuh sebagai teks_ringkas.
    static let batasKataAsli = 25
    /// Jumlah permintaan klasifikasi yang dikirim bersamaan (Ollama OLLAMA_NUM_PARALLEL=4).
    static let paralel = 4

    /// Topik Krisis RAM memakai model spesialis jika terpasang di Ollama; topik lain tetap config.model.
    /// Kesimpulan, chat, dan fitur lain tetap memakai config.model (model umum).
    static func pilihModel(config: RunConfig, baseURL: String) async -> PilihanModel {
        let umum = PilihanModel(penilai: config.model, formatPenilai: false, peringkas: nil)
        guard let url = try? Pref.ollamaEndpoint("/api/tags", base: baseURL),
              let (data, _) = try? await URLSession.shared.data(from: url),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return umum }
        let names = Set(((json["models"] as? [[String: Any]]) ?? []).compactMap { $0["name"] as? String })
        guard config.topik.lowercased().contains("krisis ram"),
              let spesialis = spesialisKrisisRAM.first(where: names.contains) else { return umum }
        let peringkas = names.contains(modelPeringkas) ? modelPeringkas : config.model
        return PilihanModel(penilai: spesialis, formatPenilai: true, peringkas: peringkas)
    }

    func userMessage(_ it: RawItem) -> String {
        if it.kategori == .komentar {
            return "Sumber: \(it.source) (komentar)\nJudul berita/video: \(it.judul)\nKomentar: \(it.isi.prefix(1200))"
        }
        var s = "Sumber: \(it.source)\nJudul: \(it.judul)"
        if it.isi != it.judul && !it.isi.hasPrefix(it.judul) { s += "\nIsi: \(it.isi.prefix(800))" }
        return s
    }

    private func chat(model: String, system: String, user: String, json: Bool, maxToken: Int? = nil) async throws -> String {
        var options: [String: Any] = ["temperature": 0, "num_ctx": 4096]
        if let maxToken { options["num_predict"] = maxToken }
        var body: [String: Any] = [
            "model": model, "stream": false, "keep_alive": "20m", "options": options,
            "messages": [["role": "system", "content": system], ["role": "user", "content": user]],
        ]
        if json { body["format"] = "json" }
        var req = URLRequest(url: try Pref.ollamaEndpoint("/api/chat", base: baseURL))
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        req.timeoutInterval = 300
        let data = try await Net.data(req, retries: 2)
        guard let resp = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let content = (resp["message"] as? [String: Any])?["content"] as? String else {
            throw NetError.invalid("Balasan LLM tidak terbaca")
        }
        TokenMeter.catat(resp, model: model)
        return content
    }

    func classify(_ it: RawItem, strict: Bool = false) async throws -> Classification {
        var user = userMessage(it)
        // model spesialis dilatih dengan pesan user persis seperti userMessage; tambahan hanya untuk model umum
        if strict && !pilihan.formatPenilai {
            user += "\n\nPENTING: aspek_utama harus PERSIS salah satu dari: " + config.aspek.joined(separator: ", ")
                + ". sentimen harus Positif, Netral, atau Negatif."
        }
        // Model spesialis: ringkasan model kecil jalan BERSAMAAN dengan penilai (tidak menunggu penilai selesai).
        // Uji percepatan 9 Des 2026 (evaluasi/percepatan): 1,25 -> 1,10 dtk/item, label 381/381 sama.
        // Kalau item ternyata tidak relevan, ringkasannya dibuang (dibatalkan otomatis saat fungsi selesai).
        async let ringkasCepat: String = pilihan.formatPenilai ? ringkasan(it) : ""
        let content = try await chat(model: pilihan.penilai, system: system, user: user, json: true)
        guard let parsed = try JSONSerialization.jsonObject(with: Data(content.utf8)) as? [String: Any] else {
            throw NetError.invalid("Balasan LLM bukan JSON")
        }
        let rel = parsed["relevan"]
        let relevan = !((rel as? Bool) == false || (rel as? String)?.lowercased() == "false")
        // item tidak relevan dibuang apa pun isi field lainnya (model kadang mengisi aspek asal-asalan)
        if !relevan {
            return Classification(sentimen: Sentimen.parse(parsed["sentimen"]) ?? .netral, aspek: config.aspek.first ?? "",
                                  ringkas: "", relevan: false)
        }
        guard let s = Sentimen.parse(parsed["sentimen"]), let a = matchAspek(parsed["aspek_utama"]) else {
            throw NetError.invalid("Sentimen/aspek tidak valid")
        }
        let ringkas: String
        if pilihan.formatPenilai {
            ringkas = await ringkasCepat
        } else {
            let r = Text_.ai(parsed["teks_ringkas"] as? String ?? "")
            ringkas = r.isEmpty ? it.judul : r
        }
        return Classification(sentimen: s, aspek: a, ringkas: ringkas, relevan: true)
    }

    /// teks_ringkas untuk model spesialis: teks pendek dipakai apa adanya, teks panjang diringkas model kecil.
    func ringkasan(_ it: RawItem) async -> String {
        let sumber = Text_.ai(it.kategori == .komentar ? it.isi : it.judul)
        let kata = sumber.split(whereSeparator: \.isWhitespace).count
        if kata <= Self.batasKataAsli || pilihan.peringkas == nil { return sumber.isEmpty ? it.judul : sumber }
        // instruksi ditaruh di pesan user: model kecil lebih patuh (diuji di evaluasi/finetune/skrip/tes_ringkas.py)
        let sys = "Kamu meringkas komentar internet ke Bahasa Indonesia. "
            + "Selalu jawab dalam Bahasa Indonesia, walaupun komentarnya berbahasa Inggris."
        let isi = it.kategori == .komentar ? String(it.isi.prefix(1500)) : it.judul
        let user = "Komentar:\n\(isi)\n\nTulis ringkasan komentar di atas dalam 1 kalimat Bahasa Indonesia sepanjang 10 sampai 25 kata. "
            + "Hanya pakai informasi yang ada di komentar, pertahankan pendapat penulisnya. Balas hanya kalimat ringkasannya."
        if let peringkas = pilihan.peringkas,
           let r = try? await chat(model: peringkas, system: sys, user: user, json: false, maxToken: 90) {
            let bersih = Text_.ai(r).trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
            if !bersih.isEmpty { return bersih }
        }
        // cadangan: potong 25 kata pertama teks asli
        return sumber.split(whereSeparator: \.isWhitespace).prefix(Self.batasKataAsli).joined(separator: " ") + " …"
    }

    private func matchAspek(_ v: Any?) -> String? {
        guard let s = (v as? String)?.trimmingCharacters(in: .whitespaces).lowercased(), !s.isEmpty else { return nil }
        if let exact = config.aspek.first(where: { $0.lowercased() == s }) { return exact }
        return config.aspek.first { s.contains($0.lowercased()) || $0.lowercased().contains(s) }
    }
}

// MARK: - Saran konfigurasi dari AI

struct Suggestion {
    var konteks: String
    var perspektif: String
    var keywordsEN: [String]
    var keywordsID: [String]
    var filter: [String]
    var aspek: [String]
}

enum Suggester {
    static func suggest(topic: String, model: String, baseURL: String) async throws -> Suggestion {
        let system = """
        Kamu asisten riset analisis sentimen opini publik. Untuk topik dari pengguna, susun konfigurasi crawling & analisis.
        Balas HANYA objek JSON dengan kunci:
        "konteks": deskripsi singkat topik (maks 20 kata, Bahasa Indonesia),
        "perspektif": sudut pandang penilaian sentimen (mis. "konsumen", "warga", "pengguna"),
        "keyword_en": 6 kata kunci pencarian berita/diskusi Bahasa Inggris (2-4 kata, spesifik ke topik, bukan kata umum seperti nama negara saja),
        "keyword_id": 5 kata kunci pencarian Bahasa Indonesia (2-4 kata, spesifik ke topik),
        "filter": 10 kata/frasa pendek huruf kecil (EN & ID) yang hampir pasti muncul di judul yang relevan,
        "aspek": 4 aspek analisis yang saling berbeda (maks 3 kata, Bahasa Indonesia).
        """
        let body: [String: Any] = [
            "model": model, "stream": false, "format": "json",
            "options": ["temperature": 0.2, "num_ctx": 2048],
            "messages": [["role": "system", "content": system], ["role": "user", "content": "Topik: \(topic)"]],
        ]
        var req = URLRequest(url: try Pref.ollamaEndpoint("/api/chat", base: baseURL))
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        req.timeoutInterval = 180
        let data = try await Net.data(req, retries: 1)
        guard let resp = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let content = (resp["message"] as? [String: Any])?["content"] as? String,
              let j = try JSONSerialization.jsonObject(with: Data(content.utf8)) as? [String: Any] else {
            throw NetError.invalid("Saran AI tidak bisa dibaca")
        }
        func list(_ k: String) -> [String] {
            (j[k] as? [Any] ?? []).compactMap { ($0 as? String).map(Text_.ai) }.filter { !$0.isEmpty }
        }
        return Suggestion(konteks: Text_.ai(j["konteks"] as? String ?? ""), perspektif: Text_.ai(j["perspektif"] as? String ?? ""),
                          keywordsEN: list("keyword_en"), keywordsID: list("keyword_id"),
                          filter: list("filter").map { $0.lowercased() },
                          aspek: list("aspek").map { $0.prefix(1).uppercased() + $0.dropFirst() })
    }
}
