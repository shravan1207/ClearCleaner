import AVFoundation
import Foundation
import Photos
import UIKit
import Vision

final class PhotoLibraryService {
    static let shared = PhotoLibraryService()
    private init() {}

    func authorizationStatus() -> PHAuthorizationStatus {
        PHPhotoLibrary.authorizationStatus(for: .readWrite)
    }

    func requestAuthorization() async -> PHAuthorizationStatus {
        await withCheckedContinuation { continuation in
            PHPhotoLibrary.requestAuthorization(for: .readWrite) { status in
                continuation.resume(returning: status)
            }
        }
    }

    // MARK: - Asset Size & Metadata

    static func fileSize(for asset: PHAsset) -> Int64 {
        let resources = PHAssetResource.assetResources(for: asset)
        var total: Int64 = 0
        let fileSizeSel = NSSelectorFromString("fileSize")
        for resource in resources {
            guard resource.responds(to: fileSizeSel) else { continue }
            if let size = resource.value(forKey: "fileSize") as? Int64 {
                total += size
            } else if let num = resource.value(forKey: "fileSize") as? NSNumber {
                total += num.int64Value
            }
        }
        return total
    }

    static func preferredVideoResource(for asset: PHAsset) -> PHAssetResource? {
        let resources = PHAssetResource.assetResources(for: asset)
        return resources.first(where: { $0.type == .fullSizeVideo })
            ?? resources.first(where: { $0.type == .video })
            ?? resources.first
    }

    // MARK: - Scan Large Videos

    func fetchVideosSortedBySize(progress: @escaping (Int, Int) -> Void) async -> [VideoItem] {
        await Task.detached(priority: .userInitiated) {
            let options = PHFetchOptions()
            options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
            let result = PHAsset.fetchAssets(with: .video, options: options)
            let total = result.count
            var items: [VideoItem] = []
            items.reserveCapacity(total)

            result.enumerateObjects { asset, idx, _ in
                let resources = PHAssetResource.assetResources(for: asset)
                var size: Int64 = 0
                let fileSizeSel = NSSelectorFromString("fileSize")
                for r in resources {
                    guard r.responds(to: fileSizeSel) else { continue }
                    if let v = r.value(forKey: "fileSize") as? Int64 {
                        size += v
                    } else if let n = r.value(forKey: "fileSize") as? NSNumber {
                        size += n.int64Value
                    }
                }
                let primary = resources.first(where: { $0.type == .fullSizeVideo })
                    ?? resources.first(where: { $0.type == .video })
                    ?? resources.first
                let filename = primary?.originalFilename ?? "video_\(idx).mov"

                items.append(VideoItem(
                    id: asset.localIdentifier,
                    asset: asset,
                    fileSize: size,
                    duration: asset.duration,
                    width: asset.pixelWidth,
                    height: asset.pixelHeight,
                    creationDate: asset.creationDate,
                    filename: filename
                ))

                if idx % 20 == 0 || idx == total - 1 {
                    progress(idx + 1, total)
                }
            }

            items.sort { $0.fileSize > $1.fileSize }
            return items
        }.value
    }

    // MARK: - Scan Similar Photos (On-Device Vision Feature Prints)

