#if DEBUG
import SwiftData
import UIKit

/// DEBUG `-seedDemo`: fills an empty store with a few weeks of made-up sessions and
/// today's attempts, each with a drawn poster frame, so the simulator shows Sessions
/// the way a phone with real history does. Never runs on a store that has anything in
/// it, and never in Release.
enum DemoSeed {
    @MainActor static func populateIfEmpty(_ context: ModelContext) {
        let all = (try? context.fetch(FetchDescriptor<ClimbSession>())) ?? []
        guard all.isEmpty else { dressUp(all, context); return }
        let calendar = Calendar.current
        let now = Date()
        // Days ago, attempts, efforts cycle, check-in answers.
        let plan: [(Int, Int)] = [(0, 5), (1, 3), (7, 15), (8, 33), (12, 19), (16, 7), (21, 12)]
        let hues: [CGFloat] = [0.33, 0.08, 0.58, 0.95, 0.12, 0.45, 0.75]
        for (index, (daysAgo, count)) in plan.enumerated() {
            let day = calendar.date(byAdding: .day, value: -daysAgo, to: now)!
            let start = daysAgo == 0 ? now.addingTimeInterval(-40 * 60)
                : calendar.date(bySettingHour: 18, minute: 0, second: 0, of: day)!
            let session = ClimbSession(createdAt: start)
            session.startedAt = start
            if daysAgo != 0 { session.endedAt = start.addingTimeInterval(90 * 60) }
            session.checkIn = [index % 3, 1, index % 2, (index + 1) % 3, 0]
            context.insert(session)
            for n in 0..<count {
                let attempt = Attempt(createdAt: start.addingTimeInterval(Double(n) * 180))
                attempt.effortRaw = [0, 1, 1, 2, 0, 3][(n + index) % 6]
                attempt.videoDuration = Double(20 + (n * 17 + index * 7) % 70)
                attempt.thumbnailFilename = poster(id: attempt.id, hue: hues[index], shade: n)
                session.attemptList.append(attempt)
                context.insert(attempt)
            }
        }
        try? context.save()
    }

