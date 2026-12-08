import AppKit
import Charts
import SwiftUI

struct ResultsView: View {
    let run: RunRecord
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var store: RunStore

    enum Tab: String, CaseIterable, Identifiable {
        case kesimpulan = "Kesimpulan", ringkasan = "Grafik", komentar = "Data komentar", berita = "Berita acuan", metode = "Metode"
        var id: String { rawValue }
        var symbol: String {
            switch self {
            case .kesimpulan: "text.badge.star"
            case .ringkasan: "chart.pie"
            case .komentar: "text.bubble"
            case .berita: "newspaper"
            case .metode: "gearshape.2"
            }
        }
    }

    @State private var tab: Tab = .kesimpulan
    @State private var sentFilter: Set<Sentimen> = []
    @State private var confirmDelete = false

    var body: some View {
        VStack(spacing: 0) {
            header
                .padding(.horizontal, 24).padding(.top, 12).padding(.bottom, 10)
            Divider()
            Group {
                switch tab {
                case .kesimpulan:
                    ConclusionTab(run: run) { s in
                        sentFilter = s.map { [$0] } ?? []
                        withAnimation { tab = .komentar }
                    }
                case .ringkasan:
                    SummaryTab(run: run) { s in
                        sentFilter = s.map { [$0] } ?? []
                        withAnimation { tab = .komentar }
                    }
                case .komentar:
                    ItemsTable(rows: run.komentarBernomor, mode: .komentar, sentFilter: $sentFilter, aspekList: run.config.aspek)
                case .berita:
                    ItemsTable(rows: run.beritaBernomor, mode: .berita, sentFilter: $sentFilter, aspekList: run.config.aspek)
                case .metode:
                    MethodTab(run: run)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .navigationTitle(run.judul)
        .navigationSubtitle(subtitle)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Picker("Tampilan", selection: $tab) {
                    ForEach(Tab.allCases) { t in Label(t.rawValue, systemImage: t.symbol).tag(t) }
                }
                .pickerStyle(.segmented)
                .labelStyle(.titleOnly)
                .frame(width: 560)
            }
            ToolbarItemGroup(placement: .primaryAction) {
                Button {
                    var cfg = run.config
                    cfg.model = Pref.defaultModel
                    model.draft = cfg
                    model.route = .new
                    model.flash("Konfigurasi “\(run.judul)” dimuat ke formulir")
                } label: { Label("Ulangi analisis", systemImage: "arrow.counterclockwise") }
                    .help("Muat konfigurasi analisis ini ke formulir untuk dijalankan ulang / diubah")
                Button { exportCSV() } label: { Label("Ekspor CSV", systemImage: "square.and.arrow.up") }
                    .help("Ekspor komentar & berita ke CSV (skema sama dengan workflow n8n)")
            }
            ToolbarSpacer(.fixed, placement: .primaryAction)
            ToolbarItem(placement: .primaryAction) {
                Button(role: .destructive) { confirmDelete = true } label: { Label("Hapus", systemImage: "trash") }
                    .help("Hapus dari riwayat")
            }
        }
        .confirmationDialog("Hapus “\(run.judul)” dari riwayat?", isPresented: $confirmDelete) {
            Button("Hapus", role: .destructive) { model.route = .home; store.delete(run.id) }
        } message: { Text("File CSV yang sudah diekspor tidak ikut terhapus.") }
    }

    private var subtitle: String {
        var parts = ["ID \(run.kode)", run.dibuat.formatted(.dateTime.day().month(.wide).year().hour().minute())]
        if run.durasi > 0 { parts.append(Dates.durasi(run.durasi)) }
        parts.append(run.stats.modelKlasifikasi ?? run.config.model)
        return parts.joined(separator: " · ")
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 8) {
            ForEach(run.stats.perSumber.sorted(by: { $0.value > $1.value }), id: \.key) { k, v in
                SourceChip(source: k, count: v)
            }
            Spacer()
            if let m = run.stats.mesin {
                Pill(text: m == "n8n" ? "Crawling via n8n" : "Crawler bawaan", symbol: m == "n8n" ? "point.3.connected.trianglepath.dotted" : "gearshape")
            }
            Pill(text: run.status.rawValue, tint: run.status == .dibatalkan ? .orange : .secondary)
        }
    }

