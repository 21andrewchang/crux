import SwiftUI
import SwiftData
import UIKit
import OSLog
import PostHog

// PostHog configuration.
// The project token is a public client-side key — it ships in the binary, which is
// the recommended approach for iOS. The host value is also embedded so the SDK can
// always reach its servers regardless of how the app is launched.
private let posthogProjectToken = "phc_Ayc7VNr8hc7hCoU6CBCwDTgoefmVxjcmg9RcpqZbXD4n"
private let posthogHost = "https://us.i.posthog.com"

@main
struct ClimbApp: App {
    init() {
        // PostHog: set up analytics once, as early as possible, before any event
        // capture. The token and host ship in the binary so analytics work in all
        // build flavors — debug, TestFlight, and App Store.
        let config = PostHogConfig(projectToken: posthogProjectToken, host: posthogHost)
        config.captureApplicationLifecycleEvents = true
        // Replay is off for the first release. It records the screen rather than only
        // what was tapped, which is a different thing to have to declare on the App
        // Store privacy card and a different thing to ask somebody to agree to — and
        // nothing in the first version needs it to answer the questions being asked of
        // it. Turning it back on is these two lines and the project's own switch:
        //   config.sessionReplay = true
        //   config.sessionReplayConfig.screenshotMode = true
        config.sessionReplay = false
        // Crashes are written to disk and uploaded on the next launch. Non-fatal
        // exception autocapture rides on the project's remote error-tracking setting
        // rather than a flag here.
        config.errorTrackingConfig.autoCapture = true
        #if DEBUG
        config.debug = true
        #endif
        PostHogSDK.shared.setup(config)

        // Recordings made before the app started excluding them are still sitting in
        // the backup. Sweeping once per launch, off the main thread, catches them
        // without holding up the first frame.
        Task.detached(priority: .utility) { VideoStore.excludeExistingVideosFromBackup() }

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
