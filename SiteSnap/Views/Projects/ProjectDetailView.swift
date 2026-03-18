import SwiftUI
import SwiftData

struct ProjectDetailView: View {
    let project: Project
    @EnvironmentObject private var projectVM: ProjectViewModel
    @Environment(\.modelContext) private var context

    @State private var showEdit = false
    @State private var showPaywall = false
    @State private var pdfData: Data?
    @State private var zipData: Data?
    @State private var isGeneratingReport = false
    @State private var isGeneratingZIP = false
    @State private var isGeneratingShareLink = false
    @State private var shareURL: String?
    @State private var showShareSheet = false
    @State private var showShareLinkAlert = false
    @State private var selectionMode = false
    @State private var selectedIDs = Set<UUID>()
    @StateObject private var subService = SubscriptionService.shared
    @Query(sort: \Project.name) private var allProjects: [Project]

    private var grouped: [(date: String, photos: [PhotoEntry])] {
        projectVM.photosByDate(for: project)
    }

    private var allEntries: [PhotoEntry] {
        grouped.flatMap { $0.photos }
    }

    var body: some View {
        Group {
            if project.photoEntries.isEmpty {
                emptyState
            } else {
                timelineList
            }
        }
        .navigationTitle(project.name)
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if selectionMode {
                    Button("Done") {
                        selectionMode = false
                        selectedIDs.removeAll()
                    }
                } else {
                    Menu {
                        Button { showEdit = true } label: {
                            Label("Edit Project", systemImage: "pencil")
                        }

                        Button {
                            selectionMode = true
                        } label: {
                            Label("Select Photos", systemImage: "checkmark.circle")
                        }
                        .disabled(project.photoEntries.isEmpty)

                        Divider()
                        
                        // Sharing section
                        if project.shareURL != nil {
                            Button {
                                shareURL = project.shareURL
                                showShareLinkAlert = true
                            } label: {
                                Label("View Share Link", systemImage: "link")
                            }
                            
                            Button(role: .destructive) {
                                revokeShareLink()
                            } label: {
                                Label("Revoke Share Link", systemImage: "xmark.circle")
                            }
                        } else {
                            Button {
                                generateShareLink()
                            } label: {
                                Label("Generate Share Link", systemImage: "square.and.arrow.up")
                            }
                            .disabled(project.photoEntries.isEmpty || isGeneratingShareLink)
                        }
                        
                        Divider()
                        
                        // Export section
                        Button {
                            exportAsZIP()
                        } label: {
                            Label("Export as ZIP", systemImage: "doc.zipper")
                        }
                        .disabled(project.photoEntries.isEmpty || isGeneratingZIP)

                        Menu {
                            ForEach(ProjectStatus.allCases, id: \.self) { s in
                                Button {
                                    project.status = s
                                    try? context.save()
                                } label: {
                                    Label(s.rawValue, systemImage: s.systemImage)
                                }
                            }
                        } label: {
                            Label("Set Status", systemImage: project.status.systemImage)
                        }

                        Button {
                            if subService.isPremiumActive { generateReport() }
                        } label: {
                            Label("Export PDF Report", systemImage: "doc.richtext")
                        }
                        .disabled(!subService.isPremiumActive)
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            if selectionMode && !selectedIDs.isEmpty {
                BulkActionBar(
                    selectedIDs: $selectedIDs,
                    selectionMode: $selectionMode,
                    allPhotos: allEntries,
                    projects: allProjects
                )
            }
        }
        .sheet(isPresented: $showEdit) {
            CreateEditProjectView(mode: .edit(project))
        }
        .sheet(isPresented: $showPaywall) {
            PaywallView()
        }
        .sheet(item: $pdfData) { data in
            ShareSheet(items: [data])
        }
        .sheet(item: $zipData) { data in
            ShareSheet(items: [data])
        }
        .alert("Share Link Generated", isPresented: $showShareLinkAlert) {
            Button("Copy Link") {
                if let url = shareURL {
                    UIPasteboard.general.string = url
                }
            }
            Button("Share") {
                if let url = shareURL {
                    showShareSheet = true
                }
            }
            Button("Done", role: .cancel) {}
        } message: {
            if let url = shareURL {
                Text("Anyone with this link can view the project photos:\n\n\(url)")
            }
        }
        .sheet(isPresented: $showShareSheet) {
            if let url = shareURL {
                ShareSheet(items: [url])
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 16) {
            Image(systemName: "photo.on.rectangle.angled")
                .font(.system(size: 56, weight: .thin))
                .foregroundStyle(.secondary)
            Text("No Photos Yet")
                .font(.title3.bold())
            Text("Photos taken near \(project.name) will appear here automatically.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 40)
        }
    }

    private var timelineList: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0, pinnedViews: .sectionHeaders) {
                // Status + count row
                HStack {
                    StatusBadge(status: project.status)
                    Spacer()
                    if selectionMode {
                        Text(selectedIDs.isEmpty ? "Tap to select" : "\(selectedIDs.count) selected")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        Text("\(project.photoEntries.count) photos")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)

                // Photo limit banner for non-unlimited plans
                if !subService.isUnlimitedPlan, subService.isPremiumActive,
                   let limit = subService.photoLimitPerProject,
                   project.photoEntries.count >= limit {
                    PhotoLimitBanner(photoCount: project.photoEntries.count, limit: limit) {
                        showPaywall = true
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 8)
                }

                ForEach(grouped, id: \.date) { group in
                    Section {
                        PhotoGridSection(
                            photos: group.photos,
                            selectionMode: selectionMode,
                            selectedIDs: $selectedIDs
                        )
                        .padding(.horizontal, 12)
                        .padding(.bottom, 16)
                    } header: {
                        Text(ReportService.friendlyDate(group.date))
                            .font(.subheadline.bold())
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(.regularMaterial)
                    }
                }
            }
        }
    }

    private func generateReport() {
        isGeneratingReport = true
        Task {
            let data = await ReportService.shared.generatePDF(for: project, photoService: PhotoLibraryService.shared)
            isGeneratingReport = false
            pdfData = data
        }
    }
    
    private func exportAsZIP() {
        isGeneratingZIP = true
        Task {
            let data = await projectVM.exportProjectAsZIP(project)
            isGeneratingZIP = false
            zipData = data
        }
    }
    
    private func generateShareLink() {
        isGeneratingShareLink = true
        Task {
            let url = await projectVM.generateShareLink(for: project)
            try? context.save()
            isGeneratingShareLink = false
            if let url = url {
                shareURL = url
                showShareLinkAlert = true
            }
        }
    }
    
    private func revokeShareLink() {
        Task {
            await projectVM.revokeShareLink(for: project)
            try? context.save()
        }
    }
}

// MARK: - Bulk Action Bar

private struct BulkActionBar: View {
    @Binding var selectedIDs: Set<UUID>
    @Binding var selectionMode: Bool
    let allPhotos: [PhotoEntry]
    let projects: [Project]
    @Environment(\.modelContext) private var context
    @Query(sort: \CustomTag.name) private var customTags: [CustomTag]