    private func exportCSV() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Ekspor ke sini"
        panel.message = "Pilih folder tujuan. Dibuat 2 file: …_komentar.csv & …_berita.csv"
        panel.directoryURL = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
        guard panel.runModal() == .OK, let dir = panel.url else { return }
        do {
            let files = try store.exportCSV(run, to: dir)
            NSWorkspace.shared.activateFileViewerSelecting(files)
            model.flash("2 file CSV diekspor ke \(dir.lastPathComponent)")
        } catch {
            model.flash("Gagal ekspor: \(error.localizedDescription)")
        }
    }
}

// MARK: - Tab Ringkasan

struct SummaryTab: View {
    let run: RunRecord
    let openComments: (Sentimen?) -> Void

    private var base: [AnalyzedItem] { run.komentar.isEmpty ? run.items : run.komentar }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                kpis
                if run.komentar.isEmpty {
                    Label("Analisis ini tidak punya komentar asli. Chart di bawah memakai data berita.", systemImage: "info.circle")
                        .font(.callout).foregroundStyle(.secondary)
                }
                HStack(alignment: .top, spacing: 18) {
                    DonutCard(items: base, open: openComments).frame(width: 380)
                    GroupBars(title: "Sentimen per source", symbol: "square.stack.3d.up",
                              items: base, key: \.source, order: nil, logos: true)
                }
                HStack(alignment: .top, spacing: 18) {
                    GroupBars(title: "Sentimen per aspek", symbol: "tag", items: base, key: \.aspek, order: run.config.aspek)
                    TrendCard(items: base)
                }
                HStack(alignment: .top, spacing: 18) {
                    topEngagement
                    if !run.berita.isEmpty { newsCompare.frame(width: 380) }
                }
            }
            .padding(24)
            .frame(maxWidth: 1300)
            .frame(maxWidth: .infinity)
        }
    }

    private var kpis: some View {
        HStack(spacing: 14) {
            StatCard(title: run.komentar.isEmpty ? "Total item" : "Komentar asli", value: "\(base.count)",
                     caption: "dari \(Set(base.map(\.source)).count) source · \(run.berita.count) berita acuan", symbol: "text.bubble.fill")
            ForEach(Sentimen.allCases) { s in
                StatCard(title: s.rawValue, value: "\(Int((base.share(s) * 100).rounded()))%",
                         caption: "\(base.count(s)) item", symbol: s.symbol, tint: s == .netral ? .secondary : s.color)
            }
            StatCard(title: "Aspek dominan", value: base.dominantAspek ?? "–",
                     caption: base.dominantAspek.map { a in "\(base.filter { $0.aspek == a }.count) item" }, symbol: "tag.fill")
        }
    }

    private var topEngagement: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(title: "Paling ramai dibicarakan", subtitle: "engagement tertinggi", symbol: "flame")
            ForEach(base.sorted { $0.engagement > $1.engagement }.prefix(5)) { item in
                HStack(alignment: .top, spacing: 10) {
                    VStack(spacing: 0) {
                        Text("\(item.engagement)").font(.headline.monospacedDigit())
                        Text("engage").font(.caption2).foregroundStyle(.secondary)
                    }
                    .frame(width: 58)
                    ItemRow(item: item, lines: 3)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    private var newsCompare: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(title: "Komentar vs berita", symbol: "arrow.left.arrow.right")
            Text("Apakah nada komentar publik sejalan dengan nada judul berita?")
                .font(.caption).foregroundStyle(.secondary)
            Chart {
                ForEach(Sentimen.allCases) { s in
                    BarMark(x: .value("Persen", run.komentar.share(s) * 100), y: .value("Jenis", "Komentar"))
                        .foregroundStyle(by: .value("Sentimen", s.rawValue))
                    BarMark(x: .value("Persen", run.berita.share(s) * 100), y: .value("Jenis", "Berita"))
                        .foregroundStyle(by: .value("Sentimen", s.rawValue))
                }
            }
            .chartForegroundStyleScale(domain: Sentimen.allCases.map(\.rawValue), range: Sentimen.allCases.map(\.color))
            .chartXAxis { AxisMarks(values: [0, 25, 50, 75, 100]) { v in AxisGridLine(); AxisValueLabel { Text("\(v.as(Int.self) ?? 0)%") } } }
            .chartLegend(position: .bottom)
            .frame(height: 130)
            let dk = run.komentar.share(.negatif) - run.berita.share(.negatif)
            Label(dk >= 0 ? "Komentar \(Int((dk * 100).rounded())) poin lebih negatif dari berita"
                          : "Komentar \(Int((-dk * 100).rounded())) poin lebih positif dari berita",
                  systemImage: dk >= 0 ? "arrow.down.right" : "arrow.up.right")
                .font(.callout.weight(.medium))
                .foregroundStyle(dk >= 0 ? Sentimen.negatif.color : Sentimen.positif.color)
        }
        .card()
    }
}

