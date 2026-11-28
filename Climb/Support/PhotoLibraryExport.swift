import Photos

/// Copies an attempt's video out to the camera roll, when asked from its menu.
///
/// Attempts live only in the app's own storage; nothing is copied to Photos on its
/// own any more, so a session no longer costs its footage twice. Add-only access is
/// all it asks for: nothing here ever reads the library back.
enum PhotoLibraryExport {
    /// Saves a copy of `url` to Photos. False when access was refused or the save
    /// failed, so the menu that asked can say so.
    @discardableResult
    static func save(videoAt url: URL) async -> Bool {
        guard await requestAddAccess() else { return false }
        return (try? await PHPhotoLibrary.shared().performChanges {
            let request = PHAssetCreationRequest.forAsset()
            let options = PHAssetResourceCreationOptions()
            // The app keeps its own copy in Application Support, so Photos takes a copy
            // rather than moving the file out from under the attempt.
            options.shouldMoveFile = false
            request.addResource(with: .video, fileURL: url, options: options)
        }) != nil
    }

    private static func requestAddAccess() async -> Bool {
        switch PHPhotoLibrary.authorizationStatus(for: .addOnly) {
        case .authorized, .limited: return true
        case .notDetermined:
            let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
            return status == .authorized || status == .limited
        default: return false
        }
    }
}
