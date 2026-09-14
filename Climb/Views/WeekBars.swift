import SwiftUI

/// The week you are in, as data: seven days, each with what you did on it.
///
/// It used to be a chart as well — two bars a day, attempts and effort interleaved,
/// with the weekday initials underneath. Two series in one plot is a puzzle that needs
/// a key, and a key is a row of furniture explaining a picture that should have
/// explained itself. Each figure has a card of its own now (see `TodayView`), the
/// series is named by the card it is in, and what is left here is the reading the
/// cards are drawn from.
enum WeekBars {
    /// One day of the week, ready to draw.
    struct Day: Identifiable {
        /// Monday is 0 — the week the page groups by.
        let id: Int
        /// The one letter the chart used to write underneath. Kept for the spoken
        /// label, which still has to say which day a bar is.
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

    static let weekdays = ["Monday", "Tuesday", "Wednesday", "Thursday",
                           "Friday", "Saturday", "Sunday"]
}

extension WeekBars {
    static func days(of sessions: [ClimbSession],
                     calendar: Calendar,
                     week: Date = Date(),
                     now: Date = Date()) -> [Day] {
        let today = calendar.startOfDay(for: now)
        guard let start = calendar.dateInterval(of: .weekOfYear, for: week)?.start else { return [] }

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

/// Seven days as bars and nothing else: no scale, no labels, no key.
///
/// Apple's own health cards are the model, and the argument for them is that a figure
/// and its shape are one reading rather than two. The number says what the week came
/// to; the bars say how it was spread — front-loaded, one big day, or even across — and
/// neither is worth a chart of its own. So the strip is small, sits on the figure's own
/// baseline at the right-hand end of its row, and carries nothing that would make it a
/// second thing to study.
///
/// The weekday initials are gone with the rest. Seven bars left to right starting on
/// Monday is a week to anybody who has seen one, and at this size the letters were the
/// tallest thing in the plot.
struct WeekStrip: View {
    let days: [WeekBars.Day]
    /// How full each bar is, 0 to 1. Nil for a day with nothing on it, which draws the
    /// floor in the ground colour — an empty day you can see rather than a hole.
    let fraction: (WeekBars.Day) -> Double?
    let color: Color

    private static let barWidth: CGFloat = 6
    private static let gap: CGFloat = 5
    private static let height: CGFloat = 34
    /// What a zero draws: a stub you can actually see.
    ///
    /// It was two points of `hairline`, which is the colour of a divider — at that size
    /// on black it is a rumour. An empty day is information: it says you rested, and
    /// seven of them say the week has not started. Three points at a quarter of paper
    /// reads as a bar that is nearly empty rather than as an artefact.
    private static let floor: CGFloat = 3
    private static let empty = Color.paper.opacity(0.25)

    var body: some View {
        HStack(alignment: .bottom, spacing: Self.gap) {
            ForEach(days) { day in
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(fraction(day) == nil ? Self.empty : color)
                    .frame(width: Self.barWidth, height: height(of: day))
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(WeekBars.weekdays[day.id])
            }
        }
        .frame(height: Self.height, alignment: .bottom)
    }

    private func height(of day: WeekBars.Day) -> CGFloat {
        guard let fraction = fraction(day), fraction > 0 else { return Self.floor }
        // A single go in a week with a thirty-go day in it still has to be visible, so
        // the fraction is floored at something you can see rather than at a hairline.
        return max(5, Self.height * fraction)
    }
}

/// One dot and one word.
///
/// The week chart's own key is gone — each figure has a card that names it — so what is
/// left using this is the readiness key over the calendar and the one on the sessions
/// list, which have to be the same mark on both pages.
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

/// The week as a calendar row: seven letters, and a mark under each.
///
/// The bars inside the cards say how much; this says which days. They are different
/// questions and the strip could never answer both — a chart small enough to sit on a
/// figure's baseline has no room for labels, and the letters were the tallest thing in
/// it when it tried.
///
/// Under the week's own name, so the block opens by saying what a week is before it
/// starts counting: these seven days, that one is today.
struct WeekDays: View {
    let days: [WeekBars.Day]

    /// A day you climbed, drawn full; a day you did not, drawn as the same dot faint.
    /// Not a ring and a disc — one mark at two strengths, which is how every other
    /// absence on this page is drawn.
    private static let mark: CGFloat = 7

    var body: some View {
        HStack(spacing: 0) {
            ForEach(days) { day in
                VStack(spacing: 7) {
                    Text(day.label)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(day.isToday ? Color.paper : Color.dim)
                    Circle()
                        .fill(colour(for: day))
                        .frame(width: Self.mark, height: Self.mark)
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(WeekBars.weekdays[day.id])
                .accessibilityValue(day.isToday ? "Today" : (day.attempts > 0 ? "\(day.attempts) attempts" : "Rest"))
            }
        }
    }

    private func colour(for day: WeekBars.Day) -> Color {
        if day.isToday { return .red }
        return day.attempts > 0 ? Color.paper : Color.paper.opacity(0.25)
    }
}