// MARK: Donut interaktif

struct DonutCard: View {
    let items: [AnalyzedItem]
    let open: (Sentimen?) -> Void
    @State private var angle: Int?
    @State private var hovered: Sentimen?

    private var data: [(s: Sentimen, n: Int)] { Sentimen.allCases.map { ($0, items.count($0)) } }

    private var selected: Sentimen? {
        guard let angle else { return hovered }
        var acc = 0
        for d in data { acc += d.n; if angle < acc { return d.s } }
        return nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(title: "Distribusi sentimen", symbol: "chart.pie.fill")
            Chart(data, id: \.s) { d in
                SectorMark(angle: .value("Jumlah", d.n), innerRadius: .ratio(0.62), angularInset: 2)
                    .cornerRadius(5)
                    .foregroundStyle(d.s.color)
                    .opacity(selected == nil || selected == d.s ? 1 : 0.3)
            }
            .chartAngleSelection(value: $angle)
            .chartBackground { proxy in
                GeometryReader { geo in
                    if let anchor = proxy.plotFrame {
                        let frame = geo[anchor]
                        VStack(spacing: 2) {
                            let s = selected
                            Text(s.map { "\(Int((items.share($0) * 100).rounded()))%" } ?? "\(items.count)")
                                .font(.system(size: 30, weight: .bold, design: .rounded)).monospacedDigit()
                                .contentTransition(.numericText())
                            Text(s.map { "\($0.rawValue) · \(items.count($0))" } ?? "total item")
                                .font(.callout).foregroundStyle(.secondary)
                        }
                        .position(x: frame.midX, y: frame.midY)
                        .animation(.snappy, value: selected)
                    }
                }
            }
            .frame(height: 230)
            VStack(spacing: 6) {
                ForEach(data, id: \.s) { d in
                    Button { open(d.s) } label: {
                        HStack {
                            RoundedRectangle(cornerRadius: 3).fill(d.s.color).frame(width: 12, height: 12)
                            Text(d.s.rawValue)
                            Spacer()
                            Text("\(d.n)").monospacedDigit()
                            Text("\(Int((items.share(d.s) * 100).rounded()))%").monospacedDigit().foregroundStyle(.secondary).frame(width: 40, alignment: .trailing)
                            Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.tertiary)
                        }
                        .padding(.horizontal, 8).padding(.vertical, 5)
                        .background(RoundedRectangle(cornerRadius: 7).fill(hovered == d.s ? d.s.color.opacity(0.1) : .clear))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .textSelection(.disabled)
                    .onHover { hovered = $0 ? d.s : (hovered == d.s ? nil : hovered) }
                    .help("Lihat komentar \(d.s.rawValue.lowercased())")
                }
            }
            .font(.callout)
        }
        .card()
    }
}

// MARK: Bar bertumpuk per kelompok

struct GroupBars: View {
    let title: String
    let symbol: String
    let items: [AnalyzedItem]
    let key: KeyPath<AnalyzedItem, String>
    let order: [String]?
    var logos = false
    @State private var showPercent = false

    private struct Row: Identifiable { let group: String; let s: Sentimen; let n: Int; let pct: Double; var id: String { group + s.rawValue } }

    private var groups: [String] {
        let present = Set(items.map { $0[keyPath: key] })
        if let order { return order.filter(present.contains) + present.subtracting(order).sorted() }
        return present.sorted { a, b in items.filter { $0[keyPath: key] == a }.count > items.filter { $0[keyPath: key] == b }.count }
    }

