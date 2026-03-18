import Foundation
import CoreLocation

/// Service for converting coordinates to human-readable addresses
@MainActor
final class GeocodingService {
    static let shared = GeocodingService()
    
    private let geocoder = CLGeocoder()
    
    private init() {}
    
    /// Fetch a human-readable address for given coordinates
    /// - Parameters:
    ///   - latitude: The latitude coordinate
    ///   - longitude: The longitude coordinate
    /// - Returns: A formatted address string or nil if geocoding fails
    func fetchAddress(latitude: Double, longitude: Double) async -> String? {
        let location = CLLocation(latitude: latitude, longitude: longitude)
        
        do {
            let placemarks = try await geocoder.reverseGeocodeLocation(location)
            guard let placemark = placemarks.first else { return nil }
            
            return formatAddress(from: placemark)
        } catch {
            print("Geocoding error: \(error.localizedDescription)")
            return nil
        }
    }
    
    /// Format a placemark into a readable address string
    private func formatAddress(from placemark: CLPlacemark) -> String {
        var components: [String] = []
        
        // Street number and name
        if let subThoroughfare = placemark.subThoroughfare,
           let thoroughfare = placemark.thoroughfare {
            components.append("\(subThoroughfare) \(thoroughfare)")
        } else if let thoroughfare = placemark.thoroughfare {
            components.append(thoroughfare)
        }
        
        // City
        if let locality = placemark.locality {
            components.append(locality)
        }
        
        // State
        if let state = placemark.administrativeArea {
            components.append(state)
        }
        
        // ZIP
        if let postalCode = placemark.postalCode {
            components.append(postalCode)
        }
        
        return components.isEmpty ? "Unknown Location" : components.joined(separator: ", ")
    }
}
