import Foundation
import SwiftData
import CoreLocation

enum ProjectStatus: String, Codable, CaseIterable {
    case active    = "Active"
    case onHold    = "On Hold"
    case completed = "Completed"

    var systemImage: String {
        switch self {
        case .active:    return "bolt.fill"
        case .onHold:    return "pause.circle.fill"
        case .completed: return "checkmark.seal.fill"
        }
    }

    var color: String {
        switch self {
        case .active:    return "blue"
        case .onHold:    return "orange"
        case .completed: return "green"
        }
    }
}

@Model
final class Project {
    var id: UUID
    var name: String
    var latitude: Double
    var longitude: Double
    var radiusFeet: Double
    var createdAt: Date
    var updatedAt: Date
    var statusRaw: String = ProjectStatus.active.rawValue
    var address: String?
    var shareToken: String?
    var shareURL: String?
    @Relationship(deleteRule: .cascade) var photoEntries: [PhotoEntry]

    init(name: String, latitude: Double, longitude: Double, radiusFeet: Double = 200) {
        self.id = UUID()
        self.name = name
        self.latitude = latitude
        self.longitude = longitude
        self.radiusFeet = radiusFeet
        self.createdAt = Date()
        self.updatedAt = Date()
        self.statusRaw = ProjectStatus.active.rawValue
        self.photoEntries = []
        self.address = nil
        self.shareToken = nil
        self.shareURL = nil
    }

    var status: ProjectStatus {
        get { ProjectStatus(rawValue: statusRaw) ?? .active }
        set { statusRaw = newValue.rawValue }
    }

    var location: CLLocation {
        CLLocation(latitude: latitude, longitude: longitude)
    }

    var radiusMeters: Double {
        radiusFeet * 0.3048
    }

    func contains(location: CLLocation) -> Bool {
        let distance = self.location.distance(from: location)
        return distance <= radiusMeters
    }

    func distance(to location: CLLocation) -> CLLocationDistance {
        self.location.distance(from: location)
    }
}
