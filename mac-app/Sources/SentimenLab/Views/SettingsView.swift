import AppKit
import SwiftUI

struct SettingsView: View {
    var body: some View {
        TabView {
            GeneralSettings().tabItem { Label("Umum", systemImage: "gearshape") }
            OllamaSettings().tabItem { Label("Ollama", systemImage: "brain") }
            YouTubeSettings().tabItem { Label("Sumber data", systemImage: "antenna.radiowaves.left.and.right") }
        }
        .frame(width: 600, height: 520)
    }
}

private struct GeneralSettings: View {
    @AppStorage(Pref.repoKey) private var repoPath = Pref.defaultRepo
    @AppStorage(Pref.autoOllamaKey) private var autoOllama = true
    @AppStorage(Pref.autoN8nKey) private var autoN8n = true
    @EnvironmentObject private var model: AppModel

    var body: some View {
        Form {
            Section("Saat app dibuka") {
                Toggle("Nyalakan Ollama otomatis", isOn: $autoOllama)
                Toggle("Nyalakan n8n otomatis (lewat jalankan_n8n.sh)", isOn: $autoN8n)
            }
            Section("Folder proyek tugas") {
                HStack {
                    Text(repoPath).font(.caption.monospaced()).lineLimit(2).truncationMode(.middle)
                    Spacer()
                    Button("Pilih…") {
                        let p = NSOpenPanel()
                        p.canChooseDirectories = true
                        p.canChooseFiles = false
                        p.directoryURL = URL(fileURLWithPath: repoPath)
                        if p.runModal() == .OK, let u = p.url { repoPath = u.path }
                    }
                }
                Text("Dipakai untuk menjalankan n8n dan membuka dataset tugas (database/krisis_ram_komentar.csv).")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Data aplikasi") {
                Button("Tampilkan riwayat analisis di Finder") { NSWorkspace.shared.open(model.store.folder) }
            }
        }
        .formStyle(.grouped)
    }
}

private struct OllamaSettings: View {
    @AppStorage(Pref.ollamaURLKey) private var url = "http://127.0.0.1:11434"
    @AppStorage(Pref.modelKey) private var defaultModel = "qwen2.5:14b"
    @EnvironmentObject private var services: ServiceManager
    @EnvironmentObject private var model: AppModel

    var body: some View {
        Form {
            Section("Koneksi") {
                TextField("URL Ollama", text: $url)
                HStack {
                    StatusDot(status: services.ollama)
                    Text(services.ollama.label).foregroundStyle(.secondary)
                    Spacer()
                    Button("Tes koneksi") { Task { await services.checkOllama() } }
                }
            }
            Section("Model bawaan") {
                Picker("Model", selection: $defaultModel) {
                    ForEach(Array(Set(services.models + [defaultModel])).filter { !Classifier.spesialisKrisisRAM.contains($0) }.sorted(),
                            id: \.self) { Text($0).tag($0) }
                }
                .onChange(of: defaultModel) { _, new in model.draft.model = new }
                .onAppear { if Classifier.spesialisKrisisRAM.contains(defaultModel) { defaultModel = Pref.defaultModel } }
                Text("Dipakai untuk chat dan klasifikasi topik selain Krisis RAM. Kesimpulan memakai qwen3.5:4b-krisis-ram (fine-tune) atau qwen3.5:4b kalau terpasang.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section {
                modelOtomatis("Penilai sentimen Krisis RAM", Classifier.spesialisKrisisRAM[0],
                              cadangan: Classifier.spesialisKrisisRAM.dropFirst().first(where: services.models.contains) ?? "qwen2.5:14b")
                modelOtomatis("Peringkas komentar panjang", Classifier.modelPeringkas, cadangan: defaultModel)
                modelOtomatis("Penyusun kesimpulan", Summarizer.modelKesimpulan,
                              cadangan: Summarizer.kandidatKesimpulan.dropFirst().first(where: services.models.contains) ?? defaultModel)
            } header: {
                Text("Model otomatis")
            } footer: {
                Text("Dipilih app sendiri saat analisis. Model penilai hanya dipakai kalau topiknya mengandung “Krisis RAM”; penyusun kesimpulan dipakai untuk semua topik.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private func modelOtomatis(_ judul: String, _ nama: String, cadangan: String) -> some View {
        let ada = services.models.contains(nama)
        return LabeledContent(judul) {
            VStack(alignment: .trailing, spacing: 2) {
                Text(nama).font(.callout.monospaced()).textSelection(.enabled)
                Text(ada ? "terpasang" : "belum terpasang, memakai \(cadangan)")
                    .font(.caption).foregroundStyle(ada ? Color.secondary : Color.orange)
            }
        }
    }
}

private struct YouTubeSettings: View {
    @State private var key = ApiKeys.youtubeKey ?? ""
    @State private var saved = false

    var body: some View {
        Form {
            Section("YouTube Data API v3") {
                SecureField("API key", text: $key)
                HStack {
                    Button("Simpan") {
                        saved = ApiKeys.setYoutubeKey(key.trimmingCharacters(in: .whitespacesAndNewlines))
                    }
                    if !key.isEmpty {
                        Button("Hapus", role: .destructive) { key = ""; ApiKeys.setYoutubeKey(nil); saved = false }
                    }
                    if saved { Label("Tersimpan", systemImage: "checkmark.circle.fill").foregroundStyle(Color.accentColor) }
                }
                Text("API key disimpan di file lokal (Application Support/SentimenLab/config.json) yang hanya bisa dibaca akun Mac ini, tidak masuk repo. Buat key di Google Cloud Console, menu APIs & Services, lalu YouTube Data API v3.")
                    .font(.caption).foregroundStyle(.secondary)
                Link("Panduan resmi YouTube Data API", destination: URL(string: "https://developers.google.com/youtube/v3/getting-started")!)
            }
            Section("Reddit (tidak dipakai)") {
                Label("Tidak memenuhi syarat program Reddit for Researchers", systemImage: "xmark.circle")
                    .foregroundStyle(.secondary)
                Text("Menurut Responsible Builder Policy, riset dengan data Reddit wajib lewat program Reddit for Researchers (RFR), bukan Data API biasa. Balasan Reddit Support (8 Des 2026): RFR khusus riset pascasarjana atau dosen (tesis S2/S3, riset dosen, paper jurnal/konferensi); tugas kuliah dan karya S1 tidak memenuhi syarat. Data RFR juga hanya lewat BigQuery (telat 6 bulan, tanpa API). Karena itu Reddit tidak dipakai dan selalu dilewati.")
                    .font(.caption).foregroundStyle(.secondary)
                Link("Reddit for Researchers Program", destination: URL(string: "https://support.reddithelp.com/hc/en-us/articles/49381918834964-Reddit-for-Researchers-Program")!)
                Link("Responsible Builder Policy", destination: URL(string: "https://support.reddithelp.com/hc/en-us/articles/42728983564564-Responsible-Builder-Policy")!)
            }
            Section("Sumber tanpa kunci") {
                Text("Hacker News (HN Search API), Google News RSS, Bluesky (API publik), dan Mastodon (API publik) tidak memerlukan kunci.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}
