import Photos

/// Copies an attempt's video out to the camera roll, when asked from its menu — or
/// every one as it is recorded, when the options menu's toggle is on.
///
/// Attempts live in the app's own storage; nothing is copied to Photos on its own
/// unless that toggle says so, so by default a session costs its footage once. Add-only access is
/// all it asks for: nothing here ever reads the library back.
enum PhotoLibraryExport {
    /// The options menu's "Save all videos to camera roll": off by default, so the
    /// app's copy stays the only one unless asked. When on, every new recording is
    /// also copied to Photos as it is saved.
    static let saveAllKey = "saveAllVideosToCameraRoll"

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

    static func requestAddAccess() async -> Bool {
        switch PHPhotoLibrary.authorizationStatus(for: .addOnly) {
        case .authorized, .limited: return true
        case .notDetermined:
            let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
            return status == .authorized || status == .limited
        default: return false
        }
    }
}
