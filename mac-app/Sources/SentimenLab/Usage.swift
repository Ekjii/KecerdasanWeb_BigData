import Foundation
import IOKit

// MARK: - Pemakaian token & energi per run analisis

/// Jumlah token satu model (angka dari balasan Ollama: prompt_eval_count & eval_count).
struct TokenCount: Codable, Hashable {
    var prompt = 0
    var keluaran = 0
    var panggilan = 0
    var total: Int { prompt + keluaran }
}

/// Dicatat dari klik "Mulai analisis" sampai analisis selesai (crawling, klasifikasi, ringkasan, kesimpulan).
struct RunUsage: Codable, Hashable {
    var token: [String: TokenCount] = [:]
    /// Energi seluruh Mac selama run (mJ), dari penghitung AccumulatedSystemEnergyConsumed baterai MacBook.
    /// nil kalau Mac tidak punya data ini (mis. Mac desktop).
    var energiSistemMJ: Double? = nil
    /// Perkiraan energi dari stopkontak (termasuk rugi adaptor), hanya bertambah saat charger terpasang.
    var energiDindingMJ: Double? = nil
    var detik: Double = 0

    var totalToken: TokenCount {
        token.values.reduce(into: TokenCount()) { $0.prompt += $1.prompt; $0.keluaran += $1.keluaran; $0.panggilan += $1.panggilan }
    }
    static func kWh(_ mJ: Double) -> Double { mJ / 3_600_000_000 }
    /// Rata-rata daya Mac selama run (watt).
    var rataWatt: Double? { energiSistemMJ.map { detik > 0 ? $0 / 1000 / detik : 0 } }
}

/// Penghitung token untuk satu run. Dipasang sebagai task-local, jadi semua panggilan Ollama di dalam run
/// (termasuk TaskGroup klasifikasi & kesimpulan) ikut tercatat, sedangkan chat di luar run tidak.
final class TokenMeter: @unchecked Sendable {
    @TaskLocal static var current: TokenMeter?

    private let lock = NSLock()
    private var data: [String: TokenCount] = [:]

    func tambah(model: String, prompt: Int, keluaran: Int) {
        lock.lock(); defer { lock.unlock() }
        data[model, default: TokenCount()].prompt += prompt
        data[model, default: TokenCount()].keluaran += keluaran
        data[model, default: TokenCount()].panggilan += 1
    }

    var hasil: [String: TokenCount] { lock.lock(); defer { lock.unlock() }; return data }

    /// Catat token dari balasan /api/chat Ollama ke run yang sedang berjalan (kalau ada).
    static func catat(_ resp: [String: Any], model: String) {
        guard let m = current else { return }
        let p = (resp["prompt_eval_count"] as? Int) ?? 0
        let k = (resp["eval_count"] as? Int) ?? 0
        m.tambah(model: (resp["model"] as? String) ?? model, prompt: p, keluaran: k)
    }
}

/// Pembaca energi MacBook dari IOKit (AppleSmartBattery → PowerTelemetryData), tanpa sudo.
/// Penghitungnya kumulatif dalam mJ (mW × detik) dan diperbarui macOS kira-kira sekali per menit,
/// jadi hasil per run akurat sampai ±1 menit pemakaian daya. Angkanya energi seluruh Mac (layar, app lain, Ollama, n8n),
/// bukan hanya app ini.
enum EnergyMeter {
    struct Baca { let sistemMJ: Double; let dindingMJ: Double?; let waktu: Date }

    static func baca() -> Baca? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        guard let prop = IORegistryEntryCreateCFProperty(service, "PowerTelemetryData" as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? [String: Any],
              let sistem = (prop["AccumulatedSystemEnergyConsumed"] as? NSNumber)?.doubleValue else { return nil }
        let dinding = (prop["AccumulatedWallEnergyEstimate"] as? NSNumber)?.doubleValue
        return Baca(sistemMJ: sistem, dindingMJ: dinding, waktu: .now)
    }

    static func selisih(_ a: Baca?, _ b: Baca?) -> (sistem: Double?, dinding: Double?) {
        guard let a, let b, b.sistemMJ >= a.sistemMJ else { return (nil, nil) }
        var dinding: Double?
        if let da = a.dindingMJ, let db = b.dindingMJ, db >= da { dinding = db - da }
        return (b.sistemMJ - a.sistemMJ, dinding)
    }
}

extension Int {
    /// 1234567 → "1.234.567"
    var ribuan: String { formatted(.number.grouping(.automatic).locale(Locale(identifier: "id_ID"))) }
}
