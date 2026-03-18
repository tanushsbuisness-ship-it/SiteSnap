import SwiftUI
import Combine
import MapKit
import CoreLocation
import SwiftData

enum ProjectFormMode {
    case create
    case edit(Project)
}

struct CreateEditProjectView: View {
    let mode: ProjectFormMode
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @EnvironmentObject private var projectVM: ProjectViewModel

    @State private var name = ""
    @State private var address = ""
    @State private var radiusFeet = 200.0
    @State private var coordinate: CLLocationCoordinate2D?
    @State private var mapRegion = MKCoordinateRegion(
        center: CLLocationCoordinate2D(latitude: 37.3318, longitude: -122.0312),
        span: MKCoordinateSpan(latitudeDelta: 0.05, longitudeDelta: 0.05)
    )
    @State private var isSaving = false
    @State private var showLocationError = false
    @State private var isFetchingAddress = false
    @StateObject private var locationManager = LocationPickerManager()

    private var isEdit: Bool {
        if case .edit = mode { return true }
        return false
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Project Details") {
                    TextField("Project Name", text: $name)
                        .autocorrectionDisabled()
                    
                    HStack {
                        TextField("Address (optional)", text: $address)
                            .autocorrectionDisabled()
                        
                        if isFetchingAddress {
                            ProgressView()
                        }
                    }
                }

                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Tap map to set jobsite location")
                            .font(.caption).foregroundStyle(.secondary)

                        Map(coordinateRegion: $mapRegion, interactionModes: .all, annotationItems: pinItems) { pin in
                            MapPin(coordinate: pin.coordinate, tint: .blue)
                        }
                        .frame(height: 220)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                        .onTapGesture(coordinateSpace: .local) { location in
                            // Map tap — convert tap point to coordinate
                            // Using gesture recogniser workaround via overlay
                        }
                        .overlay(
                            MapTapOverlay(region: $mapRegion) { coord in
                                coordinate = coord
                                mapRegion.center = coord
                                fetchAddressForCoordinate(coord)
                            }
                        )

                        Button {
                            locationManager.requestCurrentLocation { loc in
                                coordinate = loc
                                mapRegion.center = loc
                                fetchAddressForCoordinate(loc)
                            }
                        } label: {
                            Label("Use Current Location", systemImage: "location.fill")
                                .font(.subheadline)
                        }

                        if let coord = coordinate {
                            Text(String(format: "%.5f, %.5f", coord.latitude, coord.longitude))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                } header: {
                    Text("Location")
                }

                Section("Detection Radius") {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("\(Int(radiusFeet)) ft")
                                .font(.headline)
                                .monospacedDigit()
                            Spacer()
                            Text(radiusDescription)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Slider(value: $radiusFeet, in: 50...2640, step: 50)
                            .tint(.blue)
                    }
                }
            }
            .navigationTitle(isEdit ? "Edit Project" : "New Project")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(isEdit ? "Save" : "Create") {
                        save()
                    }
                    .bold()
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || coordinate == nil)
                }
            }
            .onAppear { populateIfEditing() }
            .alert("Location Required", isPresented: $showLocationError) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Please tap the map or use your current location to set the project location.")
            }
        }
    }

    private var pinItems: [IdentifiableCoordinate] {
        guard let c = coordinate else { return [] }
        return [IdentifiableCoordinate(coordinate: c)]
    }

    private var radiusDescription: String {
        let meters = radiusFeet * 0.3048
        if meters < 100 { return "Tight (single floor)" }
        if meters < 300 { return "Standard (building)" }
        return "Wide (campus/complex)"
    }

    private func populateIfEditing() {
        if case .edit(let project) = mode {
            name = project.name
            address = project.address ?? ""
            radiusFeet = project.radiusFeet
            let coord = CLLocationCoordinate2D(latitude: project.latitude, longitude: project.longitude)
            coordinate = coord
            mapRegion.center = coord
        } else {
            // Default to user location if available
            locationManager.requestCurrentLocation { loc in
                if coordinate == nil {
                    coordinate = loc
                    mapRegion.center = loc
                    fetchAddressForCoordinate(loc)
                }
            }
        }
    }
    
    private func fetchAddressForCoordinate(_ coord: CLLocationCoordinate2D) {
        isFetchingAddress = true
        Task {
            if let fetchedAddress = await GeocodingService.shared.fetchAddress(
                latitude: coord.latitude,
                longitude: coord.longitude
            ) {
                address = fetchedAddress
            }
            isFetchingAddress = false
        }
    }

    private func save() {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        guard let coord = coordinate else {
            showLocationError = true
            return
        }

        let trimmedAddress = address.trimmingCharacters(in: .whitespaces)
        let finalAddress = trimmedAddress.isEmpty ? nil : trimmedAddress

        switch mode {
        case .create:
            projectVM.createProject(
                name: trimmed,
                latitude: coord.latitude,
                longitude: coord.longitude,
                radiusFeet: radiusFeet,
                address: finalAddress,
                context: context
            )
        case .edit(let project):
            projectVM.updateProject(
                project,
                name: trimmed,
                latitude: coord.latitude,
                longitude: coord.longitude,
                radiusFeet: radiusFeet,
                address: finalAddress,
                context: context
            )
        }
        dismiss()
    }
}

struct IdentifiableCoordinate: Identifiable {
    let id = UUID()
    let coordinate: CLLocationCoordinate2D
}

// Overlay to handle map taps since MapKit tap gesture has no direct API
struct MapTapOverlay: UIViewRepresentable {
    @Binding var region: MKCoordinateRegion
    let onTap: (CLLocationCoordinate2D) -> Void

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .clear
        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.tapped(_:)))
        view.addGestureRecognizer(tap)
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        context.coordinator.region = region
        context.coordinator.onTap = onTap
    }

    func makeCoordinator() -> Coordinator { Coordinator(region: region, onTap: onTap) }

    class Coordinator: NSObject {
        var region: MKCoordinateRegion
        var onTap: (CLLocationCoordinate2D) -> Void

        init(region: MKCoordinateRegion, onTap: @escaping (CLLocationCoordinate2D) -> Void) {
            self.region = region
            self.onTap = onTap
        }

        @objc func tapped(_ gesture: UITapGestureRecognizer) {
            let point = gesture.location(in: gesture.view)
            guard let view = gesture.view else { return }
            let size = view.bounds.size
            let lat = region.center.latitude + region.span.latitudeDelta * (0.5 - Double(point.y / size.height))
            let lon = region.center.longitude + region.span.longitudeDelta * (Double(point.x / size.width) - 0.5)
            onTap(CLLocationCoordinate2D(latitude: lat, longitude: lon))
        }
    }
}

@MainActor
final class LocationPickerManager: NSObject, ObservableObject, CLLocationManagerDelegate {
    
    private let manager = CLLocationManager()
    private var callback: ((CLLocationCoordinate2D) -> Void)?

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
    }

    func requestCurrentLocation(completion: @escaping (CLLocationCoordinate2D) -> Void) {
        callback = completion
        switch manager.authorizationStatus {
        case .authorizedWhenInUse, .authorizedAlways:
            manager.requestLocation()
        case .notDetermined:
            manager.requestWhenInUseAuthorization()
        default: break
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let loc = locations.first else { return }
        Task { @MainActor in
            self.callback?(loc.coordinate)
            self.callback = nil
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        if manager.authorizationStatus == .authorizedWhenInUse || manager.authorizationStatus == .authorizedAlways {
            manager.requestLocation()
        }
    }
}
