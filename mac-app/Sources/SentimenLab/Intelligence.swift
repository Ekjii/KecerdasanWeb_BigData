import Foundation

// MARK: - Deduplikasi komentar mirip ("data inti")

/// Menyimpan komentar unik. Komentar yang isinya mirip (Jaccard kata ≥ 0,6) digabung:
/// yang engagement-nya lebih tinggi jadi perwakilan, sisanya dihitung di `serupa`.
struct DedupPool {
    private(set) var items: [RawItem] = []
    private var tokens: [Set<String>] = []

    static func tokenize(_ s: String) -> Set<String> {
        let words = s.lowercased()
            .replacingOccurrences(of: "https?://\\S+", with: " ", options: .regularExpression)
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { $0.count >= 3 }
        return Set(words)
    }

    static func similar(_ a: Set<String>, _ b: Set<String>) -> Bool {
        if a.isEmpty || b.isEmpty { return false }
        if a.count < 4 || b.count < 4 { return a == b }
        let inter = a.intersection(b).count
        return Double(inter) / Double(a.union(b).count) >= 0.6
    }

    /// true kalau item benar-benar baru; false kalau digabung ke item mirip.
    @discardableResult
    mutating func add(_ item: RawItem) -> Bool {
        guard !items.contains(where: { $0.id == item.id }) else { return false }
        let t = Self.tokenize(item.isi)
        if let i = tokens.firstIndex(where: { Self.similar($0, t) }) {
            var keep = items[i]
            if item.engagement > keep.engagement {
                var promoted = item
                promoted.serupa = (keep.serupa ?? 0) + 1
                keep = promoted
                tokens[i] = t
            } else {
                keep.serupa = (keep.serupa ?? 0) + 1
            }
            items[i] = keep
            return false
        }
        items.append(item)
        tokens.append(t)
        return true
    }

    mutating func merge(_ list: [RawItem]) { for x in list { add(x) } }
}

// MARK: - Helper chat Ollama (JSON)

enum Ollama {
    /// think: kirim `think` ke Ollama (hanya untuk model yang mendukung thinking, mis. qwen3.5; model lain menolak opsi ini).
    /// maxToken: batas panjang balasan (num_predict) supaya model yang mengulang terus tidak menggantung sampai timeout.
    static func chatJSON(system: String, user: String, model: String, numCtx: Int = 4096,
                         temperature: Double = 0, timeout: TimeInterval = 300,
                         think: Bool? = nil, maxToken: Int? = nil) async throws -> [String: Any] {
        var options: [String: Any] = ["temperature": temperature, "num_ctx": numCtx]
        if let maxToken { options["num_predict"] = maxToken }
        var body: [String: Any] = [
            "model": model, "stream": false, "format": "json", "keep_alive": "30m",
            "options": options,
            "messages": [["role": "system", "content": system], ["role": "user", "content": user]],
        ]
        if let think { body["think"] = think }
        var req = URLRequest(url: try Pref.ollamaEndpoint("/api/chat"))
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        req.timeoutInterval = timeout
        let data = try await Net.data(req, retries: 2)
        guard let resp = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw NetError.invalid("Balasan model tidak bisa dibaca")
        }
        TokenMeter.catat(resp, model: model)   // dicatat walau isinya rusak: tokennya tetap terpakai
        guard let content = (resp["message"] as? [String: Any])?["content"] as? String,
              let j = try JSONSerialization.jsonObject(with: Data(content.utf8)) as? [String: Any] else {
            throw NetError.invalid("Balasan model tidak bisa dibaca")
        }
        return j
    }

    static func strings(_ v: Any?) -> [String] {
        (v as? [Any] ?? []).compactMap { ($0 as? String).map(Text_.ai) }.filter { !$0.isEmpty }
    }
}

// MARK: - Perencana mode chat

struct Plan {
    var pemahaman: String
    var config: RunConfig
}

