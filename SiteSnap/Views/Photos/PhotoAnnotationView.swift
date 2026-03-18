import SwiftUI
import PencilKit
import SwiftData
import FirebaseAuth

struct PhotoAnnotationView: View {
    let entry: PhotoEntry
    let baseImage: UIImage
    let context: ModelContext          // passed explicitly — fullScreenCover doesn't reliably inherit modelContext
    @Environment(\.dismiss) private var dismiss

    @State private var canvasView = PKCanvasView()

    var body: some View {
        NavigationStack {
            GeometryReader { geo in
                let fitted = aspectFitSize(imageSize: baseImage.size, in: geo.size)
                ZStack {
                    Color.black.ignoresSafeArea()
                    Image(uiImage: baseImage)
                        .resizable()
                        .scaledToFit()
                    AnnotationCanvasRepresentable(canvasView: $canvasView)
                        .frame(width: fitted.width, height: fitted.height)
                }
            }
            .ignoresSafeArea(edges: .bottom)
            .navigationTitle("Annotate")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Save") { save() }.bold()
                }
                ToolbarItem(placement: .bottomBar) {
                    Button {
                        canvasView.drawing = PKDrawing()
                    } label: {
                        Label("Clear", systemImage: "trash")
                    }
                }
            }
        }
    }

    private func aspectFitSize(imageSize: CGSize, in container: CGSize) -> CGSize {
        let scale = min(container.width / imageSize.width, container.height / imageSize.height)
        return CGSize(width: imageSize.width * scale, height: imageSize.height * scale)
    }

    private func save() {
        // Use canvasView.bounds directly — no dependency on @State timing
        let canvasBounds = canvasView.bounds
        guard canvasBounds.width > 0 else { dismiss(); return }

        // Render drawing at full image resolution
        let scale = baseImage.size.width / canvasBounds.width
        let drawingImage = canvasView.drawing.image(from: canvasBounds, scale: scale)

        let outputRect = CGRect(origin: .zero, size: baseImage.size)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(size: baseImage.size, format: format)
        let result = renderer.image { _ in
            // draw(in:) scales both images to fill the full output rect
            baseImage.draw(in: outputRect)
            drawingImage.draw(in: outputRect)
        }

        guard let jpegData = result.jpegData(compressionQuality: 0.88) else { dismiss(); return }
        entry.annotationData = jpegData
        try? context.save()

        // Sync annotation to Firebase so it persists across devices
        if let uid = Auth.auth().currentUser?.uid {
            Task {
                await FirebaseUserSyncService.shared.uploadAnnotation(for: entry, userId: uid)
                try? context.save()
            }
        }

        dismiss()
    }
}

// MARK: - UIViewRepresentable for PKCanvasView

private struct AnnotationCanvasRepresentable: UIViewRepresentable {
    @Binding var canvasView: PKCanvasView

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> PKCanvasView {
        canvasView.backgroundColor = .clear
        canvasView.isOpaque = false
        canvasView.drawingPolicy = .anyInput

        context.coordinator.toolPicker.setVisible(true, forFirstResponder: canvasView)
        context.coordinator.toolPicker.addObserver(canvasView)
        DispatchQueue.main.async { canvasView.becomeFirstResponder() }

        return canvasView
    }

    func updateUIView(_ uiView: PKCanvasView, context: Context) {}

    class Coordinator {
        let toolPicker = PKToolPicker()
    }
}