    /// Scans local image assets and clusters visually similar photos using Vision feature prints.
    /// Lower `distanceThreshold` means stricter matching (e.g., 0.35 = near identical, 0.55 = similar shots).
    func findSimilarPhotos(
        distanceThreshold: Float = 0.45,
        deepScan: Bool = false,
        maxWindow: Int = 80,
        progress: @escaping (Int, Int) -> Void
    ) async -> [SimilarPhotoGroup] {
        await Task.detached(priority: .userInitiated) {
            let options = PHFetchOptions()
            options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
            let result = PHAsset.fetchAssets(with: .image, options: options)
            let total = result.count
            if total < 2 {
                progress(total, total)
                return []
            }

            struct FeatureEntry {
                let asset: PHAsset
                let observation: VNFeaturePrintObservation
                let fileSize: Int64
            }

            let manager = PHImageManager.default()
            let reqOptions = PHImageRequestOptions()
            reqOptions.isSynchronous = true
            reqOptions.deliveryMode = .fastFormat
            reqOptions.resizeMode = .fast
            reqOptions.isNetworkAccessAllowed = false // keep scan fast & offline

            let targetSize = CGSize(width: 299, height: 299)
            var entries: [FeatureEntry] = []
            entries.reserveCapacity(total)

            for i in 0..<total {
                let asset = result.object(at: i)
                autoreleasepool {
                    var cgImageResult: CGImage?
                    manager.requestImage(
                        for: asset,
                        targetSize: targetSize,
                        contentMode: .aspectFill,
                        options: reqOptions
                    ) { image, _ in
                        cgImageResult = image?.cgImage
                    }

                    guard let cgImage = cgImageResult else { return }
                    let request = VNGenerateImageFeaturePrintRequest()
                    let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
                    do {
                        try handler.perform([request])
                        if let obs = request.results?.first as? VNFeaturePrintObservation {
                            let size = PhotoLibraryService.fileSize(for: asset)
                            entries.append(FeatureEntry(asset: asset, observation: obs, fileSize: size))
                        }
                    } catch {
                        // Skip unreadable image
                    }
                }

                if i % 15 == 0 || i == total - 1 {
                    progress(i + 1, total)
                }
            }

            // Cluster similar photos using greedy grouping (fast and deterministic)
            var visited = Array(repeating: false, count: entries.count)
            var groups: [SimilarPhotoGroup] = []

            for i in 0..<entries.count {
                if visited[i] { continue }
                visited[i] = true

                var clusterIndices: [Int] = [i]
                var distances: [Int: Float] = [i: 0]

                let upperBound = deepScan ? entries.count : min(entries.count, i + maxWindow)
                for j in (i + 1)..<upperBound {
                    if visited[j] { continue }
                    var distance: Float = .greatestFiniteMagnitude
                    do {
                        try entries[i].observation.computeDistance(&distance, to: entries[j].observation)
                        if distance <= distanceThreshold {
                            visited[j] = true
                            clusterIndices.append(j)
                            distances[j] = distance
                        }
                    } catch {
                        continue
                    }
                }

                if clusterIndices.count >= 2 {
                    // Pick the best photo to keep: highest pixel count, then largest file size, then newest date
                    let bestIdx = clusterIndices.max { a, b in
                        let pa = Int64(entries[a].asset.pixelWidth) * Int64(entries[a].asset.pixelHeight)
                        let pb = Int64(entries[b].asset.pixelWidth) * Int64(entries[b].asset.pixelHeight)
                        if pa != pb { return pa < pb }
                        if entries[a].fileSize != entries[b].fileSize {
                            return entries[a].fileSize < entries[b].fileSize
                        }
                        let da = entries[a].asset.creationDate ?? .distantPast
                        let db = entries[b].asset.creationDate ?? .distantPast
                        return da < db
                    } ?? i

                    let items = clusterIndices.map { idx -> PhotoItem in
                        let e = entries[idx]
                        return PhotoItem(
                            id: e.asset.localIdentifier,
                            asset: e.asset,
                            fileSize: e.fileSize,
                            width: e.asset.pixelWidth,
                            height: e.asset.pixelHeight,
                            creationDate: e.asset.creationDate,
                            distanceFromKeep: distances[idx] ?? 0
                        )
                    }.sorted { lhs, rhs in
                        if lhs.id == entries[bestIdx].asset.localIdentifier { return true }
                        if rhs.id == entries[bestIdx].asset.localIdentifier { return false }
                        return lhs.fileSize > rhs.fileSize
                    }

                    groups.append(SimilarPhotoGroup(
                        id: entries[bestIdx].asset.localIdentifier,
                        items: items,
                        keepId: entries[bestIdx].asset.localIdentifier
                    ))
                }
            }

            groups.sort { $0.estimatedSavingsBytes > $1.estimatedSavingsBytes }
            return groups
        }.value
    }

