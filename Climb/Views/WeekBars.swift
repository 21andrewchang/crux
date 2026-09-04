import SwiftUI

/// The week you are in, drawn: two bars a day, seven days across.
///
/// The card under it is a list of sessions, which answers *what* happened and says
/// nothing about the shape of the week. Two things make that shape, and they are the
/// two things every go already carries: how many of them there were, and how hard they
/// were. Either one alone lies — thirty easy goes and eight at your limit are the same
/// bar on a volume chart and opposite weeks — so they are drawn side by side and never
/// combined into a score. Multiplying them is what a load number does, and a load
/// number is a thing to earn later; this is the two figures it would be made of, shown
/// plainly.

///
/// Attempts is relative to the week: the tallest day is full height, whatever it holds.
/// A fixed ceiling would need a number nobody has — "thirty goes is a lot" is true for
/// somebody — and a week where every bar is a stub is a chart that has decided you are
/// failing. Read across, not against a target: it says which days were the big ones.
///
/// It was keyed "Volume" until `CheckIn.Band` took that word for a readiness rung — a
/// volume day is one you were told to have, and this bar is a count of what you did,
/// and one screen cannot spend the same word on both. "Attempts" is also what the
/// figure literally is, and the noun the rest of the app already uses for it.
///
/// Effort is absolute, because it already has a scale with four steps on it. Easy is a
/// quarter of the plot and Limit is all of it, so a Limit day looks like a Limit day in
/// any week.
struct WeekBars: View {
    let days: [Day]

    /// One day of the week, ready to draw.
    struct Day: Identifiable {
        /// Monday is 0 — the week the list is grouped by, so the graph covers exactly
        /// the sessions in the card under it.
        let id: Int
        /// The one letter under the column.
        let label: String
        /// Attempts taken, filmed or not — `liveAttempts`, the same count every other
        /// figure in the app runs through.
        let attempts: Int
        /// The average of the attempts that were rated, rounded to one of the four
        /// steps. Nil for a day with attempts but none of them rated, and for an
        /// empty day.
        let effort: Effort?
        let isToday: Bool
    }

    /// How tall the plot is. Enough that the four effort steps are four distinct
    /// heights — at 40 points they are ten points apart and Easy and Med stop being
    /// telling apart — and short enough to sit above a list rather than in place of it.
    private static let height: CGFloat = 62
    private static let barWidth: CGFloat = 9
    /// The pair reads as one day at this spacing and as two charts interleaved at much
    /// more. The gap between days comes out of what is left over, and is always wider.
    private static let pairGap: CGFloat = 3
    /// What a zero draws. A floor rather than nothing, so an empty day is a day you
    /// can see you did not climb instead of a hole in the chart.
    private static let floor: CGFloat = 2

    /// The week's biggest day, which is what full height means.
    private var peak: Int { max(days.map(\.attempts).max() ?? 0, 1) }

    /// Which column gets the figure written over it: the tallest attempts bar, and the
    /// first of them where two days tie. Only one, because the number is the chart's
    /// scale rather than a value label — it says what full height is worth, and every
    /// other bar is read against it. Seven numbers would be a table with bars behind it.
    private var peakColumn: Int? {
        guard let top = days.map(\.attempts).max(), top > 0 else { return nil }
        return days.first { $0.attempts == top }?.id
    }

    var body: some View {
        Group {
            // Spacers between the columns rather than seven equal-width columns with
            // a pair centred in each: an even column leaves half its slack outside the
            // first and last bars, which sets the chart in from the titles below it by
            // ten points that nothing in the card explains. Spread this way the first
            // bar's left edge lands exactly on the left edge of the row text, the last
            // bar ends on its right, and the gaps between days are still identical.
            HStack(alignment: .bottom, spacing: 0) {
                ForEach(Array(days.enumerated()), id: \.element.id) { index, day in
                    if index > 0 { Spacer(minLength: 4) }
                    column(day)
                }
            }
        }
    }

