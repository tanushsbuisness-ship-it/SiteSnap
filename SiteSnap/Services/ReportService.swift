import PDFKit
import UIKit
internal import Photos
import SwiftData

@MainActor
final class ReportService {
    static let shared = ReportService()
    private init() {}

    func generatePDF(for project: Project, photoService: PhotoLibraryService) async -> Data? {
        let entries = project.photoEntries.sorted { $0.timestamp < $1.timestamp }
        let grouped = AutoSortingEngine.shared.groupByDate(entries)

        let pdfMetaData: [CFString: Any] = [
            kCGPDFContextTitle: project.name,
            kCGPDFContextAuthor: "SiteSnap"
        ]
        let format = UIGraphicsPDFRendererFormat()
        format.documentInfo = pdfMetaData as [String: Any]

        let pageWidth: CGFloat = 612
        let pageHeight: CGFloat = 792
        let margin: CGFloat = 40
        let renderer = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: pageWidth, height: pageHeight), format: format)

        let data = await renderer.pdfData { ctx in
            var yOffset: CGFloat = margin

            func newPage() {
                ctx.beginPage()
                yOffset = margin
            }

            func checkPageBreak(needed: CGFloat) {
                if yOffset + needed > pageHeight - margin {
                    newPage()
                }
            }

            newPage()

            // Title
            let titleAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.boldSystemFont(ofSize: 24),
                .foregroundColor: UIColor.black
            ]
            let title = NSAttributedString(string: project.name, attributes: titleAttrs)
            title.draw(at: CGPoint(x: margin, y: yOffset))
            yOffset += 36

            // Subtitle
            let subtitleAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 12),
                .foregroundColor: UIColor.gray
            ]
            let dateRange = self.dateRangeString(from: entries)
            let subtitle = NSAttributedString(string: "Report generated: \(Self.longDate(Date()))  •  Photos: \(entries.count)  •  Dates: \(dateRange)", attributes: subtitleAttrs)
            subtitle.draw(at: CGPoint(x: margin, y: yOffset))
            yOffset += 24

            // Divider
            let linePath = UIBezierPath()
            linePath.move(to: CGPoint(x: margin, y: yOffset))
            linePath.addLine(to: CGPoint(x: pageWidth - margin, y: yOffset))
            UIColor.lightGray.setStroke()
            linePath.stroke()
            yOffset += 16

            for group in grouped {
                checkPageBreak(needed: 60)

                // Date header
                let dateHeaderAttrs: [NSAttributedString.Key: Any] = [
                    .font: UIFont.boldSystemFont(ofSize: 14),
                    .foregroundColor: UIColor.darkGray
                ]
                let dateHeader = NSAttributedString(string: Self.friendlyDate(group.date), attributes: dateHeaderAttrs)
                dateHeader.draw(at: CGPoint(x: margin, y: yOffset))
                yOffset += 22

                let cols = 2
                let spacing: CGFloat = 12
                let imgWidth = (pageWidth - margin * 2 - spacing) / CGFloat(cols)
                let imgHeight = imgWidth * 0.75 // 4:3 cell
                var col = 0

                for entry in group.photos {
                    if col == 0 {
                        checkPageBreak(needed: imgHeight + 40)
                    }
                    let x = margin + CGFloat(col) * (imgWidth + spacing)
                    let cellRect = CGRect(x: x, y: yOffset, width: imgWidth, height: imgHeight)

                    // Use annotated image if available, otherwise load from library
                    let sourceImage: UIImage?
                    if let annotData = entry.annotationData {
                        sourceImage = UIImage(data: annotData)
                    } else {
                        sourceImage = Self.syncLoadThumbnail(identifier: entry.localIdentifier, size: CGSize(width: imgWidth * 2, height: imgHeight * 2))
                    }
                    if let image = sourceImage {
                        // Draw with aspect-fit so the full image is visible
                        let drawRect = Self.aspectFitRect(imageSize: image.size, in: cellRect)
                        image.draw(in: drawRect)
                    } else {
                        UIColor.systemGray5.setFill()
                        UIBezierPath(rect: cellRect).fill()
                    }

                    // Notes caption below image
                    if let notes = entry.notes, !notes.isEmpty {
                        let notesAttrs: [NSAttributedString.Key: Any] = [
                            .font: UIFont.italicSystemFont(ofSize: 8),
                            .foregroundColor: UIColor.darkGray
                        ]
                        let notesStr = NSAttributedString(string: notes, attributes: notesAttrs)
                        let maxWidth = imgWidth - 4
                        let notesRect = CGRect(x: x + 2, y: yOffset + imgHeight + 2, width: maxWidth, height: 16)
                        notesStr.draw(with: notesRect, options: .truncatesLastVisibleLine, context: nil)
                    }

                    // Tag badge (built-in or custom)
                    let tagLabel: String?
                    let tagUIColor: UIColor
                    if let tag = entry.tag {
                        tagLabel = tag.rawValue
                        tagUIColor = Self.uiColor(for: tag)
                    } else if let custom = entry.customTagRef {
                        tagLabel = custom.name
                        tagUIColor = Self.uiColorNamed(custom.colorName)
                    } else {
                        tagLabel = nil
                        tagUIColor = .systemBlue
                    }
                    if let label = tagLabel {
                        let tagAttrs: [NSAttributedString.Key: Any] = [
                            .font: UIFont.boldSystemFont(ofSize: 9),
                            .foregroundColor: UIColor.white
                        ]
                        let tagStr = NSAttributedString(string: " \(label) ", attributes: tagAttrs)
                        let tagSize = tagStr.size()
                        let badgePadding: CGFloat = 4
                        let badgeRect = CGRect(
                            x: x + badgePadding,
                            y: yOffset + imgHeight - tagSize.height - badgePadding * 2 - 4,
                            width: tagSize.width + badgePadding,
                            height: tagSize.height + badgePadding
                        )
                        tagUIColor.setFill()
                        UIBezierPath(roundedRect: badgeRect, cornerRadius: 3).fill()
                        tagStr.draw(at: CGPoint(x: badgeRect.minX + badgePadding / 2, y: badgeRect.minY + badgePadding / 2))
                    }

                    col += 1
                    if col >= cols {
                        col = 0
                        yOffset += imgHeight + 20 + spacing // 20 for notes line
                    }
                }
                if col > 0 { yOffset += imgHeight + 20 + spacing }
                yOffset += 16
            }
        }
        return data
    }

    private func dateRangeString(from entries: [PhotoEntry]) -> String {
        guard let first = entries.first?.timestamp, let last = entries.last?.timestamp else { return "N/A" }
        if Calendar.current.isDate(first, inSameDayAs: last) {
            return Self.shortDate(first)
        }
        return "\(Self.shortDate(first)) – \(Self.shortDate(last))"
    }

    private static func shortDate(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateStyle = .short
        return f.string(from: date)
    }

    private static func longDate(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .short
        return f.string(from: date)
    }

    static func friendlyDate(_ dateGroup: String) -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        guard let d = f.date(from: dateGroup) else { return dateGroup }
        f.dateStyle = .full
        f.dateFormat = nil
        return f.string(from: d)
    }

    private static func aspectFitRect(imageSize: CGSize, in rect: CGRect) -> CGRect {
        let scale = min(rect.width / imageSize.width, rect.height / imageSize.height)
        let w = imageSize.width * scale
        let h = imageSize.height * scale
        return CGRect(
            x: rect.minX + (rect.width - w) / 2,
            y: rect.minY + (rect.height - h) / 2,
            width: w,
            height: h
        )
    }

    private static func uiColorNamed(_ name: String) -> UIColor {
        switch name {
        case "red":    return .systemRed
        case "orange": return .systemOrange
        case "yellow": return .systemYellow
        case "green":  return .systemGreen
        case "teal":   return .systemTeal
        case "blue":   return .systemBlue
        case "purple": return .systemPurple
        case "pink":   return .systemPink
        default:       return .systemGray
        }
    }

    private static func uiColor(for tag: PhotoTag) -> UIColor {
        switch tag {
        case .before:    return .systemBlue
        case .after:     return .systemGreen
        case .issue:     return .systemRed
        case .completed: return .systemPurple
        }
    }

    private static func syncLoadThumbnail(identifier: String, size: CGSize) -> UIImage? {
        var result: UIImage?
        let sema = DispatchSemaphore(value: 0)
        let options = PHFetchOptions()
        let assets = PHAsset.fetchAssets(withLocalIdentifiers: [identifier], options: options)
        guard let asset = assets.firstObject else { return nil }
        let reqOpts = PHImageRequestOptions()
        reqOpts.isSynchronous = true
        reqOpts.deliveryMode = .highQualityFormat
        PHImageManager.default().requestImage(for: asset, targetSize: size, contentMode: .aspectFill, options: reqOpts) { img, _ in
            result = img
            sema.signal()
        }
        sema.wait()
        return result
    }
}
