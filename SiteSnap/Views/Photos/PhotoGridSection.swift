import SwiftUI

struct PhotoGridSection: View {
    let photos: [PhotoEntry]
    var selectionMode: Bool = false
    var selectedIDs: Binding<Set<UUID>> = .constant([])

    private let columns = [GridItem(.adaptive(minimum: 100, maximum: 140), spacing: 4)]

    var body: some View {
        LazyVGrid(columns: columns, spacing: 4) {
            ForEach(photos) { photo in
                let isSelected = selectedIDs.wrappedValue.contains(photo.id)
                Group {
                    if selectionMode {
                        Button {
                            var ids = selectedIDs.wrappedValue
                            if isSelected { ids.remove(photo.id) } else { ids.insert(photo.id) }
                            selectedIDs.wrappedValue = ids
                        } label: {
                            thumbnailCell(photo: photo, isSelected: isSelected)
                        }
                        .buttonStyle(.plain)
                    } else {
                        NavigationLink(destination: PhotoDetailView(entry: photo)) {
                            thumbnailCell(photo: photo, isSelected: false)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func thumbnailCell(photo: PhotoEntry, isSelected: Bool) -> some View {
        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .overlay(
                PhotoThumbnailView(entry: photo)
                    .clipped()
            )
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .overlay(alignment: .bottomLeading) {
                if let tag = photo.tag {
                    TagBadge(tag: tag).padding(5)
                } else if let custom = photo.customTagRef {
                    CustomTagBadge(tag: custom).padding(5)
                }
            }
            .overlay(alignment: .topTrailing) {
                HStack(spacing: 3) {
                    if let notes = photo.notes, !notes.isEmpty {
                        Image(systemName: "note.text")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(4)
                            .background(.black.opacity(0.45))
                            .clipShape(Circle())
                    }
                    if photo.annotationData != nil || photo.cloudAnnotationURL != nil {
                        Image(systemName: "pencil.tip")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(4)
                            .background(.black.opacity(0.45))
                            .clipShape(Circle())
                    }
                }
                .padding(5)
            }
            .overlay(alignment: .topLeading) {
                if selectionMode {
                    SelectionCircle(isSelected: isSelected).padding(5)
                }
            }
            .opacity(selectionMode && isSelected ? 0.8 : 1.0)
    }
}

// MARK: - Thumbnail (image only, no overlays)

struct PhotoThumbnailView: View {
    let entry: PhotoEntry
    @State private var image: UIImage?
    @State private var isLoading = true

    private func loadThumbnail() async -> UIImage? {
        // 1. Local annotation
        if let data = entry.annotationData { return UIImage(data: data) }
        // 2. Local photo library
        if !entry.localIdentifier.isEmpty,
           let img = await PhotoLibraryService.shared.loadThumbnail(
               for: entry.localIdentifier,
               size: CGSize(width: 160, height: 160)
           ) { return img }
        // 3. Cloud annotation (other device)
        if let url = entry.cloudAnnotationURL {
            if let img = await FirebaseUserSyncService.shared.downloadImage(from: url) { return img }
        }
        // 4. Cloud original photo
        if let url = entry.cloudPhotoURL {
            return await FirebaseUserSyncService.shared.downloadImage(from: url)
        }
        return nil
    }

    var body: some View {
        Group {
            if let img = image {
                Image(uiImage: img)
                    .resizable()
                    .scaledToFill()
            } else {
                Rectangle()
                    .fill(.secondary.opacity(0.15))
                    .overlay {
                        if isLoading {
                            ProgressView().scaleEffect(0.6)
                        } else {
                            Image(systemName: "photo")
                                .foregroundStyle(.secondary)
                        }
                    }
            }
        }
        .task(id: entry.id) {
            image = await loadThumbnail()
            isLoading = false
        }
    }
}

// MARK: - Badges

struct TagBadge: View {
    let tag: PhotoTag

    var body: some View {
        Text(tag.rawValue)
            .font(.system(size: 9, weight: .semibold))
            .padding(.horizontal, 5)
            .padding(.vertical, 2)
            .background(color.opacity(0.9))
            .foregroundStyle(.white)
            .clipShape(Capsule())
    }

    var color: Color {
        switch tag {
        case .before:    return .blue
        case .after:     return .green
        case .issue:     return .red
        case .completed: return .purple
        }
    }
}

struct CustomTagBadge: View {
    let tag: CustomTag

    var body: some View {
        Text(tag.name)
            .font(.system(size: 9, weight: .semibold))
            .padding(.horizontal, 5)
            .padding(.vertical, 2)
            .background(tag.color.opacity(0.9))
            .foregroundStyle(.white)
            .clipShape(Capsule())
    }
}

struct SelectionCircle: View {
    let isSelected: Bool

    var body: some View {
        ZStack {
            Circle()
                .fill(isSelected ? Color.blue : Color.black.opacity(0.35))
                .frame(width: 22, height: 22)
            if isSelected {
                Image(systemName: "checkmark")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.white)
            } else {
                Circle()
                    .stroke(Color.white, lineWidth: 1.5)
                    .frame(width: 18, height: 18)
            }
        }
    }
}
