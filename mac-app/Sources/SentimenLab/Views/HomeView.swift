import SwiftUI

struct HomeView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var services: ServiceManager
    @EnvironmentObject private var store: RunStore
    @EnvironmentObject private var runner: PipelineRunner
    @State private var showLog = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                hero
                SectionTitle(title: "Status layanan", subtitle: "dinyalakan otomatis saat app dibuka", symbol: "server.rack")
                HStack(alignment: .top, spacing: 14) {
                    ollamaCard
                    n8nCard
                    internetCard
                }
                pipelineExplainer
                recentRuns
            }
            .padding(24)
            .frame(maxWidth: 1200, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle("Beranda")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { Task { await services.refreshAll() } } label: { Label("Periksa ulang", systemImage: "arrow.clockwise") }
                    .help("Periksa ulang status layanan (Shift+Cmd+R)")
            }
        }
        .sheet(isPresented: $showLog) { N8nLogSheet() }
    }

    // MARK: Hero

    private var hero: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                GlassIcon(symbol: "waveform.badge.magnifyingglass", size: 56, tint: .accentColor)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Sentimen Lab").font(.system(size: 30, weight: .bold))
                    Text("Crawl opini publik lewat API resmi, lalu simpulkan sisi positif, netral, dan negatifnya dengan LLM lokal. Semua berjalan di Mac ini.")
                        .font(.title3).foregroundStyle(.secondary).frame(maxWidth: 680, alignment: .leading)
                }
            }
            HStack(spacing: 6) {
                ForEach(["YouTube", "Hacker News", "Google News", "Bluesky", "Mastodon"], id: \.self) { SourceChip(source: $0) }
            }
            HStack(spacing: 10) {
                Button { model.route = .chat } label: {
                    Label("Tanya lewat chat", systemImage: "bubble.left.and.text.bubble.right")
                }
                .buttonStyle(.glassProminent)
                Button { model.route = .new } label: { Label("Analisis lanjutan", systemImage: "slider.horizontal.3") }
                    .buttonStyle(.glass)
                Button { model.draft = presetRAM(); model.route = .new } label: { Label("Preset: Krisis RAM", systemImage: "memorychip") }
                    .buttonStyle(.glass)
                Button { model.importTaskDataset() } label: { Label("Buka dataset tugas (n8n)", systemImage: "tray.and.arrow.down") }
                    .buttonStyle(.glass)
            }
            .controlSize(.large)
        }
        .padding(.vertical, 8)
    }

    private func presetRAM() -> RunConfig {
        var c = RunConfig.krisisRAM
        c.model = Pref.defaultModel
        return c
    }

    // MARK: Kartu layanan

    private var ollamaCard: some View {
        ServiceCard(title: "Ollama", symbol: "brain.head.profile", status: services.ollama,
                    lines: [
                        services.ollamaVersion.isEmpty ? nil : "Versi \(services.ollamaVersion)",
                        services.ollama == .running ? "\(services.models.count) model terpasang" : nil,
                        services.ollamaCepat.map { $0 ? "Setelan cepat aktif: 4 paralel, flash attention, KV q8_0"
                                                      : "Setelan cepat belum aktif (restart Ollama)" },
                    ].compactMap { $0 }) {
            if services.ollama == .running {
                HStack(spacing: 6) {
                    Image(systemName: services.modelReady ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(services.modelReady ? Color.accentColor : .orange)
                    Text(Pref.defaultModel).font(.callout.monospaced())
                    Text(services.modelReady ? "siap" : "belum diunduh").font(.caption).foregroundStyle(.secondary)
                }
                if !services.modelReady {
                    if let p = services.pullProgress {
                        ProgressView(value: p) { Text(services.pullStatus).font(.caption) }
                    } else {
                        Button("Unduh \(Pref.defaultModel)") { Task { await services.pullModel(Pref.defaultModel) } }
                    }
                }
                if services.ollamaCepat == false {
                    Button("Restart Ollama dengan setelan cepat") { Task { await services.restartOllama() } }
                }
            } else {
                Button("Nyalakan Ollama") { Task { await services.startOllama() } }
                    .disabled(services.ollama.isBusy)
            }
        }
    }

    private var n8nCard: some View {
        ServiceCard(title: "n8n", symbol: "point.3.connected.trianglepath.dotted", status: services.n8n,
                    lines: [services.n8n == .running ? "localhost:5678 · mesin crawling Sentimen Lab" : "Mesin crawling Sentimen Lab",
                            services.n8nStartedByApp ? "Dinyalakan oleh Sentimen Lab" : nil,
                            services.workflowSiap ? "Workflow crawler & tugas di-import ulang dari repo" : nil].compactMap { $0 }) {
            HStack {
                if services.n8n == .running {
                    Button("Buka editor") { services.openN8nEditor() }
                } else {
                    Button("Nyalakan n8n") { Task { await services.startN8n(restart: true) } }
                        .disabled(services.n8n.isBusy)
                }
                if !services.n8nLog.isEmpty { Button("Log") { showLog = true } }
            }
        }
    }

    private var internetCard: some View {
        ServiceCard(title: "Sumber data", symbol: "globe", status: services.internet,
                    lines: [ApiKeys.youtubeKey == nil ? "YouTube: API key belum diisi" : "YouTube Data API: siap"]) {
            HStack(spacing: 8) {
                ForEach(["YouTube", "Hacker News", "Google News", "Bluesky", "Mastodon"], id: \.self) { src in
                    SourceLogo(source: src, size: 16)
                        .help(src)
                }
            }
            if ApiKeys.youtubeKey == nil {
                SettingsLink { Text("Isi API key YouTube…") }
            }
        }
    }

    // MARK: Penjelasan alur

    private var pipelineExplainer: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(title: "Cara kerja", subtitle: "metode sama dengan workflow n8n tugas", symbol: "flowchart")
            HStack(spacing: 0) {
                step("magnifyingglass", "Crawl", "YouTube, HN, Bluesky, Mastodon, berita lewat API/RSS resmi")
                arrow
                step("line.3.horizontal.decrease.circle", "Filter", "dedup & kata kunci relevan di judul")
                arrow
                step("brain", "LLM lokal", "Ollama qwen2.5:14b, output JSON, temperature 0")
                arrow
                step("square.on.square", "Data inti", "komentar mirip digabung, sumber jenuh dilewati")
                arrow
                step("text.badge.star", "Kesimpulan", "rasio % + alasan positif, netral, negatif")
            }
            .card()
        }
    }

    private var arrow: some View {
        Image(systemName: "chevron.right").foregroundStyle(.tertiary).padding(.horizontal, 4)
    }

    private func step(_ symbol: String, _ title: String, _ desc: String) -> some View {
        VStack(spacing: 6) {
            GlassIcon(symbol: symbol, size: 44)
            Text(title).font(.callout.weight(.semibold))
            Text(desc).font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center).lineLimit(3)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: Riwayat

    /// "8 tersimpan · total 1.234.567 token · 0,1234 kWh" (token & energi hanya dari run yang tercatat)
    private var ringkasRiwayat: String {
        let tercatat = store.runs.compactMap(\.pemakaian)
        var s = "\(store.runs.count) tersimpan"
        guard !tercatat.isEmpty else { return s }
        s += " · total \(tercatat.reduce(0) { $0 + $1.totalToken.total }.ribuan) token"
        let e = tercatat.compactMap(\.energiSistemMJ).reduce(0, +)
        if e > 0 { s += String(format: " · %.3f kWh", RunUsage.kWh(e)) }
        return s + " (\(tercatat.count) run tercatat)"
    }

    @ViewBuilder private var recentRuns: some View {
        SectionTitle(title: "Analisis terakhir", subtitle: store.runs.isEmpty ? nil : ringkasRiwayat, symbol: "clock.arrow.circlepath")
        if store.runs.isEmpty {
            ContentUnavailableView {
                Label("Belum ada analisis", systemImage: "chart.bar.xaxis")
            } description: {
                Text("Mulai analisis baru, atau buka dataset tugas hasil workflow n8n untuk melihat dashboard-nya.")
            } actions: {
                Button("Buka dataset tugas") { model.importTaskDataset() }
            }
            .card()
        } else {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 260), spacing: 14)], spacing: 14) {
                ForEach(store.runs.prefix(6)) { r in RunCard(run: r).onTapGesture { model.route = .run(r.id) } }
            }
        }
    }
}