    // MARK: - Thumbnails & Video Playback

    func loadThumbnail(for asset: PHAsset, targetSize: CGSize) async -> UIImage? {
        await withCheckedContinuation { continuation in
            let options = PHImageRequestOptions()
            options.deliveryMode = .opportunistic
            options.resizeMode = .fast
            options.isNetworkAccessAllowed = true
            var resumed = false

            PHImageManager.default().requestImage(
                for: asset,
                targetSize: targetSize,
                contentMode: .aspectFill,
                options: options
            ) { image, info in
                let isDegraded = (info?[PHImageResultIsDegradedKey] as? Bool) ?? false
                if !isDegraded && !resumed {
                    resumed = true
                    continuation.resume(returning: image)
                }
            }
        }
    }

    func loadAVAsset(for asset: PHAsset) async -> AVAsset? {
        await withCheckedContinuation { continuation in
            let options = PHVideoRequestOptions()
            options.isNetworkAccessAllowed = true
            options.deliveryMode = .automatic
            PHImageManager.default().requestAVAsset(forVideo: asset, options: options) { avAsset, _, _ in
                continuation.resume(returning: avAsset)
            }
        }
    }

    // MARK: - Export Video to Temp File for Upload / Share

    func exportVideoToTempFile(asset: PHAsset) async throws -> URL {
        guard let resource = PhotoLibraryService.preferredVideoResource(for: asset) else {
            throw NSError(
                domain: "ClearCleaner",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: "No video resource found for asset."]
            )
        }

