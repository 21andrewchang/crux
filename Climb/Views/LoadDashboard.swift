import SwiftUI

/// The top of Home: where you are in the cycle, today's ceiling, and half a year of
/// volume as a calendar grid.
struct LoadDashboard: View {
    let sessions: [ClimbSession]
    /// Today's check-in as filed, read so a check-in taken before today has a session
    /// still counts in the month — and redraws it the moment it is filed.
    @Environment(TabChrome.self) private var chrome: TabChrome?

    /// Today's answers when no session of today's carries them yet; nothing otherwise,
    /// so a day is never counted twice.
    private var looseCheckIn: [Int]? {
        let answers = chrome?.todayAnswers ?? []
        guard CheckIn.readiness(answers) != nil else { return nil }
        let todayHasOwn = sessions.contains {
            Calendar.current.isDateInToday($0.startedAt ?? $0.createdAt) && $0.readiness != nil
        }
        return todayHasOwn ? nil : answers
    }

    /// Tapping the section blurs it and says what it is; tapping again clears it.
    @State private var isExplaining = false

    /// DEBUG `-monthTitleBig YES`: the heading at Today's size, for comparing.
    static var bigTitle: Bool {
        #if DEBUG
        UserDefaults.standard.bool(forKey: "monthTitleBig")
        #else
        false
        #endif
    }

    var body: some View {
        let trained = sessions.filter(\.didTrain)
        let plan = todayPlan(trained)
        VStack(alignment: .leading, spacing: 14) {
            // Where you are, once there is a normal to be somewhere against.
            // The month on the left at the size the old Today page drew it; the
            // month's averages on the right.
            // The section's name over the whole row, so the averages start level with
            // the calendar's first row of squares rather than with the name.
            VStack(alignment: .leading, spacing: 12) {
            // The name on the left and the month's total on the right, as Today
            // carries its tags.
            // When the tags won't fit beside the name, they go under it, whole,
            // rather than wrapping inside their capsules.
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: 12) {
                    monthName
                    Spacer(minLength: 0)
                    monthTotal(trained)
                }
                VStack(alignment: .leading, spacing: 6) {
                    monthName
                    monthTotal(trained)
                }
                monthName
            }
            HStack(alignment: .top, spacing: 24) {
                // A little under half: the right side is words, and needs the room.
                VolumeMonth(days: dayLoads(trained), normal: plan.sessionSize)
                    .containerRelativeFrame(.horizontal) { width, _ in (width - 56) * 0.42 }
                // Against the right edge, as the calendar is against the left, so the
                // spare width falls between them rather than all on the right.
                averages(thisMonth(trained))
                    .frame(maxHeight: .infinity, alignment: .leading)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            // The calendar sets the height; the 2x2 stretches to fill it.
            .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.top, 8)
        // Blur and words on one quick curve, so the words never land before the blur.
        .blur(radius: isExplaining ? 10 : 0)
        .overlay {
            Text("This Month's Summary")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(Color.paper)
                .opacity(isExplaining ? 1 : 0)
        }
        .animation(.easeOut(duration: 0.12), value: isExplaining)
        // The gaps between the squares take the tap too.
        .contentShape(.rect)
        .onTapGesture { isExplaining.toggle() }
    }

    private var monthName: some View {
        Text("This Month")
            .font(.system(size: 22, weight: .bold))
            .foregroundStyle(Color.sectionHeading)
    }

    // MARK: Total

