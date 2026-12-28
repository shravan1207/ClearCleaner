import Foundation
import Photos

enum ByteFormatter {
    static func string(from bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: max(0, bytes), countStyle: .file)
    }

    static func durationString(from seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded()))
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        if h > 0 {
            return String(format: "%d:%02d:%02d", h, m, s)
        }
        return String(format: "%d:%02d", m, s)
    }
}

struct VideoItem: Identifiable, Hashable {
    let id: String
    let asset: PHAsset
    let fileSize: Int64
    let duration: TimeInterval
    let width: Int
    let height: Int
    let creationDate: Date?
    let filename: String
    var isUploaded: Bool = false

    var formattedSize: String { ByteFormatter.string(from: fileSize) }
    var formattedDuration: String { ByteFormatter.durationString(from: duration) }
    var resolutionText: String { "\(width)×\(height)" }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }

    static func == (lhs: VideoItem, rhs: VideoItem) -> Bool {
        lhs.id == rhs.id && lhs.isUploaded == rhs.isUploaded
    }
}

struct PhotoItem: Identifiable, Hashable {
    let id: String
    let asset: PHAsset
    let fileSize: Int64
    let width: Int
    let height: Int
    let creationDate: Date?
    let distanceFromKeep: Float

    var formattedSize: String { ByteFormatter.string(from: fileSize) }
    var pixelCount: Int64 { Int64(width) * Int64(height) }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }

    static func == (lhs: PhotoItem, rhs: PhotoItem) -> Bool {
        lhs.id == rhs.id
    }
}

struct SimilarPhotoGroup: Identifiable {
    let id: String
    let items: [PhotoItem]
    let keepId: String

    var removableItems: [PhotoItem] {
        items.filter { $0.id != keepId }
    }

    var estimatedSavingsBytes: Int64 {
        removableItems.reduce(0) { $0 + $1.fileSize }
    }
}