        let safeName = resource.originalFilename
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "\\", with: "_")
        let exportDir = FileManager.default.temporaryDirectory.appendingPathComponent("ClearCleanerExports", isDirectory: true)
        try FileManager.default.createDirectory(at: exportDir, withIntermediateDirectories: true)

        let destinationURL = exportDir.appendingPathComponent("\(UUID().uuidString.prefix(8))_\(safeName)")
        if FileManager.default.fileExists(atPath: destinationURL.path) {
            try? FileManager.default.removeItem(at: destinationURL)
        }

        let options = PHAssetResourceRequestOptions()
        options.isNetworkAccessAllowed = true

        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            PHAssetResourceManager.default().writeData(
                for: resource,
                toFile: destinationURL,
                options: options
            ) { error in
                if let error = error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume(returning: ())
                }
            }
        }

        return destinationURL
    }

    // MARK: - Album Queue for Direct YouTube App Upload (Zero Extra Storage)

    static let youtubeQueueAlbumTitle = "Upload to YouTube"

    private func fetchOrCreateAlbum(named title: String) async throws -> PHAssetCollection {
        let fetchOptions = PHFetchOptions()
        fetchOptions.predicate = NSPredicate(format: "title = %@", title)
        let existing = PHAssetCollection.fetchAssetCollections(with: .album, subtype: .albumRegular, options: fetchOptions)
        if let first = existing.firstObject {
            return first
        }

        var localId: String?
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            var placeholder: PHObjectPlaceholder?
            PHPhotoLibrary.shared().performChanges({
                let request = PHAssetCollectionChangeRequest.creationRequestForAssetCollection(withTitle: title)
                placeholder = request.placeholderForCreatedAssetCollection
            }) { success, error in
                if let error = error {
                    continuation.resume(throwing: error)
                } else if !success {
                    continuation.resume(throwing: NSError(
                        domain: "iPhoneCleanerPro",
                        code: 3,
                        userInfo: [NSLocalizedDescriptionKey: "Could not create the '\(title)' Photos album."]
                    ))
                } else {
                    localId = placeholder?.localIdentifier
                    continuation.resume(returning: ())
                }
            }
        }

        guard let id = localId,
              let created = PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: [id], options: nil).firstObject else {
            throw NSError(
                domain: "iPhoneCleanerPro",
                code: 4,
                userInfo: [NSLocalizedDescriptionKey: "Could not load the newly created '\(title)' album."]
            )
        }
        return created
    }

    func fetchAlbumAssetIds(named title: String = youtubeQueueAlbumTitle) -> Set<String> {
        let fetchOptions = PHFetchOptions()
        fetchOptions.predicate = NSPredicate(format: "title = %@", title)
        guard let album = PHAssetCollection.fetchAssetCollections(with: .album, subtype: .albumRegular, options: fetchOptions).firstObject else {
            return []
        }
        let assets = PHAsset.fetchAssets(in: album, options: nil)
        var ids = Set<String>()
        ids.reserveCapacity(assets.count)
        assets.enumerateObjects { asset, _, _ in
            ids.insert(asset.localIdentifier)
        }
        return ids
    }

    @discardableResult
    func addAssetsToYouTubeAlbum(_ assets: [PHAsset]) async throws -> Int {
        guard !assets.isEmpty else { return 0 }
        let album = try await fetchOrCreateAlbum(named: Self.youtubeQueueAlbumTitle)

        let existing = PHAsset.fetchAssets(in: album, options: nil)
        var existingIds = Set<String>()
        existing.enumerateObjects { asset, _, _ in
            existingIds.insert(asset.localIdentifier)
        }

        let toAdd = assets.filter { !existingIds.contains($0.localIdentifier) }
        guard !toAdd.isEmpty else { return 0 }

        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            PHPhotoLibrary.shared().performChanges({
                if let request = PHAssetCollectionChangeRequest(for: album) {
                    request.addAssets(toAdd as NSArray)
                }
            }) { success, error in
                if let error = error {
                    continuation.resume(throwing: error)
                } else if !success {
                    continuation.resume(throwing: NSError(
                        domain: "iPhoneCleanerPro",
                        code: 5,
                        userInfo: [NSLocalizedDescriptionKey: "Could not add videos to '\(Self.youtubeQueueAlbumTitle)' album."]
                    ))
                } else {
                    continuation.resume(returning: ())
                }
            }
        }
        return toAdd.count
    }

    func clearYouTubeAlbum() async throws {
        let fetchOptions = PHFetchOptions()
        fetchOptions.predicate = NSPredicate(format: "title = %@", Self.youtubeQueueAlbumTitle)
        guard let album = PHAssetCollection.fetchAssetCollections(with: .album, subtype: .albumRegular, options: fetchOptions).firstObject else {
            return
        }
        let assets = PHAsset.fetchAssets(in: album, options: nil)
        guard assets.count > 0 else { return }

        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            PHPhotoLibrary.shared().performChanges({
                if let request = PHAssetCollectionChangeRequest(for: album) {
                    request.removeAssets(assets)
                }
            }) { success, error in
                if let error = error {
                    continuation.resume(throwing: error)
                } else if !success {
                    continuation.resume(throwing: NSError(
                        domain: "iPhoneCleanerPro",
                        code: 6,
                        userInfo: [NSLocalizedDescriptionKey: "Could not clear '\(Self.youtubeQueueAlbumTitle)' album."]
                    ))
                } else {
                    continuation.resume(returning: ())
                }
            }
        }
    }

    // MARK: - Delete Assets

    func deleteAssets(_ assets: [PHAsset]) async throws {
        guard !assets.isEmpty else { return }
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            PHPhotoLibrary.shared().performChanges({
                PHAssetChangeRequest.deleteAssets(assets as NSArray)
            }) { success, error in
                if let error = error {
                    continuation.resume(throwing: error)
                } else if !success {
                    continuation.resume(throwing: NSError(
                        domain: "ClearCleaner",
                        code: 2,
                        userInfo: [NSLocalizedDescriptionKey: "Deletion was cancelled."]
                    ))
                } else {
                    continuation.resume(returning: ())
                }
            }
        }
    }
}
