import SwiftUI
import SwiftData

struct UnassignedPhotosView: View {
    let photos: [PhotoEntry]
    private let columns = [GridItem(.adaptive(minimum: 100, maximum: 140), spacing: 4)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("These photos have no GPS data or don't match any project location. Tap to assign them manually.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal)

                LazyVGrid(columns: columns, spacing: 4) {
                    ForEach(photos) { photo in
                        NavigationLink(destination: PhotoDetailView(entry: photo)) {
                            Color.clear
                                .aspectRatio(1, contentMode: .fit)
                                .overlay(
                                    PhotoThumbnailView(entry: photo)
                                        .clipped()
                                )
                                .clipShape(RoundedRectangle(cornerRadius: 6))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 12)
            }
            .padding(.top)
        }
        .navigationTitle("Unassigned (\(photos.count))")
        .navigationBarTitleDisplayMode(.inline)
    }
}