    @State private var showTagPicker = false
    @State private var showMovePicker = false
    @State private var showDeleteConfirm = false

    private var selectedPhotos: [PhotoEntry] {
        allPhotos.filter { selectedIDs.contains($0.id) }
    }

    var body: some View {
        HStack(spacing: 0) {
            actionButton(icon: "tag", label: "Tag") { showTagPicker = true }
            Divider().frame(height: 36)
            actionButton(icon: "folder", label: "Move") { showMovePicker = true }
            Divider().frame(height: 36)
            actionButton(icon: "trash", label: "Delete", tint: .red) { showDeleteConfirm = true }
        }
        .padding(.vertical, 12)
        .background(.regularMaterial)
        .overlay(alignment: .top) { Divider() }
        .sheet(isPresented: $showTagPicker) {
            BulkTagSheet(photos: selectedPhotos, customTags: customTags) { finish() }
        }
        .sheet(isPresented: $showMovePicker) {
            BulkMoveSheet(photos: selectedPhotos, projects: projects) { finish() }
        }
        .confirmationDialog(
            "Delete \(selectedIDs.count) photo\(selectedIDs.count == 1 ? "" : "s")?",
            isPresented: $showDeleteConfirm,
            titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) {
                for photo in selectedPhotos { context.delete(photo) }
                try? context.save()
                finish()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This removes them from SiteSnap. Original photos in your library are not affected.")
        }
    }

