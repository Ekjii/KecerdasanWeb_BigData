import AppKit
import SwiftUI

// MARK: - Gaya dasar (bahasa desain Apple: Liquid Glass untuk kontrol, konten polos, warna seperlunya)

/// Satu warna aksen (warna aksen sistem macOS) untuk tombol, ikon tombol, dan penanda aktif.
/// Selain itu semua netral; warna isi lain hanya hijau/putih/merah untuk sentimen.
enum Brand {
    static let indigo = Color.accentColor
    static let violet = Color.accentColor
    static let gradient = Color.accentColor
    static let card = Color.primary.opacity(0.045)
}

/// Kartu konten gaya macOS 26: latar abu tipis, sudut membulat kontinu, tanpa bayangan.
/// Liquid Glass dipakai di lapisan kontrol/navigasi (toolbar, tombol, input), bukan di konten, sesuai HIG.
struct CardStyle: ViewModifier {
    var padding: CGFloat = 16
    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Brand.card))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Color.primary.opacity(0.06), lineWidth: 0.5))
    }
}

extension View {
    func card(padding: CGFloat = 16) -> some View { modifier(CardStyle(padding: padding)) }
}

struct SectionTitle: View {
    let title: String
    var subtitle: String?
    var symbol: String?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            if let symbol { Image(systemName: symbol).foregroundStyle(.secondary) }
            Text(title).font(.headline)
            if let subtitle { Text(subtitle).font(.subheadline).foregroundStyle(.secondary) }
            Spacer(minLength: 0)
        }
    }
}

/// Ikon bulat berlapis Liquid Glass (pengganti kotak gradien warna-warni).
struct GlassIcon: View {
    let symbol: String
    var size: CGFloat = 34
    var tint: Color = .secondary

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.42, weight: .semibold))
            .foregroundStyle(tint)
            .frame(width: size, height: size)
            .glassEffect(.regular, in: Circle())
    }
}

// MARK: - Logo resmi sumber

struct SourceLogo: View {
    let source: String
    var size: CGFloat = 14

    var body: some View {
        if let img = SourceKind.logo(for: source) {
            Image(nsImage: img)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .frame(width: size, height: size)
                .accessibilityLabel(source)
        } else {
            Image(systemName: "globe").font(.system(size: size * 0.85)).foregroundStyle(.secondary)
                .frame(width: size, height: size)
        }
    }
}

/// Chip netral berisi logo + nama sumber.
struct SourceChip: View {
    let source: String
    var count: Int?

    var body: some View {
        HStack(spacing: 5) {
            SourceLogo(source: source, size: 13)
            Text(count.map { "\($0)" } ?? source).monospacedDigit()
        }
        .font(.caption.weight(.medium))
        .padding(.horizontal, 8).padding(.vertical, 4)
        .background(Capsule().fill(Color.primary.opacity(0.06)))
        .help(source)
    }
}

// MARK: - Status

struct StatusDot: View {
    let status: ServiceManager.Status
    @State private var pulse = false

    var color: Color {
        switch status {
        case .running: .green
        case .checking, .starting: .orange
        case .stopped, .unknown: .gray
        case .error: .red
        }
    }

    var body: some View {
        ZStack {
            if status.isBusy || status == .running {
                Circle().fill(color.opacity(0.35)).frame(width: 14, height: 14)
                    .scaleEffect(pulse ? 1.25 : 0.7).opacity(pulse ? 0 : 1)
            }
            Circle().fill(color).frame(width: 8, height: 8)
        }
        .frame(width: 14, height: 14)
        .onAppear {
            withAnimation(.easeOut(duration: 1.4).repeatForever(autoreverses: false)) { pulse = true }
        }
    }
}

// MARK: - Kotak warna sentimen (pengganti ikon/emoji)

struct SentimentSquare: View {
    let sentimen: Sentimen
    var size: CGFloat = 12

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.25, style: .continuous)
            .fill(sentimen == .netral ? Color.white : sentimen.color)
            .overlay(RoundedRectangle(cornerRadius: size * 0.25, style: .continuous)
                .strokeBorder(sentimen == .netral ? sentimen.boxStroke : .clear, lineWidth: 1))
            .frame(width: size, height: size)
    }
}

// MARK: - Badge & chip

struct SentimentBadge: View {
    let sentimen: Sentimen
    var compact = false

    var body: some View {
        HStack(spacing: 5) {
            SentimentSquare(sentimen: sentimen, size: 9)
            if !compact { Text(sentimen.rawValue).font(.caption.weight(.semibold)) }
        }
        .padding(.horizontal, compact ? 5 : 8).padding(.vertical, 3)
        .foregroundStyle(sentimen.ink)
        .background(Capsule().fill(sentimen == .netral ? Color.primary.opacity(0.05) : sentimen.color.opacity(0.14)))
    }
}

struct SourceBadge: View {
    let source: String

    var body: some View {
        HStack(spacing: 5) {
            SourceLogo(source: source, size: 13)
            Text(source).lineLimit(1)
        }
        .font(.caption)
    }
}

