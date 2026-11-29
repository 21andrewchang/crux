import Foundation

/// The load system, v1 — see `.claude/artifacts/2026-11-07-load-system-v1.md`.
///
/// A tracker, not a plan: it never schedules a session, says not to climb, or suggests
/// how many attempts to do. It reads what you have done and hands back where you are in
/// the cycle and what your normal session is — nothing more.
///
/// Pure Foundation and plain values, so it can be run and tested without the app. All
/// state (cycle, week, normals) is replayed from the history every time; nothing is
/// stored, so nothing can drift.
enum LoadEngine {

    // MARK: - Input

    struct Session {
        var date: Date
        /// `Effort.rawValue` per attempt; anything outside 0...3 is unrated.
        var efforts: [Int]
        /// The check-in score, 0–100, when one was taken.
        var readiness: Int?
    }

    // MARK: - Output

    enum Week: Int, Equatable { case build1, build2, build3, deload }

    enum Phase: Equatable {
        /// Tracking silently — not enough history for a normal yet.
        case calibrating
        case cycle(number: Int, week: Week)
    }

    struct Plan: Equatable {
        var phase: Phase
        /// Your normal session's load; nil while calibrating.
        var sessionSize: Double?
    }

    // MARK: - Constants

    /// Easy 1 · Med 2 · Hard 3 · Limit 5. Unrated counts as Med.
    static func weight(_ effort: Int) -> Int {
        switch effort {
        case 0: 1
        case 1: 2
        case 2: 3
        case 3: 5
        default: 2
        }
    }

    static func load(_ efforts: [Int]) -> Int { efforts.reduce(0) { $0 + weight($1) } }

    // MARK: - Weeks

    private struct WeekStats {
        var monday: Date
        var sessions: [Session]
        var load: Int { sessions.reduce(0) { $0 + LoadEngine.load($1.efforts) } }
        var attempts: Int { sessions.reduce(0) { $0 + $1.efforts.count } }
        var hardShare: Double {
            let all = sessions.flatMap(\.efforts)
            guard !all.isEmpty else { return 0 }
            return Double(all.filter { $0 == 2 || $0 == 3 }.count) / Double(all.count)
        }
        var recovery: Double? { LoadEngine.mean(sessions.compactMap(\.readiness)) }
    }

    static func mean(_ values: [Int]) -> Double? {
        values.isEmpty ? nil : Double(values.reduce(0, +)) / Double(values.count)
    }

    static func median(_ values: [Double]) -> Double? {
        guard !values.isEmpty else { return nil }
        let sorted = values.sorted()
        let mid = sorted.count / 2
        return sorted.count.isMultiple(of: 2) ? (sorted[mid - 1] + sorted[mid]) / 2 : sorted[mid]
    }

    private static func monday(of date: Date, _ calendar: Calendar) -> Date {
        var cal = calendar
        cal.firstWeekday = 2
        return cal.dateInterval(of: .weekOfYear, for: date)!.start
    }

    // MARK: - Evaluate