    /// A store that already has sessions (the simulator's, without their video files):
    /// today gets a handful of attempts if it has none, and every attempt whose poster
    /// is missing gets a drawn one.
    @MainActor private static func dressUp(_ sessions: [ClimbSession], _ context: ModelContext) {
        let now = Date()
        var sessions = sessions
        // A store whose last session was an earlier day gets one for today, so
        // Today always has something to show.
        if !sessions.contains(where: { Calendar.current.isDateInToday($0.startedAt ?? $0.createdAt) }) {
            let start = now.addingTimeInterval(-40 * 60)
            let fresh = ClimbSession(createdAt: start)
            fresh.startedAt = start
            context.insert(fresh)
            sessions.insert(fresh, at: 0)
        }
        if let today = sessions.first(where: { Calendar.current.isDateInToday($0.startedAt ?? $0.createdAt) }),
           today.liveAttempts.isEmpty {
            if today.readiness == nil { today.checkIn = [1, 1, 0, 1, 0] }
            for n in 0..<5 {
                let attempt = Attempt(createdAt: now.addingTimeInterval(Double(n - 5) * 180))
                attempt.effortRaw = [0, 1, 1, 2, 0][n]
                attempt.videoDuration = Double(24 + n * 13)
                today.attemptList.append(attempt)
                context.insert(attempt)
            }
        }
        // `-seed500`: a library the size of a real one, spread over the past sessions.
        if ProcessInfo.processInfo.arguments.contains("-seed500") {
            let total = sessions.reduce(0) { $0 + $1.liveAttempts.count }
            if total < 500, let host = sessions.last {
                for n in 0..<(500 - total) {
                    let attempt = Attempt(createdAt: (host.startedAt ?? host.createdAt).addingTimeInterval(Double(n) * 30))
                    attempt.effortRaw = n % 4
                    attempt.videoDuration = Double(20 + n % 50)
                    host.attemptList.append(attempt)
                    context.insert(attempt)
                }
            }
        }
        // `-seedMany`: a long day, to see how Today holds up under 30 attempts.
        if ProcessInfo.processInfo.arguments.contains("-seedMany"),
           let today = sessions.first(where: { Calendar.current.isDateInToday($0.startedAt ?? $0.createdAt) }),
           today.liveAttempts.count < 30 {
            for n in today.liveAttempts.count..<30 {
                let attempt = Attempt(createdAt: now.addingTimeInterval(Double(n - 30) * 120))
                attempt.effortRaw = [0, 1, 1, 2, 0, 3][n % 6]
                attempt.videoDuration = Double(20 + (n * 11) % 60)
                today.attemptList.append(attempt)
                context.insert(attempt)
            }
        }
        // `-seedBookmarks`: notes with clocks on a few of today's attempts, so the
        // Library shows bookmarks inline.
        if ProcessInfo.processInfo.arguments.contains("-seedBookmarks"),
           let today = sessions.first(where: { Calendar.current.isDateInToday($0.startedAt ?? $0.createdAt) }) {
            let takes = today.liveAttempts.sorted { $0.createdAt < $1.createdAt }
            for (n, take) in takes.enumerated() where n % 2 == 0 && take.notes.isEmpty {
                take.notes = "0:03 heel hook here\n0:08-0:11 crux move, keep hips in"
            }
        }
        for (index, session) in sessions.enumerated() {
            for (n, attempt) in session.liveAttempts.enumerated() {
                let exists = attempt.thumbnailURL.map { FileManager.default.fileExists(atPath: $0.path) } ?? false
                if !exists {
                    attempt.thumbnailFilename = poster(id: attempt.id, hue: CGFloat(index % 7) / 7, shade: n)
                }
            }
        }
        // `-seedVideos`: every attempt without a video gets a hard link to
        // `Attempts/stress.mov` (copied in from outside), so the feed, the player and
        // the filmstrip run against real decodes rather than posters alone.
        if ProcessInfo.processInfo.arguments.contains("-seedVideos") {
            let source = VideoStore.directory.appendingPathComponent("stress.mov")
            if FileManager.default.fileExists(atPath: source.path) {
                for attempt in sessions.flatMap(\.liveAttempts) where attempt.videoFilename == nil {
                    let name = "\(attempt.id.uuidString).mov"
                    let target = VideoStore.directory.appendingPathComponent(name)
                    if !FileManager.default.fileExists(atPath: target.path) {
                        try? FileManager.default.linkItem(at: source, to: target)
                    }
                    attempt.videoFilename = name
                }
            }
        }
        try? context.save()
    }

    /// A wall-ish poster: a coloured panel with a scatter of holds on it.
    private static func poster(id: UUID, hue: CGFloat, shade: Int) -> String? {
        let size = CGSize(width: 400, height: 400)
        let image = UIGraphicsImageRenderer(size: size).image { ctx in
            let base = UIColor(hue: hue, saturation: 0.35, brightness: 0.55 + CGFloat(shade % 4) * 0.08, alpha: 1)
            base.setFill(); ctx.fill(CGRect(origin: .zero, size: size))
            UIColor(white: 0.85, alpha: 1).setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 400, height: 120 + CGFloat(shade % 3) * 30))
            UIColor(white: 0.35, alpha: 1).setFill()
            ctx.fill(CGRect(x: 0, y: 330, width: 400, height: 70))
            var seed = UInt64(abs(id.hashValue))
            let colors: [UIColor] = [.systemRed, .systemYellow, .systemBlue, .black, .systemPink, .systemGreen]
            for _ in 0..<26 {
                seed = seed &* 6364136223846793005 &+ 1442695040888963407
                let x = CGFloat(seed % 380), y = CGFloat((seed >> 16) % 300) + 10
                let r = CGFloat(8 + (seed >> 32) % 18)
                colors[Int((seed >> 40) % UInt64(colors.count))].setFill()
                ctx.cgContext.fillEllipse(in: CGRect(x: x, y: y, width: r, height: r * 0.8))
            }
        }
        guard let data = image.jpegData(compressionQuality: 0.8) else { return nil }
        let name = "\(id.uuidString).jpg"
        try? data.write(to: VideoStore.directory.appendingPathComponent(name))
        return name
    }
}
#endif
