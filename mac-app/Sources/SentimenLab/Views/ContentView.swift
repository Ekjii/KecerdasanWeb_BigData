import AppKit
import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var store: RunStore
    @EnvironmentObject private var runner: PipelineRunner
    @EnvironmentObject private var chat: ChatModel

    var body: some View {
        NavigationSplitView {
            Sidebar()
                .navigationSplitViewColumnWidth(min: 230, ideal: 260, max: 320)
        } detail: {
            ZStack(alignment: .top) {
                detail
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .textSelection(.enabled)   // semua teks konten bisa diblok & disalin
                if let banner = model.banner {
                    Text(banner)
                        .font(.callout.weight(.medium))
                        .padding(.horizontal, 16).padding(.vertical, 10)
                        .glassEffect(.regular, in: Capsule())
                        .padding(.top, 10)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
            .animation(.snappy, value: model.banner)
        }
        .onChange(of: runner.isRunning) { _, running in
            if !running { chat.runFinished(runner.finishedRunID) }
        }
    }

    @ViewBuilder private var detail: some View {
        switch model.route ?? .chat {
        case .chat: ChatView()
        case .home: HomeView()
        case .new: NewAnalysisView()
        case .progress: ProgressRunView()
        case let .run(id):
            if let run = store.runs.first(where: { $0.id == id }) {
                ResultsView(run: run).id(run.id)
            } else {
                ContentUnavailableView("Analisis tidak ditemukan", systemImage: "questionmark.folder",
                                       description: Text("Mungkin sudah dihapus dari riwayat."))
            }
        }
    }
}

// MARK: - Sidebar

struct Sidebar: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var store: RunStore
    @EnvironmentObject private var runner: PipelineRunner
    @EnvironmentObject private var services: ServiceManager
    @State private var renaming: RunRecord?
    @State private var newName = ""

    var body: some View {
        List(selection: $model.route) {
            Section("Ruang kerja") {
                Label("Tanya (chat)", systemImage: "bubble.left.and.text.bubble.right").tag(AppModel.Route.chat)
                Label("Beranda & status", systemImage: "house").tag(AppModel.Route.home)
                Label("Analisis lanjutan", systemImage: "slider.horizontal.3").tag(AppModel.Route.new)
                if runner.hasSession {
                    HStack {
                        Label(runner.isRunning ? "Sedang berjalan" : "Proses terakhir",
                              systemImage: runner.isRunning ? "waveform.path.ecg" : "checkmark.circle")
                        Spacer()
                        if runner.isRunning {
                            ProgressView(value: runner.fraction).progressViewStyle(.circular).controlSize(.mini)
                        }
                    }
                    .tag(AppModel.Route.progress)
                }
            }

            Section("Riwayat analisis") {
                if store.runs.isEmpty {
                    Text("Belum ada. Mulai analisis baru atau impor dataset tugas.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                ForEach(store.runs) { r in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Image(systemName: r.status == .impor ? "tray.and.arrow.down" : "chart.bar.doc.horizontal")
                                .foregroundStyle(.secondary)
                            Text(r.judul).lineLimit(1)
                        }
                        HStack(spacing: 6) {
                            Text("\(r.kode) · \(r.komentar.count) komentar · \(r.berita.count) berita")
                            Spacer()
                            Text(r.dibuat, format: .dateTime.day().month(.abbreviated))
                        }
                        .font(.caption2).foregroundStyle(.secondary)
                        SentimentStrip(items: r.komentar.isEmpty ? r.items : r.komentar, height: 4)
                        if let p = Optional((r.komentar.isEmpty ? r.items : r.komentar).persenBulat()) {
                            HStack(spacing: 8) {
                                ForEach(Sentimen.allCases) { s in
                                    HStack(spacing: 3) {
                                        SentimentSquare(sentimen: s, size: 8)
                                        Text("\(p[s] ?? 0)%")
                                    }
                                }
                            }
                            .font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 3)
                    .tag(AppModel.Route.run(r.id))
                    .contextMenu {
                        Button("Salin ID (\(r.kode))") {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(r.kode, forType: .string)
                        }
                        Button("Salin judul") {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(r.judul, forType: .string)
                        }
                        Button("Ganti nama…") { newName = r.judul; renaming = r }
                        Button("Hapus", role: .destructive) {
                            if model.route == .run(r.id) { model.route = .home }
                            store.delete(r.id)
                        }
                    }
                }
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .bottom) { serviceFooter }
        .alert("Ganti nama analisis", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Nama", text: $newName)
            Button("Simpan") { if let r = renaming { store.rename(r.id, to: newName) }; renaming = nil }
            Button("Batal", role: .cancel) { renaming = nil }
        }
    }

    private var serviceFooter: some View {
        VStack(alignment: .leading, spacing: 6) {
            footerRow("Ollama", services.ollama, detail: services.modelReady ? Pref.defaultModel : "model belum ada")
            footerRow("n8n", services.n8n, detail: services.n8n == .running ? "localhost:5678" : nil)
            footerRow("Internet", services.internet, detail: nil)
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .padding(.horizontal, 10).padding(.bottom, 10)
        .contentShape(Rectangle())
        .onTapGesture { model.route = .home }
        .help("Klik untuk melihat status layanan")
    }

    private func footerRow(_ name: String, _ s: ServiceManager.Status, detail: String?) -> some View {
        HStack(spacing: 8) {
            StatusDot(status: s)
            Text(name).font(.caption.weight(.medium))
            Spacer()
            Text(detail ?? s.label).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
        }
    }
}
