import SwiftUI

// MARK: - Bar rasio Positif | Netral | Negatif

struct RatioBar: View {
    let items: [AnalyzedItem]
    var height: CGFloat = 40
    var showLegend = true

    var body: some View {
        let pct = items.persenBulat()
        VStack(alignment: .leading, spacing: 8) {
            GeometryReader { geo in
                HStack(spacing: 3) {
                    ForEach(Sentimen.allCases) { s in
                        let p = pct[s] ?? 0
                        if p > 0 {
                            ZStack {
                                RoundedRectangle(cornerRadius: 8, style: .continuous).fill(s == .netral ? Color.white : s.color)
                                RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(s == .netral ? s.boxStroke : .clear)
                                if CGFloat(p) / 100 * geo.size.width > 44 {
                                    Text("\(p)%").font(.system(size: height > 30 ? 15 : 11, weight: .bold, design: .rounded))
                                        .foregroundStyle(s == .netral ? s.ink : .white)
                                }
                            }
                            .frame(width: max(6, (geo.size.width - 6) * CGFloat(p) / 100))
                            .help("\(s.rawValue): \(p)% (\(items.bobot(s)) komentar)")
                        }
                    }
                }
            }
            .frame(height: height)
            if showLegend {
                HStack(spacing: 16) {
                    ForEach(Sentimen.allCases) { s in
                        HStack(spacing: 6) {
                            RoundedRectangle(cornerRadius: 3).fill(s == .netral ? Color.white : s.color)
                                .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(s == .netral ? s.boxStroke : .clear))
                                .frame(width: 12, height: 12)
                            Text("\(s.rawValue) \(pct[s] ?? 0)%").font(.callout.weight(.semibold)).foregroundStyle(s.ink)
                            Text("(\(items.bobot(s)))").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
    }
}

// MARK: - Kotak kesimpulan per sentimen (hijau / putih / merah)

struct SentimentBox: View {
    let sentimen: Sentimen
    let items: [AnalyzedItem]      // semua item dasar (untuk persen & kutipan)
    let summary: SentimentSummary?
    var compact = false
    var open: (() -> Void)?

    private var mine: [AnalyzedItem] { items.filter { $0.sentimen == sentimen } }

    var body: some View {
        let pct = items.persenBulat()[sentimen] ?? 0
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                SentimentSquare(sentimen: sentimen, size: 14)
                Text(sentimen.rawValue).font(.title3.bold()).foregroundStyle(sentimen.ink)
                Spacer()
                Text("\(pct)%").font(.system(size: compact ? 24 : 34, weight: .bold, design: .rounded)).foregroundStyle(sentimen.ink)
            }
            Text("\(items.bobot(sentimen)) komentar").font(.caption).foregroundStyle(.secondary)

            if let summary, !summary.kesimpulan.isEmpty {
                Text(summary.kesimpulan)
                    .font(compact ? .callout : .body)
                    .lineLimit(compact ? 4 : nil)
                    .fixedSize(horizontal: false, vertical: true)
                if !compact, !summary.tema.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Poin utama").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        ForEach(summary.tema) { t in
                            HStack(alignment: .top, spacing: 8) {
                                Text("\(t.jumlah)")
                                    .font(.caption.bold().monospacedDigit())
                                    .frame(minWidth: 26)
                                    .padding(.vertical, 2)
                                    .background(Capsule().fill(sentimen == .netral ? Color.primary.opacity(0.07) : sentimen.color.opacity(0.18)))
                                    .foregroundStyle(sentimen.ink)
                                    .help("\(t.jumlah) komentar")
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(t.judul).font(.callout.weight(.semibold))
                                    if !t.penjelasan.isEmpty {
                                        Text(t.penjelasan).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                                    }
                                }
                            }
                        }
                    }
                }
            } else if mine.isEmpty {
                Text("Tidak ada komentar bernada \(sentimen.rawValue.lowercased()).").font(.callout).foregroundStyle(.secondary)
            } else if !compact {
                Text("Kesimpulan AI belum dibuat. Contoh komentar teratas:").font(.caption).foregroundStyle(.secondary)
            }

