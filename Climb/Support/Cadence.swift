import Foundation

/// The year as it has actually been climbed.
///
/// One square a day, seven to a column, fifty-two columns running from the week of the
/// first session — the year starts when you did, not in January.
///
/// The one thing it does not borrow from the chart it looks like: on a contribution
/// graph every blank square is a day you failed to show up. That is wrong for training.
/// Climbing every other day means half the year is *supposed* to be empty, and a chart
/// that reads those days as misses is telling you to overtrain. So the rhythm is
/// measured off the sessions themselves — the median gap between the days you climbed —
/// and a day off inside that rhythm is drawn as rest rather than as a hole. Only the
/// days past the gap are blank, and those are the only ones that mean anything.
struct Cadence {
    /// What one day came to.
    ///
    /// Two things, kept apart, because they arrive on different days and neither one
    /// stands in for the other. Whether you trained is the *case*. How you were is the
    /// `band` hanging off it, and it is on every case rather than only on the trained
    /// one — the check-in is a reading you take before deciding, so it lands on rest
    /// days as readily as on the days it sends you to the wall. A shape that could only
    /// carry it on a session was throwing away the days it is most worth having.
    enum Day: Equatable {
        /// Not yet. Drawn faintly rather than not at all: half a year is the frame, and
        /// what is left of it should be visible without reading as something missed.
        case future
        /// Nothing, and nothing earned it.
        case missed(CheckIn.Band?)
        /// A day off inside the rhythm.
        case rest(CheckIn.Band?)
        /// A session that actually started.
        case trained(CheckIn.Band?)

        /// The check-in on the day, wherever it fell.
        var band: CheckIn.Band? {
            switch self {
            case .future: nil
            case .missed(let band), .rest(let band), .trained(let band): band
            }
        }

        var isTrained: Bool { if case .trained = self { true } else { false } }

        /// A day off inside the rhythm — drawn as a smaller square of the same colour.
        var isRested: Bool { if case .rest = self { true } else { false } }
    }

    /// Half a year of columns — twenty-six weeks, whatever the calendar does with the
    /// odd day or two.
    ///
    /// The window is the argument the chart is making, so it is worth saying why this
    /// one. A week is a microcycle: it is how training is *scheduled*, not a length of
    /// time anything measurable happens in, and a chart with a week on it can only ever
    /// report noise. A mesocycle — one block aimed at one adaptation — runs three to
    /// twelve weeks, so four columns is the shortest run that means anything at all. A
    /// macrocycle, the whole arc a goal is set across, is six to twelve months.
    ///
    /// Twenty-six weeks is the bottom of that macrocycle range, and it is where the
    /// slow things start to show. Motor skill is laid down over sessions and weeks and
    /// keeps improving offline for weeks after that. Connective tissue is slower still:
    /// climbers' A2 and A4 pulleys come out sixty to seventy-five per cent thicker than
    /// a non-climber's, and that is measured over *years*, not weeks. Fingers are the
    /// part of this sport that takes longest to build and is easiest to break, and a
    /// chart pitched at a week is exactly the chart that tells somebody to go again
    /// tomorrow.
    ///
    /// So: long enough that the honest adaptations are inside the frame, short enough
    /// that the far edge is a date you can picture. A full year was the first cut and
    /// it put nine months of empty squares on screen — a frame mostly made of nothing
    /// is not a longer view, it is a smaller chart.
    static let weeks = 26

    /// Every square of the year, week-major: `column * 7 + weekday`, Monday at the top.
    let states: [Day]
    /// The first day `states` covers — the Monday of the week the first session fell in.
    /// A caller that wants to read a *date* rather than an index needs this to find one.
    let start: Date
    /// Where today sits in `states`, or nil once the year has run past its end.
    let todayIndex: Int?
    /// Days between sessions as they have actually fallen. Two, for every other day.
    let gap: Int
    /// Sessions logged since Monday.
    let thisWeek: Int
    /// What today is, pulled out of `states` so callers don't have to index for it.
    let today: Day

    /// Reads a year off the sessions, or nothing at all if there are none yet — an
    /// empty grid is a year of failure drawn for somebody on their first day.
    /// What one day came to, once everything written on it is folded together.
    private struct Logged {
        /// The worst check-in of the day, or nothing where none was answered.
        var band: CheckIn.Band?
        /// Whether a session actually started. Answering the check-in and tapping
        /// Later leaves a note with no clock on it, which is exactly what a rest-day
        /// reading is — a day you took stock of and did not climb. Counting those as
        /// training was the chart lying about the one thing it exists to say.
        var trained: Bool
    }

