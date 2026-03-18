import Foundation
internal import Photos
import ZIPFoundation

/// Service for exporting project photos as a ZIP archive
@MainActor
final class ZIPExportService {
    static let shared = ZIPExportService()
    
    private init() {}
    
    /// Export all photos from a project as a ZIP file
    /// - Parameters:
    ///   - project: The project to export
    ///   - photoService: The photo library service for fetching images
    /// - Returns: The ZIP file data or nil if export fails
    func exportProjectAsZIP(project: Project, photoService: PhotoLibraryService) async -> Data? {
        // Create a temporary directory for the export
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        
        do {
            try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
            
            // Create a subfolder with the project name
            let projectFolder = tempDir.appendingPathComponent(sanitizeFileName(project.name))
            try FileManager.default.createDirectory(at: projectFolder, withIntermediateDirectories: true)
            
            // Fetch all photos
            let photos = project.photoEntries.sorted { $0.timestamp < $1.timestamp }
            
            // Date formatter for organizing files
            let dateFormatter = DateFormatter()
            dateFormatter.dateFormat = "yyyy-MM-dd_HHmmss"
            
            for (index, photo) in photos.enumerated() {
                guard let imageData = await photoService.fetchFullResImage(localIdentifier: photo.localIdentifier) else {
                    continue
                }
                
                // Create filename: index_timestamp_tag.jpg
                let timestamp = dateFormatter.string(from: photo.timestamp)
                var filename = String(format: "%03d_%@", index + 1, timestamp)
                
                if let tag = photo.tag {
                    filename += "_\(tag.rawValue.replacingOccurrences(of: " ", with: "_"))"
                } else if let customTag = photo.customTagRef {
                    filename += "_\(customTag.name.replacingOccurrences(of: " ", with: "_"))"
                }
                
                filename += ".jpg"
                
                let fileURL = projectFolder.appendingPathComponent(filename)
                try imageData.write(to: fileURL)
            }
            
            // Create a manifest file with project info
            let manifestContent = createManifest(for: project)
            let manifestURL = projectFolder.appendingPathComponent("project_info.txt")
            try manifestContent.write(to: manifestURL, atomically: true, encoding: .utf8)
            
            // Create the ZIP archive
            let zipURL = tempDir.appendingPathComponent("\(sanitizeFileName(project.name)).zip")
            try FileManager.default.zipItem(at: projectFolder, to: zipURL)
            
            // Read the ZIP data
            let zipData = try Data(contentsOf: zipURL)
            
            // Clean up temporary files
            try? FileManager.default.removeItem(at: tempDir)
            
            return zipData
        } catch {
            print("ZIP export error: \(error.localizedDescription)")
            try? FileManager.default.removeItem(at: tempDir)
            return nil
        }
    }
    
    /// Create a text manifest with project information
    private func createManifest(for project: Project) -> String {
        var manifest = "PROJECT INFORMATION\n"
        manifest += "==================\n\n"
        manifest += "Project Name: \(project.name)\n"
        manifest += "Status: \(project.status.rawValue)\n"
        manifest += "Created: \(formatDate(project.createdAt))\n"
        manifest += "Last Updated: \(formatDate(project.updatedAt))\n"
        manifest += "Total Photos: \(project.photoEntries.count)\n"
        
        if let address = project.address {
            manifest += "Address: \(address)\n"
        }
        
        manifest += "Location: \(String(format: "%.6f, %.6f", project.latitude, project.longitude))\n"
        manifest += "Detection Radius: \(Int(project.radiusFeet)) feet\n\n"
        
        manifest += "PHOTOS\n"
        manifest += "======\n\n"
        
        let photos = project.photoEntries.sorted { $0.timestamp < $1.timestamp }
        for (index, photo) in photos.enumerated() {
            manifest += "\(index + 1). \(formatDate(photo.timestamp))"
            if let tag = photo.tag {
                manifest += " - [\(tag.rawValue)]"
            } else if let customTag = photo.customTagRef {
                manifest += " - [\(customTag.name)]"
            }
            if let notes = photo.notes, !notes.isEmpty {
                manifest += "\n   Notes: \(notes)"
            }
            manifest += "\n"
        }
        
        return manifest
    }
    
    private func formatDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }
    
    /// Remove unsafe characters from filenames
    private func sanitizeFileName(_ name: String) -> String {
        let invalidCharacters = CharacterSet(charactersIn: ":/\\?%*|\"<>")
        return name.components(separatedBy: invalidCharacters).joined(separator: "_")
    }
}

// Extension to fetch full resolution images
extension PhotoLibraryService {
    func fetchFullResImage(localIdentifier: String) async -> Data? {
        let fetchResult = PHAsset.fetchAssets(withLocalIdentifiers: [localIdentifier], options: nil)
        guard let asset = fetchResult.firstObject else { return nil }
        
        let options = PHImageRequestOptions()
        options.isSynchronous = false
        options.deliveryMode = .highQualityFormat
        options.isNetworkAccessAllowed = true
        
        return await withCheckedContinuation { continuation in
            PHImageManager.default().requestImageDataAndOrientation(for: asset, options: options) { data, _, _, _ in
                continuation.resume(returning: data)
            }
        }
    }
}