    @ViewBuilder
    private func actionButton(icon: String, label: String, tint: Color = .primary, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: icon).font(.system(size: 18))
                Text(label).font(.caption2)
            }
            .frame(maxWidth: .infinity)
            .foregroundStyle(tint)
        }
    }

    private func finish() {
        selectedIDs.removeAll()
        selectionMode = false
    }
}

// MARK: - Bulk Tag Sheet

private struct BulkTagSheet: View {
    let photos: [PhotoEntry]
    let customTags: [CustomTag]
    let onDone: () -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context

    var body: some View {
        NavigationStack {
            List {
                Section("Built-in Tags") {
                    ForEach(PhotoTag.allCases, id: \.self) { tag in
                        Button {
                            photos.forEach { $0.tag = tag; $0.customTagRef = nil }
                            try? context.save()
                            dismiss(); onDone()
                        } label: {
                            Label(tag.rawValue, systemImage: tag.systemImage)
                        }
                        .foregroundStyle(.primary)
                    }
                    Button {
                        photos.forEach { $0.tag = nil; $0.customTagRef = nil }
                        try? context.save()
                        dismiss(); onDone()
                    } label: {
                        Label("Remove Tag", systemImage: "xmark.circle")
                    }
                    .foregroundStyle(.red)
                }

                if !customTags.isEmpty {
                    Section("Custom Tags") {
                        ForEach(customTags) { tag in
                            Button {
                                photos.forEach { $0.customTagRef = tag; $0.tag = nil }
                                try? context.save()
                                dismiss(); onDone()
                            } label: {
                                HStack(spacing: 10) {
                                    Circle().fill(tag.color).frame(width: 12, height: 12)
                                    Text(tag.name)
                                }
                            }
                            .foregroundStyle(.primary)
                        }
                    }
                }
            }
            .navigationTitle("Tag \(photos.count) Photo\(photos.count == 1 ? "" : "s")")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button("Cancel") { dismiss() } }
            }
        }
    }
}

// MARK: - Bulk Move Sheet

private struct BulkMoveSheet: View {
    let photos: [PhotoEntry]
    let projects: [Project]
    let onDone: () -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context

    var body: some View {
        NavigationStack {
            List(projects) { project in
                Button {
                    photos.forEach { $0.project = project; $0.isManuallyAssigned = true }
                    try? context.save()
                    dismiss(); onDone()
                } label: {
                    Text(project.name)
                }
                .foregroundStyle(.primary)
            }
            .navigationTitle("Move \(photos.count) Photo\(photos.count == 1 ? "" : "s")")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button("Cancel") { dismiss() } }
            }
        }
    }
}

// MARK: - Photo Limit Banner

private struct PhotoLimitBanner: View {
    let photoCount: Int
    let limit: Int
    let onUpgrade: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "lock.fill")
                .foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 2) {
                Text("Photo limit reached (\(photoCount)/\(limit))")
                    .font(.subheadline.bold())
                Text("Upgrade to Unlimited to add more photos to this project.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("Upgrade") { onUpgrade() }
                .font(.subheadline.bold())
                .foregroundStyle(.white)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(.orange)
                .clipShape(Capsule())
        }
        .padding(12)
        .background(.orange.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(.orange.opacity(0.3), lineWidth: 1))
    }
}

// Data+Identifiable is declared in Extensions/DataIdentifiable.swift
