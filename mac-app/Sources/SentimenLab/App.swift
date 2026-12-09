import AppKit
import SwiftUI

@main
struct SentimenLabApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var model = AppModel.shared

    var body: some Scene {
        WindowGroup("Sentimen Lab", id: "main") {
            ContentView()
                .environmentObject(model)
                .environmentObject(model.services)
                .environmentObject(model.runner)
                .environmentObject(model.store)
                .environmentObject(model.chat)
                .environmentObject(model.trends)
                .frame(minWidth: 1080, minHeight: 700)
                .task { await model.bootstrap() }
        }
        .windowToolbarStyle(.unified)
        .defaultSize(width: 1360, height: 860)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Tanya (Chat)") { model.route = .chat }
                    .keyboardShortcut("n")
                Button("Analisis Lanjutan") { model.route = .new }
                    .keyboardShortcut("n", modifiers: [.command, .shift])
                Button("Impor Dataset Tugas (n8n)") { model.importTaskDataset() }
                    .keyboardShortcut("i", modifiers: [.command, .shift])
            }
            CommandMenu("Analisis") {
                Button("Mulai Crawl & Analisis") { model.startAnalysis() }
                    .keyboardShortcut(.return, modifiers: .command)
                    .disabled(model.runner.isRunning)
                Button("Batalkan Analisis") { model.runner.cancel() }
                    .keyboardShortcut(".", modifiers: .command)
                Divider()
                Button("Lihat Proses Berjalan") { model.route = .progress }
            }
            CommandMenu("Layanan") {
                Button("Periksa Ulang Status") { Task { await model.services.refreshAll() } }
                    .keyboardShortcut("r", modifiers: [.command, .shift])
                Button("Buka Editor n8n") { model.services.openN8nEditor() }
            }
        }

        Settings {
            SettingsView()
                .environmentObject(model)
                .environmentObject(model.services)
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationWillTerminate(_ notification: Notification) {
        MainActor.assumeIsolated { AppModel.shared.services.shutdown() }
    }
}

@MainActor
final class AppModel: ObservableObject {
    static let shared = AppModel()

    enum Route: Hashable {
        case chat, home, new, progress
        case run(UUID)
    }

    @Published var route: Route? = .chat
    @Published var draft: RunConfig { didSet { saveDraft() } }
    @Published var banner: String?

    let services = ServiceManager()
    let runner = PipelineRunner()
    let store = RunStore()
    let chat = ChatModel()
    let trends = TrendService()
    private var booted = false

    init() {
        Pref.registerDefaults()
        if let data = UserDefaults.standard.data(forKey: "draftConfig"),
           let saved = try? JSONDecoder().decode(RunConfig.self, from: data) {
            draft = saved
        } else {
            var d = RunConfig.krisisRAM
            d.model = Pref.defaultModel
            draft = d
        }
    }

    private func saveDraft() {
        if let data = try? JSONEncoder().encode(draft) { UserDefaults.standard.set(data, forKey: "draftConfig") }
    }

    func bootstrap() async {
        guard !booted else { return }
        booted = true
        await services.bootstrap()
        // Dibuka dengan argumen --mulai-preset-ram: langsung jalankan analisis preset Krisis RAM, sama persis dengan
        // klik "Preset: Krisis RAM" lalu "Mulai" (hasilnya masuk riwayat seperti run biasa). Untuk run otomatis/terjadwal.
        if ProcessInfo.processInfo.arguments.contains("--mulai-preset-ram") {
            var c = RunConfig.krisisRAM
            c.model = Pref.defaultModel
            draft = c
            startAnalysis()
        }
    }

    func startAnalysis() {
        runner.start(config: draft, store: store)
        route = .progress
    }

    func importTaskDataset() {
        do {
            let r = try store.importDataset(repo: Pref.repoURL)
            route = .run(r.id)
        } catch {
            flash("Gagal impor: \(error.localizedDescription)")
        }
    }

    func flash(_ text: String) {
        banner = text
        Task {
            try? await Task.sleep(for: .seconds(4))
            if banner == text { banner = nil }
        }
    }
}
