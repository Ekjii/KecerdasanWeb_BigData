import SwiftUI

struct NewAnalysisView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var services: ServiceManager
    @EnvironmentObject private var runner: PipelineRunner
    @State private var suggesting = false
    @State private var suggestError: String?
    @State private var showPrompt = false
    @State private var showPanduan = false

    private var c: Binding<RunConfig> { $model.draft }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header
                HStack(alignment: .top, spacing: 18) {
                    VStack(spacing: 18) {
                        topicCard
                        keywordCard
                        analysisCard
                    }
                    .frame(maxWidth: .infinity)
                    VStack(spacing: 18) {
                        sourcesCard
                        summaryCard
                    }
                    .frame(width: 360)
                }
            }
            .padding(24)
            .frame(maxWidth: 1240)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle("Analisis lanjutan")
        .toolbar {
            ToolbarItem {
                Menu {
                    Button("Krisis RAM & Memory (dataset tugas)") { applyPreset(.krisisRAM) }
                    Button("Kosong") { applyPreset(.kosong) }
                } label: { Label("Preset", systemImage: "square.stack.3d.up") }
                    .help("Isi formulir dari preset")
            }
        }
        .sheet(isPresented: $showPrompt) { PromptSheet(prompt: model.draft.systemPrompt()) }
    }

    private func applyPreset(_ p: RunConfig) {
        var x = p
        x.model = Pref.defaultModel
        withAnimation { model.draft = x }
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .center, spacing: 14) {
            Image(systemName: "plus.magnifyingglass").font(.title).foregroundStyle(.white)
                .frame(width: 52, height: 52).background(RoundedRectangle(cornerRadius: 14).fill(Brand.gradient))
            VStack(alignment: .leading, spacing: 3) {
                Text("Analisis lanjutan").font(.title2.bold())
                Text("Atur sendiri topik, kata kunci, aspek & sumber. Cara cepat: pakai menu Tanya (chat).")
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
    }

    // MARK: Topik

    private var topicCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(title: "Topik", symbol: "text.magnifyingglass")
            TextField("Contoh: Kenaikan harga BBM, Kebijakan PPN 12%, Mobil listrik…", text: c.topik)
                .textFieldStyle(.roundedBorder).font(.title3)
            TextField("Konteks singkat topik (membantu LLM memahami topik)", text: c.konteks, axis: .vertical)
                .textFieldStyle(.roundedBorder).lineLimit(2...3)
            HStack(spacing: 10) {
                Button {
                    Task { await suggest() }
                } label: {
                    if suggesting {
                        HStack(spacing: 6) { ProgressView().controlSize(.small); Text("AI sedang menyusun…") }
                    } else {
                        Label("Sarankan kata kunci & aspek dengan AI", systemImage: "lightbulb")
                    }
                }
                .buttonStyle(.borderedProminent).tint(Brand.violet)
                .disabled(suggesting || model.draft.topik.trimmingCharacters(in: .whitespaces).isEmpty || services.ollama != .running)
                if let suggestError { Text(suggestError).font(.caption).foregroundStyle(.red).lineLimit(2) }
                Spacer()
            }
            Text("AI (Ollama lokal) mengisi konteks, kata kunci EN/ID, kata filter, dan 4 aspek. Hasilnya tetap bisa kamu edit.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .card()
    }

    private func suggest() async {
        suggesting = true
        suggestError = nil
        defer { suggesting = false }
        do {
            let s = try await Suggester.suggest(topic: model.draft.topik, model: model.draft.model, baseURL: Pref.ollamaURL)
            withAnimation(.snappy) {
                if !s.konteks.isEmpty { model.draft.konteks = s.konteks }
                if !s.perspektif.isEmpty { model.draft.perspektif = s.perspektif }
                if !s.keywordsEN.isEmpty { model.draft.keywordsEN = s.keywordsEN }
                if !s.keywordsID.isEmpty { model.draft.keywordsID = s.keywordsID }
                if !s.filter.isEmpty { model.draft.filterTerms = s.filter }
                if s.aspek.count >= 2 { model.draft.aspek = Array(s.aspek.prefix(6)) }
                model.draft.panduan = RunConfig.panduanUmum
            }
            model.flash("Saran AI diterapkan. Cek & sesuaikan sebelum mulai.")
        } catch {
            suggestError = error.localizedDescription
        }
    }

    // MARK: Kata kunci

    private var keywordCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            SectionTitle(title: "Kata kunci pencarian", symbol: "key")
            ChipEditor(title: "Bahasa Inggris", hint: "Dipakai untuk Hacker News & Google News (EN).", values: c.keywordsEN)
            ChipEditor(title: "Bahasa Indonesia", hint: "Dipakai untuk Google News (ID) & YouTube.", tint: .teal, values: c.keywordsID)
            ChipEditor(title: "Filter relevansi judul",
                       hint: "Judul harus mengandung salah satu kata ini (toleran bentuk jamak/angka, mis. ddr juga cocok dengan ddr5). Kosongkan = tanpa filter.",
                       tint: .orange, values: c.filterTerms)
        }
        .card()
    }

    // MARK: Analisis

    private var analysisCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionTitle(title: "Analisis LLM", symbol: "brain")
            ChipEditor(title: "Aspek", hint: "LLM wajib memilih salah satu aspek ini untuk tiap teks (ideal 3–6).", tint: Brand.violet, values: c.aspek)
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Sudut pandang penilaian").font(.subheadline.weight(.medium))
                    TextField("mis. konsumen, warga, pengguna", text: c.perspektif).textFieldStyle(.roundedBorder)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("Model Ollama").font(.subheadline.weight(.medium))
                    Picker("", selection: c.model) {
                        // model spesialis tidak ditampilkan: app memakainya otomatis saat klasifikasi Krisis RAM
                        ForEach(Array(Set(services.models + [model.draft.model])).filter { !Classifier.spesialisKrisisRAM.contains($0) }.sorted(),
                                id: \.self) { Text($0).tag($0) }
                    }
                    .labelsHidden()
                }
                .frame(width: 200)
            }
            DisclosureGroup(isExpanded: $showPanduan) {
                TextEditor(text: c.panduan)
                    .font(.system(.callout, design: .monospaced))
                    .frame(minHeight: 90)
                    .scrollContentBackground(.hidden)
                    .padding(6)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .textBackgroundColor)))
            } label: {
                Text("Panduan sentimen (bagian dari prompt)").font(.subheadline.weight(.medium))
            }
            HStack {
                Button { showPrompt = true } label: { Label("Lihat prompt lengkap", systemImage: "doc.text.magnifyingglass") }
                    .buttonStyle(.link)
                Spacer()
                Text("format: JSON · temperature 0 · num_ctx 4096").font(.caption.monospaced()).foregroundStyle(.secondary)
            }
        }
        .card()
    }

    // MARK: Sumber

    private var sourcesCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(title: "Sumber data", symbol: "antenna.radiowaves.left.and.right")
            Picker("Jumlah data", selection: Binding(get: { model.draft.isLengkap }, set: { model.draft.setSkala(lengkap: $0) })) {
                Text("Demo (ratusan)").tag(false)
                Text("Lengkap (ribuan)").tag(true)
            }
            .pickerStyle(.segmented)
            sourceToggle("Hacker News · Komentar", "bubble.left.and.text.bubble.right.fill", Color(hex: 0xFF6600), c.pakaiHNComments,
                         note: "komentar asli dari diskusi berita") {
                Stepper("Story: \(model.draft.commentStories)", value: c.commentStories, in: 1...60)
                Stepper("Komentar / story: \(model.draft.commentsPerStory)", value: c.commentsPerStory, in: 1...60)
            }
            sourceToggle("YouTube · Komentar", "play.rectangle.fill", Color(hex: 0xE5352B), c.pakaiYouTube,
                         note: ApiKeys.youtubeKey == nil ? "butuh API key YouTube (Pengaturan)" : "YouTube Data API v3") {
                Stepper("Video / kata kunci: \(model.draft.ytVideosPerQuery)", value: c.ytVideosPerQuery, in: 1...20)
                Stepper("Komentar / video: \(model.draft.ytCommentsPerVideo)", value: c.ytCommentsPerVideo, in: 5...500, step: 5)
                if ApiKeys.youtubeKey == nil { SettingsLink { Text("Isi API key…") }.font(.caption) }
            }
            sourceToggle("Bluesky · Postingan", "cloud.fill", Color(hex: 0x1185FE),
                         Binding(get: { model.draft.bluesky }, set: { model.draft.pakaiBluesky = $0 }),
                         note: "API publik resmi, EN & ID") { EmptyView() }
            sourceToggle("Mastodon · Postingan", "bubble.left.and.bubble.right.fill", Color(hex: 0x6364FF),
                         Binding(get: { model.draft.mastodon }, set: { model.draft.pakaiMastodon = $0 }),
                         note: "hashtag di mastodon.social") { EmptyView() }
            sourceToggle("Reddit · Komentar", "r.circle.fill", Color(hex: 0xFF4500),
                         Binding(get: { model.draft.reddit }, set: { model.draft.pakaiReddit = $0 }),
                         note: ApiKeys.redditReady ? "Reddit Data API (via n8n)" : "menunggu persetujuan Reddit for Researchers, dilewati") { EmptyView() }
            Stepper("Batas komentar unik per sumber: \(model.draft.batas)",
                    value: Binding(get: { model.draft.batas }, set: { model.draft.batasPerSumber = $0 }), in: 20...2000, step: 10)
                .font(.caption).controlSize(.small)
            Text("Komentar yang isinya mirip digabung (dihitung “+N serupa”). Sumber berhenti lebih awal kalau sudah jenuh.")
                .font(.caption2).foregroundStyle(.secondary)
            Divider()
            Text("Berita (acuan, tanpa komentar)").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            sourceToggle("Hacker News · Stories", "flame.fill", Color(hex: 0xFF6600), c.pakaiHNStories, note: "judul story + engagement") {
                Stepper("Maks story: \(model.draft.maxStories)", value: c.maxStories, in: 5...100, step: 5)
            }
            sourceToggle("Google News · English", "newspaper.fill", Color(hex: 0x1A73E8), c.pakaiGNEN, note: "RSS resmi, judul berita") {
                Stepper("Berita: \(model.draft.newsPerLang)", value: c.newsPerLang, in: 5...60, step: 5)
            }
            sourceToggle("Google News · Indonesia", "newspaper.fill", Color(hex: 0x1A73E8), c.pakaiGNID, note: "RSS resmi, judul berita") {
                Stepper("Berita: \(model.draft.newsPerLang)", value: c.newsPerLang, in: 5...60, step: 5)
            }
            Divider()
            DatePicker("Data sejak", selection: c.sejak, in: ...Date.now, displayedComponents: .date)
        }
        .card()
    }

    private func sourceToggle<Extra: View>(_ title: String, _ symbol: String, _ color: Color, _ on: Binding<Bool>,
                                           note: String, @ViewBuilder extra: () -> Extra) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Toggle(isOn: on.animation(.snappy)) {
                HStack(spacing: 8) {
                    Image(systemName: symbol).foregroundStyle(color).frame(width: 18)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(title).font(.callout.weight(.medium))
                        Text(note).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            .toggleStyle(.switch).controlSize(.small)
            if on.wrappedValue {
                VStack(alignment: .leading, spacing: 4) { extra() }
                    .font(.caption).controlSize(.small).padding(.leading, 26)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }

    // MARK: Ringkasan & tombol mulai

    private var blockers: [String] {
        var b: [String] = []
        let d = model.draft
        if d.topik.trimmingCharacters(in: .whitespaces).isEmpty { b.append("Isi topik") }
        if d.keywordsEN.isEmpty && d.keywordsID.isEmpty { b.append("Tambah minimal 1 kata kunci") }
        if d.aspek.count < 2 { b.append("Tambah minimal 2 aspek") }
        if d.sumberAktif.isEmpty { b.append("Pilih minimal 1 sumber") }
        if services.ollama != .running { b.append("Ollama belum menyala") }
        else if !services.models.contains(d.model) { b.append("Model \(d.model) belum terpasang") }
        if services.internet != .running { b.append("Sumber data tidak terjangkau") }
        if runner.isRunning { b.append("Masih ada analisis yang berjalan") }
        return b
    }

    private var summaryCard: some View {
        let d = model.draft
        let est = d.estimasiItem
        return VStack(alignment: .leading, spacing: 12) {
            SectionTitle(title: "Ringkasan", symbol: "list.bullet.clipboard")
            LabeledContent("Sumber", value: d.sumberAktif.isEmpty ? "–" : d.sumberAktif.joined(separator: ", "))
            LabeledContent("Kata kunci", value: "\(d.keywordsEN.count) EN · \(d.keywordsID.count) ID")
            LabeledContent("Aspek", value: d.aspek.joined(separator: ", "))
            LabeledContent("Perkiraan item", value: "± \(est)")
            LabeledContent("Perkiraan waktu", value: "± \(Dates.durasi(model.draft.estimasiDetik))")
            Divider()
            if blockers.isEmpty {
                Label("Siap dijalankan", systemImage: "checkmark.circle.fill").foregroundStyle(.green).font(.callout)
            } else {
                ForEach(blockers, id: \.self) { Label($0, systemImage: "exclamationmark.circle").foregroundStyle(.orange).font(.callout) }
            }
            Button {
                model.startAnalysis()
            } label: {
                Label("Mulai crawl & analisis", systemImage: "play.fill").frame(maxWidth: .infinity).padding(.vertical, 4)
            }
            .buttonStyle(.borderedProminent).tint(Brand.indigo).controlSize(.large)
            .keyboardShortcut(.return, modifiers: .command)
            .disabled(!blockers.isEmpty)
            Text("Cmd+Enter untuk mulai. Proses bisa dibatalkan kapan saja; hasil parsial tetap disimpan.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .font(.callout)
        .card()
    }
}

struct PromptSheet: View {
    let prompt: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Prompt sistem untuk Ollama").font(.headline)
                Spacer()
                Button("Salin") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(prompt, forType: .string)
                }
                Button("Tutup") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            ScrollView {
                Text(prompt).font(.system(.callout, design: .monospaced)).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .textBackgroundColor)))
            Text("Pesan pengguna per item: “Sumber: … / Judul berita/video: … / Komentar: …” (maks 1.200 karakter).")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(18)
        .frame(width: 720, height: 440)
    }
}
