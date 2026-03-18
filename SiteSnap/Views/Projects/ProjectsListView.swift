import SwiftUI
import SwiftData
internal import Photos

struct ProjectsListView: View {
    @EnvironmentObject private var projectVM: ProjectViewModel
    @EnvironmentObject private var authVM: AuthViewModel
    @Environment(\.modelContext) private var context
    @Query(sort: \Project.createdAt, order: .reverse) private var projects: [Project]

    @State private var showCreateProject = false
    @State private var showPaywall = false
    @State private var showSettings = false
    @State private var showCameraLocationTip = false
    @AppStorage("hasShownCameraLocationTip") private var hasShownCameraLocationTip = false
    @StateObject private var subService = SubscriptionService.shared

    var body: some View {
        NavigationStack {
            Group {
                if projects.isEmpty {
                    emptyState
                } else {
                    projectList
                }
            }
            .navigationTitle("SiteSnap")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    HStack(spacing: 16) {
                        if projectVM.isLoadingPhotos {
                            ProgressView().scaleEffect(0.8)
                        }
                        Button {
                            Task { await projectVM.syncPhotos(context: context) }
                        } label: {
                            Image(systemName: "arrow.clockwise")
                        }
                        Button {
                            showCreateProject = true
                        } label: {
                            Image(systemName: "plus")
                        }
                        Button {
                            showSettings = true
                        } label: {
                            Image(systemName: "person.circle")
                        }
                    }
                }
            }
            .sheet(isPresented: $showCreateProject) {
                CreateEditProjectView(mode: .create)
            }
            .sheet(isPresented: $showSettings) {
                SettingsView()
            }
            .sheet(isPresented: $showPaywall) {
                PaywallView()
            }
            .sheet(isPresented: $showCameraLocationTip) {
                CameraLocationTipView()
            }
            .task {
                projectVM.loadProjects(context: context)
                await subService.checkSubscriptionStatus()
                if !subService.isPremiumActive {
                    showPaywall = true
                } else {
                    if !hasShownCameraLocationTip {
                        showCameraLocationTip = true
                        hasShownCameraLocationTip = true
                    }
                    if PhotoLibraryService.shared.authorizationStatus == .authorized ||
                       PhotoLibraryService.shared.authorizationStatus == .limited {
                        await projectVM.syncPhotos(context: context)
                    }
                }
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 20) {
            Image(systemName: "folder.badge.plus")
                .font(.system(size: 64, weight: .thin))
                .foregroundStyle(.secondary)
            Text("No Projects Yet")
                .font(.title2.bold())
            Text("Create a project to start organizing your jobsite photos automatically.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 40)
            Button {
                showCreateProject = true
            } label: {
                Label("Create Project", systemImage: "plus.circle.fill")
                    .font(.body.bold())
                    .padding(.horizontal, 24)
                    .padding(.vertical, 12)
                    .background(.blue)
                    .foregroundStyle(.white)
                    .clipShape(Capsule())
            }
        }
    }

    private var projectList: some View {
        List {
            if projectVM.sortedCount > 0 {
                Section {
                    HStack {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                        Text("\(projectVM.sortedCount) photo(s) auto-sorted")
                            .font(.subheadline)
                    }
                }
            }

            ForEach(projects) { project in
                NavigationLink(destination: ProjectDetailView(project: project)) {
                    ProjectRowView(project: project)
                }
            }
            .onDelete { indexSet in
                for i in indexSet {
                    let project = projects[i]
                    Task { await projectVM.deleteProject(project, context: context) }
                }
            }

            // Unassigned photos row
            let unassigned = projectVM.unassignedPhotos(context: context)
            if !unassigned.isEmpty {
                NavigationLink(destination: UnassignedPhotosView(photos: unassigned)) {
                    HStack {
                        ZStack {
                            Circle().fill(.orange.opacity(0.15)).frame(width: 44, height: 44)
                            Image(systemName: "questionmark.circle")
                                .foregroundStyle(.orange)
                                .font(.title3)
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Unassigned Photos")
                                .font(.headline)
                            Text("\(unassigned.count) photo(s) without a project")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
        }
        .listStyle(.insetGrouped)
    }
}

private struct ProjectRowView: View {
    let project: Project

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle().fill(statusColor.opacity(0.12)).frame(width: 48, height: 48)
                Image(systemName: "folder.fill")
                    .foregroundStyle(statusColor)
                    .font(.title3)
            }
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(project.name)
                        .font(.headline)
                    StatusBadge(status: project.status)
                }
                
                if let address = project.address {
                    Text(address)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                
                HStack(spacing: 4) {
                    Image(systemName: "photo.stack")
                        .font(.caption2)
                    Text("\(project.photoEntries.count) photos")
                    Text("•")
                    Image(systemName: "location.fill")
                        .font(.caption2)
                    Text("\(Int(project.radiusFeet)) ft radius")
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }

    private var statusColor: Color {
        switch project.status {
        case .active:    return .blue
        case .onHold:    return .orange
        case .completed: return .green
        }
    }
}

// MARK: - Camera Location Tip

private struct CameraLocationTipView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 20) {
            Capsule()
                .fill(.secondary.opacity(0.4))
                .frame(width: 36, height: 4)
                .padding(.top, 12)

            HStack(spacing: 16) {
                Image(systemName: "location.fill.viewfinder")
                    .font(.system(size: 32))
                    .foregroundStyle(.blue)

                VStack(alignment: .leading, spacing: 4) {
                    Text("Camera Location Required")
                        .font(.headline)
                    Text("For auto-sorting to work, go to **Settings → Privacy & Security → Location Services → Camera** and set it to **While Using**.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.horizontal, 24)

            HStack(spacing: 12) {
                Button {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                } label: {
                    Label("Open Settings", systemImage: "gear")
                        .font(.subheadline.bold())
                        .frame(maxWidth: .infinity)
                        .frame(height: 46)
                        .background(.blue)
                        .foregroundStyle(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                }

                Button("Dismiss") { dismiss() }
                    .font(.subheadline)
                    .frame(height: 46)
                    .padding(.horizontal, 16)
                    .background(.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
                    .foregroundStyle(.primary)
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 32)
        }
        .presentationDetents([.height(220)])
        .presentationDragIndicator(.hidden)
    }
}

struct StatusBadge: View {
    let status: ProjectStatus

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: status.systemImage)
                .font(.system(size: 8, weight: .bold))
            Text(status.rawValue)
                .font(.system(size: 9, weight: .semibold))
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 2)
        .background(badgeColor.opacity(0.15))
        .foregroundStyle(badgeColor)
        .clipShape(Capsule())
    }

    private var badgeColor: Color {
        switch status {
        case .active:    return .blue
        case .onHold:    return .orange
        case .completed: return .green
        }
    }
}