    /// Where today sits. `history` is every earlier session (today's own excluded).
    static func plan(history: [Session], now: Date = Date(),
                     calendar: Calendar = .current) -> Plan {
        let past = history.filter { $0.date < now }.sorted { $0.date < $1.date }
        let thisMonday = monday(of: now, calendar)

        // Completed weeks, Monday to Sunday, from the first session's week up to last
        // week. Empty weeks are kept: a week off is a real zero.
        var weeks: [WeekStats] = []
        if let first = past.first {
            var cursor = monday(of: first.date, calendar)
            while cursor < thisMonday {
                let next = calendar.date(byAdding: .day, value: 7, to: cursor)!
                weeks.append(WeekStats(monday: cursor,
                                       sessions: past.filter { $0.date >= cursor && $0.date < next }))
                cursor = next
            }
        }

        // Replay the cycle week by week. A week counts as calibration until one full
        // week has been tracked; two empty weeks in a row send it back to calibration.
        var base: Double?                // normal session load
        var preBreakBase: Double?
        var cycle = 0
        var week: Week = .build1
        var calibrating = true
        var emptyRun = 0
        var cycleSessions: [Session] = []
        var cycleClean = true
        var deloadNext = false
        var phaseByWeek: [Week?] = []    // nil = calibration, for picking normals

        for (index, stats) in weeks.enumerated() {
            emptyRun = stats.sessions.isEmpty ? emptyRun + 1 : 0
            if emptyRun >= 2, !calibrating {
                calibrating = true
                preBreakBase = base
            }

            if calibrating {
                phaseByWeek.append(nil)
                guard !stats.sessions.isEmpty else { continue }
                // The very first week only counts if it was tracked from its Monday;
                // a partial one is just watched.
                if index == 0, !calendar.isDate(past[0].date, inSameDayAs: stats.monday) { continue }
                var size = median(stats.sessions.map { Double(load($0.efforts)) }) ?? 0
                // Back from a break: never above where you were before it.
                if let prior = preBreakBase { size = min(size, prior) }
                guard size > 0 else { continue }
                base = size
                preBreakBase = nil
                calibrating = false
                // Every cycle count starts over, so the flat early cycles run again.
                cycle = 1
                week = .build1
                cycleSessions = []
                cycleClean = true
                deloadNext = false
                continue
            }

            phaseByWeek.append(week)
            cycleSessions += stats.sessions

            // Week-end patterns, judged against the weeks before this one.
            let normal = weeklyNormal(weeks, phaseByWeek, before: index)
            let overloaded = normal.map { Double(stats.load) > $0 * 1.15 } ?? false
            let hardHeavy = stats.attempts >= 10 && stats.hardShare > 0.4
            let rough = recoveryDrop(weeks, upTo: index)
            let flags = [overloaded, hardHeavy, rough].filter { $0 }.count

            if week != .deload {
                if let normal, Double(stats.load) > normal * 1.10 { cycleClean = false }
                if stats.hardShare > 0.4 { cycleClean = false }
                if rough { cycleClean = false }
                if flags >= 2 { deloadNext = true }
            }

            // Advance.
            if week == .deload {
                // Cycle over: normals may move up 5% from cycle 3 on, if clean and the
                // work was actually done; they can also come down to what was done.
                let done = median(cycleSessions.map { Double(load($0.efforts)) }) ?? 0
                if let current = base {
                    var next = current
                    if cycle >= 2, cycleClean, done >= current * 0.9 { next = current * 1.05 }
                    if done > 0 { next = min(next, max(done * 1.15, current * 0.85)) }
                    base = next
                }
                cycle += 1
                week = .build1
                cycleSessions = []
                cycleClean = true
                deloadNext = false
            } else if deloadNext {
                week = .deload
            } else {
                week = Week(rawValue: week.rawValue + 1)!
            }
        }

        // A break running into this week also means calibrating.
        let currentWeekSessions = past.filter { $0.date >= thisMonday }
        if !calibrating, emptyRun >= 1, currentWeekSessions.isEmpty,
           let lastSession = past.last,
           now.timeIntervalSince(lastSession.date) > 14 * 86_400 {
            calibrating = true
        }

        guard !calibrating, let base else { return Plan(phase: .calibrating, sessionSize: nil) }
        return Plan(phase: .cycle(number: cycle, week: week), sessionSize: base)
    }

    /// Median weekly load of up to four tracked non-deload weeks before `index`.
    private static func weeklyNormal(_ weeks: [WeekStats], _ phases: [Week?], before index: Int) -> Double? {
        // Deloads and the empty weeks of a break are not your normal.
        let candidates = (0..<index).reversed().filter {
            phases.indices.contains($0) && phases[$0] != .deload
                && !(phases[$0] == nil && weeks[$0].sessions.isEmpty)
        }
        let picked = candidates.prefix(4).map { Double(weeks[$0].load) }
        guard picked.count >= 2 else { return nil }
        return median(picked)
    }

    /// Whether a week's check-ins sat 10+ below the four weeks before it.
    private static func recoveryDrop(_ weeks: [WeekStats], upTo index: Int) -> Bool {
        guard let now = weeks[index].recovery else { return false }
        let prior = weeks[max(0, index - 4)..<index].flatMap { $0.sessions.compactMap(\.readiness) }
        guard prior.count >= 3, let before = mean(prior) else { return false }
        return now <= before - 10
    }
}

// MARK: - From the store

extension ClimbSession {
    /// This session as the load engine reads it.
    var loadInput: LoadEngine.Session {
        LoadEngine.Session(date: startedAt ?? createdAt,
                           efforts: liveAttempts.map(\.effortRaw),
                           readiness: readiness)
    }


}

