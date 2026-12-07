import SwiftUI

// MARK: - State percakapan

@MainActor
final class ChatModel: ObservableObject {
    enum Role { case user, assistant }

    enum Kind {
        case text(String)
        case thinking(String)
        case plan(Plan)
        case progress
        case result(UUID)
        case error(String)
    }

    struct Message: Identifiable {
        let id = UUID()
        let role: Role
        var kind: Kind
    }

    enum Phase { case idle, planning, confirming, running, answering, done }

    @Published var messages: [Message] = []
    @Published var phase: Phase = .idle
    @Published var plan: Plan?
    @Published var activeRunID: UUID?
    private var turns: [String] = []

    var busy: Bool { phase == .planning || phase == .answering }

    var placeholder: String {
        switch phase {
        case .idle: "Tulis masalah yang mau kamu cari tahu…"
        case .planning, .answering: "Sebentar, Sentimen Lab lagi mikir…"
        case .confirming: "Ketik koreksi kalau rencananya kurang pas, mis. “fokus ke harga aja”"
        case .running: "Analisis sedang berjalan…"
        case .done: "Tanya apa saja soal hasil ini, mis. “keluhan utama soal harga apa?”"
        }
    }

    func reset() {
        messages = []
        phase = .idle
        plan = nil
        activeRunID = nil
        turns = []
    }

    func send(_ raw: String, app: AppModel) async {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !busy else { return }
        messages.append(Message(role: .user, kind: .text(text)))

        switch phase {
        case .running:
            messages.append(Message(role: .assistant, kind: .text("Analisis masih berjalan. Tunggu sampai selesai ya, nanti kamu bisa tanya soal hasilnya.")))
        case .done:
            await answer(text, app: app)
        case .idle, .confirming, .planning, .answering:
            await makePlan(text, app: app)
        }
    }

    private func makePlan(_ text: String, app: AppModel) async {
        guard app.services.ollama == .running else {
            messages.append(Message(role: .assistant, kind: .error("Ollama belum menyala. Nyalakan dulu dari Beranda.")))
            return
        }
        turns.append(text)
        phase = .planning
        let thinking = Message(role: .assistant, kind: .thinking(plan == nil ? "Memahami maksud kamu…" : "Menyesuaikan rencana…"))
        messages.append(thinking)
        do {
            let p = try await Planner.plan(conversation: turns, previous: plan?.config, model: Pref.defaultModel)
            plan = p
            replace(thinking.id, with: .plan(p))
            phase = .confirming
        } catch {
            replace(thinking.id, with: .error("Gagal menyusun rencana: \(error.localizedDescription)"))
            phase = plan == nil ? .idle : .confirming
        }
    }

    /// Ganti skala data (Demo/Lengkap) dari kartu rencana tanpa memanggil LLM lagi.
    func setSkala(lengkap: Bool) {
        guard var p = plan, phase == .confirming, p.config.isLengkap != lengkap else { return }
        p.config.setSkala(lengkap: lengkap)
        plan = p
        if let i = messages.lastIndex(where: { if case .plan = $0.kind { return true } else { return false } }) {
            messages[i].kind = .plan(p)
        }
    }

    func confirm(app: AppModel) {
        guard let p = plan, phase == .confirming else { return }
        guard !app.runner.isRunning else {
            messages.append(Message(role: .assistant, kind: .error("Masih ada analisis lain yang berjalan.")))
            return
        }
        messages.append(Message(role: .user, kind: .text("Ya, jalankan.")))
        phase = .running
        messages.append(Message(role: .assistant, kind: .progress))
        app.runner.start(config: p.config, store: app.store, question: turns.joined(separator: " — "))
    }

    func runFinished(_ id: UUID?) {
        guard phase == .running else { return }
        if let id {
            activeRunID = id
            messages.append(Message(role: .assistant, kind: .result(id)))
            phase = .done
        } else {
            messages.append(Message(role: .assistant, kind: .error("Analisis selesai tanpa hasil (tidak ada data relevan atau dibatalkan). Coba ubah kata kunci.")))
            phase = .confirming
        }
    }