    private var rows: [Row] {
        groups.flatMap { g -> [Row] in
            let sub = items.filter { $0[keyPath: key] == g }
            return Sentimen.allCases.map { Row(group: g, s: $0, n: sub.count($0), pct: sub.share($0) * 100) }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                SectionTitle(title: title, symbol: symbol)
                Picker("", selection: $showPercent) { Text("Jumlah").tag(false); Text("%").tag(true) }
                    .pickerStyle(.segmented).labelsHidden().frame(width: 120)
            }
            Chart(rows) { r in
                BarMark(x: .value(showPercent ? "Persen" : "Jumlah", showPercent ? r.pct : Double(r.n)), y: .value("Kelompok", r.group))
                    .foregroundStyle(by: .value("Sentimen", r.s.rawValue))
                    .annotation(position: .overlay) {
                        if (showPercent ? r.pct >= 9 : r.n >= 3) {
                            Text(showPercent ? "\(Int(r.pct.rounded()))%" : "\(r.n)")
                                .font(.caption2.bold()).foregroundStyle(r.s == .netral ? Color.black.opacity(0.7) : .white)
                        }
                    }
            }
            .chartForegroundStyleScale(domain: Sentimen.allCases.map(\.rawValue), range: Sentimen.allCases.map(\.color))
            .chartLegend(position: .top, alignment: .trailing)
            .chartYAxis {
                AxisMarks { v in
                    AxisValueLabel {
                        if let g = v.as(String.self) {
                            HStack(spacing: 5) {
                                if logos { SourceLogo(source: g, size: 13) }
                                Text(g)
                            }
                            .font(.callout)
                        }
                    }
                }
            }
            .frame(height: max(150, CGFloat(groups.count) * 46 + 40))
            .animation(.snappy, value: showPercent)
        }
        .frame(maxWidth: .infinity)
        .card()
    }
}

// MARK: Tren bulanan dengan hover

struct TrendCard: View {
    let items: [AnalyzedItem]
    @State private var hover: Date?

    private struct Point: Identifiable { let month: Date; let s: Sentimen; let n: Int; var id: String { "\(month)\(s.rawValue)" } }

    private static let cal: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }()

    private var points: [Point] {
        let months = Set(items.map(\.bulan)).compactMap { Dates.ym.date(from: $0) }.sorted()
        return months.flatMap { m in
            let key = Dates.ym.string(from: m)
            let sub = items.filter { $0.bulan == key }
            return Sentimen.allCases.map { Point(month: m, s: $0, n: sub.count($0)) }
        }
    }

    private var snapped: Date? {
        guard let hover else { return nil }
        let comps = Self.cal.dateComponents([.year, .month], from: hover.addingTimeInterval(15 * 86400))
        let d = Self.cal.date(from: comps)
        return points.contains { $0.month == d } ? d : nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(title: "Tren per bulan", subtitle: "arahkan kursor untuk detail", symbol: "chart.xyaxis.line")
            Chart {
                ForEach(points) { p in
                    LineMark(x: .value("Bulan", p.month, unit: .month), y: .value("Jumlah", p.n))
                        .foregroundStyle(by: .value("Sentimen", p.s.rawValue))
                        .interpolationMethod(.monotone)
                        .lineStyle(StrokeStyle(lineWidth: 2))
                    PointMark(x: .value("Bulan", p.month, unit: .month), y: .value("Jumlah", p.n))
                        .foregroundStyle(by: .value("Sentimen", p.s.rawValue))
                        .symbolSize(snapped == p.month ? 70 : 24)
                }
                if let m = snapped {
                    RuleMark(x: .value("Bulan", m, unit: .month))
                        .foregroundStyle(Color.primary.opacity(0.25))
                        .annotation(position: .top, overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                            tooltip(m)
                        }
                }
            }
            .chartForegroundStyleScale(domain: Sentimen.allCases.map(\.rawValue), range: Sentimen.allCases.map(\.color))
            .chartXSelection(value: $hover)
            .chartXAxis { AxisMarks(values: .stride(by: .month, count: 2)) { _ in AxisGridLine(); AxisValueLabel(format: .dateTime.month(.abbreviated).year(.twoDigits)) } }
            .chartLegend(position: .top, alignment: .trailing)
            .frame(height: 230)
        }
        .frame(maxWidth: .infinity)
        .card()
    }

    private func tooltip(_ m: Date) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(m, format: .dateTime.month(.wide).year()).font(.caption.bold())
            ForEach(Sentimen.allCases) { s in
                HStack(spacing: 6) {
                    Circle().fill(s.color).frame(width: 7, height: 7)
                    Text(s.rawValue)
                    Spacer(minLength: 10)
                    Text("\(points.first { $0.month == m && $0.s == s }?.n ?? 0)").monospacedDigit().bold()
                }
                .font(.caption)
            }
        }
        .padding(8)
        .frame(width: 140)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

