import Photos
import SwiftUI

struct LargeVideosView: View {
    @AppStorage("uploadServerURL") private var serverURL: String = ""

    @State private var videos: [VideoItem] = []
    @State private var selectedIds: Set<String> = []
    @State private var uploadedIds: Set<String> = []

    @State private var isScanning = false
    @State private var scanProgressText = ""

    @State private var isUploading = false
    @State private var uploadTitle = ""
    @State private var uploadProgress: Double = 0
    @State private var uploadDetail = ""
    @State private var uploader = VideoUploader()

    @State private var isExporting = false
    @State private var sharePayload: SharePayload?
    @State private var previewVideo: VideoItem?

    @State private var alertMessage: String?
    @State private var recentlyDeletedBanner: String?

    private var selectedVideos: [VideoItem] {
        videos.filter { selectedIds.contains($0.id) }
    }

    private var totalBytes: Int64 {
        videos.reduce(0) { $0 + $1.fileSize }
    }

    private var selectedBytes: Int64 {
        selectedVideos.reduce(0) { $0 + $1.fileSize }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if let banner = recentlyDeletedBanner {
                    HStack(spacing: 8) {
                        Image(systemName: "info.circle.fill")
                        Text(banner)
                            .font(.footnote)
                        Spacer()
                        Button {
                            recentlyDeletedBanner = nil
                        } label: {
                            Image(systemName: "xmark")
                                .font(.caption)
                        }
                    }
                    .padding(10)
                    .background(Color.orange.opacity(0.18))
                }

                if isScanning {
                    ProgressView(scanProgressText)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if videos.isEmpty {
                    ContentUnavailableView {
                        Label("No Videos Scanned", systemImage: "film.stack")
                    } description: {
                        Text("Tap Scan to rank all videos from largest to smallest.")
                    } actions: {
                        Button("Scan Videos") {
                            Task { await scanVideos() }
                        }
                        .buttonStyle(.borderedProminent)
                    }
                } else {
                    summaryHeader

                    if isUploading {
                        uploadProgressBanner
                    }

                    List {
                        ForEach(videos) { video in
                            videoRow(video)
                        }
                    }
                    .listStyle(.plain)

                    if !selectedIds.isEmpty {
                        actionBar
                    }
                }
            }
            .navigationTitle("Large Videos")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if !videos.isEmpty {
                        Button(selectedIds.count == videos.count ? "Clear" : "Select Top 10") {
                            if selectedIds.count == videos.count {
                                selectedIds.removeAll()
                            } else {
                                selectedIds = Set(videos.prefix(10).map(\.id))
                            }
                        }
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Task { await scanVideos() }
                    } label: {
                        Label("Scan", systemImage: "arrow.clockwise")
                    }
                    .disabled(isScanning || isUploading || isExporting)
                }
            }
            .sheet(item: $previewVideo) { video in
                VideoPreviewSheet(video: video)
            }
            .sheet(item: $sharePayload) { payload in
                ActivityShareSheet(items: payload.urls) {
                    cleanupTempFiles(payload.urls)
                }
            }
            .alert("ClearCleaner", isPresented: Binding(
                get: { alertMessage != nil },
                set: { if !$0 { alertMessage = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(alertMessage ?? "")
            }
            .task {
                if videos.isEmpty {
                    await scanVideos()
                }
            }
        }
    }

    private var summaryHeader: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(videos.count) videos • \(ByteFormatter.string(from: totalBytes))")
                    .font(.subheadline.weight(.semibold))
                if !selectedIds.isEmpty {
                    Text("\(selectedIds.count) selected • \(ByteFormatter.string(from: selectedBytes))")
                        .font(.caption)
                        .foregroundStyle(.blue)
                }
            }
            Spacer()
            if !uploadedIds.isEmpty {
                Button("Select Uploaded") {
                    selectedIds = uploadedIds.intersection(Set(videos.map(\.id)))
                }
                .font(.caption.weight(.medium))
            }
        }
        .padding(.horizontal)
        .padding(.vertical, 10)
        .background(Color(.secondarySystemBackground))
    }

    private var uploadProgressBanner: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(uploadTitle)
                    .font(.footnote.weight(.semibold))
                    .lineLimit(1)
                Spacer()
                Button("Cancel", role: .destructive) {
                    uploader.cancel()
                }
                .font(.footnote)
            }
            ProgressView(value: uploadProgress)
            Text(uploadDetail)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding(12)
        .background(Color.blue.opacity(0.1))
    }

    private func videoRow(_ video: VideoItem) -> some View {
        let isSelected = selectedIds.contains(video.id)
        let isUploaded = uploadedIds.contains(video.id)

        return HStack(spacing: 12) {
            Button {
                if isSelected {
                    selectedIds.remove(video.id)
                } else {
                    selectedIds.insert(video.id)
                }
            } label: {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(isSelected ? .blue : .secondary)
            }
            .buttonStyle(.plain)

            Button {
                previewVideo = video
            } label: {
                ZStack(alignment: .bottomTrailing) {
                    AssetThumbnailView(asset: video.asset, size: CGSize(width: 72, height: 72))
                        .cornerRadius(8)
                    Text(video.formattedDuration)
                        .font(.system(size: 10, weight: .semibold))
                        .padding(.horizontal, 4)
                        .padding(.vertical, 2)
                        .background(.black.opacity(0.72))
                        .foregroundStyle(.white)
                        .cornerRadius(4)
                        .padding(4)
                }
            }
            .buttonStyle(.plain)

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(video.formattedSize)
                        .font(.headline)
                    if isUploaded {
                        Text("UPLOADED")
                            .font(.system(size: 9, weight: .bold))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(Color.green.opacity(0.2))
                            .foregroundStyle(.green)
                            .cornerRadius(4)
                    }
                }
                Text(video.filename)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                HStack(spacing: 8) {
                    Text(video.resolutionText)
                    if let date = video.creationDate {
                        Text(date.formatted(date: .abbreviated, time: .omitted))
                    }
                }
                .font(.caption2)
                .foregroundStyle(.tertiary)
            }

            Spacer()
        }
        .padding(.vertical, 4)
    }

    private var actionBar: some View {
        HStack(spacing: 10) {
            Button {
                Task { await uploadSelectedToPC() }
            } label: {
                Label("Upload PC", systemImage: "wifi")
                    .font(.footnote.weight(.semibold))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .disabled(isUploading || isExporting)

            Button {
                Task { await shareSelected() }
            } label: {
                Label(isExporting ? "Exporting..." : "Cloud/Share", systemImage: "square.and.arrow.up")
                    .font(.footnote.weight(.semibold))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .disabled(isUploading || isExporting)

            Button(role: .destructive) {
                Task { await deleteSelected() }
            } label: {
                Label("Delete", systemImage: "trash")
                    .font(.footnote.weight(.semibold))
            }
            .buttonStyle(.bordered)
            .disabled(isUploading || isExporting)
        }
        .padding(12)
        .background(.ultraThinMaterial)
    }

    // MARK: - Actions

    private func scanVideos() async {
        isScanning = true
        scanProgressText = "Scanning videos..."
        let scanned = await PhotoLibraryService.shared.fetchVideosSortedBySize { current, total in
            Task { @MainActor in
                scanProgressText = "Scanning videos \(current)/\(total)..."
            }
        }
        videos = scanned
        selectedIds = selectedIds.intersection(Set(scanned.map(\.id)))
        isScanning = false
    }

    private func uploadSelectedToPC() async {
        guard !serverURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            alertMessage = "Set your Windows PC receiver URL in the Upload tab first (e.g. http://192.168.1.5:8080)."
            return
        }

        let targets = selectedVideos
        guard !targets.isEmpty else { return }

        isUploading = true
        var succeeded = 0

        for (index, video) in targets.enumerated() {
            uploadTitle = "Uploading \(index + 1)/\(targets.count): \(video.filename)"
            uploadProgress = 0
            uploadDetail = "Preparing \(video.formattedSize) file..."

            var tempURL: URL?
            do {
                let fileURL = try await PhotoLibraryService.shared.exportVideoToTempFile(asset: video.asset)
                tempURL = fileURL

                try await uploader.upload(
                    fileURL: fileURL,
                    to: serverURL,
                    filename: video.filename,
                    assetId: video.id
                ) { ratio, sent, total in
                    Task { @MainActor in
                        uploadProgress = ratio
                        uploadDetail = "\(ByteFormatter.string(from: sent)) / \(ByteFormatter.string(from: total))"
                    }
                }

                uploadedIds.insert(video.id)
                succeeded += 1
            } catch {
                if let url = tempURL {
                    try? FileManager.default.removeItem(at: url)
                }
                isUploading = false
                alertMessage = "Stopped after \(succeeded)/\(targets.count) uploads: \(error.localizedDescription)"
                return
            }

            if let url = tempURL {
                try? FileManager.default.removeItem(at: url)
            }
        }

        isUploading = false
        alertMessage = "Uploaded \(succeeded) video(s). Verify them on your PC, then tap Delete to free \(ByteFormatter.string(from: selectedBytes))."
    }

    private func shareSelected() async {
        let targets = selectedVideos
        guard !targets.isEmpty else { return }

        isExporting = true
        var exportedURLs: [URL] = []
        do {
            for video in targets {
                let url = try await PhotoLibraryService.shared.exportVideoToTempFile(asset: video.asset)
                exportedURLs.append(url)
            }
            sharePayload = SharePayload(urls: exportedURLs)
        } catch {
            cleanupTempFiles(exportedURLs)
            alertMessage = "Export failed: \(error.localizedDescription)"
        }
        isExporting = false
    }

    private func deleteSelected() async {
        let targets = selectedVideos
        guard !targets.isEmpty else { return }
        let bytesToFree = selectedBytes

        do {
            try await PhotoLibraryService.shared.deleteAssets(targets.map(\.asset))
            let removed = Set(targets.map(\.id))
            videos.removeAll { removed.contains($0.id) }
            selectedIds.subtract(removed)
            uploadedIds.subtract(removed)
            recentlyDeletedBanner = "Moved \(ByteFormatter.string(from: bytesToFree)) to Recently Deleted. Empty it in Photos to free space now."
        } catch {
            alertMessage = error.localizedDescription
        }
    }

    private func cleanupTempFiles(_ urls: [URL]) {
        for url in urls {
            try? FileManager.default.removeItem(at: url)
        }
    }
}