struct Pill: View {
    let text: String
    var symbol: String?
    var tint: Color = .secondary

    var body: some View {
        HStack(spacing: 4) {
            if let symbol { Image(systemName: symbol) }
            Text(text)
        }
        .font(.caption.weight(.medium))
        .padding(.horizontal, 8).padding(.vertical, 4)
        .foregroundStyle(tint == .secondary ? Color.primary.opacity(0.75) : tint)
        .background(Capsule().fill(tint == .secondary ? Color.primary.opacity(0.06) : tint.opacity(0.12)))
    }
}

// MARK: - Kartu angka

struct StatCard: View {
    let title: String
    let value: String
    var caption: String?
    var symbol: String
    var tint: Color = .secondary

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                GlassIcon(symbol: symbol, size: 28, tint: tint)
                Text(title).font(.subheadline).foregroundStyle(.secondary)
                Spacer(minLength: 0)
            }
            Text(value).font(.system(size: 28, weight: .bold, design: .rounded)).monospacedDigit()
                .contentTransition(.numericText())
            if let caption { Text(caption).font(.caption).foregroundStyle(.secondary).lineLimit(2) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: 14)
    }
}

/// Bar sentimen bertumpuk kecil (untuk kartu riwayat & baris sidebar).
struct SentimentStrip: View {
    let items: [AnalyzedItem]
    var height: CGFloat = 6

    var body: some View {
        GeometryReader { geo in
            HStack(spacing: 1.5) {
                ForEach(Sentimen.allCases) { s in
                    let share = items.share(s)
                    if share > 0 {
                        Rectangle().fill(s.color).frame(width: max(2, geo.size.width * share - 1.5))
                    }
                }
            }
        }
        .frame(height: height)
        .clipShape(Capsule())
        .background(Capsule().fill(Color.primary.opacity(0.06)))
    }
}

// MARK: - Editor chip (kata kunci, aspek)

struct ChipEditor: View {
    let title: String
    var hint: String = ""
    var placeholder: String = "Ketik lalu Enter…"
    var tint: Color = .secondary
    @Binding var values: [String]
    @State private var input = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title).font(.subheadline.weight(.medium))
                Text("\(values.count)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    .padding(.horizontal, 6).background(Capsule().fill(Color.primary.opacity(0.07)))
                Spacer()
                if !values.isEmpty {
                    Button("Kosongkan") { withAnimation { values.removeAll() } }
                        .buttonStyle(.link).font(.caption)
                }
            }
            FlowLayout(spacing: 6) {
                ForEach(values, id: \.self) { v in
                    HStack(spacing: 4) {
                        Text(v)
                        Button {
                            withAnimation(.snappy) { values.removeAll { $0 == v } }
                        } label: { Image(systemName: "xmark").font(.system(size: 8, weight: .bold)) }
                            .buttonStyle(.plain)
                            .help("Hapus “\(v)”")
                    }
                    .font(.callout)
                    .padding(.leading, 9).padding(.trailing, 7).padding(.vertical, 4)
                    .background(Capsule().fill(Color.primary.opacity(0.07)))
                    .transition(.scale.combined(with: .opacity))
                }
                TextField(placeholder, text: $input)
                    .textFieldStyle(.plain)
                    .frame(minWidth: 140)
                    .padding(.vertical, 4)
                    .onSubmit(add)
            }
            .padding(8)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color(nsColor: .textBackgroundColor)))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.primary.opacity(0.1)))
            if !hint.isEmpty { Text(hint).font(.caption).foregroundStyle(.secondary) }
        }
    }

    private func add() {
        let parts = input.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        withAnimation(.snappy) {
            for p in parts where !values.contains(where: { $0.caseInsensitiveCompare(p) == .orderedSame }) { values.append(p) }
        }
        input = ""
    }
}

// MARK: - Flow layout

struct FlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 600
        var x: CGFloat = 0, y: CGFloat = 0, rowH: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x + s.width > width, x > 0 { x = 0; y += rowH + spacing; rowH = 0 }
            x += s.width + spacing
            rowH = max(rowH, s.height)
        }
        return CGSize(width: width, height: y + rowH)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowH: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x + s.width > bounds.maxX, x > bounds.minX { x = bounds.minX; y += rowH + spacing; rowH = 0 }
            v.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(s))
            x += s.width + spacing
            rowH = max(rowH, s.height)
        }
    }
}

// MARK: - Baris item (feed & daftar)

struct ItemRow: View {
    let item: AnalyzedItem
    var lines = 2

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            RoundedRectangle(cornerRadius: 2).fill(item.sentimen.color).frame(width: 4)
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    SourceBadge(source: item.source)
                    Text("·").foregroundStyle(.tertiary)
                    Text(item.tanggal).font(.caption).foregroundStyle(.secondary)
                    Spacer(minLength: 4)
                    Pill(text: item.aspek)
                    SentimentBadge(sentimen: item.sentimen)
                }
                Text(item.kategori == .komentar ? item.isi : item.judul)
                    .font(.callout).lineLimit(lines)
                Text(item.ringkas).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.primary.opacity(0.035)))
    }
}