enum Planner {
    static let system = """
    Kamu perencana riset analisis sentimen opini publik di aplikasi "Sentimen Lab".
    Tugasmu: pahami pertanyaan/masalah pengguna, lalu susun rencana pencarian data & analisis.
    Sumber yang tersedia: "youtube" (komentar video, kuat untuk opini warga Indonesia), "hn_komentar" (diskusi Hacker News, berbahasa Inggris, topik teknologi/ekonomi global),
    "bluesky" (postingan media sosial), "mastodon" (postingan media sosial, sedikit), "google_news" (judul berita EN+ID, sebagai acuan), "hn_story" (judul berita teknologi, acuan).
    Balas HANYA objek JSON:
    {
     "pemahaman": "1-2 kalimat Bahasa Indonesia diawali 'Maksud kamu:' yang merangkum apa yang ingin diketahui pengguna",
     "topik": "judul topik singkat (maks 8 kata)",
     "konteks": "deskripsi topik maks 20 kata",
     "perspektif": "sudut pandang penilaian sentimen, mis. 'konsumen', 'warga', 'pengguna'",
     "keyword_en": [5-7 kata kunci pencarian Bahasa Inggris, 2-4 kata, spesifik],
     "keyword_id": [4-6 kata kunci pencarian Bahasa Indonesia, 2-4 kata, spesifik],
     "filter": [8-12 kata/frasa pendek huruf kecil EN & ID yang hampir pasti muncul di teks relevan],
     "aspek": [3-5 aspek analisis berbeda, maks 3 kata, Bahasa Indonesia, huruf awal kapital],
     "rentang_bulan": angka 3-24
    }
    Jika pengguna mengoreksi rencana sebelumnya, ubah rencana sesuai koreksinya.
    """

    static func plan(conversation: [String], previous: RunConfig?, model: String) async throws -> Plan {
        var user = "Percakapan pengguna (urut):\n" + conversation.enumerated().map { "\($0.offset + 1). \($0.element)" }.joined(separator: "\n")
        if let p = previous {
            user += "\n\nRencana sebelumnya: topik=\(p.topik); keyword_en=\(p.keywordsEN); keyword_id=\(p.keywordsID); aspek=\(p.aspek); sumber=\(p.sumberAktif)"
        }
        let j = try await Ollama.chatJSON(system: system, user: user, model: model, numCtx: 4096, temperature: 0.1, timeout: 180)
        var c = RunConfig.kosong
        c.model = model
        c.topik = (j["topik"] as? String).map(Text_.ai) ?? "Analisis"
        c.konteks = (j["konteks"] as? String).map(Text_.ai) ?? ""
        c.perspektif = (j["perspektif"] as? String).map(Text_.ai).flatMap { $0.isEmpty ? nil : $0 } ?? "masyarakat umum"
        c.keywordsEN = Array(Ollama.strings(j["keyword_en"]).prefix(7))
        c.keywordsID = Array(Ollama.strings(j["keyword_id"]).prefix(6))
        c.filterTerms = Array(Ollama.strings(j["filter"]).map { $0.lowercased() }.prefix(12))
        let aspek = Ollama.strings(j["aspek"]).map { $0.prefix(1).uppercased() + $0.dropFirst() }
        c.aspek = aspek.count >= 2 ? Array(aspek.prefix(5)) : ["Harga", "Kualitas", "Kebijakan", "Dampak Sosial"]
        // Semua sumber selalu dipakai supaya data sebanyak mungkin; yang tidak relevan dibuang oleh filter relevansi LLM.
        c.pakaiYouTube = true
        c.pakaiHNComments = true
        c.pakaiHNStories = true
        c.pakaiGNEN = true
        c.pakaiGNID = true
        c.pakaiBluesky = true
        c.pakaiMastodon = true
        c.pakaiReddit = false   // tidak memenuhi syarat Reddit for Researchers (lihat Pengaturan)
        // skala: Demo (ratusan) kecuali pengguna minta data banyak; koreksi tanpa menyebut skala mempertahankan skala sebelumnya
        let teks = conversation.joined(separator: " ").lowercased()
        let mintaBanyak = teks.range(of: "ribuan|ribu data|lengkap|sebanyak-banyaknya|sebanyak mungkin|data besar|big data", options: .regularExpression) != nil
        let mintaSedikit = conversation.last.map { $0.lowercased().range(of: "ratusan|demo|cepat|sedikit", options: .regularExpression) != nil } ?? false
        c.setSkala(lengkap: mintaSedikit ? false : (mintaBanyak || (previous?.isLengkap ?? false)))
        let bulan = max(3, min(24, (j["rentang_bulan"] as? Int) ?? Int((j["rentang_bulan"] as? Double) ?? 12)))
        c.sejak = Calendar.current.date(byAdding: .month, value: -bulan, to: .now) ?? c.sejak
        let pem = (j["pemahaman"] as? String).map(Text_.ai) ?? "Maksud kamu: mencari tahu opini publik tentang \(c.topik)."
        return Plan(pemahaman: pem, config: c)
    }
}

