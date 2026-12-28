import SwiftUI

struct SettingsView: View {
    @AppStorage("uploadServerURL") private var serverURL: String = ""
    @State private var connectionStatus: String = ""
    @State private var isTesting = false
    @State private var cacheSizeBytes: Int64 = 0

    var body: some View {
        NavigationView {
            Form {
                Section {
                    TextField("http://192.168.1.5:8080", text: $serverURL)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()

                    Button {
                        Task { await testConnection() }
                    } label: {
                        HStack {
                            Text("Test PC Receiver Connection")
                            Spacer()
                            if isTesting {
                                ProgressView()
                            }
                        }
                    }
                    .disabled(isTesting || serverURL.trimmingCharacters(in: .whitespaces).isEmpty)

                    if !connectionStatus.isEmpty {
                        Text(connectionStatus)
                            .font(.caption)
                            .foregroundStyle(connectionStatus.hasPrefix("Connected") ? .green : .red)
                    }
                } header: {
                    Text("Direct Wi-Fi Upload (Windows PC)")
                } footer: {
                    Text("Run tools/windows_receiver.py on your Windows PC on the same Wi-Fi, then paste the URL it prints here. Streams 4K videos straight to your PC without cloud limits.")
                }

                Section {
                    HStack {
                        Text("Temporary export cache")
                        Spacer()
                        Text(ByteFormatter.string(from: cacheSizeBytes))
                            .foregroundStyle(.secondary)
                    }
                    Button("Clear Export Cache", role: .destructive) {
                        clearExportCache()
                    }
                } header: {
                    Text("Storage")
                }

                Section {
                    Text("1. Upload your largest videos to your PC (or tap Cloud/Share to save to Google Drive, OneDrive, Dropbox, or iCloud Drive).")
                    Text("2. Verify the files arrived safely, then delete them in iPhone Cleaner Pro.")
                    Text("3. Open Photos → Utilities → Recently Deleted → Delete All to reclaim the gigabytes immediately.")
                } header: {
                    Text("Fastest Cleanup Checklist")
                }
                .font(.footnote)

                Section {
                    Text("iOS 15.0 or later (iOS 15, 16, 17, 18, and iOS 26)")
                    Text("Supports iPhone 6s / 6s Plus, SE (1st–3rd gen), 7, 8, X, XR, XS, 11, 12, 13, 14, 15, 16 / 16e, 17 / 17e / Air / Pro / Pro Max.")
                } header: {
                    Text("Compatibility")
                }
                .font(.footnote)
            }
            .navigationTitle("Upload Settings")
            .onAppear {
                refreshCacheSize()
            }
        }
        .navigationViewStyle(.stack)
    }

    private func testConnection() async {
        isTesting = true
        connectionStatus = ""
        let trimmed = serverURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalized = trimmed.hasSuffix("/") ? String(trimmed.dropLast()) : trimmed
        guard let url = URL(string: "\(normalized)/health") else {
            connectionStatus = "Invalid URL format."
            isTesting = false
            return
        }

        do {
            let (data, response) = try await URLSession.shared.data(from: url)
            if let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) {
                let text = String(data: data, encoding: .utf8) ?? "OK"
                connectionStatus = "Connected: \(text.trimmingCharacters(in: .whitespacesAndNewlines))"
            } else {
                connectionStatus = "Server responded with unexpected status."
            }
        } catch {
            connectionStatus = "Failed: \(error.localizedDescription)"
        }
        isTesting = false
    }

    private func refreshCacheSize() {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("ClearCleanerExports", isDirectory: true)
        guard let files = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.fileSizeKey]) else {
            cacheSizeBytes = 0
            return
        }
        cacheSizeBytes = files.reduce(0) { sum, url in
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            return sum + Int64(size)
        }
    }

    private func clearExportCache() {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("ClearCleanerExports", isDirectory: true)
        try? FileManager.default.removeItem(at: dir)
        refreshCacheSize()
    }
}
