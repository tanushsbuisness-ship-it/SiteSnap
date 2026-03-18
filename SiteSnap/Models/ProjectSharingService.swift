import Foundation
import FirebaseFirestore
import FirebaseStorage
internal import Photos

/// Service for generating shareable project links via Firebase
@MainActor
final class ProjectSharingService {
    static let shared = ProjectSharingService()
    
    private let db = Firestore.firestore()
    private let storage = Storage.storage()
    
    // MARK: - Configuration
    private let webAppBaseURL = "https://sitesnapapp.netlify.app"
    
    private init() {}
    
    /// Generate a shareable link for a project
    /// - Parameters:
    ///   - project: The project to share
    ///   - photoService: Service to fetch photos
    /// - Returns: The shareable URL or nil if generation fails
    func generateShareLink(for project: Project, photoService: PhotoLibraryService) async -> String? {
        // Generate a unique share token if needed
        let shareToken = project.shareToken ?? UUID().uuidString
        
        do {
            // Upload project data to Firestore
            let projectData = try await uploadProjectData(project: project, shareToken: shareToken, photoService: photoService)
            
            // Generate the public URL
            let shareURL = "\(webAppBaseURL)/project/\(shareToken)"
            
            return shareURL
        } catch {
            print("Error generating share link: \(error.localizedDescription)")
            return nil
        }
    }
    
    /// Upload project data to Firebase
    private func uploadProjectData(project: Project, shareToken: String, photoService: PhotoLibraryService) async throws -> [String: Any] {
        // Prepare photo data
        var photoDataArray: [[String: Any]] = []
        
        let photos = project.photoEntries.sorted { $0.timestamp < $1.timestamp }
        
        for photo in photos {
            // Upload thumbnail image to Firebase Storage
            guard let thumbnailURL = await uploadPhotoThumbnail(photo: photo, shareToken: shareToken, photoService: photoService) else {
                continue
            }
            
            var photoData: [String: Any] = [
                "id": photo.id.uuidString,
                "timestamp": Timestamp(date: photo.timestamp),
                "thumbnailURL": thumbnailURL
            ]
            
            if let latitude = photo.latitude, let longitude = photo.longitude {
                photoData["latitude"] = latitude
                photoData["longitude"] = longitude
            }
            
            if let tag = photo.tag {
                photoData["tag"] = tag.rawValue
            } else if let customTag = photo.customTagRef {
                photoData["customTag"] = customTag.name
                photoData["customTagColor"] = customTag.colorName
            }
            
            if let notes = photo.notes, !notes.isEmpty {
                photoData["notes"] = notes
            }
            
            photoDataArray.append(photoData)
        }
        
        // Prepare project document
        let projectData: [String: Any] = [
            "id": project.id.uuidString,
            "name": project.name,
            "address": project.address ?? "",
            "latitude": project.latitude,
            "longitude": project.longitude,
            "radiusFeet": project.radiusFeet,
            "status": project.status.rawValue,
            "createdAt": Timestamp(date: project.createdAt),
            "updatedAt": Timestamp(date: Date()),
            "photoCount": photos.count,
            "photos": photoDataArray,
            "shareToken": shareToken,
            "isPublic": true
        ]
        
        // Upload to Firestore
        try await db.collection("shared_projects").document(shareToken).setData(projectData)
        
        return projectData
    }
    
    /// Upload a photo thumbnail to Firebase Storage
    private func uploadPhotoThumbnail(photo: PhotoEntry, shareToken: String, photoService: PhotoLibraryService) async -> String? {
        guard let imageData = await photoService.fetchThumbnailImage(localIdentifier: photo.localIdentifier) else {
            return nil
        }
        
        let filename = "\(photo.id.uuidString).jpg"
        let storageRef = storage.reference().child("shared_photos/\(shareToken)/\(filename)")
        
        do {
            _ = try await storageRef.putDataAsync(imageData, metadata: nil)
            let downloadURL = try await storageRef.downloadURL()
            return downloadURL.absoluteString
        } catch {
            print("Error uploading thumbnail: \(error.localizedDescription)")
            return nil
        }
    }
    
    /// Revoke a share link by deleting the shared data
    func revokeShareLink(shareToken: String) async {
        do {
            // Delete Firestore document
            try await db.collection("shared_projects").document(shareToken).delete()
            
            // Delete Storage folder
            let storageRef = storage.reference().child("shared_photos/\(shareToken)")
            try await deleteStorageFolder(ref: storageRef)
            
            print("Share link revoked successfully")
        } catch {
            print("Error revoking share link: \(error.localizedDescription)")
        }
    }
    
    /// Helper to delete a storage folder and its contents
    private func deleteStorageFolder(ref: StorageReference) async throws {
        let result = try await ref.listAll()
        
        for item in result.items {
            try await item.delete()
        }
    }
    
    /// Update an existing shared project
    func updateSharedProject(for project: Project, photoService: PhotoLibraryService) async -> Bool {
        guard let shareToken = project.shareToken else { return false }
        
        do {
            _ = try await uploadProjectData(project: project, shareToken: shareToken, photoService: photoService)
            return true
        } catch {
            print("Error updating shared project: \(error.localizedDescription)")
            return false
        }
    }
}

// Extension to fetch thumbnail images
extension PhotoLibraryService {
    func fetchThumbnailImage(localIdentifier: String) async -> Data? {
        let fetchResult = PHAsset.fetchAssets(withLocalIdentifiers: [localIdentifier], options: nil)
        guard let asset = fetchResult.firstObject else { return nil }
        
        let options = PHImageRequestOptions()
        options.isSynchronous = false
        options.deliveryMode = .highQualityFormat
        options.isNetworkAccessAllowed = true
        options.resizeMode = .exact
        
        let targetSize = CGSize(width: 800, height: 800)
        
        return await withCheckedContinuation { continuation in
            PHImageManager.default().requestImage(
                for: asset,
                targetSize: targetSize,
                contentMode: .aspectFit,
                options: options
            ) { image, _ in
                guard let image = image,
                      let data = image.jpegData(compressionQuality: 0.8) else {
                    continuation.resume(returning: nil)
                    return
                }
                continuation.resume(returning: data)
            }
        }
    }
}

// Extension for CustomTag color
extension CustomTag {
    var colorHex: String {
        // Return the color name for web display
        return colorName
    }
}
