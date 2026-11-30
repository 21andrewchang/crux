import Foundation
import Observation

/// Crux's own analytics and remote switches, against its own tiny server
/// (`server/` in this repo, at `Pulse.host`). Two things only:
///
/// - **The one number.** Each time this phone records a video (not the tutorial's
///   practice one), it says so: a random id made on the phone and the local date. And
///   once, that the tutorial was finished. No name, no account, nothing else.
///   The server turns those into "of the phones that started in a week, the share that
///   recorded again 1, 2, 3 weeks later".
/// - **The funnel.** Installs (first launch), the check-in quiz, the tutorial; the
///   server adds "recorded" and "came back" (recorded on a second day) from the videos.
/// - **The switches.** Whether the paywall is up for new installs, who started early
///   enough to be kept free, and the oldest version that may still run.
///
/// Mac-installed builds send too, marked as Andrew's phone: the dashboard shows that
/// phone on its own line and leaves it out of every number.
@MainActor @Observable
final class Pulse {
    static let shared = Pulse()

    static let host = URL(string: "https://crux-pulse.21andrewch.workers.dev")!

    private static let idKey = "pulse.id"
    private static let firstLaunchKey = "pulse.firstLaunch"
    private static let paywallKey = "pulse.paywall"
    private static let freeBeforeKey = "pulse.freeBefore"
    private static let minVersionKey = "pulse.minVersion"
    private static let installSentKey = "pulse.installSent"

    /// Last known switches, kept between launches so a launch offline acts as the one
    /// before it did.
    private(set) var paywallOn: Bool
    private(set) var freeBefore: Date?
    private(set) var minVersion: String?

    /// When this install first ran. Every install already out there gets today, the day
    /// this shipped — they are the early ones, and they started before any wall.
    let firstLaunch: Date

    private let id: String

    private init() {
        let defaults = UserDefaults.standard
        if let saved = defaults.string(forKey: Self.idKey) {
            id = saved
        } else {
            id = UUID().uuidString
            defaults.set(id, forKey: Self.idKey)
        }
        if let saved = defaults.object(forKey: Self.firstLaunchKey) as? Date {
            firstLaunch = saved
        } else {
            firstLaunch = Date()
            defaults.set(firstLaunch, forKey: Self.firstLaunchKey)
        }
        paywallOn = defaults.bool(forKey: Self.paywallKey)
        freeBefore = defaults.object(forKey: Self.freeBeforeKey) as? Date
        minVersion = defaults.string(forKey: Self.minVersionKey)
    }

    /// Whether this install meets the paywall: it's on, and this install started after
    /// the day it first went on. Early installs are free for good.
    var paywallApplies: Bool {
        guard paywallOn else { return false }
        guard let freeBefore else { return true }
        return firstLaunch >= freeBefore
    }

    /// Whether this build is older than the oldest the server still allows.
    var mustUpdate: Bool {
        guard let minVersion, !minVersion.isEmpty,
              let current = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String
        else { return false }
        return current.compare(minVersion, options: .numeric) == .orderedAscending
    }

    /// A video was recorded: tell the server. Every recording is counted; a lost one
    /// (offline) is simply not.
    func recordedVideo() {
        var request = URLRequest(url: Self.host.appendingPathComponent("ping"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)
        Task { _ = try? await URLSession.shared.data(for: request) }
    }

    /// This install, once: the top of the funnel (installs → tutorials → recorded).
    /// Sent until it lands, so a first launch offline still counts later. Installs from
    /// before this shipped count on their first launch of it.
    private func sendInstallIfNeeded() async {
        guard !UserDefaults.standard.bool(forKey: Self.installSentKey) else { return }
        var request = URLRequest(url: Self.host.appendingPathComponent("install"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)
        guard let (_, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 204 else { return }
        UserDefaults.standard.set(true, forKey: Self.installSentKey)
    }

    /// The check-in quiz answered. The server keeps the first per phone (the funnel's
    /// second step); later days' check-ins are sent too but only that one counts.
    func finishedQuiz() {
        var request = URLRequest(url: Self.host.appendingPathComponent("quiz"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)
        Task { _ = try? await URLSession.shared.data(for: request) }
    }

    /// The tutorial finished. Counted once per phone, however many times it's run.
    func finishedTutorial() {
        var request = URLRequest(url: Self.host.appendingPathComponent("tutorial"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)
        Task { _ = try? await URLSession.shared.data(for: request) }
    }

    /// The switches, fetched at launch and whenever the app comes back.
    func refresh() async {
        await sendInstallIfNeeded()
        struct Config: Decodable {
            let paywall: Bool
            let freeBefore: String?
            let minVersion: String?
        }
        guard let (data, _) = try? await URLSession.shared.data(from: Self.host.appendingPathComponent("config")),
              let config = try? JSONDecoder().decode(Config.self, from: data)
        else { return }
        let defaults = UserDefaults.standard
        paywallOn = config.paywall
        freeBefore = config.freeBefore.flatMap { ISO8601DateFormatter.withFraction.date(from: $0) }
        minVersion = config.minVersion
        defaults.set(paywallOn, forKey: Self.paywallKey)
        defaults.set(freeBefore, forKey: Self.freeBeforeKey)
        defaults.set(minVersion, forKey: Self.minVersionKey)
    }

    /// What every ping carries. A build installed from the Mac marks its phone as
    /// Andrew's: the server keeps that phone out of the numbers for good, App Store
    /// updates included (the id survives them).
    private var body: [String: Any] {
        var body: [String: Any] = ["id": id, "day": Self.today()]
        #if DEBUG
        body["dev"] = true
        #endif
        return body
    }

    private static func today() -> String {
        let parts = Calendar.current.dateComponents([.year, .month, .day], from: Date())
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }
}

private extension ISO8601DateFormatter {
    /// The server writes `Date.toISOString()`, milliseconds and all.
    static let withFraction: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()
}