            if !compact {
                let quotes = quoteItems
                if !quotes.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Contoh komentar").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        ForEach(quotes) { q in
                            VStack(alignment: .leading, spacing: 3) {
                                Text("“\(q.isi.count > 220 ? String(q.isi.prefix(220)) + "…" : q.isi)”")
                                    .font(.callout.italic()).fixedSize(horizontal: false, vertical: true)
                                HStack(spacing: 6) {
                                    SourceBadge(source: q.source)
                                    if q.bobot > 1 { Text("+\(q.bobot - 1) serupa").font(.caption2).foregroundStyle(.secondary) }
                                }
                            }
                            .padding(10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(sentimen == .netral ? 0 : 0.7)))
                            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.primary.opacity(0.06)))
                        }
                    }
                }
            }
            Spacer(minLength: 0)
            if let open, !mine.isEmpty {
                Button(action: open) {
                    HStack { Text("Lihat \(mine.count) komentar \(sentimen.rawValue.lowercased())"); Image(systemName: "arrow.right") }
                        .font(.callout.weight(.medium))
                }
                .buttonStyle(.link)
                .tint(sentimen.ink)
                .textSelection(.disabled)
            }
        }
        .padding(compact ? 14 : 18)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(sentimen.boxFill))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(sentimen.boxStroke, lineWidth: 1.5))
        .environment(\.colorScheme, .light) // kotak putih/hijau/merah tetap terbaca di mode gelap
    }

    private var quoteItems: [AnalyzedItem] {
        if let ids = summary?.tema.flatMap(\.contohIDs), !ids.isEmpty {
            let lookup = Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            return Array(ids.compactMap { lookup[$0] }.prefix(2))
        }
        return Array(mine.sorted { ($0.engagement + $0.bobot * 5) > ($1.engagement + $1.bobot * 5) }.prefix(2))
    }
}

// MARK: - Tab Kesimpulan

struct ConclusionTab: View {
    let run: RunRecord
    let openComments: (Sentimen?) -> Void
    @EnvironmentObject private var store: RunStore

    private var base: [AnalyzedItem] { run.komentar.isEmpty ? run.items : run.komentar }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if let q = run.pertanyaan, !q.isEmpty {
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "quote.opening").foregroundStyle(.secondary)
                        Text(q).font(.title3.weight(.medium))
                    }
                }
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("Rasio sentimen").font(.headline)
                        Spacer()
                        let unik = base.count, total = base.totalBobot
                        Text(total > unik ? "\(total) komentar (\(unik) unik + \(total - unik) serupa digabung)" : "\(total) komentar")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    RatioBar(items: base, height: 44)
                }
                .card()

                if let s = run.ringkasan, !s.kesimpulanUmum.isEmpty {
                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: "text.alignleft").font(.title2).foregroundStyle(.secondary)
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Kesimpulan").font(.headline)
                            Text(s.kesimpulanUmum).font(.body).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .card()
                } else {
                    summaryMissing
                }

                HStack(alignment: .top, spacing: 14) {
                    ForEach(Sentimen.allCases) { s in
                        SentimentBox(sentimen: s, items: base, summary: run.ringkasan?.of(s)) { openComments(s) }
                    }
                }
                .fixedSize(horizontal: false, vertical: true)

                if let s = run.ringkasan {
                    Text("Kesimpulan & poin utama disusun oleh \(s.model ?? run.config.model) dari maks. 60 komentar paling berbobot per sentimen (dibuat \(s.dibuat.formatted(date: .abbreviated, time: .shortened))). Angka di samping poin = jumlah komentar.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .padding(24)
            .frame(maxWidth: 1300)
            .frame(maxWidth: .infinity)
        }
    }

    @ViewBuilder private var summaryMissing: some View {
        HStack(spacing: 12) {
            Image(systemName: "text.alignleft").font(.title2).foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 3) {
                Text("Kesimpulan AI belum dibuat").font(.headline)
                Text(store.summarizing[run.id] ?? "Ollama akan merangkum alasan di balik tiap sentimen (±30 detik dengan qwen3.5:4b-krisis-ram, ±2 menit dengan model 14B).")
                    .font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
            if store.summarizing[run.id] != nil {
                ProgressView().controlSize(.small)
            } else {
                Button { Task { await store.summarize(run.id) } } label: { Label("Buat kesimpulan", systemImage: "wand.and.stars") }
                    .buttonStyle(.glassProminent)
            }
        }
        .card()
    }
}