// MARK: - Perangkum kesimpulan per sentimen

enum Summarizer {
    /// Model "Menyusun kesimpulan" (dipakai kalau terpasang di Ollama, untuk semua topik), thinking dimatikan, urut prioritas.
    /// 1. qwen3.5:4b-krisis-ram: qwen3.5:4b + LoRA, belajar dari gemma4:12b (evaluasi/kesimpulan/FINETUNE.md, 9 Des 2026).
    ///    Di 2 run uji: komentar ganda antar tema 2 vs 17, cakupan 89% vs 85%, tema Positif tidak lagi berisi keluhan,
    ///    kecepatan sama (±27 dtk).
    /// 2. qwen3.5:4b: benchmark 9 Des 2026 (evaluasi/kesimpulan/HASIL.md, run 363 item): 28,7 dtk vs qwen2.5:14b 130,9 dtk.
    static let kandidatKesimpulan = ["qwen3.5:4b-krisis-ram", "qwen3.5:4b"]
    static var modelKesimpulan: String { kandidatKesimpulan[0] }
    /// Balasan normal ±250-750 token; batas ini hanya menghentikan model yang mengulang terus.
    static let batasToken = 3000

    struct Pilihan: Sendable { let model: String; let think: Bool? }

    /// Kandidat pertama yang terpasang, selain itu model umum (config.model) seperti sebelumnya.
    static func pilihModel(config: RunConfig) async -> Pilihan {
        guard let url = try? Pref.ollamaEndpoint("/api/tags"),
              let (data, _) = try? await URLSession.shared.data(from: url),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return Pilihan(model: config.model, think: nil)
        }
        let names = Set(((json["models"] as? [[String: Any]]) ?? []).compactMap { $0["name"] as? String })
        if let m = kandidatKesimpulan.first(where: names.contains) { return Pilihan(model: m, think: false) }
        return Pilihan(model: config.model, think: nil)
    }

    static func pick(_ items: [AnalyzedItem], max n: Int) -> [AnalyzedItem] {
        // ambil yang paling "berbobot" (engagement + komentar serupa), tapi tetap sebar antar source
        let sorted = items.sorted { ($0.engagement + $0.bobot * 5) > ($1.engagement + $1.bobot * 5) }
        guard sorted.count > n else { return sorted }
        var bySource = Dictionary(grouping: sorted, by: \.source).mapValues { ArraySlice($0) }
        var out: [AnalyzedItem] = []
        while out.count < n, bySource.values.contains(where: { !$0.isEmpty }) {
            for k in bySource.keys.sorted() where out.count < n {
                if let x = bySource[k]?.popFirst() { out.append(x) }
            }
        }
        return out
    }

    static func summarize(_ s: Sentimen, items: [AnalyzedItem], config: RunConfig, question: String?, pilihan: Pilihan) async throws -> SentimentSummary {
        guard !items.isEmpty else {
            return SentimentSummary(kesimpulan: "Tidak ada komentar bernada \(s.rawValue.lowercased()).", tema: [], dasar: 0)
        }
        let sample = pick(items, max: 60)
        let lines = sample.enumerated().map { i, it in
            let teks = it.isi.count > 260 ? String(it.isi.prefix(260)) + "…" : it.isi
            return "[\(i + 1)] (\(it.source), aspek \(it.aspek)\(it.bobot > 1 ? ", +\(it.bobot - 1) serupa" : "")) \(teks)"
        }.joined(separator: "\n")
        let system = """
        Kamu analis opini publik. Kamu akan menerima komentar-komentar bernada \(s.rawValue.uppercased()) tentang "\(config.topik)".
        Kelompokkan komentar ke 2-5 tema yang paling sering muncul. Jangan mengarang isi yang tidak ada di komentar.
        Balas HANYA JSON:
        {"kesimpulan": "2-3 kalimat Bahasa Indonesia: mengapa orang bernada \(s.rawValue.lowercased()), apa poin utamanya",
         "tema": [{"judul": "maks 6 kata", "penjelasan": "1 kalimat", "nomor": [nomor komentar yang termasuk tema ini]}]}
        """
        let user = (question.map { "Pertanyaan pengguna: \($0)\n\n" } ?? "") + "Komentar:\n" + lines
        let j = try await Ollama.chatJSON(system: system, user: user, model: pilihan.model, numCtx: 16384, temperature: 0.1, timeout: 600,
                                          think: pilihan.think, maxToken: batasToken)
        var tema: [Theme] = []
        var dipakai = Set<Int>()
        for t in j["tema"] as? [[String: Any]] ?? [] {
            let nomor = ((t["nomor"] as? [Any]) ?? []).compactMap { ($0 as? Int) ?? Int(String(describing: $0)) }
                .filter { $0 >= 1 && $0 <= sample.count && !dipakai.contains($0) }
            guard !nomor.isEmpty, let judul = t["judul"] as? String else { continue }
            dipakai.formUnion(nomor)
            let anggota = nomor.map { sample[$0 - 1] }
            tema.append(Theme(judul: Text_.ai(judul), penjelasan: Text_.ai(t["penjelasan"] as? String ?? ""),
                              jumlah: anggota.reduce(0) { $0 + $1.bobot },
                              contohIDs: anggota.sorted { $0.engagement > $1.engagement }.prefix(2).map(\.id)))
        }
        tema.sort { $0.jumlah > $1.jumlah }
        return SentimentSummary(kesimpulan: Text_.ai(j["kesimpulan"] as? String ?? ""), tema: tema, dasar: sample.count)
    }

    static func overall(items: [AnalyzedItem], parts: [Sentimen: SentimentSummary], config: RunConfig, question: String?, pilihan: Pilihan) async throws -> String {
        let pct = items.persenBulat()
        let ringkas = Sentimen.allCases.map { s in
            "\(s.rawValue) \(pct[s] ?? 0)% (\(items.bobot(s)) komentar): \(parts[s]?.kesimpulan ?? "-")"
        }.joined(separator: "\n")
        let system = """
        Kamu analis opini publik. Tulis kesimpulan umum 3-4 kalimat Bahasa Indonesia yang menjawab pertanyaan pengguna
        berdasarkan rasio sentimen dan rangkuman tiap kelompok. Sebutkan kecenderungan utamanya dengan angka persen. Jangan mengarang.
        Balas HANYA JSON: {"kesimpulan_umum": "..."}
        """
        let user = "Pertanyaan: \(question ?? "Bagaimana opini publik tentang \(config.topik)?")\nTopik: \(config.topik)\n\n\(ringkas)"
        // num_ctx sama dengan rangkuman per sentimen supaya Ollama tidak memuat ulang model
        let j = try await Ollama.chatJSON(system: system, user: user, model: pilihan.model, numCtx: 16384, temperature: 0.1, timeout: 300,
                                          think: pilihan.think, maxToken: batasToken)
        return Text_.ai(j["kesimpulan_umum"] as? String ?? "")
    }

    /// Ringkasan lengkap (3 sentimen + kesimpulan umum).
    static func full(run: RunRecord, progress: @escaping @Sendable (String) -> Void) async throws -> RunSummary {
        let base = run.komentar.isEmpty ? run.items : run.komentar
        var parts: [Sentimen: SentimentSummary] = [:]
        let pilihan = await pilihModel(config: run.config)
        // ketiga sentimen dirangkum bersamaan (Ollama OLLAMA_NUM_PARALLEL=4): ±2x lebih cepat daripada berurutan
        progress("Merangkum komentar positif, netral & negatif…")
        try await withThrowingTaskGroup(of: (Sentimen, SentimentSummary).self) { group in
            for s in Sentimen.allCases {
                let items = base.filter { $0.sentimen == s }
                group.addTask { (s, try await summarize(s, items: items, config: run.config, question: run.pertanyaan, pilihan: pilihan)) }
            }
            for try await (s, hasil) in group {
                parts[s] = hasil
                progress("Kesimpulan \(s.rawValue.lowercased()) selesai (\(parts.count)/3)…")
            }
        }
        try Task.checkCancellation()
        progress("Menulis kesimpulan umum…")
        let umum = try await overall(items: base, parts: parts, config: run.config, question: run.pertanyaan, pilihan: pilihan)
        return RunSummary(kesimpulanUmum: umum, perSentimen: Dictionary(uniqueKeysWithValues: parts.map { ($0.key.rawValue, $0.value) }), dibuat: .now,
                          model: pilihan.model)
    }
}

