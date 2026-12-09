import AppKit
import Foundation

/// Menyalakan & memantau layanan lokal: Ollama, n8n, dan koneksi internet ke sumber data.
@MainActor
final class ServiceManager: ObservableObject {
    enum Status: Equatable {
        case unknown, checking, starting, running, stopped
        case error(String)

        var label: String {
            switch self {
            case .unknown: "Belum dicek"
            case .checking: "Memeriksa…"
            case .starting: "Menyalakan…"
            case .running: "Berjalan"
            case .stopped: "Mati"
            case let .error(m): m
            }
        }

        var isBusy: Bool { self == .checking || self == .starting }
    }

    @Published var ollama: Status = .unknown
    @Published var n8n: Status = .unknown
    @Published var internet: Status = .unknown
    @Published var models: [String] = []
    @Published var ollamaVersion: String = ""
    @Published var n8nLog: [String] = []
    @Published var n8nStartedByApp = false
    @Published var pullProgress: Double?
    @Published var pullStatus = ""
    /// nil = belum dicek atau server Ollama bukan dari Ollama.app/app ini (env-nya tidak bisa dipastikan)
    @Published var ollamaCepat: Bool?
    /// workflow n8n di repo sudah di-import ulang di sesi app ini
    @Published var workflowSiap = false

    private var n8nProcess: Process?
    /// false selama restart_n8n.sh masih mematikan n8n lama (status /healthz belum boleh dipercaya).
    private var n8nRestartSiap = true
    private var ollamaProcess: Process?

    var modelReady: Bool { models.contains(Pref.defaultModel) }
    var readyToAnalyze: Bool { ollama == .running && modelReady && internet == .running }

    // MARK: Startup

    /// Dipanggil sekali saat app dibuka: semua layanan disiapkan otomatis supaya app langsung siap dipakai.
    /// Ollama dan n8n disiapkan bersamaan (tidak saling bergantung).
    func bootstrap() async {
        Self.pasangEnvOllama()
        await refreshAll()
        async let o: Void = siapkanOllama()
        async let n: Void = siapkanN8n()
        _ = await (o, n)
    }

    private func siapkanOllama() async {
        guard Pref.autoStartOllama else { await cekSetelanOllama(); return }
        if ollama != .running {
            await startOllama()
        } else {
            await cekSetelanOllama()
            if ollamaCepat == false { await restartOllama() }
        }
    }

    private func siapkanN8n() async {
        guard Pref.autoStartN8n else { return }
        // n8n kadang menggantung (dan proses lama tetap hidup setelah app ditutup), jadi tiap app dibuka
        // n8n milik proyek ini dimatikan lalu dinyalakan ulang lewat restart_n8n.sh.
        await startN8n(restart: true)
        // workflow di database n8n disamakan dengan file di repo (n8n execute memakai versi di database)
        do {
            try await N8nCrawler.ensureImported()
            workflowSiap = true
        } catch {
            appendLog("Import workflow gagal: \(error.localizedDescription)")
        }
    }

    func refreshAll() async {
        async let a: Void = checkOllama()
        async let b: Void = checkN8n()
        async let c: Void = checkInternet()
        _ = await (a, b, c)
        await cekSetelanOllama()
    }

    // MARK: Ollama

    func checkOllama(silent: Bool = false) async {
        if !silent { ollama = .checking }
        guard let url = try? Pref.ollamaEndpoint("/api/tags") else { ollama = .error("URL tidak valid"); return }
        var req = URLRequest(url: url)
        req.timeoutInterval = 3
        do {
            let (data, _) = try await URLSession.shared.data(for: req)
            let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
            models = ((json?["models"] as? [[String: Any]]) ?? []).compactMap { $0["name"] as? String }.sorted()
            ollama = .running
            if let vurl = try? Pref.ollamaEndpoint("/api/version"),
               let v = try? await URLSession.shared.data(from: vurl).0,
               let j = try? JSONSerialization.jsonObject(with: v) as? [String: Any] {
                ollamaVersion = j["version"] as? String ?? ""
            }
        } catch {
            if !silent || ollama == .running { ollama = .stopped }
        }
    }

    // MARK: Setelan cepat Ollama