    /// The month's attempts so far, in a tag like Today's, with an arrow for whether
    /// that is up or down on last month by the same day. Grey, like the tags: the
    /// arrow reports, it doesn't judge.
    private func monthTotal(_ trained: [ClimbSession]) -> some View {
        let calendar = Calendar.current
        let now = Date()
        let total = thisMonth(trained).reduce(0) { $0 + $1.liveAttempts.count }
        // Last month from its first day up to today's date in it, so the 10th is set
        // against the 1st–10th rather than against a whole month.
        let startThis = calendar.dateInterval(of: .month, for: now)!.start
        let startLast = calendar.date(byAdding: .month, value: -1, to: startThis)!
        let sameDayLast = min(calendar.date(byAdding: .month, value: -1, to: now)!, startThis)
        let last = trained.filter {
            let day = $0.startedAt ?? $0.createdAt
            return day >= startLast && day <= sameDayLast
        }.reduce(0) { $0 + $1.liveAttempts.count }
        var change = total - last
        #if DEBUG
        // `-monthChange N`: a made-up change on last month, for checking the fit.
        if let i = ProcessInfo.processInfo.arguments.firstIndex(of: "-monthChange"),
           let n = Int(ProcessInfo.processInfo.arguments[safe: i + 1] ?? "") { change = n }
        #endif
        let arrow: String? = (last == 0 && change == total) || change == 0 ? nil : (change > 0 ? "arrow.up" : "arrow.down")
        // One tag: the month's total.
        _ = arrow
        return Self.tag {
            Image(systemName: "square.stack.3d.up.fill")
                .font(.system(size: 11))
            Text(total == 1 ? "1 Attempt" : "\(total) Attempts")
        }
        .font(.system(size: 13, weight: .medium).monospacedDigit())
        .foregroundStyle(Color.paper.opacity(0.8))
        .lineLimit(1)
        .fixedSize()
    }