    private func answer(_ q: String, app: AppModel) async {
        guard let id = activeRunID, let run = app.store.runs.first(where: { $0.id == id }) else { return }
        phase = .answering
        let thinking = Message(role: .assistant, kind: .thinking("Mencari jawaban dari data hasil…"))
        messages.append(thinking)
        do {
            let a = try await Answerer.answer(question: q, run: run)
            replace(thinking.id, with: .text(a))
        } catch {
            replace(thinking.id, with: .error("Gagal menjawab: \(error.localizedDescription)"))
        }
        phase = .done
    }

    private func replace(_ id: UUID, with kind: Kind) {
        if let i = messages.firstIndex(where: { $0.id == id }) { messages[i].kind = kind }
    }
}

// MARK: - Tampilan chat

struct ChatView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var chat: ChatModel
    @EnvironmentObject private var runner: PipelineRunner
    @EnvironmentObject private var services: ServiceManager
    @EnvironmentObject private var trends: TrendService
    @State private var input = ""
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 16) {
                        if chat.messages.isEmpty { welcome }
                        ForEach(chat.messages) { m in
                            MessageRow(message: m).id(m.id)
                        }
                        Color.clear.frame(height: 1).id("bottom")
                    }
                    .padding(24)
                    .frame(maxWidth: 980)
                    .frame(maxWidth: .infinity)
                }
                .onChange(of: chat.messages.count) { _, _ in
                    withAnimation(.snappy) { proxy.scrollTo("bottom", anchor: .bottom) }
                }
            }
            Divider()
            inputBar
        }
        .navigationTitle("Tanya")
        .toolbar {
            ToolbarItem {
                Button { chat.reset(); input = "" } label: { Label("Percakapan baru", systemImage: "square.and.pencil") }
                    .help("Mulai topik baru")
                    .disabled(chat.phase == .running)
            }
        }
        .onAppear { focused = true }
        .task(id: services.ollama) {
            if services.ollama == .running { await trends.refresh() }
        }
    }

    private var welcome: some View {
        VStack(spacing: 18) {
            Image(systemName: "bubble.left.and.text.bubble.right.fill")
                .font(.system(size: 44)).foregroundStyle(Brand.gradient)
                .padding(.top, 40)
            Text("Mau cari tahu opini publik soal apa?").font(.system(size: 26, weight: .bold, design: .rounded))
            Text("Tulis pertanyaanmu. Sentimen Lab akan memahami maksudmu, menunjukkan rencananya untuk kamu setujui, lalu mencari komentar dari YouTube, Hacker News, Bluesky, Mastodon & berita, dan menyimpulkan sisi positif, netral, dan negatifnya.")
                .multilineTextAlignment(.center).foregroundStyle(.secondary).frame(maxWidth: 620)
            trendingSection.frame(maxWidth: 720)
            if services.ollama != .running {
                Label("Ollama belum menyala: \(services.ollama.label)", systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange).font(.callout)
            }
        }
    }

    // MARK: Topik yang sedang tren

    private var shown: [TrendSuggestion] { trends.suggestions.isEmpty ? TrendService.fallback : trends.suggestions }
    private var isLive: Bool { !trends.suggestions.isEmpty }

    private var trendingSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: isLive ? "chart.line.uptrend.xyaxis" : "text.bubble").foregroundStyle(Brand.indigo)
                Text(isLive ? "Lagi ramai dibahas" : "Contoh pertanyaan").font(.headline)
                if let t = trends.updatedAt, isLive {
                    Text("diperbarui \(t.formatted(date: .omitted, time: .shortened)) · Google Trends & Google News")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if trends.loading {
                    HStack(spacing: 6) { ProgressView().controlSize(.small); Text("Mengambil topik tren…").font(.caption).foregroundStyle(.secondary) }
                } else {
                    Button { Task { await trends.refresh(force: true) } } label: { Label("Perbarui", systemImage: "arrow.clockwise") }
                        .buttonStyle(.link).font(.callout)
                        .disabled(services.ollama != .running)
                        .help("Ambil ulang topik yang sedang tren")
                }
            }
            if trends.failed && !isLive {
                Text("Topik tren belum bisa diambil (cek internet/Ollama). Sementara pakai contoh.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                ForEach(shown) { s in
                    Button {
                        input = ""
                        Task { await chat.send(s.pertanyaan, app: model) }
                    } label: {
                        HStack(alignment: .top) {
                            VStack(alignment: .leading, spacing: 5) {
                                Text(s.pertanyaan).multilineTextAlignment(.leading).foregroundStyle(.primary)
                                if isLive, !s.judul.isEmpty {
                                    Text("\(s.sumber): \(s.judul)")
                                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                        .help(s.judul)
                                }
                            }
                            Spacer()
                            Image(systemName: "arrow.up.right").foregroundStyle(Brand.indigo)
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, minHeight: 58, alignment: .topLeading)
                        .background(RoundedRectangle(cornerRadius: 12).fill(Brand.card))
                        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.primary.opacity(0.08)))
                        .redacted(reason: trends.loading && !isLive ? .placeholder : [])
                    }
                    .buttonStyle(.plain)
                    .disabled(services.ollama != .running || chat.busy)
                }
            }
            .animation(.snappy, value: trends.suggestions)
        }
    }

    private var inputBar: some View {
        HStack(alignment: .bottom, spacing: 10) {
            TextField(chat.placeholder, text: $input, axis: .vertical)
                .textFieldStyle(.plain)
                .lineLimit(1...5)
                .focused($focused)
                .padding(.horizontal, 14).padding(.vertical, 10)
                .background(RoundedRectangle(cornerRadius: 14).fill(Color(nsColor: .textBackgroundColor)))
                .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(focused ? Brand.indigo.opacity(0.6) : Color.primary.opacity(0.12)))
                .onSubmit(submit)
                .disabled(chat.busy || chat.phase == .running)
            Button(action: submit) {
                Image(systemName: chat.busy ? "ellipsis" : "arrow.up")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 36, height: 36)
                    .background(Circle().fill(canSend ? AnyShapeStyle(Brand.gradient) : AnyShapeStyle(Color.gray.opacity(0.35))))
            }
            .buttonStyle(.plain)
            .disabled(!canSend)
            .keyboardShortcut(.return, modifiers: .command)
        }
        .padding(.horizontal, 24).padding(.vertical, 14)
        .frame(maxWidth: 980)
        .frame(maxWidth: .infinity)
        .background(.bar)
    }

    private var canSend: Bool {
        !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !chat.busy && chat.phase != .running
    }

    private func submit() {
        guard canSend else { return }
        let t = input
        input = ""
        Task { await chat.send(t, app: model) }
    }
}

