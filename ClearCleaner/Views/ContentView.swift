import Photos
import SwiftUI

struct ContentView: View {
    @State private var authStatus: PHAuthorizationStatus = PhotoLibraryService.shared.authorizationStatus()

    var body: some View {
        Group {
            switch authStatus {
            case .authorized, .limited:
                TabView {
                    LargeVideosView()
                        .tabItem {
                            Label("Large Videos", systemImage: "film.stack")
                        }

                    SimilarPhotosView()
                        .tabItem {
                            Label("Similar Photos", systemImage: "square.on.square")
                        }

                    SettingsView()
                        .tabItem {
                            Label("Upload", systemImage: "icloud.and.arrow.up")
                        }
                }
            default:
                permissionView
            }
        }
        .onAppear {
            authStatus = PhotoLibraryService.shared.authorizationStatus()
        }
    }

    private var permissionView: some View {
        VStack(spacing: 20) {
            Image(systemName: "photo.stack.fill")
                .font(.system(size: 56))
                .foregroundStyle(.blue)

            Text("iPhone Cleaner Pro")
                .font(.largeTitle.bold())

            Text("Scan your library on-device to find similar photos, sort videos by file size, and upload large videos directly over Wi-Fi or to any cloud app.")
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 28)

            if authStatus == .denied || authStatus == .restricted {
                Button("Open Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                }
                .buttonStyle(.borderedProminent)
            } else {
                Button("Allow Photo Access") {
                    Task {
                        authStatus = await PhotoLibraryService.shared.requestAuthorization()
                    }
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding()
    }
}