    /// Today's tag, the same capsule.
    private static func tag<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        HStack(spacing: 5) { content() }
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(Color.white.opacity(0.09), in: .capsule)
    }

    // MARK: Averages

    private func thisMonth(_ trained: [ClimbSession]) -> [ClimbSession] {
        let calendar = Calendar.current
        return trained.filter {
            calendar.isDate($0.startedAt ?? $0.createdAt, equalTo: Date(), toGranularity: .month)
        }
    }

    /// The month per session: attempts, effort and recovery, and the one check-in
    /// answer that keeps coming in lowest — the thing to look after.
    private func averages(_ month: [ClimbSession]) -> some View {
        let attempts = month.map { $0.liveAttempts.count }
        let rated = month.flatMap { $0.liveAttempts.compactMap(\.effort) }
        // The effort the month was mostly spent at: the one rated most often. A tie
        // goes to the one nearer the middle of everything rated (the median), so an
        // even split between two levels doesn't read as either extreme.
        var effort: Effort? = {
            guard !rated.isEmpty else { return nil }
            let sorted = rated.map(\.rawValue).sorted()
            let median = Double(sorted[(sorted.count - 1) / 2] + sorted[sorted.count / 2]) / 2
            let counts = Dictionary(grouping: sorted, by: { $0 }).mapValues(\.count)
            let top = counts.values.max()!
            let best = counts.filter { $0.value == top }.keys
                .min { abs(Double($0) - median) < abs(Double($1) - median) }!
            return Effort(rawValue: best)
        }()
        let scores = month.compactMap(\.readiness) + [looseCheckIn.flatMap(CheckIn.readiness)].compactMap { $0 }
        let recovery = LoadEngine.mean(scores).map { Int($0.rounded()) }
        let averageAttempts = LoadEngine.mean(attempts).map { Int($0.rounded()) }

        var focus = weakestAnswer()
        #if DEBUG
        // `-focus <name>`: force the focus cell, for checking every name fits.
        if let i = ProcessInfo.processInfo.arguments.firstIndex(of: "-focus"),
           ProcessInfo.processInfo.arguments.indices.contains(i + 1) {
            focus = ProcessInfo.processInfo.arguments[i + 1]
            effort = .medium  // the longest effort word
        }
        // `-shortWords`: the shortest effort and limiter words instead.
        if ProcessInfo.processInfo.arguments.contains("-shortWords") {
            focus = "Sore"
            effort = .easy
        }
        #endif
        // Two rows pinned to the calendar's top and bottom edges, two columns splitting
        // the half — the 2x2 fills the same box the calendar does.
        // A grid so the left column is only as wide as its numbers need, and the right
        // one — where "Fatigue" and "Fingers" live — gets everything else. A clear
        // middle row takes the slack, pinning the rows to the calendar's edges.
        return Grid(alignment: .leading, horizontalSpacing: 30, verticalSpacing: 0) {
            GridRow(alignment: .top) {
                cell(label: "Avg Effort", wide: true) {
                    // The dot at the icons' size, so the four read as one set; grey
                    // until there is a rating to colour it.
                    Circle().fill(effort?.color ?? Color.dim).frame(width: 15, height: 15)
                    // Spelled out here; "Med" is the short pill on a single attempt.
                    Text(effort.map { $0 == .medium ? "Medium" : $0.label } ?? "—")
                }
                cell(label: "Avg Recovery") {
                    Image(systemName: "bolt.heart.fill")
                        .font(.system(size: 15))
                        .foregroundStyle(recovery.map { Readiness.color(for: $0) } ?? Color.dim)
                    Text(recovery.map(String.init) ?? "—")
                }
            }
            GridRow {
                // No width of its own: a clear cell is greedy, and spread the columns apart.
                Color.clear.frame(width: 0).frame(minHeight: 12, maxHeight: .infinity)
                    .gridCellColumns(2)
            }
            GridRow(alignment: .bottom) {
                cell(label: "Limiter", wide: true) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 15))
                        .foregroundStyle(focus == nil ? Color.dim : Color.focusYellow)
                    Text(focus ?? "—")
                }
                cell(label: "Avg Attempts") {
                    Image(systemName: "square.stack.3d.up.fill")
                        .font(.system(size: 15))
                        .foregroundStyle(Color.dim)
                    Text(averageAttempts.map(String.init) ?? "—")
                }
            }
        }
    }

    /// The value with its mark, and its name under it in the dim step.
    private func cell<Value: View>(label: String, wide: Bool = false,
                                   @ViewBuilder value: () -> Value) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            ZStack(alignment: .leading) {
                // The word column is held at the width of its longest words, an icon
                // and "Medium" or "Fatigue", so it never shifts as the month's values
                // change — and takes no more than that, so the columns sit together.
                if wide {
                    VStack(alignment: .leading, spacing: 0) {
                        HStack(spacing: 6) { Color.clear.frame(width: 15, height: 1); Text("Medium") }
                        HStack(spacing: 6) { Color.clear.frame(width: 15, height: 1); Text("Fatigue") }
                        HStack(spacing: 6) { Color.clear.frame(width: 15, height: 1); Text("Fingers") }
                    }
                    .frame(height: 0)
                    .hidden()
                }
                HStack(spacing: 6) { value() }
            }
                .font(.system(size: 18, weight: .semibold).monospacedDigit())
                .foregroundStyle(Color.paper)
                // No shrink-to-fit: it shrank each cell by its own amount, so the four
                // values stopped matching.
                .lineLimit(1)
            Text(label)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Color.dim)
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    /// The check-in question that has come in worst, on average, over your last ten
    /// check-ins. Needs three to say anything.
    private func weakestAnswer() -> String? {
        let recent = ([looseCheckIn].compactMap { $0 } + sessions
            .sorted { ($0.startedAt ?? $0.createdAt) > ($1.startedAt ?? $1.createdAt) }
            .map(\.checkIn))
            .filter { CheckIn.readiness($0) != nil }
            .prefix(10)
        guard recent.count >= 3 else { return nil }
        let means = CheckIn.fields.indices.map { field in
            recent.map { CheckIn.fields[field].quality[$0[field]] }.reduce(0, +) / Double(recent.count)
        }
        guard let worst = means.indices.min(by: { means[$0] < means[$1] }) else { return nil }
        return CheckIn.fields[worst].title
    }

    /// Today's plan as it stands before checking in. If a session is already running
    /// today, its own check-in is used.
    private func todayPlan(_ trained: [ClimbSession]) -> LoadEngine.Plan {
        Self.todayPlan(sessions: sessions, trained: trained)
    }

    static func todayPlan(sessions: [ClimbSession], trained: [ClimbSession]) -> LoadEngine.Plan {
        let calendar = Calendar.current
        let now = Date()
        let today = sessions.first { calendar.isDateInToday($0.startedAt ?? $0.createdAt) }
        let history = trained
            .filter { $0 !== today && ($0.startedAt ?? $0.createdAt) < now }
            .map(\.loadInput)
        return LoadEngine.plan(history: history, now: now)
    }

    private func phaseTitle(_ phase: LoadEngine.Phase) -> String? {
        switch phase {
        case .calibrating: nil
        case .cycle(_, .deload): "Deload"
        case .cycle: "Train"
        }
    }

    private func dayLoads(_ trained: [ClimbSession]) -> [Date: Int] {
        var out: [Date: Int] = [:]
        for session in trained {
            let day = Calendar.current.startOfDay(for: session.startedAt ?? session.createdAt)
            out[day, default: 0] += LoadEngine.load(session.liveAttempts.map(\.effortRaw))
        }
        return out
    }
}

