internal import Photos
import CoreLocation
import Combine
import SwiftUI

struct PhotoMetadata {
    let localIdentifier: String
    let timestamp: Date
    let latitude: Double?
    let longitude: Double?
}

@MainActor
final class PhotoLibraryService: NSObject, ObservableObject {
    static let shared = PhotoLibraryService()

    @Published var authorizationStatus: PHAuthorizationStatus = .notDetermined
    @Published var newPhotosDetected: [PhotoMetadata] = []

    private var lastFetchDate: Date {
        get { UserDefaults.standard.object(forKey: "lastPhotoFetch") as? Date ?? .distantPast }
        set { UserDefaults.standard.set(newValue, forKey: "lastPhotoFetch") }
    }

    private override init() {
        super.init()
        authorizationStatus = PHPhotoLibrary.authorizationStatus(for: .readWrite)
    }

    func requestPermission() async {
        let status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        authorizationStatus = status
        if status == .authorized || status == .limited {
            PHPhotoLibrary.shared().register(self)
        }
    }

    func fetchAllPhotos() async -> [PhotoMetadata] {
        guard authorizationStatus == .authorized || authorizationStatus == .limited else { return [] }

        return await Task.detached(priority: .userInitiated) {
            var results: [PhotoMetadata] = []
            let options = PHFetchOptions()
            options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
            options.includeAssetSourceTypes = [.typeUserLibrary, .typeCloudShared, .typeiTunesSynced]

            let assets = PHAsset.fetchAssets(with: .image, options: options)
            assets.enumerateObjects { asset, _, _ in
                let meta = PhotoMetadata(
                    localIdentifier: asset.localIdentifier,
                    timestamp: asset.creationDate ?? Date(),
                    latitude: asset.location?.coordinate.latitude,
                    longitude: asset.location?.coordinate.longitude
                )
                results.append(meta)
            }
            return results
        }.value
    }

    func fetchNewPhotosSinceLastSync() async -> [PhotoMetadata] {
        guard authorizationStatus == .authorized || authorizationStatus == .limited else { return [] }
        let since = lastFetchDate
        let now = Date()

        let results = await Task.detached(priority: .userInitiated) {
            var newOnes: [PhotoMetadata] = []
            let options = PHFetchOptions()
            options.predicate = NSPredicate(format: "creationDate > %@", since as CVarArg)
            options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: true)]

            let assets = PHAsset.fetchAssets(with: .image, options: options)
            assets.enumerateObjects { asset, _, _ in
                newOnes.append(PhotoMetadata(
                    localIdentifier: asset.localIdentifier,
                    timestamp: asset.creationDate ?? Date(),
                    latitude: asset.location?.coordinate.latitude,
                    longitude: asset.location?.coordinate.longitude
                ))
            }
            return newOnes
        }.value

        lastFetchDate = now
        return results
    }

    func loadThumbnail(for identifier: String, size: CGSize = CGSize(width: 200, height: 200)) async -> UIImage? {
        await withCheckedContinuation { continuation in
            let options = PHFetchOptions()
            let assets = PHAsset.fetchAssets(withLocalIdentifiers: [identifier], options: options)
            guard let asset = assets.firstObject else {
                continuation.resume(returning: nil)
                return
            }
            let reqOptions = PHImageRequestOptions()
            reqOptions.isNetworkAccessAllowed = true
            reqOptions.deliveryMode = .opportunistic
            reqOptions.resizeMode = .fast

            PHImageManager.default().requestImage(
                for: asset,
                targetSize: size,
                contentMode: .aspectFill,
                options: reqOptions
            ) { image, info in
                let isDegraded = (info?[PHImageResultIsDegradedKey] as? Bool) ?? false
                if !isDegraded {
                    continuation.resume(returning: image)
                }
            }
        }
    }

    func loadFullImage(for identifier: String) async -> UIImage? {
        await withCheckedContinuation { continuation in
            let options = PHFetchOptions()
            let assets = PHAsset.fetchAssets(withLocalIdentifiers: [identifier], options: options)
            guard let asset = assets.firstObject else {
                continuation.resume(returning: nil)
                return
            }
            let reqOptions = PHImageRequestOptions()
            reqOptions.isNetworkAccessAllowed = true
            reqOptions.deliveryMode = .highQualityFormat

            PHImageManager.default().requestImage(
                for: asset,
                targetSize: PHImageManagerMaximumSize,
                contentMode: .aspectFit,
                options: reqOptions
            ) { image, info in
                let isDegraded = (info?[PHImageResultIsDegradedKey] as? Bool) ?? false
                if !isDegraded {
                    continuation.resume(returning: image)
                }
            }
        }
    }
}

extension PhotoLibraryService: PHPhotoLibraryChangeObserver {
    nonisolated func photoLibraryDidChange(_ changeInstance: PHChange) {
        Task { @MainActor in
            let newPhotos = await self.fetchNewPhotosSinceLastSync()
            self.newPhotosDetected = newPhotos
        }
    }
}
