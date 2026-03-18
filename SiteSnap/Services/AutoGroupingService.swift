import Foundation
import Vision
import UIKit

/// Classifies construction site photos into named subfolders.
///
/// Strategy (in order):
/// 1. Apple Vision on-device — free, instant, private, works offline.
/// 2. Claude Haiku API — only called when Vision confidence is below threshold
///    AND the user has confirmed AI usage. Hard-capped at `maxAICallsPerRun`
///    per auto-group session to prevent unexpected API charges.
@MainActor
final class AutoGroupingService {
    static let shared = AutoGroupingService()
    private init() {}

    // MARK: - Configuration

    /// Vision confidence below this triggers the AI fallback (0–1).
    static let visionConfidenceThreshold: Float = 0.55

    /// Maximum Claude API calls per single auto-group run.
    static let maxAICallsPerRun = 100

    /// Construction categories surfaced in the UI and returned by the AI.
    static let categories: [String] = [
        "Electrical", "Plumbing", "HVAC", "Framing", "Roofing",
        "Siding", "Drywall", "Flooring","Carpet", "Hardwood", "Foundation",
        "Exterior", "Interior", "General", "Outlets", "Switches", "Technology"
    ]

    // Tracks AI usage within the current run; reset in `autoGroup`.
    private var aiCallsThisRun = 0

    // MARK: - Public API

    /// Auto-group all un-grouped photos in `project`.
    /// - Parameters:
    ///   - project: The project whose photos are classified.
    ///   - useAI: When `true`, low-confidence Vision results fall back to Claude.
    ///   - onProgress: Called after each photo is classified; passes (completed, total).
    /// - Returns: Number of photos that received a new subfolder.
    func autoGroup(
        project: Project,
        useAI: Bool,
        onProgress: @escaping (Int, Int) -> Void
    ) async -> Int {
        aiCallsThisRun = 0
        let unclassified = project.photoEntries.filter { $0.subfolderName == nil }
        let total = unclassified.count
        var classified = 0

        for (index, entry) in unclassified.enumerated() {
            if let category = await classifyPhoto(entry: entry, useAI: useAI) {
                entry.subfolderName = category
                classified += 1
            }
            onProgress(index + 1, total)
        }
        return classified
    }

    // MARK: - Classification

    private func classifyPhoto(entry: PhotoEntry, useAI: Bool) async -> String? {
        guard let image = await loadImage(for: entry) else { return nil }

        let (visionResult, confidence) = await classifyWithVision(image: image)

        if let result = visionResult, confidence >= Self.visionConfidenceThreshold {
            return result
        }

        // AI fallback
        if useAI, APIConfig.hasClaudeKey, aiCallsThisRun < Self.maxAICallsPerRun {
            aiCallsThisRun += 1
            if let aiResult = await classifyWithClaude(image: image) {
                return aiResult
            }
        }

        // Return low-confidence Vision result rather than nothing
        return visionResult ?? "General"
    }

    // MARK: - On-Device Vision

    private func classifyWithVision(image: UIImage) async -> (String?, Float) {
        guard let cgImage = image.cgImage else { return (nil, 0) }

        return await withCheckedContinuation { continuation in
            let request = VNClassifyImageRequest { request, error in
                guard error == nil,
                      let observations = request.results as? [VNClassificationObservation]
                else {
                    continuation.resume(returning: (nil, 0))
                    return
                }

                var bestCategory: String?
                var bestScore: Float = 0

                for obs in observations where obs.confidence > 0.05 {
                    if let cat = Self.mapVisionLabel(obs.identifier), obs.confidence > bestScore {
                        bestScore = obs.confidence
                        bestCategory = cat
                    }
                }
                continuation.resume(returning: (bestCategory, bestScore))
            }

            let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
            try? handler.perform([request])
        }
    }

    /// Maps Vision framework label identifiers → construction category strings.
    static func mapVisionLabel(_ label: String) -> String? {
        let l = label.lowercased()
        let map: [(keywords: [String], category: String)] = [
            (["electric", "wire", "outlet", "socket", "panel", "circuit", "switch", "conduit", "breaker"], "Electrical"),
            (["plumb", "pipe", "faucet", "drain", "toilet", "sink", "valve", "sewer", "water_heater"], "Plumbing"),
            (["hvac", "duct", "vent", "furnace", "heat", "cool", "air_condition", "boiler", "thermostat"], "HVAC"),
            (["frame", "stud", "lumber", "beam", "joist", "truss", "sheathing", "wood_frame"], "Framing"),
            (["roof", "shingle", "gutter", "flashing", "fascia", "soffit", "chimney"], "Roofing"),
            (["siding", "cladding", "facade", "vinyl", "brick", "stucco"], "Siding"),
            (["drywall", "plaster", "gypsum", "ceiling", "tape_joint"], "Drywall"),
            (["floor", "tile", "carpet", "hardwood", "laminate", "subfloor", "grout"], "Flooring"),
            (["foundation", "concrete", "basement", "footing", "slab", "rebar"], "Foundation"),
            (["outdoor", "exterior", "landscape", "yard", "fence", "driveway", "sidewalk"], "Exterior"),
            (["indoor", "interior", "room", "kitchen", "bathroom", "living", "bedroom", "hallway"], "Interior"),
        ]
        for (keywords, category) in map {
            if keywords.contains(where: { l.contains($0) }) { return category }
        }
        return nil
    }

    // MARK: - Claude API Fallback

    private func classifyWithClaude(image: UIImage) async -> String? {
        // Compress thumbnail to keep cost and latency low (~$0.001 per call with Haiku)
        let targetSize = CGSize(width: 512, height: 512)
        guard let resized = resized(image, to: targetSize),
              let jpegData = resized.jpegData(compressionQuality: 0.5)
        else { return nil }

        let base64 = jpegData.base64EncodedString()
        let categoriesList = AutoGroupingService.categories.joined(separator: ", ")

        let body: [String: Any] = [
            "model": "claude-haiku-4-5-20251001",
            "max_tokens": 10,
            "messages": [[
                "role": "user",
                "content": [
                    [
                        "type": "image",
                        "source": [
                            "type": "base64",
                            "media_type": "image/jpeg",
                            "data": base64
                        ]
                    ],
                    [
                        "type": "text",
                        "text": "Construction site photo. Reply with exactly one word from: \(categoriesList). Pick the best match."
                    ]
                ]
            ]]
        ]

        guard let url = URL(string: "https://api.anthropic.com/v1/messages"),
              let bodyData = try? JSONSerialization.data(withJSONObject: body)
        else { return nil }

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(APIConfig.claudeAPIKey, forHTTPHeaderField: "x-api-key")
        req.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        req.httpBody = bodyData
        req.timeoutInterval = 15

        guard let (data, _) = try? await URLSession.shared.data(for: req),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let content = (json["content"] as? [[String: Any]])?.first,
              let text = (content["text"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        else { return nil }

        // Match case-insensitively against the canonical list
        return Self.categories.first { $0.lowercased() == text.lowercased() } ?? "General"
    }

    // MARK: - Helpers

    private func loadImage(for entry: PhotoEntry) async -> UIImage? {
        if let data = entry.annotationData { return UIImage(data: data) }
        if !entry.localIdentifier.isEmpty {
            return await PhotoLibraryService.shared.loadThumbnail(
                for: entry.localIdentifier,
                size: CGSize(width: 512, height: 512)
            )
        }
        if let url = entry.cloudPhotoURL {
            return await FirebaseUserSyncService.shared.downloadImage(from: url)
        }
        return nil
    }

    private func resized(_ image: UIImage, to size: CGSize) -> UIImage? {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
    }
}