struct ServiceCard<Actions: View>: View {
    let title: String
    let symbol: String
    let status: ServiceManager.Status
    var lines: [String] = []
    @ViewBuilder var actions: Actions

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                GlassIcon(symbol: symbol, size: 34)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.headline)
                    HStack(spacing: 6) {
                        StatusDot(status: status)
                        Text(status.label).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                Spacer()
                if status.isBusy { ProgressView().controlSize(.small) }
            }
            ForEach(lines, id: \.self) { Text($0).font(.caption).foregroundStyle(.secondary) }
            Spacer(minLength: 0)
            actions.controlSize(.small).buttonStyle(.glass)
        }
        .frame(maxWidth: .infinity, minHeight: 150, alignment: .topLeading)
        .card()
    }
}

struct RunCard: View {
    let run: RunRecord
    @State private var hover = false

    var body: some View {
        let base = run.komentar.isEmpty ? run.items : run.komentar
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(run.judul).font(.headline).lineLimit(1)
                Spacer()
                Pill(text: run.status.rawValue, tint: run.status == .dibatalkan ? .orange : .secondary)
            }
            Text("ID \(run.kode) · \(run.dibuat.formatted(.dateTime.day().month().year().hour().minute()))")
                .font(.caption).foregroundStyle(.secondary)
            SentimentStrip(items: base, height: 8)
            HStack(spacing: 12) {
                ForEach(Sentimen.allCases) { s in
                    HStack(spacing: 4) {
                        Circle().fill(s.color).frame(width: 7, height: 7)
                        Text("\(Int((base.share(s) * 100).rounded()))%").font(.caption.monospacedDigit())
                    }
                }
                Spacer()
                Text("\(run.items.count) item").font(.caption).foregroundStyle(.secondary)
            }
        }
        .card()
        .textSelection(.disabled)   // kartu bisa diklik untuk membuka hasil
        .scaleEffect(hover ? 1.015 : 1)
        .animation(.snappy(duration: 0.2), value: hover)
        .onHover { hover = $0 }
        .contentShape(Rectangle())
    }
}

struct N8nLogSheet: View {
    @EnvironmentObject private var services: ServiceManager
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Log n8n").font(.headline)
                Spacer()
                Button("Tutup") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            ScrollView {
                Text(services.n8nLog.joined(separator: "\n"))
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(8)
            .background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .textBackgroundColor)))
        }
        .padding(18)
        .frame(width: 720, height: 460)
    }
}
