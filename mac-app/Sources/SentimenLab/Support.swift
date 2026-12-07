import Foundation

// MARK: - Preferensi

enum Pref {
    static let ollamaURLKey = "ollamaURL"
    static let modelKey = "defaultModel"
    static let repoKey = "repoPath"
    static let autoOllamaKey = "autoStartOllama"
    static let autoN8nKey = "autoStartN8n"

    static var defaultRepo: String {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs/ITS/S9/KecerdasanWeb_BigData").path
    }

    static func registerDefaults() {
        UserDefaults.standard.register(defaults: [
            ollamaURLKey: "http://127.0.0.1:11434",
            modelKey: "qwen2.5:14b",
            repoKey: defaultRepo,
            autoOllamaKey: true,
            autoN8nKey: true,
        ])
    }

    static var ollamaURL: String { UserDefaults.standard.string(forKey: ollamaURLKey) ?? "http://127.0.0.1:11434" }
    /// Model umum untuk chat, kesimpulan, perencana, dan topik lain. Model spesialis (hasil fine-tune penilai)
    /// hanya bisa memberi label, jadi tidak pernah dipakai di sini; app memakainya otomatis saat klasifikasi.
    static var defaultModel: String {
        let m = UserDefaults.standard.string(forKey: modelKey) ?? "qwen2.5:14b"
        return Classifier.spesialisKrisisRAM.contains(m) ? "qwen2.5:14b" : m
    }
    static var repoPath: String { UserDefaults.standard.string(forKey: repoKey) ?? defaultRepo }
    static var repoURL: URL { URL(fileURLWithPath: repoPath, isDirectory: true) }
    static var autoStartOllama: Bool { UserDefaults.standard.bool(forKey: autoOllamaKey) }
    static var autoStartN8n: Bool { UserDefaults.standard.bool(forKey: autoN8nKey) }

    /// URL endpoint Ollama yang sudah divalidasi (tidak crash kalau URL di Pengaturan salah ketik).
    static func ollamaEndpoint(_ path: String, base: String = ollamaURL) throws -> URL {
        let b = base.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard let u = URL(string: b + path), let scheme = u.scheme?.lowercased(),
              scheme == "http" || scheme == "https", u.host != nil else {
            throw NetError.invalid("URL Ollama tidak valid, periksa Pengaturan > Ollama")
        }
        return u
    }
}

// MARK: - API key (file lokal, tanpa popup Keychain)

/// API key YouTube disimpan di ~/Library/Application Support/SentimenLab/config.json
/// dengan izin 0600 (hanya bisa dibaca akun Mac ini). Tidak pernah masuk repo.
enum ApiKeys {
    static var configURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("SentimenLab/config.json")
    }

    private static var cache: [String: String]?

    private static var all: [String: String] {
        if let c = cache { return c }
        var d: [String: String] = [:]
        if let data = try? Data(contentsOf: configURL),
           let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            for (k, v) in j { if let s = (v as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty { d[k] = s } }
        }
        cache = d
        return d
    }

    static var youtubeKey: String? { all["youtubeApiKey"] }
    static var redditID: String? { all["redditClientId"] }
    static var redditSecret: String? { all["redditClientSecret"] }
    static var redditReady: Bool { redditID != nil && redditSecret != nil }

    @discardableResult
    static func setYoutubeKey(_ key: String?) -> Bool { set(["youtubeApiKey": key]) }

    @discardableResult
    static func setReddit(id: String?, secret: String?) -> Bool { set(["redditClientId": id, "redditClientSecret": secret]) }

    /// Simpan ke config.json dengan izin 0600 (hanya akun Mac ini yang bisa membaca). Nilai kosong = dihapus.
    @discardableResult
    private static func set(_ changes: [String: String?]) -> Bool {
        var d = all
        for (k, v) in changes {
            let clean = v?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if clean.isEmpty { d.removeValue(forKey: k) } else { d[k] = clean }
        }
        cache = d
        let fm = FileManager.default
        do {
            if d.isEmpty { try? fm.removeItem(at: configURL); return true }
            try fm.createDirectory(at: configURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONSerialization.data(withJSONObject: d, options: [.prettyPrinted, .sortedKeys]).write(to: configURL, options: .atomic)
            try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: configURL.path)
            return true
        } catch {
            return false
        }
    }
}

// MARK: - HTTP

enum NetError: LocalizedError {
    case http(Int, String)
    case invalid(String)

    var errorDescription: String? {
        switch self {
        case let .http(code, msg): "HTTP \(code)\(msg.isEmpty ? "" : ": \(msg)")"
        case let .invalid(msg): msg
        }
    }
}

