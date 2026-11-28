import Foundation

/// The load system, v1 — see `.claude/artifacts/2026-11-07-load-system-v1.md`.
///
/// A tracker, not a plan: it never schedules a session or says not to climb. It reads
/// what you have done and hands back a *ceiling* for today — "stay under", never "hit
/// this" — plus a hint when a pattern is worth speaking up about.
///
/// Pure Foundation and plain values, so it can be run and tested without the app. All
/// state (cycle, week, normals) is replayed from the history every time; nothing is
/// stored, so nothing can drift.
enum LoadEngine {

    // MARK: - Input

    /// How today's check-in came out, as far as load cares.
    enum Recovery: Equatable {
        case good, volume, rest, fingers, skipped

        /// What the check-in does to the ceiling, and the hardest effort it leaves in.
        var factor: Double {
            switch self {
            case .good: 1.0
            case .volume: 0.7
            case .rest, .fingers: 0.4
            case .skipped: 0.85
            }
        }

        var effortCap: Int? {
            switch self {
            case .good, .skipped: nil
            case .volume: 1      // Med
            case .rest: 1        // no Hard or Limit
            case .fingers: 2     // no Limit
            }
        }
    }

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

    enum Hint: Equatable {
        case highVolume, hardHeavy, feelingRough, compound, consecutiveDays, deload
    }

    struct Plan: Equatable {
        var phase: Phase
        /// Today's ceiling in load points; nil while calibrating.
        var ceilingLoad: Int?
        /// The hardest effort the ceiling leaves in (`Effort.rawValue`), if any.
        var effortCap: Int?
        var hint: Hint?
        /// Normal load per attempt, for turning load into attempts.
        var loadPerAttempt: Double
        /// The normal session's load the ceiling was scaled from.
        var sessionSize: Double?

        /// The ceiling as attempts, given what has been recorded so far today: done
        /// plus what the load left would buy at your normal effort. Shrinks faster
        /// after a Limit than an Easy. Nil while calibrating.
        func ceilingAttempts(done efforts: [Int]) -> Int? {
            guard let ceilingLoad else { return nil }
            let used = LoadEngine.load(efforts)
            let left = max(0, Double(ceilingLoad - used))
            return efforts.count + Int((left / max(loadPerAttempt, 1)).rounded(.down))
        }

        func isOver(done efforts: [Int]) -> Bool {
            guard let ceilingLoad else { return false }
            return LoadEngine.load(efforts) > ceilingLoad
        }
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

    private static func cycleFactor(cycle: Int, week: Week) -> Double {
        switch week {
        case .deload: 0.6
        case .build1: 1.0
        case .build2: cycle <= 2 ? 1.0 : 1.05
        case .build3: cycle <= 2 ? 1.0 : 1.10
        }
    }

    private static func hintFactor(_ hint: Hint) -> Double {
        switch hint {
        case .highVolume: 0.85
        case .hardHeavy: 1.0
        case .feelingRough: 0.7
        case .compound: 0.5
        case .consecutiveDays: 0.7
        // The cycle's own deload factor already applies; this is only the words.
        case .deload: 1.0
        }
    }

    private static func hintEffortCap(_ hint: Hint) -> Int? {
        switch hint {
        case .hardHeavy, .feelingRough, .compound: 1
        default: nil
        }
    }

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