// MARK: - Baris pesan

struct MessageRow: View {
    let message: ChatModel.Message

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            if message.role == .user { Spacer(minLength: 120) }
            if message.role == .assistant {
                Image(systemName: "waveform.badge.magnifyingglass")
                    .font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                    .frame(width: 30, height: 30).background(Circle().fill(Brand.gradient))
            }
            content
            if message.role == .assistant { Spacer(minLength: 40) }
        }
        .transition(.opacity.combined(with: .move(edge: .bottom)))
    }

    @ViewBuilder private var content: some View {
        switch message.kind {
        case let .text(t):
            Text(.init(t))
                .textSelection(.enabled)
                .padding(.horizontal, 14).padding(.vertical, 10)
                .foregroundStyle(message.role == .user ? Color.white : Color.primary)
                .background(RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(message.role == .user ? AnyShapeStyle(Brand.gradient) : AnyShapeStyle(Brand.card)))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(message.role == .user ? .clear : Color.primary.opacity(0.07)))
        case let .thinking(t):
            HStack(spacing: 8) { ProgressView().controlSize(.small); Text(t).foregroundStyle(.secondary) }
                .padding(.horizontal, 14).padding(.vertical, 10)
                .background(RoundedRectangle(cornerRadius: 16).fill(Brand.card))
        case let .error(t):
            Label(t, systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
                .padding(.horizontal, 14).padding(.vertical, 10)
                .background(RoundedRectangle(cornerRadius: 16).fill(Color.orange.opacity(0.1)))
        case let .plan(p):
            PlanCard(plan: p)
        case .progress:
            ProgressCard()
        case let .result(id):
            ResultCard(runID: id)
        }
    }
}