    static func measure(_ sessions: [ClimbSession],
                        calendar: Calendar,
                        now: Date = Date()) -> Cadence? {
        let today = calendar.startOfDay(for: now)

        // One entry per day rather than per session: two notes written in an evening is
        // one day climbed, and counting it twice would make the rhythm look tighter
        // than it is. Where a day has two check-ins on it the worse one wins — the
        // point of the reading is the load you were under, and averaging a bad morning
        // against a good evening is how you lose the bad morning.
        var logged: [Date: Logged] = [:]
        for session in sessions {
            let day = calendar.startOfDay(for: session.createdAt)
            guard day <= today else { continue }
            var entry = logged[day] ?? Logged(band: nil, trained: false)
            if let band = CheckIn.verdict(for: session.checkIn)?.band {
                entry.band = [entry.band, band].compactMap(\.self).max(by: { $0.rank < $1.rank })
            }
            entry.trained = entry.trained
                || session.startedAt != nil
                || session.attemptList.contains { $0.deletedAt == nil }
            logged[day] = entry
        }

        let climbed = logged.filter(\.value.trained).keys.sorted()
        guard let first = climbed.first,
              let start = calendar.dateInterval(of: .weekOfYear, for: first)?.start
        else { return nil }

        // The median rather than the mean: one fortnight away on holiday would drag an
        // average out to a rhythm nobody is actually on, and the median ignores it the
        // way you do. Two until there is enough to say otherwise — the gap only has to
        // be right about what a rest day is, and every other day is where most people
        // training start.
        let steps = zip(climbed, climbed.dropFirst()).map {
            calendar.dateComponents([.day], from: $0, to: $1).day ?? 0
        }
        let gap: Int = {
            guard steps.count >= 2 else { return 2 }
            let sorted = steps.sorted()
            return min(7, max(1, sorted[sorted.count / 2]))
        }()

        /// Rest is earned by a session close enough behind it. A gap of two makes the
        /// day after a session rest and the day after that a miss; a gap of one — daily
        /// — earns nothing, because every day was meant to be a day.
        func state(on day: Date) -> Day {
            if day > today { return .future }
            let band = logged[day]?.band
            if logged[day]?.trained == true { return .trained(band) }
            guard gap > 1 else { return .missed(band) }
            for back in 1..<gap {
                guard let earlier = calendar.date(byAdding: .day, value: -back, to: day)
                else { break }
                if logged[earlier]?.trained == true { return .rest(band) }
            }
            return .missed(band)
        }

        var states: [Day] = []
        states.reserveCapacity(weeks * 7)
        var todayIndex: Int?
        for index in 0..<(weeks * 7) {
            guard let day = calendar.date(byAdding: .day, value: index, to: start) else { break }
            if day == today { todayIndex = index }
            states.append(state(on: day))
        }

        let weekStart = calendar.dateInterval(of: .weekOfYear, for: now)?.start ?? today
        return Cadence(states: states,
                       start: start,
                       todayIndex: todayIndex,
                       gap: gap,
                       thisWeek: climbed.filter { $0 >= weekStart }.count,
                       today: state(on: today))
    }

    /// What one day came to, looked up by its date rather than by its place in the run.
    ///
    /// The block is read as a run of squares and a calendar is read as a set of dates,
    /// so one of the two has to convert — and it is cheaper here, where the offset from
    /// `start` is a subtraction, than it would be to store the days twice.
    func day(on date: Date, calendar: Calendar) -> Day? {
        let day = calendar.startOfDay(for: date)
        guard let offset = calendar.dateComponents([.day], from: start, to: day).day,
              states.indices.contains(offset)
        else { return nil }
        return states[offset]
    }

    /// What today is, in the words you'd use about it. Rest is said as plainly as
    /// training is — the whole point of measuring the gap is that a day off inside it
    /// is the plan working, not the plan slipping.
    var status: String {
        switch today {
        case .trained: "Logged today"
        case .rest: "Rest day"
        case .missed, .future: "Due today"
        }
    }

    /// Whether today is the thing to act on. The one place today's ring is allowed
    /// colour, and only when there is actually something to do about it.
    var isDue: Bool { if case .missed = today { true } else { false } }

    /// The line under the grid: what today is, then what the week has come to.
    var summary: String {
        "\(status) · \(thisWeek) this week"
    }
}