// MARK: - Tanya jawab atas hasil

enum Answerer {
    static func answer(question: String, run: RunRecord) async throws -> String {
        let q = DedupPool.tokenize(question)
        let base = run.komentar.isEmpty ? run.items : run.komentar
        let scored = base.map { it -> (AnalyzedItem, Int) in
            let t = DedupPool.tokenize(it.isi + " " + it.aspek + " " + it.sentimen.rawValue)
            return (it, t.intersection(q).count * 10 + min(it.engagement, 50) / 10)
        }
        let top = scored.sorted { $0.1 > $1.1 }.prefix(30).map(\.0)
        let pct = base.persenBulat()
        let konteks = top.enumerated().map { i, it in
            "[\(i + 1)] \(it.sentimen.rawValue) · \(it.aspek) · \(it.source): \(it.isi.prefix(240))"
        }.joined(separator: "\n")
        var ringkasan = "Rasio: " + Sentimen.allCases.map { "\($0.rawValue) \(pct[$0] ?? 0)%" }.joined(separator: ", ")
        if let r = run.ringkasan { ringkasan += "\nKesimpulan umum: \(r.kesimpulanUmum)" }
        let system = """
        Kamu asisten analis yang menjawab pertanyaan pengguna HANYA berdasarkan data hasil analisis sentimen di bawah.
        Jawab ringkas dalam Bahasa Indonesia (maks 6 kalimat atau poin), sebut angka bila ada, dan rujuk komentar dengan [nomor].
        Kalau data tidak cukup untuk menjawab, katakan terus terang. Balas HANYA JSON: {"jawaban": "..."}
        """
        let user = "Topik: \(run.config.topik)\n\(ringkasan)\n\nKomentar relevan:\n\(konteks)\n\nPertanyaan: \(question)"
        let j = try await Ollama.chatJSON(system: system, user: user, model: run.config.model, numCtx: 8192, temperature: 0.2, timeout: 300)
        return Text_.noEmoji((j["jawaban"] as? String) ?? "Maaf, belum bisa menjawab dari data ini.")
    }
}