// MARK: - Tabel komentar / berita + inspector

struct ItemsTable: View {
    enum Mode { case komentar, berita }

    let rows: [NumberedItem]
    let mode: Mode
    @Binding var sentFilter: Set<Sentimen>
    let aspekList: [String]

    @State private var search = ""
    @State private var aspek: String = "Semua"
    @State private var source: String = "Semua"
    @State private var selection: NumberedItem.ID?
    @State private var sort: [KeyPathComparator<NumberedItem>] = [.init(\.nomor)]
    @State private var showInspector = false

    private var sources: [String] { ["Semua"] + Set(rows.map(\.source)).sorted() }
    private var aspeks: [String] { ["Semua"] + (aspekList + Set(rows.map(\.aspek)).subtracting(aspekList).sorted()) }

    private var filtered: [NumberedItem] {
        let q = search.trimmingCharacters(in: .whitespaces).lowercased()
        return rows.filter { r in
            (sentFilter.isEmpty || sentFilter.contains(r.item.sentimen))
                && (aspek == "Semua" || r.aspek == aspek)
                && (source == "Semua" || r.source == source)
                && (q.isEmpty || r.isi.lowercased().contains(q) || r.judul.lowercased().contains(q) || r.item.ringkas.lowercased().contains(q))
        }
        .sorted(using: sort)
    }

    private var selectedItem: NumberedItem? { rows.first { $0.id == selection } }

    var body: some View {
        VStack(spacing: 0) {
            filterBar
                .padding(.horizontal, 20).padding(.vertical, 10)
            Divider()
            if rows.isEmpty {
                ContentUnavailableView(mode == .komentar ? "Tidak ada komentar" : "Tidak ada berita",
                                       systemImage: "tray", description: Text("Sumber ini tidak dipilih atau tidak menghasilkan data."))
            } else {
                table
            }
        }
        .inspector(isPresented: $showInspector) {
            Group {
                if let s = selectedItem { DetailPanel(row: s, mode: mode) } else {
                    ContentUnavailableView("Pilih baris", systemImage: "sidebar.right", description: Text("Detail lengkap tampil di sini."))
                }
            }
            .inspectorColumnWidth(min: 300, ideal: 360, max: 480)
        }
        .onChange(of: selection) { _, new in if new != nil { showInspector = true } }
        .toolbar {
            ToolbarItem {
                Button { showInspector.toggle() } label: { Label("Detail", systemImage: "sidebar.right") }
                    .help("Tampilkan/sembunyikan panel detail")
            }
        }
    }

