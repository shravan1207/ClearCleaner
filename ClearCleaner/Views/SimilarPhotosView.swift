import Photos
import SwiftUI

struct SimilarPhotosView: View {
    @State private var groups: [SimilarPhotoGroup] = []
    @State private var selectedIds: Set<String> = []
    @State private var isScanning = false
    @State private var scanProgressText = ""

    @State private var distanceThreshold: Double = 0.45
    @State private var deepScan = false

    @State private var alertMessage: String?
    @State private var recentlyDeletedBanner: String?

    private var selectedPhotoItems: [PhotoItem] {
        groups.flatMap(\.items).filter { selectedIds.contains($0.id) }
    }

    private var selectedBytes: Int64 {
        selectedPhotoItems.reduce(0) { $0 + $1.fileSize }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                scanControls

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
                } else if groups.isEmpty {
                    ContentUnavailableView {
                        Label("No Similar Groups Found", systemImage: "square.on.square")
                    } description: {
                        Text("Tap Scan to group visually similar photos on-device using Apple Vision. Try raising the threshold if nothing matches.")
                    } actions: {
                        Button("Scan Photos") {
                            Task { await scanSimilarPhotos() }
                        }
                        .buttonStyle(.borderedProminent)
                    }
                } else {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 16) {
                            ForEach(Array(groups.enumerated()), id: \.element.id) { index, group in
                                groupCard(index: index + 1, group: group)
                            }
                        }
                        .padding()
                    }

                    if !selectedIds.isEmpty {
                        deleteBar
                    }
                }
            }
            .navigationTitle("Similar Photos")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Task { await scanSimilarPhotos() }
                    } label: {
                        Label("Scan", systemImage: "arrow.clockwise")
                    }
                    .disabled(isScanning)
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
        }
    }

    private var scanControls: some View {
        VStack(spacing: 8) {
            HStack {
                Text("Sensitivity")
                    .font(.caption.weight(.medium))
                Slider(value: $distanceThreshold, in: 0.25...0.70, step: 0.05)
                Text(String(format: "%.2f", distanceThreshold))
                    .font(.caption.monospacedDigit())
                    .frame(width: 34)
            }
            HStack {
                Toggle("Deep scan (all dates, slower)", isOn: $deepScan)
                    .font(.caption)
                Spacer()
                Button("Scan") {
                    Task { await scanSimilarPhotos() }
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(isScanning)
            }
        }
        .padding(.horizontal)
        .padding(.vertical, 10)
        .background(Color(.secondarySystemBackground))
    }

    private func groupCard(index: Int, group: SimilarPhotoGroup) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Group \(index) • \(group.items.count) photos")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Text("Save ~\(ByteFormatter.string(from: group.estimatedSavingsBytes))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(group.items) { item in
                        photoTile(item: item, isKeep: item.id == group.keepId)
                    }
                }
            }
        }
        .padding(12)
        .background(Color(.secondarySystemBackground))
        .cornerRadius(12)
    }

    private func photoTile(item: PhotoItem, isKeep: Bool) -> some View {
        let isSelected = selectedIds.contains(item.id)

        return Button {
            if isSelected {
                selectedIds.remove(item.id)
            } else {
                selectedIds.insert(item.id)
            }
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                ZStack(alignment: .topTrailing) {
                    AssetThumbnailView(asset: item.asset, size: CGSize(width: 112, height: 112))
                        .cornerRadius(8)
                        .overlay(
                            RoundedRectangle(cornerRadius: 8)
                                .stroke(isSelected ? Color.red : (isKeep ? Color.green : Color.clear), lineWidth: 3)
                        )

                    Image(systemName: isSelected ? "checkmark.circle.fill" : (isKeep ? "star.circle.fill" : "circle"))
                        .font(.title3)
                        .foregroundStyle(isSelected ? .red : (isKeep ? .green : .white))
                        .shadow(radius: 2)
                        .padding(6)
                }

                HStack {
                    Text(isKeep ? "KEEP" : item.formattedSize)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(isKeep ? .green : .primary)
                    Spacer()
                    Text("\(item.width)×\(item.height)")
                        .font(.system(size: 9))
                        .foregroundStyle(.secondary)
                }
                .frame(width: 112)
            }
        }
        .buttonStyle(.plain)
    }

    private var deleteBar: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(selectedIds.count) photos selected")
                    .font(.subheadline.weight(.semibold))
                Text("Est. \(ByteFormatter.string(from: selectedBytes))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button(role: .destructive) {
                Task { await deleteSelectedPhotos() }
            } label: {
                Label("Delete", systemImage: "trash")
                    .font(.subheadline.weight(.semibold))
            }
            .buttonStyle(.borderedProminent)
            .tint(.red)
        }
        .padding(12)
        .background(.ultraThinMaterial)
    }

    private func scanSimilarPhotos() async {
        isScanning = true
        scanProgressText = "Preparing Vision scan..."
        let result = await PhotoLibraryService.shared.findSimilarPhotos(
            distanceThreshold: Float(distanceThreshold),
            deepScan: deepScan
        ) { current, total in
            Task { @MainActor in
                scanProgressText = "Analyzing photo \(current)/\(total)..."
            }
        }
        groups = result
        // Pre-select duplicates (everything except the best "KEEP" photo in each group)
        selectedIds = Set(result.flatMap { $0.removableItems.map(\.id) })
        isScanning = false
    }

    private func deleteSelectedPhotos() async {
        let targets = selectedPhotoItems
        guard !targets.isEmpty else { return }
        let freedBytes = selectedBytes

        do {
            try await PhotoLibraryService.shared.deleteAssets(targets.map(\.asset))
            let removed = Set(targets.map(\.id))
            groups = groups.compactMap { group in
                let remaining = group.items.filter { !removed.contains($0.id) }
                guard remaining.count >= 2 else { return nil }
                let nextKeep = remaining.contains(where: { $0.id == group.keepId }) ? group.keepId : remaining[0].id
                return SimilarPhotoGroup(id: group.id, items: remaining, keepId: nextKeep)
            }
            selectedIds.subtract(removed)
            recentlyDeletedBanner = "Moved \(targets.count) photos (\(ByteFormatter.string(from: freedBytes))) to Recently Deleted. Empty it in Photos to free space now."
        } catch {
            alertMessage = error.localizedDescription
        }
    }
}
