import Foundation
import SwiftData
import FirebaseAuth
import FirebaseFirestore
import FirebaseStorage
internal import Photos

/// Syncs all user projects and photo entries to Firebase so data is available across devices.
/// - Projects + photo metadata are stored in Firestore under `users/{uid}/projects/` and `users/{uid}/photoEntries/`
/// - Photo images and annotations are uploaded to Firebase Storage under `users/{uid}/photos/` and `users/{uid}/annotations/`
@MainActor
final class FirebaseUserSyncService {
    static let shared = FirebaseUserSyncService()

    private let db = Firestore.firestore()
    private let storage = Storage.storage()
    private let photoService = PhotoLibraryService.shared

    private init() {}

    // MARK: - Pending Deletes (offline tombstone queue)

    private let pendingDeletesKey = "pendingProjectDeletes"

    private var pendingDeleteProjectIds: Set<String> {
        get { Set(UserDefaults.standard.stringArray(forKey: pendingDeletesKey) ?? []) }
        set { UserDefaults.standard.set(Array(newValue), forKey: pendingDeletesKey) }
    }

    func queuePendingDelete(projectId: String) {
        var pending = pendingDeleteProjectIds
        pending.insert(projectId)
        pendingDeleteProjectIds = pending
    }

    /// Delete a project from Firebase. If offline, queues the ID for deletion on next sync.
    func deleteProject(projectId: String, userId: String) async {
        do {
            // Remove all photo entry documents belonging to this project
            let entryDocs = try await db
                .collection("users").document(userId)
                .collection("photoEntries")
                .whereField("projectId", isEqualTo: projectId)
                .getDocuments()
            for doc in entryDocs.documents {
                try? await doc.reference.delete()
            }

            // Remove the project document
            try await db
                .collection("users").document(userId)
                .collection("projects").document(projectId)
                .delete()

            // Confirm removal from pending queue
            var pending = pendingDeleteProjectIds
            pending.remove(projectId)
            pendingDeleteProjectIds = pending
        } catch {
            // Offline — queue for processing when connectivity returns
            queuePendingDelete(projectId: projectId)
        }
    }

    /// Flush any queued deletions. Called at the start of syncOnLogin so they
    /// are applied before the download phase can re-add the projects.
    func processPendingDeletes(userId: String) async {
        let ids = pendingDeleteProjectIds
        guard !ids.isEmpty else { return }
        for projectId in ids {
            do {
                let entryDocs = try await db
                    .collection("users").document(userId)
                    .collection("photoEntries")
                    .whereField("projectId", isEqualTo: projectId)
                    .getDocuments()
                for doc in entryDocs.documents {
                    try? await doc.reference.delete()
                }
                try await db
                    .collection("users").document(userId)
                    .collection("projects").document(projectId)
                    .delete()
                var pending = pendingDeleteProjectIds
                pending.remove(projectId)
                pendingDeleteProjectIds = pending
            } catch {
                // Still offline — leave in queue
            }
        }
    }

    // MARK: - On-Login Full Sync

    /// Called once after login. Flushes pending deletes first, then uploads local
    /// data, then downloads cloud-only data (created on another device).
    func syncOnLogin(userId: String, context: ModelContext) async {
        await processPendingDeletes(userId: userId)
        await uploadLocalData(userId: userId, context: context)
        await downloadCloudData(userId: userId, context: context)
        try? context.save()
    }

    // MARK: - Upload

    private func uploadLocalData(userId: String, context: ModelContext) async {
        let projects = (try? context.fetch(FetchDescriptor<Project>())) ?? []
        for project in projects {
            await uploadProject(project, userId: userId)
        }
    }

    /// Upload a single project's metadata and all its photo entries.
    func uploadProject(_ project: Project, userId: String) async {
        let data: [String: Any] = [
            "id": project.id.uuidString,
            "name": project.name,
            "latitude": project.latitude,
            "longitude": project.longitude,
            "radiusFeet": project.radiusFeet,
            "status": project.status.rawValue,
            "address": project.address ?? "",
            "createdAt": Timestamp(date: project.createdAt),
            "updatedAt": Timestamp(date: project.updatedAt)
        ]
        try? await db
            .collection("users").document(userId)
            .collection("projects").document(project.id.uuidString)
            .setData(data)

        for entry in project.photoEntries {
            await uploadPhotoEntry(entry, userId: userId)
        }
    }