    /// Today's plan. `history` is every earlier session (today's own excluded);
    /// `today` is how today's check-in came out.
    static func plan(history: [Session], today recovery: Recovery,
                     now: Date = Date(), calendar: Calendar = .current) -> Plan {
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

        // Normal load per attempt over the last four tracked weeks.
        let recent = weeks.suffix(4).flatMap(\.sessions)
        let attempts = recent.reduce(0) { $0 + $1.efforts.count }
        let loadPerAttempt = attempts > 0
            ? Double(recent.reduce(0) { $0 + load($1.efforts) }) / Double(attempts)
            : 2

        // A break running into this week also means calibrating.
        let currentWeekSessions = past.filter { $0.date >= thisMonday }
        if !calibrating, emptyRun >= 1, currentWeekSessions.isEmpty,
           let lastSession = past.last,
           now.timeIntervalSince(lastSession.date) > 14 * 86_400 {
            calibrating = true
        }

        guard !calibrating, let base else {
            return Plan(phase: .calibrating, ceilingLoad: nil, effortCap: nil, hint: nil,
                        loadPerAttempt: loadPerAttempt, sessionSize: nil)
        }

        // Hints active now.
        var hints: [Hint] = []
        let lastWeekIndex = weeks.count - 1
        // High volume: a week over 115% of its normal, for the next 3 sessions.
        if lastWeekIndex >= 0 {
            for index in max(0, lastWeekIndex - 2)...lastWeekIndex {
                guard let normal = weeklyNormal(weeks, phaseByWeek, before: index),
                      Double(weeks[index].load) > normal * 1.15 else { continue }
                let end = calendar.date(byAdding: .day, value: 7, to: weeks[index].monday)!
                if past.filter({ $0.date >= end }).count < 3 { hints.append(.highVolume); break }
            }
        }
        // Hard-heavy: over 40% Hard/Limit in the 7 days before any of the last 3
        // sessions or now.
        let checkpoints = [now] + past.suffix(3).map(\.date)
        if checkpoints.contains(where: { point in
            let window = past.filter { $0.date < point && $0.date >= point.addingTimeInterval(-7 * 86_400) }
            let all = window.flatMap(\.efforts)
            return all.count >= 10
                && Double(all.filter { $0 == 2 || $0 == 3 }.count) / Double(all.count) > 0.4
        }) { hints.append(.hardHeavy) }
        // Feeling rough: the last 7 days' check-ins 10+ below the 4 weeks before.
        let lastWeekScores = past.filter { $0.date >= now.addingTimeInterval(-7 * 86_400) }.compactMap(\.readiness)
        let priorScores = past.filter {
            $0.date < now.addingTimeInterval(-7 * 86_400) && $0.date >= now.addingTimeInterval(-35 * 86_400)
        }.compactMap(\.readiness)
        if lastWeekScores.count >= 2, let recentMean = mean(lastWeekScores),
           priorScores.count >= 3, let priorMean = mean(priorScores),
           recentMean <= priorMean - 10 { hints.append(.feelingRough) }

        if Set(hints).intersection([.highVolume, .hardHeavy, .feelingRough]).count >= 2 {
            hints = [.compound]
        }
        // Third day in a row.
        let days = Set(past.map { calendar.startOfDay(for: $0.date) })
        let today0 = calendar.startOfDay(for: now)
        if let d1 = calendar.date(byAdding: .day, value: -1, to: today0),
           let d2 = calendar.date(byAdding: .day, value: -2, to: today0),
           days.contains(d1), days.contains(d2) { hints.append(.consecutiveDays) }
        if week == .deload { hints.append(.deload) }

        // Ceiling: the lowest of cycle, check-in and any hint. Always rounded down.
        let hintLimit = hints.map(hintFactor).min() ?? 1
        let factor = cycleFactor(cycle: cycle, week: week) * recovery.factor * hintLimit
        var cap = recovery.effortCap
        for hintCap in hints.compactMap(hintEffortCap) { cap = min(cap ?? hintCap, hintCap) }
        let ceiling = Int((base * factor).rounded(.down))
        // The hint shown is the one that matters most.
        let order: [Hint] = [.compound, .feelingRough, .highVolume, .hardHeavy, .consecutiveDays, .deload]
        let shown = order.first { hints.contains($0) }

        return Plan(phase: .cycle(number: cycle, week: week), ceilingLoad: max(1, ceiling),
                    effortCap: cap, hint: shown, loadPerAttempt: loadPerAttempt, sessionSize: base)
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

    /// Today's check-in, as far as load cares.
    var loadRecovery: LoadEngine.Recovery {
        let answers = checkIn
        guard let verdict = CheckIn.verdict(for: answers) else { return .skipped }
        if answers.indices.contains(CheckIn.fingers), answers[CheckIn.fingers] >= 3 { return .fingers }
        switch verdict.band {
        case .send, .training: return .good
        case .volume: return .volume
        case .rest: return .rest
        }
    }

    /// Today's plan for this session, from every other session that trained before it.
    func loadPlan(among sessions: [ClimbSession]) -> LoadEngine.Plan {
        let start = startedAt ?? createdAt
        let history = sessions
            .filter { $0 !== self && $0.didTrain && ($0.startedAt ?? $0.createdAt) < start }
            .map(\.loadInput)
        return LoadEngine.plan(history: history, today: loadRecovery, now: start)
    }
}

extension LoadEngine.Plan {
    /// The one line of advice, when there is something to say. A tracker speaks up;
    /// it doesn't schedule — every line is "maybe stay under", never "don't go".
    func message(recovery: LoadEngine.Recovery) -> String? {
        guard let n = ceilingAttempts(done: []) else { return nil }
        switch hint {
        case .compound:
            return "You've been climbing a lot, hard, and feeling rough. For the next few sessions, stay under \(n) attempts and keep it Easy to Med."
        case .feelingRough:
            return "You've been feeling rough. Keep the next few sessions lighter: under \(n) attempts, Easy to Med."
        case .highVolume:
            return "You've been climbing a lot. For the next few sessions, maybe stay under \(n) attempts."
        case .hardHeavy:
            return "Lots of hard attempts lately. Try keeping it to Med for a few sessions."
        case .consecutiveDays:
            return "Third day in a row. Keep it light if you're going: under \(n) attempts."
        case .deload:
            return "Lighter week. Under \(n) attempts a session."
        case nil:
            switch recovery {
            case .volume: return "Volume day. Under \(n) attempts, Easy to Med."
            case .rest: return "Low check-in. If you climb, under \(n) attempts and nothing Hard."
            case .fingers: return "Fingers first. Under \(n) attempts, nothing at Limit."
            case .good, .skipped: return nil
            }
        }
    }
}
