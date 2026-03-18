import SwiftUI
import Combine
import SwiftData
import CoreLocation
import PhotosUI

@MainActor
final class ProjectViewModel: ObservableObject {
    @Published var projects: [Project] = []
    @Published var isLoadingPhotos = false
    @Published var sortedCount = 0
    @Published var errorMessage: String?

    private let photoService = PhotoLibraryService.shared
    private let sortingEngine = AutoSortingEngine.shared

    func loadProjects(context: ModelContext) {
        let descriptor = FetchDescriptor<Project>(sortBy: [SortDescriptor(\.createdAt, order: .reverse)])
        projects = (try? context.fetch(descriptor)) ?? []
    }

    func createProject(name: String, latitude: Double, longitude: Double, radiusFeet: Double = 200, address: String? = nil, context: ModelContext) {
        let project = Project(name: name, latitude: latitude, longitude: longitude, radiusFeet: radiusFeet)
        project.address = address
        context.insert(project)
        try? context.save()
        loadProjects(context: context)
    }

    func updateProject(_ project: Project, name: String, latitude: Double, longitude: Double, radiusFeet: Double, address: String? = nil, context: ModelContext) {
        project.name = name
        project.latitude = latitude
        project.longitude = longitude
        project.radiusFeet = radiusFeet
        project.address = address
        project.updatedAt = Date()
        try? context.save()
        loadProjects(context: context)
    }

    func deleteProject(_ project: Project, context: ModelContext) {
        context.delete(project)
        try? context.save()
        loadProjects(context: context)
    }

    func syncPhotos(context: ModelContext) async {
        guard !isLoadingPhotos else { return }
        isLoadingPhotos = true
        defer { isLoadingPhotos = false }

        let status = photoService.authorizationStatus
        if status == .authorized || status == .limited {
            // already authorized, proceed
        } else {
            await photoService.requestPermission()
            let newStatus = photoService.authorizationStatus
            if newStatus != .authorized && newStatus != .limited {
                return
            }
        }

        let photos = await photoService.fetchNewPhotosSinceLastSync()
        let projects = self.projects
        let limit = SubscriptionService.shared.photoLimitPerProject
        sortedCount = sortingEngine.sortPhotos(photos, into: projects, context: context, photoLimit: limit)
        loadProjects(context: context)
    }

    func initialSync(context: ModelContext) async {
        isLoadingPhotos = true
        defer { isLoadingPhotos = false }

        let photos = await photoService.fetchAllPhotos()
        let limit = SubscriptionService.shared.photoLimitPerProject
        sortedCount = sortingEngine.sortPhotos(photos, into: projects, context: context, photoLimit: limit)
        loadProjects(context: context)
    }

    func photosByDate(for project: Project) -> [(date: String, photos: [PhotoEntry])] {
        sortingEngine.groupByDate(project.photoEntries)
    }

    func unassignedPhotos(context: ModelContext) -> [PhotoEntry] {
        let descriptor = FetchDescriptor<PhotoEntry>(
            predicate: #Predicate { $0.project == nil },
            sortBy: [SortDescriptor(\.timestamp, order: .reverse)]
        )
        return (try? context.fetch(descriptor)) ?? []
    }
    
    // MARK: - Sharing & Export
    
    func generateShareLink(for project: Project) async -> String? {
        guard let shareURL = await ProjectSharingService.shared.generateShareLink(
            for: project,
            photoService: photoService
        ) else {
            errorMessage = "Failed to generate share link"
            return nil
        }
        
        // Save the share token and URL to the project
        project.shareToken = shareURL.components(separatedBy: "/").last
        project.shareURL = shareURL
        
        return shareURL
    }
    
    func revokeShareLink(for project: Project) async {
        guard let shareToken = project.shareToken else { return }
        
        await ProjectSharingService.shared.revokeShareLink(shareToken: shareToken)
        
        // Clear the share data from the project
        project.shareToken = nil
        project.shareURL = nil
    }
    
    func updateSharedProject(_ project: Project) async -> Bool {
        return await ProjectSharingService.shared.updateSharedProject(
            for: project,
            photoService: photoService
        )
    }
    
    func exportProjectAsZIP(_ project: Project) async -> Data? {
        return await ZIPExportService.shared.exportProjectAsZIP(
            project: project,
            photoService: photoService
        )
    }
}