    /// Hasil ukur di Mac ini (penilai 14B, 4 komentar paralel, 48 item): tanpa setelan ±1,9 dtk/item, dengan setelan ±1,3.
    nonisolated static let envCepat: [(String, String)] = [
        ("OLLAMA_NUM_PARALLEL", "4"), ("OLLAMA_FLASH_ATTENTION", "1"), ("OLLAMA_KV_CACHE_TYPE", "q8_0"),
    ]
    private nonisolated static let polaServerApp = "^/Applications/Ollama.app/Contents/Resources/ollama serve"

    /// Pasang env di sesi launchd pengguna, supaya Ollama.app yang dinyalakan sesudahnya ikut memakainya.
    nonisolated static func pasangEnvOllama() {
        for (k, v) in envCepat { _ = jalankan("/bin/launchctl", ["setenv", k, v]) }
    }

    private nonisolated static var ollamaAppJalan: Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: "com.electron.ollama").isEmpty
    }

    /// PID server `ollama serve` milik Ollama.app (atau yang dinyalakan app ini), nil kalau tidak ada.
    private func pidServerOllama() -> Int32? {
        if let p = ollamaProcess, p.isRunning { return p.processIdentifier }
        let out = Self.jalankan("/usr/bin/pgrep", ["-f", Self.polaServerApp]) ?? ""
        return out.split(whereSeparator: \.isNewline).first.flatMap { Int32($0) }
    }

    /// Cek apakah server Ollama yang sedang jalan memakai setelan cepat (dibaca dari env prosesnya).
    func cekSetelanOllama() async {
        guard ollama == .running, let pid = pidServerOllama() else { ollamaCepat = nil; return }
        let env = Self.jalankan("/bin/ps", ["eww", "-o", "command=", "-p", String(pid)]) ?? ""
        ollamaCepat = Self.envCepat.allSatisfy { env.contains("\($0.0)=\($0.1)") }
    }

    /// Matikan Ollama yang jalan tanpa setelan cepat, lalu nyalakan lagi (mewarisi env launchctl).
    func restartOllama() async {
        Self.pasangEnvOllama()
        ollama = .starting
        if let p = ollamaProcess, p.isRunning { p.terminate() }
        // Ollama.app harus ikut mati: kalau cuma servernya yang dimatikan, Ollama.app langsung menyalakan server
        // baru dengan env lamanya sendiri (terlihat 9 Des 2026). NSRunningApplication.terminate() diabaikan Ollama.app,
        // jadi pakai SIGTERM (sama dengan LaunchAgent com.sentimenlab.ollama-paralel), lalu SIGKILL kalau masih hidup.
        Self.jalankan("/usr/bin/pkill", ["-x", "Ollama"])
        for _ in 0..<20 where Self.ollamaAppJalan { try? await Task.sleep(for: .milliseconds(250)) }
        if Self.ollamaAppJalan { Self.jalankan("/usr/bin/pkill", ["-9", "-x", "Ollama"]) }
        Self.jalankan("/usr/bin/pkill", ["-f", Self.polaServerApp])
        for _ in 0..<20 where pidServerOllama() != nil { try? await Task.sleep(for: .milliseconds(250)) }
        if pidServerOllama() != nil { Self.jalankan("/usr/bin/pkill", ["-9", "-f", Self.polaServerApp]) }
        try? await Task.sleep(for: .seconds(1))
        await startOllama()
    }

    func startOllama() async {
        Self.pasangEnvOllama()
        ollama = .starting
        let appURL = URL(fileURLWithPath: "/Applications/Ollama.app")
        if FileManager.default.fileExists(atPath: appURL.path) {
            let cfg = NSWorkspace.OpenConfiguration()
            cfg.activates = false
            cfg.addsToRecentItems = false
            _ = try? await NSWorkspace.shared.openApplication(at: appURL, configuration: cfg)
        } else if let bin = Self.findExecutable("ollama") {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: bin)
            p.arguments = ["serve"]
            var env = ProcessInfo.processInfo.environment
            for (k, v) in Self.envCepat { env[k] = v }
            p.environment = env
            p.standardOutput = FileHandle.nullDevice
            p.standardError = FileHandle.nullDevice
            try? p.run()
            ollamaProcess = p
        } else {
            ollama = .error("Ollama tidak ditemukan")
            return
        }
        for _ in 0..<30 {
            try? await Task.sleep(for: .seconds(1))
            await checkOllama(silent: true)
            if ollama == .running { await cekSetelanOllama(); return }
        }
        ollama = .error("Ollama tidak merespons")
    }

    func pullModel(_ name: String) async {
        pullProgress = 0
        pullStatus = "Menyiapkan unduhan…"
        defer { pullProgress = nil }
        guard let pullURL = try? Pref.ollamaEndpoint("/api/pull") else { pullStatus = "Gagal: URL Ollama tidak valid"; return }
        var req = URLRequest(url: pullURL)
        req.httpMethod = "POST"
        req.httpBody = try? JSONSerialization.data(withJSONObject: ["name": name, "stream": true])
        req.timeoutInterval = 3600
        do {
            let (bytes, _) = try await URLSession.shared.bytes(for: req)
            for try await line in bytes.lines {
                guard let j = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any] else { continue }
                pullStatus = j["status"] as? String ?? pullStatus
                if let total = j["total"] as? Double, let done = j["completed"] as? Double, total > 0 { pullProgress = done / total }
            }
            pullStatus = "Selesai"
            await checkOllama()
        } catch {
            pullStatus = "Gagal: \(error.localizedDescription)"
        }
    }

    // MARK: n8n

    func checkN8n(silent: Bool = false) async {
        if !silent { n8n = .checking }
        var req = URLRequest(url: URL(string: "http://localhost:5678/healthz")!)
        req.timeoutInterval = 3
        if let (_, resp) = try? await URLSession.shared.data(for: req), (resp as? HTTPURLResponse)?.statusCode == 200 {
            n8n = .running
        } else if !silent || n8n == .running {
            n8n = n8nProcess?.isRunning == true ? .starting : .stopped
        }
    }

    /// restart: pakai restart_n8n.sh (matikan n8n lama proyek ini dulu); selain itu jalankan_n8n.sh start.
    func startN8n(restart: Bool = false) async {
        let restartScript = Pref.repoURL.appendingPathComponent("restart_n8n.sh")
        let pakaiRestart = restart && FileManager.default.isExecutableFile(atPath: restartScript.path)
        let script = pakaiRestart ? restartScript : Pref.repoURL.appendingPathComponent("jalankan_n8n.sh")
        guard FileManager.default.isExecutableFile(atPath: script.path) else {
            n8n = .error("jalankan_n8n.sh tidak ditemukan")
            appendLog("Script tidak ditemukan di \(script.path). Atur folder proyek di Pengaturan.")
            return
        }
        guard let n8nBin = Self.findExecutable("n8n") else {
            n8n = .error("n8n belum ter-install")
            appendLog("Perintah n8n tidak ditemukan. Install dengan: npm i -g n8n")
            return
        }
        n8n = .starting
        n8nRestartSiap = !pakaiRestart
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/bash")
        p.arguments = pakaiRestart ? [script.path] : [script.path, "start"]
        p.currentDirectoryURL = Pref.repoURL
        var env = ProcessInfo.processInfo.environment
        let binDir = (n8nBin as NSString).deletingLastPathComponent
        env["PATH"] = "\(binDir):/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        p.environment = env
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe
        pipe.fileHandleForReading.readabilityHandler = { [weak self] h in
            let data = h.availableData
            guard !data.isEmpty else { h.readabilityHandler = nil; return }
            let chunk = String(decoding: data, as: UTF8.self)
            Task { @MainActor in
                for line in chunk.split(whereSeparator: \.isNewline) { self?.appendLog(String(line)) }
            }
        }
        p.terminationHandler = { [weak self] proc in
            Task { @MainActor in
                self?.appendLog("n8n berhenti (kode \(proc.terminationStatus))")
                self?.n8nProcess = nil
                self?.n8nStartedByApp = false
                await self?.checkN8n()
            }
        }
        do {
            try p.run()
            n8nProcess = p
            n8nStartedByApp = true
            appendLog("Menjalankan \(script.lastPathComponent) …")
        } catch {
            n8n = .error("Gagal menjalankan n8n")
            appendLog(error.localizedDescription)
            return
        }
        for _ in 0..<90 {
            try? await Task.sleep(for: .seconds(1))
            if n8nProcess == nil { break }
            // saat restart, n8n lama masih bisa menjawab /healthz sebelum dimatikan; tunggu sampai n8n baru mulai
            guard n8nRestartSiap else { continue }
            await checkN8n(silent: true)
            if n8n == .running { return }
        }
        if n8nProcess == nil { await checkN8n(silent: true) }
        if n8n != .running { n8n = .error("n8n tidak merespons") }
    }

    func stopN8n() {
        n8nProcess?.terminate()
    }

    /// Buka editor n8n. Editor dibuka lewat http://localhost, jadi n8n harus jalan dengan
    /// N8N_SECURE_COOKIE=false (diset di jalankan_n8n.sh); kalau tidak, browser (terutama Safari) memblokir login.
    func openN8nEditor() {
        Task {
            await checkN8n(silent: true)
            if n8n != .running {
                await startN8n(restart: true)   // n8n yang menggantung masih memegang port 5678
            } else if await n8nSecureCookieAktif() {
                if n8nStartedByApp {
                    appendLog("n8n masih memakai secure cookie, menyalakan ulang dengan N8N_SECURE_COOKIE=false …")
                    await restartN8n()
                } else {
                    appendLog("n8n yang sedang jalan bukan dari app dan memakai secure cookie, jadi editor bisa terblokir. "
                              + "Matikan n8n itu, lalu tekan Buka Editor n8n lagi supaya app menyalakannya dengan N8N_SECURE_COOKIE=false.")
                }
            }
            if n8n == .running { NSWorkspace.shared.open(URL(string: "http://localhost:5678")!) }
        }
    }

    /// true jika n8n yang sedang jalan memakai cookie secure (dibaca dari /rest/settings milik n8n).
    private func n8nSecureCookieAktif() async -> Bool {
        var req = URLRequest(url: URL(string: "http://localhost:5678/rest/settings")!)
        req.timeoutInterval = 3
        guard let (data, _) = try? await URLSession.shared.data(for: req),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return false }
        let settings = (json["data"] as? [String: Any]) ?? json
        return ((settings["authCookie"] as? [String: Any])?["secure"] as? Bool) ?? false
    }

    /// Matikan n8n yang dijalankan app, tunggu sampai benar-benar berhenti, lalu nyalakan lagi.
    private func restartN8n() async {
        n8nProcess?.terminate()
        for _ in 0..<40 where n8nProcess != nil {
            try? await Task.sleep(for: .seconds(1))
        }
        await startN8n()
    }

    private func appendLog(_ line: String) {
        if line.hasPrefix("[restart] Menyalakan n8n") { n8nRestartSiap = true }
        n8nLog.append(line)
        if n8nLog.count > 400 { n8nLog.removeFirst(n8nLog.count - 400) }
    }

    // MARK: Internet

    func checkInternet() async {
        internet = .checking
        var req = URLRequest(url: URL(string: "https://hn.algolia.com/api/v1/search?query=test&hitsPerPage=1")!)
        req.timeoutInterval = 6
        if let (_, resp) = try? await URLSession.shared.data(for: req), (resp as? HTTPURLResponse)?.statusCode == 200 {
            internet = .running
        } else {
            internet = .error("Tidak bisa menjangkau sumber data")
        }
    }

    // MARK: Shutdown

    func shutdown() {
        // n8n membaca/menulis log lewat pipe ke app. Kalau app sudah keluar sementara n8n masih shutdown,
        // n8n menggantung di CPU 100% sambil tetap memegang port 5678 (terlihat 9 Des 2026). Jadi tunggu
        // maks 3 detik sampai n8n berhenti selagi app masih hidup, lalu paksa (SIGKILL).
        if let p = n8nProcess, p.isRunning {
            let pid = p.processIdentifier
            p.terminate()
            let batas = Date().addingTimeInterval(3)
            while p.isRunning, Date() < batas { usleep(100_000) }
            if p.isRunning { kill(pid, SIGKILL) }
        }
        ollamaProcess?.terminate()
    }

    // MARK: Util

    /// Jalankan perintah singkat dan kembalikan stdout (nil kalau gagal dijalankan).
    @discardableResult
    nonisolated static func jalankan(_ bin: String, _ args: [String]) -> String? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: bin)
        p.arguments = args
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return nil }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return String(decoding: data, as: UTF8.self)
    }

    nonisolated static func findExecutable(_ name: String) -> String? {
        let fm = FileManager.default
        var dirs = ["/opt/homebrew/bin", "/usr/local/bin", "/usr/bin"]
        let nvm = fm.homeDirectoryForCurrentUser.appendingPathComponent(".nvm/versions/node")
        if let versions = try? fm.contentsOfDirectory(atPath: nvm.path) {
            dirs = versions.sorted(by: >).map { nvm.appendingPathComponent($0).appendingPathComponent("bin").path } + dirs
        }
        return dirs.map { "\($0)/\(name)" }.first { fm.isExecutableFile(atPath: $0) }
    }
}
