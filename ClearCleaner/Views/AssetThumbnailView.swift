import AVKit
import Photos
import SwiftUI
import UIKit

struct AssetThumbnailView: View {
    let asset: PHAsset
    let size: CGSize
    @Environment(\.displayScale) private var displayScale
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            Color(.secondarySystemFill)
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                Image(systemName: asset.mediaType == .video ? "video" : "photo")
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: size.width, height: size.height)
        .clipped()
        .task(id: asset.localIdentifier) {
            let scale = max(1.0, displayScale)
            let target = CGSize(width: size.width * scale, height: size.height * scale)
            image = await PhotoLibraryService.shared.loadThumbnail(for: asset, targetSize: target)
        }
    }
}

struct VideoPreviewSheet: View {
    let video: VideoItem
    @Environment(\.dismiss) private var dismiss
    @State private var player: AVPlayer?
    @State private var isLoading = true

    var body: some View {
        NavigationStack {
            ZStack {
                Color.black.ignoresSafeArea()
                if let player {
                    VideoPlayer(player: player)
                        .ignoresSafeArea(edges: .bottom)
                } else if isLoading {
                    ProgressView("Loading video...")
                        .tint(.white)
                        .foregroundStyle(.white)
                } else {
                    Text("Unable to load video preview.")
                        .foregroundStyle(.white)
                }
            }
            .navigationTitle(video.formattedSize)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .task {
            if let avAsset = await PhotoLibraryService.shared.loadAVAsset(for: video.asset) {
                let p = AVPlayer(playerItem: AVPlayerItem(asset: avAsset))
                player = p
                p.play()
            }
            isLoading = false
        }
        .onDisappear {
            player?.pause()
            player = nil
        }
    }
}

struct SharePayload: Identifiable {
    let id = UUID()
    let urls: [URL]
}

struct ActivityShareSheet: UIViewControllerRepresentable {
    let items: [URL]
    var onComplete: (() -> Void)?

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: items, applicationActivities: nil)
        controller.completionWithItemsHandler = { _, _, _, _ in
            onComplete?()
        }
        return controller
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