enum Net {
    static let session: URLSession = {
        let c = URLSessionConfiguration.default
        c.timeoutIntervalForRequest = 30
        c.timeoutIntervalForResource = 600
        c.httpAdditionalHeaders = ["User-Agent": "SentimenLab/1.0 (macOS; riset akademik)"]
        return URLSession(configuration: c)
    }()

    static func data(_ request: URLRequest, retries: Int = 3) async throws -> Data {
        var last: Error = NetError.invalid("Request gagal")
        for attempt in 0..<retries {
            try Task.checkCancellation()
            do {
                let (data, resp) = try await session.data(for: request)
                let code = (resp as? HTTPURLResponse)?.statusCode ?? 200
                if (200..<300).contains(code) { return data }
                let msg = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])
                    .flatMap { ($0["error"] as? [String: Any])?["message"] as? String ?? $0["error"] as? String } ?? ""
                last = NetError.http(code, msg)
                if (400..<500).contains(code) && code != 429 { throw last }
            } catch is CancellationError {
                throw CancellationError()
            } catch let e as URLError where e.code == .cancelled {
                throw CancellationError()
            } catch let e as NetError {
                throw e
            } catch {
                last = error
            }
            if attempt < retries - 1 { try await Task.sleep(for: .seconds(2)) }
        }
        throw last
    }

    static func json(_ url: URL, retries: Int = 3) async throws -> [String: Any] {
        let data = try await data(URLRequest(url: url), retries: retries)
        guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw NetError.invalid("Respons bukan JSON")
        }
        return obj
    }

    static func text(_ url: URL) async throws -> String {
        let data = try await data(URLRequest(url: url))
        return String(decoding: data, as: UTF8.self)
    }
}

// MARK: - Teks

enum Text_ {
    static func stripHTML(_ s: String?) -> String {
        guard var t = s, !t.isEmpty else { return "" }
        t = t.replacingOccurrences(of: "<p>", with: " ", options: .caseInsensitive)
        t = t.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
        t = decodeEntities(t)
        return collapse(t)
    }

    static func decodeEntities(_ s: String) -> String {
        var t = s
        let map = ["&#x27;": "'", "&#39;": "'", "&quot;": "\"", "&#x2F;": "/", "&gt;": ">", "&lt;": "<", "&nbsp;": " ", "&amp;": "&"]
        for (k, v) in map { t = t.replacingOccurrences(of: k, with: v) }
        return t
    }

    /// Hapus emoji/pictograph (dipakai untuk semua teks buatan LLM; komentar asli tidak disentuh).
    static func noEmoji(_ s: String) -> String {
        var out = String.UnicodeScalarView()
        for u in s.unicodeScalars {
            let p = u.properties
            if u.value == 0xFE0F || u.value == 0x200D || (0x1F3FB...0x1F3FF).contains(u.value) { continue }
            if p.isEmojiPresentation || (p.isEmoji && u.value >= 0x2190) { continue }
            out.append(u)
        }
        return String(out)
    }

    /// Teks buatan LLM: tanpa emoji, spasi dirapikan.
    static func ai(_ s: String) -> String { collapse(noEmoji(s)) }

    static func collapse(_ s: String) -> String {
        s.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func djb2(_ s: String) -> String {
        var h: UInt32 = 5381
        for u in s.unicodeScalars { h = (h &* 33) ^ u.value }
        return String(h, radix: 36)
    }
}

/// Pencocok kata kunci untuk filter relevansi judul (word boundary, toleran plural/angka: hbm4, ddr5, ssds).
struct TermMatcher {
    private let regex: NSRegularExpression?

    init(terms: [String]) {
        let parts = terms
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .filter { !$0.isEmpty }
            .map { NSRegularExpression.escapedPattern(for: $0).replacingOccurrences(of: " ", with: "\\s+") }
        regex = parts.isEmpty ? nil
            : try? NSRegularExpression(pattern: "\\b(" + parts.joined(separator: "|") + ")(s|es|\\d\\w*)?\\b", options: [.caseInsensitive])
    }

    func matches(_ s: String) -> Bool {
        guard let regex else { return true }
        return regex.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil
    }
}

enum Dates {
    static let ymd: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    static let ym: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyy-MM"
        return f
    }()

    static let rfc822: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        return f
    }()

    static let iso = ISO8601DateFormatter()

    static let human: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "id_ID")
        f.dateStyle = .medium
        f.timeStyle = .short
        return f
    }()

    static func durasi(_ t: TimeInterval) -> String {
        let s = Int(t.rounded())
        if s < 60 { return "\(s) dtk" }
        if s < 3600 { return "\(s / 60) mnt \(s % 60) dtk" }
        return "\(s / 3600) jam \((s % 3600) / 60) mnt"
    }
}