// MARK: - Kartu rencana (konfirmasi)

struct PlanCard: View {
    let plan: Plan
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var chat: ChatModel

    private var isCurrent: Bool { chat.plan?.config == plan.config && chat.phase == .confirming }

    var body: some View {
        let c = plan.config
        VStack(alignment: .leading, spacing: 14) {
            Text(plan.pemahaman).font(.title3.weight(.semibold)).fixedSize(horizontal: false, vertical: true)
            Grid(alignment: .topLeading, horizontalSpacing: 14, verticalSpacing: 10) {
                GridRow {
                    label("Topik"); Text(c.topik).font(.callout.weight(.medium))
                }
                GridRow {
                    label("Sudut pandang"); Text(c.perspektif).font(.callout)
                }
                GridRow {
                    label("Aspek"); FlowLayout { ForEach(c.aspek, id: \.self) { Pill(text: $0, tint: Brand.violet) } }
                }
                GridRow {
                    label("Kata kunci"); FlowLayout {
                        ForEach(c.keywordsID, id: \.self) { Pill(text: $0, tint: .teal) }
                        ForEach(c.keywordsEN, id: \.self) { Pill(text: $0, tint: Brand.indigo) }
                    }
                }
                GridRow {
                    label("Sumber"); FlowLayout {
                        ForEach(c.sumberAktif, id: \.self) { s in Pill(text: s, symbol: SourceKind.symbol(for: s), tint: SourceKind.color(for: s)) }
                    }
                }
                GridRow {
                    label("Jumlah data")
                    VStack(alignment: .leading, spacing: 6) {
                        Picker("Jumlah data", selection: Binding(get: { c.isLengkap }, set: { chat.setSkala(lengkap: $0) })) {
                            Text("Demo (ratusan)").tag(false)
                            Text("Lengkap (ribuan)").tag(true)
                        }
                        .pickerStyle(.segmented).labelsHidden().frame(maxWidth: 320).disabled(!isCurrent)
                        Text(c.isLengkap
                             ? "Sampai 1.000 komentar unik per sumber. Biarkan Mac menyala, app mencegah Mac tidur selama proses."
                             : "Sampai 100 komentar unik per sumber, cocok untuk demo.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                GridRow {
                    label("Rentang"); Text("Sejak \(c.sejak.formatted(.dateTime.month(.wide).year())) · perkiraan ± \(c.estimasiItem) item, ± \(Dates.durasi(c.estimasiDetik))")
                        .font(.callout)
                }
            }
            if isCurrent {
                HStack(spacing: 10) {
                    Button { chat.confirm(app: model) } label: {
                        Label("Ya, betul. Jalankan", systemImage: "play.fill").padding(.horizontal, 4)
                    }
                    .buttonStyle(.borderedProminent).tint(Brand.indigo).controlSize(.large)
                    Button {
                        model.draft = plan.config
                        model.route = .new
                    } label: { Label("Ubah detail…", systemImage: "slider.horizontal.3") }
                        .controlSize(.large)
                    Spacer()
                }
                Text("Kurang pas? Ketik koreksinya di bawah, mis. “fokus ke harga aja” atau “tambah sudut pandang pemerintah”.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Brand.card))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(isCurrent ? Brand.indigo.opacity(0.5) : Color.primary.opacity(0.07), lineWidth: isCurrent ? 1.5 : 1))
        .opacity(isCurrent || chat.phase != .confirming ? 1 : 0.6)
    }

    private func label(_ t: String) -> some View {
        Text(t).font(.caption.weight(.semibold)).foregroundStyle(.secondary).frame(width: 96, alignment: .leading)
    }
}

// MARK: - Kartu progres

struct ProgressCard: View {
    @EnvironmentObject private var runner: PipelineRunner
    @EnvironmentObject private var model: AppModel

    var body: some View {
        let current = runner.steps.first { $0.state == .running }
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                if runner.isRunning { ProgressView().controlSize(.small) } else { Image(systemName: "checkmark.circle.fill").foregroundStyle(.green) }
                Text(runner.isRunning ? (current?.id.rawValue ?? "Menyiapkan…") : "Proses selesai").font(.headline)
                Spacer()
                Button("Detail proses") { model.route = .progress }.buttonStyle(.link)
            }
            if let d = current?.detail, !d.isEmpty { Text(d).font(.callout).foregroundStyle(.secondary).lineLimit(2) }
            HStack(spacing: 6) {
                ForEach(runner.steps) { s in
                    Capsule().fill(color(s.state)).frame(height: 5).help(s.id.rawValue)
                }
            }
            if runner.total > 0 {
                ProgressView(value: runner.fraction) {
                    Text("Klasifikasi \(runner.done)/\(runner.total) · \(runner.analyzed.count) relevan" + (runner.eta.map { " · sisa ± \(Dates.durasi($0))" } ?? ""))
                        .font(.caption.monospacedDigit())
                }
                .tint(Brand.indigo)
                let kom = runner.analyzed.filter { $0.kategori == .komentar }
                if !kom.isEmpty { RatioBar(items: kom, height: 14, showLegend: true) }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 16).fill(Brand.card))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Color.primary.opacity(0.07)))
    }

    private func color(_ s: PipelineRunner.StepState) -> Color {
        switch s {
        case .done: .green
        case .running: Brand.indigo
        case .failed: .red
        case .skipped: Color.primary.opacity(0.12)
        case .pending: Color.primary.opacity(0.08)
        }
    }
}

// MARK: - Kartu hasil

struct ResultCard: View {
    let runID: UUID
    @EnvironmentObject private var store: RunStore
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var chat: ChatModel

