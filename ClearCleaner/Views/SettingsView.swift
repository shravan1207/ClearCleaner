import SwiftUI
import UIKit

struct SettingsView: View {
    @AppStorage("uploadServerURL") private var serverURL: String = ""

    @State private var connectionStatus: String = ""
    @State private var isTesting = false
    @State private var cacheSizeBytes: Int64 = 0
    @State private var ytAlbumCount: Int = 0
    @State private var ytAlbumMessage: String = ""

    var body: some View {
        NavigationView {
            Form {
                Section {
                    Button {
                        openURL(primary: "youtube://", fallback: "https://www.youtube.com")
                    } label: {
                        Label("Open YouTube App", systemImage: "play.rectangle.fill")
                            .foregroundStyle(.red)
                    }

                    Button {
                        openURL(primary: "ytstudio://", fallback: "https://studio.youtube.com")
                    } label: {
                        Label("Open YouTube Studio", systemImage: "slider.horizontal.3")
                    }

                    HStack {
                        Text("\"Upload to YouTube\" album")
                        Spacer()
                        Text("\(ytAlbumCount) video(s)")
                            .foregroundStyle(.secondary)
                    }

                    Button("Clear Album List (keeps originals)") {
                        Task {
                            do {
                                try await PhotoLibraryService.shared.clearYouTubeAlbum()
                                ytAlbumCount = 0
                                ytAlbumMessage = "Album list cleared. Original videos are still in Photos."
                            } catch {
                                ytAlbumMessage = error.localizedDescription
                            }
                        }
                    }
                    .disabled(ytAlbumCount == 0)

                    if !ytAlbumMessage.isEmpty {
                        Text(ytAlbumMessage)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    Text("YouTube Multi-Account Upload")
                } footer: {
                    Text("No Google Cloud setup or daily upload limit. In Large Videos, select videos → tap YouTube to add them to the \"Upload to YouTube\" album (uses zero extra storage), then tap Open YouTube → + → Upload a video → Albums → \"Upload to YouTube\". Switch accounts freely inside YouTube.")
                }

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
                    Text("Run tools/windows_receiver.py on your Windows PC on the same Wi-Fi, then paste the URL it prints here. Streams 4K videos straight to your PC with no cloud limit.")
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
                    Text("1. Select your largest videos in Large Videos → tap YouTube (or PC / Share).")
                    Text("2. Upload in YouTube (switch accounts anytime) and verify they finished.")
                    Text("3. Return to iPhone Cleaner Pro → Select YT → Delete.")
                    Text("4. Open Photos → Utilities → Recently Deleted → Delete All to reclaim the gigabytes immediately.")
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
                ytAlbumCount = PhotoLibraryService.shared.fetchAlbumAssetIds().count
            }
        }
        .navigationViewStyle(.stack)
    }

    private func openURL(primary: String, fallback: String) {
        if let appURL = URL(string: primary), UIApplication.shared.canOpenURL(appURL) {
            UIApplication.shared.open(appURL)
        } else if let webURL = URL(string: fallback) {
            UIApplication.shared.open(webURL)
        }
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
