import SwiftUI
import SwiftData

struct PhotoDetailView: View {
    let entry: PhotoEntry
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var image: UIImage?
    @State private var isLoading = true
    @State private var showAssignSheet = false
    @State private var showDeleteConfirm = false
    @State private var showAnnotation = false
    @Query(sort: \Project.name) private var projects: [Project]
    @Query(sort: \CustomTag.name) private var customTags: [CustomTag]

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                // Photo
                Group {
                    if let img = image {
                        Image(uiImage: img)
                            .resizable()
                            .scaledToFit()
                    } else {
                        Rectangle()
                            .fill(.secondary.opacity(0.1))
                            .frame(maxWidth: .infinity)
                            .frame(height: 300)
                            .overlay {
                                if isLoading {
                                    ProgressView()
                                } else {
                                    Image(systemName: "photo")
                                        .font(.largeTitle)
                                        .foregroundStyle(.secondary)
                                }
                            }
                    }
                }
                .frame(maxWidth: .infinity)

                VStack(alignment: .leading, spacing: 16) {

                    // Built-in tags
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Tag")
                            .font(.subheadline.bold())
                            .foregroundStyle(.secondary)
                        HStack(spacing: 10) {
                            ForEach(PhotoTag.allCases, id: \.self) { tag in
                                TagButton(tag: tag, isSelected: entry.tag == tag) {
                                    if entry.tag == tag {
                                        entry.tag = nil
                                    } else {
                                        entry.tag = tag
                                        entry.customTagRef = nil
                                    }
                                    try? context.save()
                                }
                            }
                        }
                    }

                    // Custom tags
                    if !customTags.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Custom Tags")
                                .font(.subheadline.bold())
                                .foregroundStyle(.secondary)
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ForEach(customTags) { tag in
                                        CustomTagButton(tag: tag, isSelected: entry.customTagRef?.id == tag.id) {
                                            if entry.customTagRef?.id == tag.id {
                                                entry.customTagRef = nil
                                            } else {
                                                entry.customTagRef = tag
                                                entry.tag = nil
                                            }
                                            try? context.save()
                                        }
                                    }
                                }
                            }
                        }
                    }

                    Divider()

                    // Metadata
                    VStack(alignment: .leading, spacing: 10) {
                        MetaRow(icon: "calendar", label: "Date", value: entry.timestamp.formatted(date: .long, time: .shortened))
                        if let lat = entry.latitude, let lon = entry.longitude {
                            MetaRow(icon: "location.fill", label: "GPS", value: String(format: "%.4f, %.4f", lat, lon))
                        } else {
                            MetaRow(icon: "location.slash", label: "GPS", value: "Not available")
                        }
                        if let project = entry.project {
                            MetaRow(icon: "folder.fill", label: "Project", value: project.name)
                        }
                        if entry.isManuallyAssigned {
                            MetaRow(icon: "hand.point.up", label: "Assignment", value: "Manual")
                        }
                    }

                    Divider()

                    // Notes
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Notes")
                            .font(.subheadline.bold())
                            .foregroundStyle(.secondary)
                        TextField("Add a note about this photo…", text: Binding(
                            get: { entry.notes ?? "" },
                            set: { entry.notes = $0.isEmpty ? nil : $0 }
                        ), axis: .vertical)
                        .lineLimit(3...6)
                        .padding(10)
                        .background(.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
                        .onSubmit { try? context.save() }
                        .onChange(of: entry.notes) { _, _ in try? context.save() }
                    }

                    Divider()

                    // Assign / reassign button
                    Button {
                        showAssignSheet = true
                    } label: {
                        Label(entry.project == nil ? "Assign to Project" : "Reassign Project", systemImage: "arrow.right.circle")
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(.secondary.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
                    }
                    .foregroundStyle(.primary)
                }
                .padding()
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .navigationTitle(entry.timestamp.formatted(date: .abbreviated, time: .omitted))
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                HStack(spacing: 16) {
                    if image != nil {
                        Button {
                            showAnnotation = true
                        } label: {
                            Image(systemName: "pencil.tip.crop.circle")
                        }
                    }
                    Button(role: .destructive) {
                        showDeleteConfirm = true
                    } label: {
                        Image(systemName: "trash")
                    }
                    .tint(.red)
                }
            }
        }
        .confirmationDialog("Delete Photo", isPresented: $showDeleteConfirm, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                context.delete(entry)
                try? context.save()
                dismiss()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This removes the photo from SiteSnap. The original photo in your library is not affected.")
        }
        .task {
            image = await loadImage()
            isLoading = false
        }
        .sheet(isPresented: $showAssignSheet) {
            AssignProjectSheet(entry: entry, projects: projects)
        }
        .fullScreenCover(isPresented: $showAnnotation) {
            if let img = image {
                PhotoAnnotationView(entry: entry, baseImage: img, context: context)
                    .onDisappear {
                        // Reload to show newly saved annotation
                        if let annotData = entry.annotationData {
                            image = UIImage(data: annotData)
                        }
                    }
            }
        }
    }

    private func loadImage() async -> UIImage? {
        // 1. Local annotation data (fastest)
        if let data = entry.annotationData { return UIImage(data: data) }
        // 2. Remote annotation (other device saved an annotation)
        if let url = entry.cloudAnnotationURL {
            if let img = await FirebaseUserSyncService.shared.downloadImage(from: url) { return img }
        }
        // 3. Local photo library
        if !entry.localIdentifier.isEmpty,
           let img = await PhotoLibraryService.shared.loadFullImage(for: entry.localIdentifier) {
            return img
        }
        // 4. Remote original photo (other device)
        if let url = entry.cloudPhotoURL {
            return await FirebaseUserSyncService.shared.downloadImage(from: url)
        }
        return nil
    }
}

