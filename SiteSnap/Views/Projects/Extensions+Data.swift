import Foundation

// Make Data identifiable for sheet presentation
extension Data: Identifiable {
    public var id: UUID {
        UUID()
    }
}