    var body: some View {
        if let run = store.runs.first(where: { $0.id == runID }) {
            let base = run.komentar.isEmpty ? run.items : run.komentar
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("Hasil: \(run.judul)").font(.headline)
                    Spacer()
                    Text("\(base.totalBobot) komentar · \(Set(base.map(\.source)).count) sumber").font(.caption).foregroundStyle(.secondary)
                }
                RatioBar(items: base, height: 34)
                if let s = run.ringkasan, !s.kesimpulanUmum.isEmpty {
                    Text(s.kesimpulanUmum).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                }
                HStack(alignment: .top, spacing: 10) {
                    ForEach(Sentimen.allCases) { s in
                        SentimentBox(sentimen: s, items: base, summary: run.ringkasan?.of(s), compact: true)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 10) {
                    Button { model.route = .run(run.id) } label: { Label("Buka hasil lengkap", systemImage: "chart.pie.fill") }
                        .buttonStyle(.borderedProminent).tint(Brand.indigo)
                    Button { chat.reset() } label: { Label("Topik baru", systemImage: "square.and.pencil") }
                    Spacer()
                    Text("Tanya lanjut di kolom bawah").font(.caption).foregroundStyle(.secondary)
                }
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 16).fill(Brand.card))
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Color.primary.opacity(0.07)))
        }
    }
}