// MARK: - Built-in Tag Button

private struct TagButton: View {
    let tag: PhotoTag
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: tag.systemImage)
                    .font(.title3)
                Text(tag.rawValue)
                    .font(.caption2.bold())
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background(isSelected ? tagColor.opacity(0.2) : Color.secondary.opacity(0.08))
            .foregroundStyle(isSelected ? tagColor : .secondary)
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(isSelected ? tagColor : .clear, lineWidth: 1.5)
            )
        }
        .buttonStyle(.plain)
    }

    private var tagColor: Color {
        switch tag {
        case .before:    return .blue
        case .after:     return .green
        case .issue:     return .red
        case .completed: return .purple
        }
    }
}

// MARK: - Custom Tag Button

private struct CustomTagButton: View {
    let tag: CustomTag
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Circle().fill(tag.color).frame(width: 8, height: 8)
                Text(tag.name).font(.subheadline.bold())
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(isSelected ? tag.color.opacity(0.2) : Color.secondary.opacity(0.08))
            .foregroundStyle(isSelected ? tag.color : .secondary)
            .clipShape(Capsule())
            .overlay(Capsule().stroke(isSelected ? tag.color : .clear, lineWidth: 1.5))
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Metadata Row

private struct MetaRow: View {
    let icon: String
    let label: String
    let value: String

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .foregroundStyle(.secondary)
                .frame(width: 20)
            Text(label)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .font(.subheadline)
                .multilineTextAlignment(.trailing)
        }
    }
}

// MARK: - Assign Sheet

struct AssignProjectSheet: View {
    let entry: PhotoEntry
    let projects: [Project]
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context

    var body: some View {
        NavigationStack {
            List(projects) { project in
                Button {
                    AutoSortingEngine.shared.assignManually(entry, to: project, context: context)
                    dismiss()
                } label: {
                    HStack {
                        Text(project.name)
                        Spacer()
                        if entry.project?.id == project.id {
                            Image(systemName: "checkmark").foregroundStyle(.blue)
                        }
                    }
                }
                .foregroundStyle(.primary)
            }
            .navigationTitle("Assign to Project")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }
}
