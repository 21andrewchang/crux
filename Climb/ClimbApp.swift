import SwiftUI
import SwiftData
import UIKit
import OSLog

@main
struct ClimbApp: App {
    init() {
        // Older builds kept recordings out of the backup; they are the only copy now.
        // Swept off the main thread so it never holds up the first frame.
        Task.detached(priority: .utility) { VideoStore.includeVideosInBackup() }

        // Shaking the phone is not an undo gesture here — the note carries its own
        // undo button, and a bag-jostle should never eat what was just typed.
        UIApplication.shared.applicationSupportsShakeToEdit = false

        // The back chevron is the system's own button, not one of ours, so it can only
        // be sized through the bar's appearance — and it has to be, or it stands a
        // head taller than every mark beside it. The appearance objects already on the
        // proxy are edited in place rather than replaced: a fresh one would come with
        // its own background and take the bar's glass with it.
        let back = topBarGlyphImage("chevron.backward")
        let bar = UINavigationBar.appearance()
        for appearance in [bar.standardAppearance, bar.scrollEdgeAppearance, bar.compactAppearance] {
            appearance?.setBackIndicatorImage(back, transitionMaskImage: back)
        }
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                // The app is one surface, black, in any system appearance.
                .preferredColorScheme(.dark)
                .tint(.white)
        }
        .modelContainer(Self.container)
    }

    /// The store, synced to the private CloudKit database — which is what stops the
    /// phone being the only copy. Sessions, attempts, climbs and notes ride up and
    /// follow the Apple ID. Attempt videos do not: they are files in Application
    /// Support that the store only names, so they still live on the phone alone.
    ///
    /// Sync is allowed to fail. No iCloud account, no network on first launch, an
    /// entitlement that did not make it into the build — any of those throw here, and
    /// a container that will not open is a crash on launch, which is the one failure
    /// that ends with the app being deleted and the data going with it. So a second
    /// try opens the same file with sync switched off: the app runs exactly as it did
    /// before, just unsynced, and picks sync back up on a later launch.
    private static let logger = Logger(subsystem: "com.627b8d.Crux", category: "store")

    static let container: ModelContainer = {
        let schema = Schema([ClimbSession.self, Attempt.self, NoteBlock.self])
        do {
            return try ModelContainer(
                for: schema,
                configurations: ModelConfiguration(schema: schema, cloudKitDatabase: .private("iCloud.com.627b8d.Crux"))
            )
        } catch {
            // Said out loud rather than swallowed. This fallback hid a dead sync for a
            // whole day once — CloudKit had refused the model over a relationship with
            // no inverse, and because the second try always works, nothing anywhere
            // said so. A fallback that cannot be observed is indistinguishable from the
            // feature working.
            logger.error("CloudKit refused the store, opening unsynced: \(error, privacy: .public)")
            do {
                return try ModelContainer(
                    for: schema,
                    configurations: ModelConfiguration(schema: schema, cloudKitDatabase: .none)
                )
            } catch {
                fatalError("Could not open the store, with or without sync: \(error)")
            }
        }
    }()
}
