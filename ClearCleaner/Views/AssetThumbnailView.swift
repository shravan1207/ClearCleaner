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

struct EmptyStateView: View {
    let title: String
    let systemImage: String
    let description: String
    var actionTitle: String?
    var action: (() -> Void)?

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: systemImage)
                .font(.system(size: 46))
                .foregroundStyle(.secondary)
            Text(title)
                .font(.title3.weight(.semibold))
                .multilineTextAlignment(.center)
            Text(description)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 28)
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .buttonStyle(.borderedProminent)
                    .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding()
    }
}

struct VideoPreviewSheet: View {
    let video: VideoItem
    @Environment(\.dismiss) private var dismiss
    @State private var player: AVPlayer?
    @State private var isLoading = true

    var body: some View {
        NavigationView {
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
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .navigationViewStyle(.stack)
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
