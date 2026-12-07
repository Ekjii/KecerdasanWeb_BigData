import Charts
import SwiftUI

struct ProgressRunView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var runner: PipelineRunner
    @State private var confirmCancel = false

    var body: some View {
        if !runner.hasSession {
            ContentUnavailableView {
                Label("Belum ada proses", systemImage: "waveform.path.ecg")
            } description: {
                Text("Mulai analisis baru untuk melihat progres crawling & klasifikasi secara live.")
            } actions: {
                Button("Analisis baru") { model.route = .new }
            }
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    header
                    if !runner.isRunning { finishedBanner }
                    HStack(alignment: .top, spacing: 18) {
                        VStack(spacing: 18) {
                            stepsCard
                            classifyCard
                        }
                        .frame(width: 420)
                        VStack(spacing: 18) {
                            liveChart
                            feed
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                .padding(24)
                .frame(maxWidth: 1240)
                .frame(maxWidth: .infinity)
            }
            .navigationTitle("Proses analisis")
            .confirmationDialog("Batalkan analisis?", isPresented: $confirmCancel) {
                Button("Batalkan & simpan hasil parsial", role: .destructive) { runner.cancel() }
                Button("Lanjutkan", role: .cancel) {}
            } message: {
                Text("Item yang sudah dianalisis tetap disimpan ke riwayat.")
            }
        }
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .center, spacing: 16) {
            ZStack {
                Circle().stroke(Color.primary.opacity(0.08), lineWidth: 7)
                Circle().trim(from: 0, to: runner.fraction)
                    .stroke(Brand.gradient, style: StrokeStyle(lineWidth: 7, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.snappy, value: runner.fraction)
                Text("\(Int((runner.fraction * 100).rounded()))%").font(.callout.bold().monospacedDigit())
            }
            .frame(width: 62, height: 62)
            VStack(alignment: .leading, spacing: 4) {
                Text(runner.config?.topik ?? "Analisis").font(.title2.bold())
                TimelineView(.periodic(from: .now, by: 1)) { _ in
                    HStack(spacing: 14) {
                        if let s = runner.startedAt {
                            Label(Dates.durasi((runner.finishedAt ?? .now).timeIntervalSince(s)), systemImage: "timer")
                        }
                        if let eta = runner.eta { Label("sisa ± \(Dates.durasi(eta))", systemImage: "hourglass") }
                        if runner.avgSeconds > 0 { Label(String(format: "%.1f dtk/item", runner.avgSeconds), systemImage: "speedometer") }
                    }
                    .font(.callout).foregroundStyle(.secondary).monospacedDigit()
                }
            }
            Spacer()
            if runner.isRunning {
                Button(role: .destructive) { confirmCancel = true } label: { Label("Batalkan", systemImage: "stop.fill") }
                    .controlSize(.large)
                    .disabled(runner.cancelled)
            }
        }
    }

    private var finishedBanner: some View {
        HStack(spacing: 12) {
            Image(systemName: runner.cancelled ? "pause.circle.fill" : "checkmark.seal.fill").font(.title)
                .foregroundStyle(runner.cancelled ? .orange : .green)
            VStack(alignment: .leading, spacing: 2) {
                Text(runner.cancelled ? "Analisis dibatalkan" : "Analisis selesai").font(.headline)
                Text("\(runner.analyzed.count) item relevan · \(runner.tidakRelevan) tidak relevan · \(runner.gagal) gagal")
                    .font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
            if let id = runner.finishedRunID {
                Button { model.route = .run(id) } label: { Label("Buka dashboard hasil", systemImage: "chart.pie.fill") }
                    .buttonStyle(.borderedProminent).tint(Brand.indigo).controlSize(.large)
            }
            Button("Analisis baru") { model.route = .new }.controlSize(.large)
        }
        .card()
        .transition(.move(edge: .top).combined(with: .opacity))
    }

    // MARK: Langkah

    private var stepsCard: some View {
        VStack(alignment: .leading, spacing: 4) {
            SectionTitle(title: "Tahapan", symbol: "list.number")
                .padding(.bottom, 6)
            ForEach(runner.steps) { s in
                HStack(alignment: .top, spacing: 10) {
                    stepIcon(s.state)
                        .frame(width: 22, height: 22)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Label(s.id.rawValue, systemImage: s.id.symbol).font(.callout.weight(.medium))
                                .foregroundStyle(s.state == .skipped ? .secondary : .primary)
                            Spacer()
                            if let n = s.count { Text("\(n)").font(.callout.bold().monospacedDigit()) }
                        }
                        if !s.detail.isEmpty {
                            Text(s.detail).font(.caption).foregroundStyle(s.state == .failed ? .red : .secondary).lineLimit(2)
                        }
                    }
                }
                .padding(.vertical, 6)
                .animation(.snappy, value: s.state)
            }
        }
        .card()
    }

    @ViewBuilder private func stepIcon(_ st: PipelineRunner.StepState) -> some View {
        switch st {
        case .pending: Image(systemName: "circle").foregroundStyle(.tertiary)
        case .running: ProgressView().controlSize(.small)
        case .done: Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
        case .skipped: Image(systemName: "minus.circle").foregroundStyle(.secondary)
        case .failed: Image(systemName: "xmark.octagon.fill").foregroundStyle(.red)
        }
    }

    // MARK: Klasifikasi

    private var classifyCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(title: "Klasifikasi Ollama", subtitle: runner.config?.model, symbol: "brain")
            ProgressView(value: runner.fraction) {
                Text("\(runner.done) dari \(runner.total) item").font(.callout.monospacedDigit())
            }
            .tint(Brand.indigo)
            HStack(spacing: 10) {
                miniStat("Relevan", runner.analyzed.count, .green)
                miniStat("Tidak relevan", runner.tidakRelevan, .secondary)
                miniStat("Gagal", runner.gagal, .red)
            }
            if let cur = runner.current {
                VStack(alignment: .leading, spacing: 4) {
                    HStack { ProgressView().controlSize(.mini); Text("Sedang dianalisis").font(.caption.weight(.semibold)) }
                    SourceBadge(source: cur.source)
                    Text(cur.kategori == .komentar ? cur.isi : cur.judul).font(.callout).lineLimit(3)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 10).fill(Brand.indigo.opacity(0.07)))
                .transition(.opacity)
            }
        }
        .card()
    }

    private func miniStat(_ t: String, _ v: Int, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("\(v)").font(.title3.bold().monospacedDigit()).foregroundStyle(color == .secondary ? Color.primary : color)
                .contentTransition(.numericText())
            Text(t).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: Chart live

    private var liveChart: some View {
        let kom = runner.analyzed.filter { $0.kategori == .komentar }
        let ber = runner.analyzed.filter { $0.kategori == .berita }
        return VStack(alignment: .leading, spacing: 10) {
            SectionTitle(title: "Sentimen sementara", subtitle: "diperbarui tiap item selesai", symbol: "chart.bar.fill")
            Chart {
                ForEach(Sentimen.allCases) { s in
                    BarMark(x: .value("Jumlah", kom.count(s)), y: .value("Kategori", "Komentar asli"))
                        .foregroundStyle(by: .value("Sentimen", s.rawValue))
                    BarMark(x: .value("Jumlah", ber.count(s)), y: .value("Kategori", "Berita (acuan)"))
                        .foregroundStyle(by: .value("Sentimen", s.rawValue))
                }
            }
            .chartForegroundStyleScale(domain: Sentimen.allCases.map(\.rawValue), range: Sentimen.allCases.map(\.color))
            .chartLegend(position: .top, alignment: .trailing)
            .frame(height: 120)
            .animation(.snappy, value: runner.analyzed.count)
        }
        .card()
    }

    private var feed: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(title: "Hasil terbaru", subtitle: "\(runner.analyzed.count) item", symbol: "text.bubble")
            if runner.analyzed.isEmpty {
                Text(runner.isRunning ? "Menunggu crawling selesai…" : "Belum ada item.")
                    .foregroundStyle(.secondary).frame(maxWidth: .infinity, minHeight: 120)
            } else {
                LazyVStack(spacing: 8) {
                    ForEach(runner.analyzed.suffix(25).reversed()) { item in
                        ItemRow(item: item).transition(.asymmetric(insertion: .move(edge: .top).combined(with: .opacity), removal: .opacity))
                    }
                }
                .animation(.snappy, value: runner.analyzed.count)
            }
        }
        .card()
    }
}
