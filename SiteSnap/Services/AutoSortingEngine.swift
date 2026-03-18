import Foundation
import CoreLocation
import SwiftData

@MainActor
final class AutoSortingEngine {
    static let shared = AutoSortingEngine()
    private init() {}

    /// Assigns photos to projects based on GPS proximity. Returns count of newly assigned photos.
    /// - Parameter photoLimit: Max photos per project. nil = unlimited.
    func sortPhotos(_ photos: [PhotoMetadata], into projects: [Project], context: ModelContext, photoLimit: Int? = nil) -> Int {
        guard !projects.isEmpty else { return 0 }

        // Fetch existing identifiers to avoid duplicates
        let existingIds = fetchExistingIdentifiers(context: context)
        var newCount = 0
        // Track in-session additions per project to respect limit
        var sessionCounts: [UUID: Int] = [:]

        for photo in photos {
            guard !existingIds.contains(photo.localIdentifier) else { continue }

            let entry = PhotoEntry(
                localIdentifier: photo.localIdentifier,
                timestamp: photo.timestamp,
                latitude: photo.latitude,
                longitude: photo.longitude
            )

            if let location = makeLocation(from: photo) {
                if let nearest = nearestProject(to: location, among: projects) {
                    // Enforce per-project photo limit
                    if let limit = photoLimit {
                        let existing = nearest.photoEntries.count
                        let addedThisSession = sessionCounts[nearest.id, default: 0]
                        if existing + addedThisSession >= limit {
                            // Over limit — insert as unassigned
                            context.insert(entry)
                            newCount += 1
                            continue
                        }
                        sessionCounts[nearest.id, default: 0] += 1
                    }
                    entry.project = nearest
                    entry.isManuallyAssigned = false
                }
                // else: unassigned, GPS available but no matching project
            }
            // Photos without GPS stay unassigned for manual assignment

            context.insert(entry)
            newCount += 1
        }

        try? context.save()
        return newCount
    }

    func assignManually(_ entry: PhotoEntry, to project: Project, context: ModelContext) {
        entry.project = project
        entry.isManuallyAssigned = true
        try? context.save()
    }

    func unassign(_ entry: PhotoEntry, context: ModelContext) {
        entry.project = nil
        entry.isManuallyAssigned = false
        try? context.save()
    }

    // MARK: - Private

    private func nearestProject(to location: CLLocation, among projects: [Project]) -> Project? {
        var nearest: Project?
        var nearestDistance = Double.infinity

        for project in projects {
            let distance = project.distance(to: location)
            if distance <= project.radiusMeters && distance < nearestDistance {
                nearest = project
                nearestDistance = distance
            }
        }
        return nearest
    }

    private func makeLocation(from photo: PhotoMetadata) -> CLLocation? {
        guard let lat = photo.latitude, let lon = photo.longitude else { return nil }
        return CLLocation(latitude: lat, longitude: lon)
    }

    private func fetchExistingIdentifiers(context: ModelContext) -> Set<String> {
        let descriptor = FetchDescriptor<PhotoEntry>()
        let entries = (try? context.fetch(descriptor)) ?? []
        return Set(entries.map { $0.localIdentifier })
    }

    /// Groups photo entries by date string for timeline display
    func groupByDate(_ entries: [PhotoEntry]) -> [(date: String, photos: [PhotoEntry])] {
        let grouped = Dictionary(grouping: entries) { $0.dateGroup }
        return grouped
            .sorted { $0.key > $1.key }
            .map { (date: $0.key, photos: $0.value.sorted { $0.timestamp > $1.timestamp }) }
    }
}