    private var filterBar: some View {
        VStack(alignment: .leading, spacing: 10) {
        HStack(spacing: 12) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField(mode == .komentar ? "Cari di judul, komentar, ringkasan…" : "Cari judul berita…", text: $search)
                    .textFieldStyle(.plain)
                if !search.isEmpty {
                    Button { search = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }.buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .textBackgroundColor)))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.primary.opacity(0.1)))
            .frame(maxWidth: 380)
            Spacer()
            Text("\(filtered.count) dari \(rows.count)").font(.callout.monospacedDigit()).foregroundStyle(.secondary)
            if !sentFilter.isEmpty || aspek != "Semua" || source != "Semua" || !search.isEmpty {
                Button("Reset filter") { sentFilter = []; aspek = "Semua"; source = "Semua"; search = "" }
            }
        }
        HStack(spacing: 12) {
            HStack(spacing: 6) {
                ForEach(Sentimen.allCases) { s in
                    let on = sentFilter.contains(s)
                    Button {
                        withAnimation(.snappy) { if on { sentFilter.remove(s) } else { sentFilter.insert(s) } }
                    } label: {
                        HStack(spacing: 4) {
                            Circle().fill(s.color).frame(width: 8, height: 8)
                            Text(s.rawValue)
                            Text("\(rows.filter { $0.item.sentimen == s }.count)").foregroundStyle(.secondary).monospacedDigit()
                        }
                        .font(.callout)
                        .fixedSize()
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(Capsule().fill(on ? s.color.opacity(0.18) : Color.primary.opacity(0.05)))
                        .overlay(Capsule().strokeBorder(on ? s.color.opacity(0.6) : .clear))
                    }
                    .buttonStyle(.plain)
                    .textSelection(.disabled)
                }
            }

            Divider().frame(height: 18)
            Picker("Aspek", selection: $aspek) { ForEach(aspeks, id: \.self) { Text($0).tag($0) } }.fixedSize()
            Picker("Source", selection: $source) { ForEach(sources, id: \.self) { Text($0).tag($0) } }.fixedSize()
            Spacer()
        }
        }
    }

    private func copyText(_ ids: Set<NumberedItem.ID>) -> String {
        rows.filter { ids.contains($0.id) }.sorted { $0.nomor < $1.nomor }.map { r in
            mode == .komentar
                ? "\(r.nomor)\t\(r.judul)\t\(r.isi)\t\(r.item.sentimen.rawValue)\t\(r.source)"
                : "\(r.nomor)\t\(r.tanggal)\t\(r.judul)\t\(r.item.sentimen.rawValue)\t\(r.aspek)\t\(r.source)"
        }.joined(separator: "\n")
    }

    private func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    @ViewBuilder private var table: some View {
        tableBody
            .textSelection(.disabled)   // klik memilih baris; teks disalin lewat Cmd+C, menu klik kanan, atau panel detail
            .contextMenu(forSelectionType: NumberedItem.ID.self) { ids in
                if let id = ids.first, let r = rows.first(where: { $0.id == id }), ids.count == 1 {
                    if mode == .komentar { Button("Salin isi komentar") { copy(r.isi) } }
                    Button("Salin judul berita") { copy(r.judul) }
                    Button("Salin ringkasan") { copy(r.item.ringkas) }
                }
                Button(ids.count > 1 ? "Salin \(ids.count) baris" : "Salin baris") { copy(copyText(ids)) }
                    .disabled(ids.isEmpty)
            }
            .onCopyCommand {
                guard let id = selection else { return [] }
                return [NSItemProvider(object: copyText([id]) as NSString)]
            }
    }

    @ViewBuilder private var tableBody: some View {
        switch mode {
        case .komentar:
            Table(filtered, selection: $selection, sortOrder: $sort) {
                TableColumn("Nomor", value: \.nomor) { Text("\($0.nomor)").monospacedDigit().foregroundStyle(.secondary) }
                    .width(56)
                TableColumn("Judul berita", value: \.judul) { Text($0.judul).lineLimit(2) }
                    .width(min: 140, ideal: 210)
                TableColumn("Isi Komentar", value: \.isi) { Text($0.isi).lineLimit(3) }
                    .width(min: 220, ideal: 420)
                TableColumn("Sentimen Komentar", value: \.sentimenText) { SentimentBadge(sentimen: $0.item.sentimen) }
                    .width(min: 110, ideal: 128)
                TableColumn("Source", value: \.source) { SourceBadge(source: $0.source) }
                    .width(min: 110, ideal: 150)
            }
        case .berita:
            Table(filtered, selection: $selection, sortOrder: $sort) {
                TableColumn("Nomor", value: \.nomor) { Text("\($0.nomor)").monospacedDigit().foregroundStyle(.secondary) }
                    .width(56)
                TableColumn("Tanggal", value: \.tanggal) { Text($0.tanggal).monospacedDigit() }
                    .width(96)
                TableColumn("Judul berita", value: \.judul) { Text($0.judul).lineLimit(2) }
                    .width(min: 260, ideal: 460)
                TableColumn("Sentimen", value: \.sentimenText) { SentimentBadge(sentimen: $0.item.sentimen) }
                    .width(min: 110, ideal: 120)
                TableColumn("Aspek", value: \.aspek) { Text($0.aspek) }
                    .width(min: 110, ideal: 140)
                TableColumn("Source", value: \.source) { SourceBadge(source: $0.source) }
                    .width(min: 130, ideal: 160)
            }
        }
    }
}

struct DetailPanel: View {
    let row: NumberedItem
    let mode: ItemsTable.Mode

