import Foundation
import SwiftData
import SwiftUI

@Model
final class CustomTag {
    var id: UUID
    var name: String
    var colorName: String
    @Relationship(deleteRule: .nullify, inverse: \PhotoEntry.customTagRef)
    var photos: [PhotoEntry] = []

    init(name: String, colorName: String = "blue") {
        self.id = UUID()
        self.name = name
        self.colorName = colorName
    }

    var color: Color {
        CustomTag.swiftUIColor(for: colorName)
    }

    static func swiftUIColor(for name: String) -> Color {
        switch name {
        case "red":    return .red
        case "orange": return .orange
        case "yellow": return .yellow
        case "green":  return .green
        case "teal":   return .teal
        case "blue":   return .blue
        case "purple": return .purple
        case "pink":   return .pink
        default:       return .gray
        }
    }

    static let colorOptions: [(name: String, color: Color)] = [
        ("red", .red), ("orange", .orange), ("yellow", .yellow),
        ("green", .green), ("teal", .teal), ("blue", .blue),
        ("purple", .purple), ("pink", .pink), ("gray", .gray)
    ]
}