    /// Upload a single photo entry: image + annotation to Storage, metadata to Firestore.
    func uploadPhotoEntry(_ entry: PhotoEntry, userId: String) async {
        // Upload original photo to Storage (only if not already uploaded)
        if entry.cloudPhotoURL == nil {
            if let imageData = await photoService.fetchThumbnailImage(localIdentifier: entry.localIdentifier) {
                let ref = storage.reference().child("users/\(userId)/photos/\(entry.id.uuidString).jpg")
                if let url = try? await uploadData(imageData, to: ref) {
                    entry.cloudPhotoURL = url
                }
            }
        }

        // Upload annotation if present (always re-upload to keep in sync)
        if let annotData = entry.annotationData {
            let ref = storage.reference().child("users/\(userId)/annotations/\(entry.id.uuidString).jpg")
            if let url = try? await uploadData(annotData, to: ref) {
                entry.cloudAnnotationURL = url
            }
        }

        // Write metadata to Firestore
        var data: [String: Any] = [
            "id": entry.id.uuidString,
            "localIdentifier": entry.localIdentifier,
            "timestamp": Timestamp(date: entry.timestamp),
            "isManuallyAssigned": entry.isManuallyAssigned,
            "dateGroup": entry.dateGroup
        ]
        if let projectId = entry.project?.id.uuidString { data["projectId"] = projectId }
        if let lat = entry.latitude { data["latitude"] = lat }
        if let lon = entry.longitude { data["longitude"] = lon }
        if let tag = entry.tagRaw { data["tag"] = tag }
        if let notes = entry.notes { data["notes"] = notes }
        if let url = entry.cloudPhotoURL { data["cloudPhotoURL"] = url }
        if let url = entry.cloudAnnotationURL { data["cloudAnnotationURL"] = url }
        if let folder = entry.subfolderName { data["subfolderName"] = folder }

        try? await db
            .collection("users").document(userId)
            .collection("photoEntries").document(entry.id.uuidString)
            .setData(data)
    }

    /// Upload annotation data after a user saves an annotation. Call this from PhotoAnnotationView.
    func uploadAnnotation(for entry: PhotoEntry, userId: String) async {
        guard let annotData = entry.annotationData else { return }
        let ref = storage.reference().child("users/\(userId)/annotations/\(entry.id.uuidString).jpg")
        guard let url = try? await uploadData(annotData, to: ref) else { return }
        entry.cloudAnnotationURL = url

        try? await db
            .collection("users").document(userId)
            .collection("photoEntries").document(entry.id.uuidString)
            .setData(["cloudAnnotationURL": url], merge: true)
    }

    // MARK: - Download (cross-device restore)

    private func downloadCloudData(userId: String, context: ModelContext) async {
        // Build sets of IDs already present locally to avoid duplicates
        let localProjectIds = Set((try? context.fetch(FetchDescriptor<Project>()))?.map { $0.id.uuidString } ?? [])
        let localEntryIds = Set((try? context.fetch(FetchDescriptor<PhotoEntry>()))?.map { $0.id.uuidString } ?? [])

        // Download and insert cloud-only projects
        guard let projectDocs = try? await db
            .collection("users").document(userId)
            .collection("projects").getDocuments()
        else { return }

        let pendingDeletes = pendingDeleteProjectIds

        for doc in projectDocs.documents {
            let d = doc.data()
            guard
                let idStr = d["id"] as? String,
                !localProjectIds.contains(idStr),
                !pendingDeletes.contains(idStr),
                let id = UUID(uuidString: idStr),
                let name = d["name"] as? String,
                let lat = d["latitude"] as? Double,
                let lon = d["longitude"] as? Double,
                let radius = d["radiusFeet"] as? Double
            else { continue }

            let project = Project(name: name, latitude: lat, longitude: lon, radiusFeet: radius)
            project.id = id
            project.address = (d["address"] as? String).flatMap { $0.isEmpty ? nil : $0 }
            if let s = d["status"] as? String { project.statusRaw = s }
            if let t = (d["createdAt"] as? Timestamp)?.dateValue() { project.createdAt = t }
            if let t = (d["updatedAt"] as? Timestamp)?.dateValue() { project.updatedAt = t }
            context.insert(project)
        }
        try? context.save()

        // Download and insert cloud-only photo entries
        guard let entryDocs = try? await db
            .collection("users").document(userId)
            .collection("photoEntries").getDocuments()
        else { return }

        let allProjects = (try? context.fetch(FetchDescriptor<Project>())) ?? []

        for doc in entryDocs.documents {
            let d = doc.data()
            guard
                let idStr = d["id"] as? String, !localEntryIds.contains(idStr),
                let id = UUID(uuidString: idStr),
                let timestamp = (d["timestamp"] as? Timestamp)?.dateValue()
            else { continue }

            let entry = PhotoEntry(
                localIdentifier: (d["localIdentifier"] as? String) ?? "",
                timestamp: timestamp,
                latitude: d["latitude"] as? Double,
                longitude: d["longitude"] as? Double
            )
            entry.id = id
            entry.cloudPhotoURL = d["cloudPhotoURL"] as? String
            entry.cloudAnnotationURL = d["cloudAnnotationURL"] as? String
            entry.notes = d["notes"] as? String
            entry.isManuallyAssigned = d["isManuallyAssigned"] as? Bool ?? false
            entry.tagRaw = d["tag"] as? String
            if let dg = d["dateGroup"] as? String { entry.dateGroup = dg }
            entry.subfolderName = d["subfolderName"] as? String

            if let projectIdStr = d["projectId"] as? String,
               let project = allProjects.first(where: { $0.id.uuidString == projectIdStr }) {
                entry.project = project
            }
            context.insert(entry)
        }
    }

    // MARK: - Helpers

    private func uploadData(_ data: Data, to ref: StorageReference) async throws -> String {
        _ = try await ref.putDataAsync(data, metadata: nil)
        let url = try await ref.downloadURL()
        return url.absoluteString
    }

    /// Download a remote image (used for cross-device photo loading).
    func downloadImage(from urlString: String) async -> UIImage? {
        guard let url = URL(string: urlString) else { return nil }
        guard let (data, _) = try? await URLSession.shared.data(from: url) else { return nil }
        return UIImage(data: data)
    }
}
