import SwiftUI
internal import Photos

struct PermissionDeniedView: View {
    let title: String
    let message: String
    let systemImage: String

    var body: some View {
        VStack(spacing: 20) {
            Image(systemName: systemImage)
                .font(.system(size: 56, weight: .thin))
                .foregroundStyle(.orange)
            Text(title)
                .font(.title3.bold())
            Text(message)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 40)
            Button {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            } label: {
                Text("Open Settings")
                    .font(.body.bold())
                    .padding(.horizontal, 24)
                    .padding(.vertical, 12)
                    .background(.blue)
                    .foregroundStyle(.white)
                    .clipShape(Capsule())
            }
        }
    }
}

struct PhotoPermissionView: View {
    @ObservedObject var photoService = PhotoLibraryService.shared

    var body: some View {
        switch photoService.authorizationStatus {
        case .denied, .restricted:
            PermissionDeniedView(
                title: "Photos Access Required",
                message: "SiteSnap needs access to your photo library to auto-sort your jobsite photos.",
                systemImage: "photo.circle"
            )
        default:
            EmptyView()
        }
    }
}