/// This month as a wall calendar — Sunday first, six rows whatever the month needs —
/// with each day shaded by how much was climbed, against your normal session. The
/// old Today page's month, carrying volume instead of recovery. White only: the
/// calendar says how much, not how it felt.
struct VolumeMonth: View {
    let days: [Date: Int]
    /// Your normal session load; without one, the busiest day sets the scale.
    let normal: Double?

    /// Tighter than the old calendar's 0.30: more of the width goes to the squares.
    private static let gap: CGFloat = 0.18
    private static let across = 7 + 6 * gap
    private static let ground = Color.paper.opacity(0.13)

    var body: some View {
        var calendar = Calendar.current
        calendar.firstWeekday = 1
        let today = calendar.startOfDay(for: Date())
        let month = calendar.dateInterval(of: .month, for: today)!.start
        let offset = (calendar.component(.weekday, from: month) - calendar.firstWeekday + 7) % 7
        let count = calendar.range(of: .day, in: .month, for: month)?.count ?? 30
        let scale = normal ?? Double(days.values.max() ?? 1)
        // Only the rows this month needs: nothing sits beside it to line up with, so an
        // empty sixth row is just a gap above the list.
        let rows = (offset + count + 6) / 7
        let down = CGFloat(rows) + CGFloat(rows - 1) * Self.gap

        return Canvas { context, size in
            let cell = size.width / Self.across
            let step = cell * (1 + Self.gap)
            for index in 0..<count {
                guard let date = calendar.date(byAdding: .day, value: index, to: month) else { continue }
                let slot = offset + index
                let rect = CGRect(x: CGFloat(slot % 7) * step, y: CGFloat(slot / 7) * step,
                                  width: cell, height: cell)
                let path = Path(roundedRect: rect, cornerRadius: cell * 0.2)
                // Past or future, a day with nothing climbed is the same ground, so
                // the days already gone can't read as a run of training.
                let colour = date > today
                    ? Self.ground
                    : Self.fill(days[calendar.startOfDay(for: date)], scale: scale)
                context.fill(path, with: .color(colour))
                // Today: a thin outline inside its square, which can't be clipped at
                // the calendar's edges the way a ring outside it was.
                if date == today {
                    let inner = rect.insetBy(dx: cell * 0.06, dy: cell * 0.06)
                    context.stroke(Path(roundedRect: inner, cornerRadius: cell * 0.16),
                                   with: .color(Color.paper.opacity(0.7)),
                                   lineWidth: max(1, cell * 0.1))
                }
            }
        }
        .aspectRatio(Self.across / down, contentMode: .fit)
        .accessibilityLabel("Volume this month")
    }

    /// Four steps against a normal session: light, half, normal, big.
    private static func fill(_ load: Int?, scale: Double) -> Color {
        guard let load, load > 0 else { return ground }
        let ratio = Double(load) / max(scale, 1)
        let strength: Double = switch ratio {
        case ..<0.5: 0.3
        case ..<1.0: 0.55
        case ..<1.3: 0.8
        default: 1.0
        }
        return Color.paper.opacity(strength)
    }
}