    var body: some View {
        let it = row.item
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("#\(row.nomor)").font(.title3.bold().monospacedDigit()).foregroundStyle(.secondary)
                    Spacer()
                    SentimentBadge(sentimen: it.sentimen)
                }
                SourceBadge(source: it.source)
                field("Judul berita", it.judul, font: .headline)
                if mode == .komentar { field("Isi komentar", it.isi, font: .body) }
                VStack(alignment: .leading, spacing: 4) {
                    Text("Ringkasan LLM").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "text.quote").foregroundStyle(.secondary)
                        Text(it.ringkas).textSelection(.enabled)
                    }
                    .padding(10)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.primary.opacity(0.05)))
                }
                Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 8) {
                    GridRow { Text("Aspek").foregroundStyle(.secondary); Pill(text: it.aspek) }
                    GridRow { Text("Tanggal").foregroundStyle(.secondary); Text(it.tanggal).monospacedDigit() }
                    GridRow { Text("Engagement").foregroundStyle(.secondary); Text("\(it.engagement)").monospacedDigit() }
                    GridRow { Text("ID").foregroundStyle(.secondary); Text(it.id).font(.caption.monospaced()).textSelection(.enabled) }
                }
                .font(.callout)
                if let u = it.url, let url = URL(string: u) {
                    Link(destination: url) { Label("Buka sumber asli", systemImage: "arrow.up.right.square") }
                }
            }
            .padding(16)
        }
    }

    private func field(_ label: String, _ text: String, font: Font) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            Text(text).font(font).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
        }
    }
}

// MARK: - Tab Metode

struct MethodTab: View {
    let run: RunRecord

