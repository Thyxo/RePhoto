// De nyeste ægte fotos fra kamerarullen (PhotoKit). De ligger nederst i biblioteket; det nyeste er normalt
// billedet med kortet (taget med den rigtige Kamera-app lige før).
import Photos
import UIKit

final class RealPhotos {
    static let shared = RealPhotos()

    private(set) var assets: [PHAsset] = []          // nyeste først
    let manager = PHCachingImageManager()

    var authorized: Bool {
        let s = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        return s == .authorized || s == .limited
    }
    var limited: Bool { PHPhotoLibrary.authorizationStatus(for: .readWrite) == .limited }
    var undetermined: Bool { PHPhotoLibrary.authorizationStatus(for: .readWrite) == .notDetermined }

    func requestAccess() async -> Bool {
        let s = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        return s == .authorized || s == .limited
    }

    /// Henter de `count` nyeste fotos. `pinned` (et valgt foto) tages med, også selv om det er ældre.
    func load(count: Int, pinned: String? = nil) {
        guard count > 0, authorized else { assets = []; return }
        let opt = PHFetchOptions()
        opt.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        opt.fetchLimit = count
        let res = PHAsset.fetchAssets(with: .image, options: opt)
        var list: [PHAsset] = []
        res.enumerateObjects { a, _, _ in list.append(a) }
        if let pinned, !pinned.isEmpty, !list.contains(where: { $0.localIdentifier == pinned }),
           let p = PHAsset.fetchAssets(withLocalIdentifiers: [pinned], options: nil).firstObject {
            list.append(p)
            list.sort { ($0.creationDate ?? .distantPast) > ($1.creationDate ?? .distantPast) }
        }
        assets = list
    }

    /// Id på det nyeste foto i kamerarullen lige nu (til at se, om der er taget et nyt)
    func newestID() -> String? {
        guard authorized else { return nil }
        let opt = PHFetchOptions()
        opt.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        opt.fetchLimit = 1
        return PHAsset.fetchAssets(with: .image, options: opt).firstObject?.localIdentifier
    }

    func image(_ asset: PHAsset, px: CGFloat, quality: Bool, fit: Bool = false) async -> CGImage? {
        await withCheckedContinuation { cont in
            let o = PHImageRequestOptions()
            o.deliveryMode = quality ? .highQualityFormat : .fastFormat
            o.resizeMode = quality ? .exact : .fast
            o.isNetworkAccessAllowed = true
            o.isSynchronous = false
            var done = false
            manager.requestImage(for: asset, targetSize: CGSize(width: px, height: px),
                                 contentMode: fit ? .aspectFit : .aspectFill, options: o) { img, info in
                let degraded = (info?[PHImageResultIsDegradedKey] as? Bool) ?? false
                if done || (degraded && quality) { return }
                done = true
                cont.resume(returning: img.flatMap(Self.upright))
            }
        }
    }

    /// CGImage der vender rigtigt (UIImage kan have en orientering)
    static func upright(_ img: UIImage) -> CGImage? {
        if img.imageOrientation == .up, let cg = img.cgImage { return cg }
        let f = UIGraphicsImageRendererFormat.default()
        f.scale = 1
        return UIGraphicsImageRenderer(size: img.size, format: f).image { _ in img.draw(at: .zero) }.cgImage
    }

    /// Gem et billede som et nyt foto med samme dato og sted som originalen (så det ligger ved siden af den).
    /// Kopien huskes, så den aldrig selv bliver "billedet med kortet".
    func saveCopy(_ image: CGImage, like original: PHAsset?) async -> Bool {
        guard let data = UIImage(cgImage: image).jpegData(compressionQuality: 0.93) else { return false }
        final class Box: @unchecked Sendable { var id: String? }
        let box = Box()
        do {
            try await PHPhotoLibrary.shared().performChanges {
                let r = PHAssetCreationRequest.forAsset()
                r.addResource(with: .photo, data: data, options: nil)
                if let o = original {
                    r.creationDate = o.creationDate
                    r.location = o.location
                }
                box.id = r.placeholderForCreatedAsset?.localIdentifier
            }
            if let id = box.id { Self.copies.insert(id) }
            return true
        } catch {
            return false
        }
    }

    /// Kopier gemt fra appen (springes over, når det nyeste foto vælges)
    static var copies: Set<String> {
        get { Set(UserDefaults.standard.stringArray(forKey: "rephoto.copies") ?? []) }
        set { UserDefaults.standard.set(Array(newValue.suffix(200)), forKey: "rephoto.copies") }
    }
}
