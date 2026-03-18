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
        let photos = project.photoEntries.sorted { $0.timestamp < $1.timestamp }

        // Extract all values from SwiftData objects before entering the task group
        // so child tasks don't capture @Model instances across suspension points.
        struct PhotoSnapshot {
            let id: String
            let timestamp: Date
            let latitude: Double?
            let longitude: Double?
            let tag: String?
            let customTag: String?
            let customTagColor: String?
            let notes: String?
            let annotationData: Data?
            let cloudAnnotationURL: String?
            let localIdentifier: String
            let subfolderName: String?
        }
        let snapshots = photos.map { p in
            PhotoSnapshot(
                id: p.id.uuidString,
                timestamp: p.timestamp,
                latitude: p.latitude,
                longitude: p.longitude,
                tag: p.tag?.rawValue,
                customTag: p.customTagRef?.name,
                customTagColor: p.customTagRef?.colorName,
                notes: p.notes,
                annotationData: p.annotationData,
                cloudAnnotationURL: p.cloudAnnotationURL,
                localIdentifier: p.localIdentifier,
                subfolderName: p.subfolderName
            )
        }

        // Upload all photos concurrently — each thumbnail + annotated image pair
        // runs in its own task so network I/O is fully parallelised.
        var indexedResults: [(index: Int, data: [String: Any])] = []

        await withTaskGroup(of: (Int, [String: Any]?).self) { group in
            for (index, snap) in snapshots.enumerated() {
                group.addTask {
                    guard let thumbnailURL = await self.uploadThumbnailData(
                        localIdentifier: snap.localIdentifier, photoId: snap.id,
                        shareToken: shareToken, photoService: photoService
                    ) else {
                        return (index, nil)
                    }

                    var photoData: [String: Any] = [
                        "id": snap.id,
                        "timestamp": Timestamp(date: snap.timestamp),
                        "thumbnailURL": thumbnailURL
                    ]
                    if let lat = snap.latitude, let lon = snap.longitude {
                        photoData["latitude"] = lat
                        photoData["longitude"] = lon
                    }
                    if let tag = snap.tag { photoData["tag"] = tag }
                    if let ct = snap.customTag { photoData["customTag"] = ct }
                    if let ctc = snap.customTagColor { photoData["customTagColor"] = ctc }
                    if let notes = snap.notes, !notes.isEmpty { photoData["notes"] = notes }
                    if let folder = snap.subfolderName { photoData["subfolderName"] = folder }

                    if let annotatedURL = await self.uploadAnnotatedData(
                        annotationData: snap.annotationData, cloudAnnotationURL: snap.cloudAnnotationURL,
                        photoId: snap.id, shareToken: shareToken
                    ) {
                        photoData["annotatedImageURL"] = annotatedURL
                    }
                    return (index, photoData)
                }
            }

            for await (index, data) in group {
                if let data { indexedResults.append((index, data)) }
            }
        }

        // Restore original chronological order
        let photoDataArray = indexedResults
            .sorted { $0.index < $1.index }
            .map { $0.data }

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

        try await db.collection("shared_projects").document(shareToken).setData(projectData)
        return projectData
    }

    // MARK: - Upload helpers (take plain values, no SwiftData types)

    private func uploadThumbnailData(
        localIdentifier: String, photoId: String,
        shareToken: String, photoService: PhotoLibraryService
    ) async -> String? {
        guard let imageData = await photoService.fetchThumbnailImage(localIdentifier: localIdentifier) else { return nil }
        let ref = storage.reference().child("shared_photos/\(shareToken)/\(photoId).jpg")
        do {
            _ = try await ref.putDataAsync(imageData, metadata: nil)
            return try await ref.downloadURL().absoluteString
        } catch {
            return nil
        }
    }

    private func uploadAnnotatedData(
        annotationData: Data?, cloudAnnotationURL: String?,
        photoId: String, shareToken: String
    ) async -> String? {
        var imageData: Data? = annotationData
        if imageData == nil, let urlStr = cloudAnnotationURL, let url = URL(string: urlStr) {
            imageData = try? await URLSession.shared.data(from: url).0
        }
        guard let imageData else { return nil }
        let ref = storage.reference().child("shared_photos/\(shareToken)/annotated/\(photoId).jpg")
        do {
            _ = try await ref.putDataAsync(imageData, metadata: nil)
            return try await ref.downloadURL().absoluteString
        } catch {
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
    
    func fetchAnnotatedImage(localIdentifier: String) async -> Data? {
        // 1) If you persist a rendered annotated image on disk, try loading it first
        if let data = await loadPersistedAnnotatedImage(localIdentifier: localIdentifier) {
            return data
        }

        // 2) Otherwise, try to render from the base image and any overlay annotations
        guard let baseImage = await loadBaseImage(localIdentifier: localIdentifier) else {
            return nil
        }
        guard let overlays = await loadOverlayAnnotations(localIdentifier: localIdentifier), !overlays.isEmpty else {
            // No overlays; return nil so caller can skip uploading an annotated image
            return nil
        }

        let rendered = renderAnnotated(baseImage: baseImage, overlays: overlays)
        return rendered.jpegData(compressionQuality: 0.9)
    }
    
    // MARK: - Annotated image helpers
    private func loadPersistedAnnotatedImage(localIdentifier: String) async -> Data? {
        // If you save a flattened annotated image to disk, load and return it here.
        // Default: look for a file in Application Support/Annotations/<localIdentifier>.jpg
        let fn = "\(localIdentifier).jpg"
        do {
            let url = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: false)
                .appendingPathComponent("Annotations", isDirectory: true)
                .appendingPathComponent(fn)
            if let data = try? Data(contentsOf: url) { return data }
        } catch { }
        return nil
    }

    private func loadBaseImage(localIdentifier: String) async -> UIImage? {
        // Load a reasonably large base image from Photos for rendering overlays
        let fetchResult = PHAsset.fetchAssets(withLocalIdentifiers: [localIdentifier], options: nil)
        guard let asset = fetchResult.firstObject else { return nil }
        let options = PHImageRequestOptions()
        options.isSynchronous = false
        options.deliveryMode = .highQualityFormat
        options.isNetworkAccessAllowed = true
        options.resizeMode = .none
        let targetSize = CGSize(width: CGFloat(asset.pixelWidth), height: CGFloat(asset.pixelHeight))
        return await withCheckedContinuation { continuation in
            PHImageManager.default().requestImage(
                for: asset,
                targetSize: targetSize,
                contentMode: .aspectFit,
                options: options
            ) { image, _ in
                continuation.resume(returning: image)
            }
        }
    }

    private func loadOverlayAnnotations(localIdentifier: String) async -> [OverlayAnnotation]? {
        // Load overlay annotations from your persistence layer if available.
        // Default returns nil; replace with your storage (Core Data, file, etc.).
        return nil
    }

    private func renderAnnotated(baseImage: UIImage, overlays: [OverlayAnnotation]) -> UIImage {
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(size: baseImage.size, format: format)
        let img = renderer.image { ctx in
            baseImage.draw(in: CGRect(origin: .zero, size: baseImage.size))
            for overlay in overlays {
                overlay.draw(in: ctx.cgContext, canvasSize: baseImage.size)
            }
        }
        return img
    }
}