    var body: some View {
        let c = run.config
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .top, spacing: 18) {
                    funnel
                    perSource
                }
                VStack(alignment: .leading, spacing: 12) {
                    SectionTitle(title: "Konfigurasi", symbol: "slider.horizontal.3")
                    Grid(alignment: .topLeading, horizontalSpacing: 18, verticalSpacing: 10) {
                        row("Topik", c.topik)
                        row("Konteks", c.konteks.isEmpty ? "–" : c.konteks)
                        row("Sudut pandang", c.perspektif)
                        row("Model klasifikasi", "\(run.stats.modelKlasifikasi ?? c.model) · format JSON · temperature 0 · num_ctx 4096")
                        row("Model kesimpulan", run.ringkasan.map { $0.model ?? c.model } ?? "belum dibuat")
                        row("Model chat", c.model)
                        row("Token terpakai", tokenText)
                        row("Energi (seluruh Mac)", energiText)
                        row("Data sejak", Dates.ymd.string(from: c.sejak))
                        row("Sumber", c.sumberAktif.joined(separator: ", "))
                        row("Mesin crawling", run.stats.mesin == "n8n" ? "n8n: workflow “Sentimen Lab - Crawler Multi-Source” (n8n/workflow_sentimenlab_crawler.json)"
                            : run.stats.mesin == "bawaan" ? "Crawler bawaan app (cadangan saat n8n tidak tersedia)" : "Workflow n8n tugas (impor CSV)")
                        GridRow {
                            Text("Kata kunci EN").foregroundStyle(.secondary)
                            FlowLayout { ForEach(c.keywordsEN, id: \.self) { Pill(text: $0) } }
                        }
                        GridRow {
                            Text("Kata kunci ID").foregroundStyle(.secondary)
                            FlowLayout { ForEach(c.keywordsID, id: \.self) { Pill(text: $0) } }
                        }
                        GridRow {
                            Text("Filter judul").foregroundStyle(.secondary)
                            FlowLayout { ForEach(c.filterTerms, id: \.self) { Pill(text: $0) } }
                        }
                        GridRow {
                            Text("Aspek").foregroundStyle(.secondary)
                            FlowLayout { ForEach(c.aspek, id: \.self) { Pill(text: $0) } }
                        }
                    }
                    .font(.callout)
                }
                .card()
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        SectionTitle(title: "Prompt sistem", symbol: "text.quote")
                        Button { 
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(c.systemPrompt(), forType: .string)
                        } label: { Label("Salin", systemImage: "doc.on.doc") }
                            .buttonStyle(.glass).controlSize(.small)
                    }
                    Text(c.systemPrompt()).font(.system(.callout, design: .monospaced)).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                        .background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .textBackgroundColor)))
                    Text(run.status == .impor
                         ? "Dataset ini hasil workflow n8n (workflow_krisis_ram_multisource.json): penilai qwen2.5:14b-krisis-ram + peringkas qwen2.5:3b. Panduan sentimennya sama dengan prompt di atas."
                         : "Sumber: HN Search API (Algolia), Google News RSS, YouTube Data API v3. Tanpa scraping; username tidak disimpan.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                .card()
            }
            .padding(24)
            .frame(maxWidth: 1240)
            .frame(maxWidth: .infinity)
        }
    }

    /// Token dari "Mulai analisis" sampai selesai, total + per model.
    private var tokenText: String {
        guard let u = run.pemakaian else { return "tidak tercatat (run dibuat sebelum fitur ini ada / dataset impor)" }
        let t = u.totalToken
        let perModel = u.token.sorted { $0.value.total > $1.value.total }
            .map { "\($0.key): \($0.value.total.ribuan) (\($0.value.panggilan.ribuan)×)" }.joined(separator: " · ")
        return "\(t.total.ribuan) token (prompt \(t.prompt.ribuan) + keluaran \(t.keluaran.ribuan), \(t.panggilan.ribuan) panggilan)\n\(perModel)"
    }

    private var energiText: String {
        guard let u = run.pemakaian else { return "tidak tercatat" }
        guard let e = u.energiSistemMJ else { return "tidak tersedia di Mac ini (butuh data baterai MacBook)" }
        var s = String(format: "%.4f kWh (%.1f Wh, rata-rata %.0f W", RunUsage.kWh(e), e / 3_600_000, u.rataWatt ?? 0)
            + " selama \(Dates.durasi(u.detik)))"
        if let d = u.energiDindingMJ, d > 0 { s += String(format: "\nDari stopkontak (termasuk rugi adaptor): %.4f kWh", RunUsage.kWh(d)) }
        return s + "\nDiukur dari penghitung energi baterai macOS (diperbarui ±1 menit sekali), termasuk layar & app lain."
    }

    private func row(_ k: String, _ v: String) -> some View {
        GridRow {
            Text(k).foregroundStyle(.secondary)
            Text(v).textSelection(.enabled)
        }
    }

    private var funnel: some View {
        let s = run.stats
        let steps: [(String, Int, Color)] = [
            ("Terkumpul setelah filter", s.dikumpulkan, Color.primary.opacity(0.18)),
            ("Dianalisis LLM", s.dianalisis, Color.primary.opacity(0.3)),
            ("Relevan (masuk dataset)", run.items.count, Color.accentColor),
        ]
        let maxV = max(1, steps.map(\.1).max() ?? 1)
        return VStack(alignment: .leading, spacing: 12) {
            SectionTitle(title: "Alur data", symbol: "line.3.horizontal.decrease")
            ForEach(steps, id: \.0) { st in
                VStack(alignment: .leading, spacing: 4) {
                    HStack { Text(st.0).font(.callout); Spacer(); Text("\(st.1)").font(.callout.bold().monospacedDigit()) }
                    GeometryReader { g in
                        RoundedRectangle(cornerRadius: 6, style: .continuous).fill(st.2)
                            .frame(width: g.size.width * CGFloat(st.1) / CGFloat(maxV))
                    }
                    .frame(height: 12)
                }
            }
            HStack(spacing: 16) {
                Label("\(s.tidakRelevan) tidak relevan", systemImage: "line.3.horizontal.decrease.circle")
                Label("\(s.gagal) gagal diproses", systemImage: "exclamationmark.triangle")
            }
            .font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .card()
    }

    private var perSource: some View {
        let data = run.stats.perSumber.sorted { $0.value > $1.value }
        return VStack(alignment: .leading, spacing: 10) {
            SectionTitle(title: "Item per source", symbol: "antenna.radiowaves.left.and.right")
            Chart(data, id: \.key) { d in
                BarMark(x: .value("Jumlah", d.value), y: .value("Source", d.key))
                    .foregroundStyle(Color.primary.opacity(0.22))
                    .cornerRadius(5)
                    .annotation(position: .trailing) { Text("\(d.value)").font(.caption.monospacedDigit()) }
            }
            .chartXAxis(.hidden)
            .chartYAxis {
                AxisMarks { v in
                    AxisValueLabel {
                        if let k = v.as(String.self) { HStack(spacing: 5) { SourceLogo(source: k, size: 13); Text(k) } }
                    }
                }
            }
            .frame(height: max(120, CGFloat(data.count) * 36))
        }
        .frame(maxWidth: .infinity)
        .card()
    }
}
