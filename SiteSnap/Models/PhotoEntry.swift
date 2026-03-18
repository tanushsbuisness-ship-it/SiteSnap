import Foundation
import SwiftData

enum PhotoTag: String, Codable, CaseIterable {
    case before = "Before"
    case after = "After"
    case issue = "Issue"
    case completed = "Completed"

    var systemImage: String {
        switch self {
        case .before: return "clock.arrow.circlepath"
        case .after: return "checkmark.circle"
        case .issue: return "exclamationmark.triangle"
        case .completed: return "checkmark.seal"
        }
    }

    var color: String {
        switch self {
        case .before: return "blue"
        case .after: return "green"
        case .issue: return "red"
        case .completed: return "purple"
        }
    }
}

@Model
final class PhotoEntry {
    var id: UUID
    var localIdentifier: String  // PHAsset localIdentifier
    var timestamp: Date
    var latitude: Double?
    var longitude: Double?
    var tagRaw: String?
    var notes: String?
    var annotationData: Data?
    var cloudPhotoURL: String?
    var cloudAnnotationURL: String?
    var subfolderName: String?
    var customTagRef: CustomTag?
    var isManuallyAssigned: Bool
    var dateGroup: String  // "yyyy-MM-dd" for grouping
    var project: Project?

    init(localIdentifier: String, timestamp: Date, latitude: Double? = nil, longitude: Double? = nil) {
        self.id = UUID()
        self.localIdentifier = localIdentifier
        self.timestamp = timestamp
        self.latitude = latitude
        self.longitude = longitude
        self.isManuallyAssigned = false
        self.dateGroup = Self.makeDateGroup(from: timestamp)
    }

    var tag: PhotoTag? {
        get { tagRaw.flatMap { PhotoTag(rawValue: $0) } }
        set { tagRaw = newValue?.rawValue }
    }

    static func makeDateGroup(from date: Date) -> String {
        let fmt = DateFormatter()
        fmt.dateFormat = "yyyy-MM-dd"
        return fmt.string(from: date)
    }

    var hasGPS: Bool {
        latitude != nil && longitude != nil
    }
}