    /// One day: the figure if this is the big one, the two bars on a baseline, the
    /// letter under them.
    private func column(_ day: Day) -> some View {
        VStack(spacing: 0) {
            // A reserved line above every column rather than a label hung off one bar:
            // the plot has to start on the same baseline in every column, and an
            // overlay would either move the bars under it or be clipped by the row.
            //
            // Centred on the attempts bar, not on the pair — it is that bar's number.
            // Allowed to overflow the bar's width, since a two-figure count is wider
            // than nine points and the day either side of the tallest one is empty
            // space by definition.
            HStack(spacing: Self.pairGap) {
                Text(day.id == peakColumn ? "\(day.attempts)" : "")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color.paper)
                    .fixedSize()
                    .frame(width: Self.barWidth)
                Color.clear.frame(width: Self.barWidth, height: 0)
            }
            .frame(height: 15, alignment: .bottom)
            HStack(alignment: .bottom, spacing: Self.pairGap) {
                bar(height: attemptsHeight(day), color: Color.dim)
                bar(height: effortHeight(day), color: day.effort?.color ?? Color.hairline)
            }
            .frame(height: Self.height, alignment: .bottom)
            Text(day.label)
                .padding(.top, 7)
                // Today is the one letter in the row that is read rather than
                // scanned — it says where in the week you are standing, which is what
                // turns the bars to its left into a run rather than a set.
                .font(.system(size: 11, weight: day.isToday ? .semibold : .medium))
                .foregroundStyle(day.isToday ? Color.paper : Color.dim)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Self.weekdays[day.id])
        .accessibilityValue(spoken(day))
    }

    private static let weekdays = ["Monday", "Tuesday", "Wednesday", "Thursday",
                                   "Friday", "Saturday", "Sunday"]

    private func spoken(_ day: Day) -> String {
        guard day.attempts > 0 else { return "No attempts" }
        let count = "\(day.attempts) attempts"
        guard let effort = day.effort else { return count }
        return "\(count), \(effort.label) on average"
    }

    private func bar(height: CGFloat, color: Color) -> some View {
        RoundedRectangle(cornerRadius: 2.5, style: .continuous)
            .fill(color)
            .frame(width: Self.barWidth, height: height)
    }

    private func attemptsHeight(_ day: Day) -> CGFloat {
        guard day.attempts > 0 else { return Self.floor }
        // A single go in a week with a thirty-go day in it still has to be visible, so
        // the fraction is floored at something you can see rather than at a hairline.
        return max(6, Self.height * CGFloat(day.attempts) / CGFloat(peak))
    }

    private func effortHeight(_ day: Day) -> CGFloat {
        guard let effort = day.effort else { return Self.floor }
        return Self.height * CGFloat(effort.rawValue + 1) / CGFloat(Effort.allCases.count)
    }
}

extension WeekBars {
    /// The week read off the sessions in it.
    ///
    /// Attempts are filed by the day of the *session*, not by their own timestamps. An
    /// evening that runs past midnight is one session and one day climbed, and a chart
    /// that split it would put two half-days in the week where there was one.
    ///
    /// Monday to Sunday, on the caller's calendar — the same week the list groups by, so
    /// the bars and the card under them are the same seven days. Sunday-first was tried,
    /// to match the month calendar at the top of the page, and the cost is that on any
    /// day but Sunday the leading column falls in the week the list calls history: the
    /// graph and the card disagreed about what "this week" meant, which is worse than
    /// two charts starting their weeks in different places.
    static func days(of sessions: [ClimbSession],
                     calendar: Calendar,
                     now: Date = Date()) -> [Day] {
        let today = calendar.startOfDay(for: now)
        guard let start = calendar.dateInterval(of: .weekOfYear, for: now)?.start else { return [] }

        var counts: [Int: (attempts: Int, effortTotal: Int, rated: Int)] = [:]
        for session in sessions {
            let day = calendar.startOfDay(for: session.createdAt)
            guard let index = calendar.dateComponents([.day], from: start, to: day).day,
                  (0..<7).contains(index)
            else { continue }
            var entry = counts[index] ?? (0, 0, 0)
            for attempt in session.liveAttempts {
                entry.attempts += 1
                if let effort = attempt.effort {
                    entry.effortTotal += effort.rawValue
                    entry.rated += 1
                }
            }
            counts[index] = entry
        }

        let letters = ["M", "T", "W", "T", "F", "S", "S"]
        return (0..<7).map { index in
            let entry = counts[index]
            let day = calendar.date(byAdding: .day, value: index, to: start) ?? start
            var effort: Effort?
            if let entry, entry.rated > 0 {
                // Rounded rather than truncated: two Hards and a Med average to 1.67
                // and that week was hard, not medium.
                let mean = Double(entry.effortTotal) / Double(entry.rated)
                effort = Effort(rawValue: Int(mean.rounded()))
            }
            return Day(id: index,
                       label: letters[index],
                       attempts: entry?.attempts ?? 0,
                       effort: effort,
                       isToday: calendar.isDate(day, inSameDayAs: today))
        }
    }
}

extension WeekBars {
    /// Which bar is which. Two bars with nothing said about them is a puzzle and the
    /// answer is two words long, so it is said once, small, on the end of the week's
    /// own heading — the line that already names what is being read. A legend of its own
    /// above the plot was a third row of furniture for a chart two bars deep.
    ///
    /// Dots rather than little bars. A swatch shaped like the thing it labels reads as a
    /// bar that fell over, and at this size the pair of them looked like a fifteenth and
    /// sixteenth day; a dot is plainly a key.
    ///
    /// Each colour family is keyed by its brightest member, because a dot cannot show a
    /// ramp and the end of one is the honest stand-in — `Exertion.hard` stands for the
    /// four efforts.
    struct Legend: View {
        var body: some View {
            HStack(spacing: 10) {
                key(Color.dim, "Attempts")
                key(Exertion.hard, "Effort")
            }
        }

        private func key(_ color: Color, _ text: String) -> some View {
            LegendKey(color, text)
        }
    }
}

/// One dot and one word: the unit both legends on the sessions page are built from.
///
/// Shared rather than copied because there are now two of them on the same screen —
/// the bars' key on the week heading and readiness up beside the page title — and two
/// keys that were not exactly the same size would read as two different kinds of mark
/// rather than one legend split by scope.
struct LegendKey: View {
    private let color: Color
    private let text: String

    init(_ color: Color, _ text: String) {
        self.color = color
        self.text = text
    }

    var body: some View {
        HStack(spacing: 4) {
            Circle()
                .fill(color)
                .frame(width: 6, height: 6)
            Text(text)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Color.dim)
        }
    }
}