// Extension for CustomTag color
extension CustomTag {
    var colorHex: String {
        // Return the color name for web display
        return colorName
    }
}

// MARK: - Overlay annotations minimal types
import UIKit

enum OverlayKind: String {
    case line
    case rect
    case text
}

struct OverlayAnnotation {
    var kind: OverlayKind
    var points: [CGPoint]      // for line/polyline or rect corners
    var color: UIColor
    var lineWidth: CGFloat
    var text: String?
    var fontSize: CGFloat?
}

extension OverlayAnnotation {
    func draw(in ctx: CGContext, canvasSize: CGSize) {
        ctx.setStrokeColor(color.cgColor)
        ctx.setLineWidth(lineWidth)
        switch kind {
        case .line:
            guard let first = points.first else { return }
            ctx.beginPath()
            ctx.move(to: first)
            for p in points.dropFirst() { ctx.addLine(to: p) }
            ctx.strokePath()
        case .rect:
            guard points.count >= 2 else { return }
            let p0 = points[0]
            let p1 = points[1]
            let rect = CGRect(x: min(p0.x, p1.x), y: min(p0.y, p1.y), width: abs(p1.x - p0.x), height: abs(p1.y - p0.y))
            ctx.stroke(rect)
        case .text:
            guard let text = text, let fontSize = fontSize, let first = points.first else { return }
            let attrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: fontSize, weight: .medium),
                .foregroundColor: color
            ]
            let ns = NSString(string: text)
            ns.draw(at: first, withAttributes: attrs)
        }
    }
}

// MARK: - Annotation serialization shims
protocol SerializableAnnotation {
    var serializedRepresentation: [String: Any] { get }
}

extension OverlayAnnotation: SerializableAnnotation {
    var serializedRepresentation: [String : Any] {
        var dict: [String: Any] = [
            "type": kind.rawValue,
            "color": color.toHexString(),
            "lineWidth": lineWidth,
            "points": points.map { ["x": $0.x, "y": $0.y] }
        ]
        if let text = text { dict["text"] = text }
        if let fontSize = fontSize { dict["fontSize"] = fontSize }
        return dict
    }
}

extension UIColor {
    func toHexString() -> String {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        getRed(&r, green: &g, blue: &b, alpha: &a)
        let ri = Int(r * 255), gi = Int(g * 255), bi = Int(b * 255)
        return String(format: "#%02X%02X%02X", ri, gi, bi)
    }
}

extension PhotoEntry {
    // Default: no annotations until your model supplies them.
    // If you already have a stored overlay model, map it to [OverlayAnnotation]
    var annotations: [SerializableAnnotation]? { nil }
}

