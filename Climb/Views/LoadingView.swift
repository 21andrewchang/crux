import SwiftUI
import UIKit

/// The beat between the quiz and the walkthrough: a ring filling while the answers are
/// turned into something, with the list of what is being made ticking off under it.
///
/// The copy names only what the app actually does with what was just answered — a
/// profile, a pair of grades, the focus areas, and the goal page they all land on.
/// Nothing here claims work that isn't happening.
struct LoadingView: View {
    /// Ticked in order, one per quarter of the ring. Named for the thing being made
    /// rather than for the code making it.
    private static let steps = ["Climbing profile",
                                "Grade targets",
                                "Focus areas",
                                "Your goal page"]

    /// How long the ring spends actually moving. The pauses between the steps are on
    /// top of it, and the two together come to about the two seconds this screen has
    /// always taken. Long enough that the ring reads as a fill rather than a jump,
    /// short enough that it never becomes waiting.
    private static let duration: TimeInterval = 1.72

    /// What share of the ring each step is worth. Uneven, and in no order — four equal
    /// quarters is the one thing real work never divides into, and a bar that gives the
    /// same time to every line is a bar counting rather than reporting. The third is
    /// the quick one and the second is the slow one for no reason at all, which is
    /// exactly why it reads as true.
    private static let weights: [Double] = [0.22, 0.34, 0.16, 0.28]

    /// How much of a step the crawl covers before the step is actually finished. The
    /// ring hurries into each one and then hesitates just short of the end of it —
    /// which is what waiting on something looks like — and the last sixth lands all at
    /// once when the line ticks. A ring that arrived smoothly at every boundary would
    /// be a ring that knew in advance how long the work was going to take.
    private static let crawl = 0.84

    /// The beat of nothing between one step finishing and the next setting off. Short,
    /// but it is the whole difference between four things happening one after another
    /// and one thing being drawn in four colours.
    private static let beat: TimeInterval = 0.07

    var onFinish: () -> Void

    /// Driven by hand rather than by `withAnimation`, because the number in the middle
    /// has to be the same value the ring is drawn from — an implicit animation would
    /// move the arc and leave the digits behind.
    @State private var progress: Double = 0

    /// How many lines have ticked. Counted rather than read off `progress`, now that
    /// the steps are different sizes: a quarter of the ring is no longer a step, so
    /// dividing the fill by four would tick the wrong lines at the wrong moments.
    @State private var done = 0

    var body: some View {
        VStack(spacing: 0) {
            Spacer()

            ring

            Text("Setting up your journal")
                .font(.title2.weight(.semibold))
                .multilineTextAlignment(.center)
                .padding(.top, 40)

            card
                .padding(.top, 36)

            Spacer()
            Spacer()
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black)
        .task(run)
    }

    private var ring: some View {
        ZStack {
            Circle()
                .stroke(Color.surface, lineWidth: 14)
            Circle()
                .trim(from: 0, to: progress)
                .stroke(Color.white, style: StrokeStyle(lineWidth: 14, lineCap: .round))
                // From the top, clockwise — a ring that starts anywhere else reads as a
                // dial being turned rather than as something filling up.
                .rotationEffect(.degrees(-90))

            Text("\(Int(progress * 100))%")
                .font(.system(size: 44, weight: .heavy))
                .tracking(-1)
                .monospacedDigit()
        }
        .frame(width: 180, height: 180)
    }

    /// The list of what is being made, lifted off the black by a few percent rather than
    /// boxed in by a line — the same way every other block in the app stands apart.
    private var card: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("From your answers")
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.45))

            ForEach(Array(Self.steps.enumerated()), id: \.offset) { index, step in
                let isDone = index < done
                HStack(spacing: 12) {
                    Image(systemName: isDone ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 20))
                        .foregroundStyle(isDone ? Color.white : Color.white.opacity(0.25))
                        .contentTransition(.symbolEffect(.replace))
                    Text(step)
                        .foregroundStyle(isDone ? Color.white : Color.white.opacity(0.4))
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
        .background(Color.surface, in: .rect(cornerRadius: 18))
        .animation(.easeInOut(duration: 0.25), value: done)
    }

    /// The fill, stepped by hand at screen rate — one step at a time rather than one
    /// sweep across all four.
    ///
    /// Each step hurries in and then stalls short of its own end; when its time is up
    /// the rest of it lands at once, the line ticks, the phone taps, and there is a
    /// beat of nothing before the next one sets off. Four of those in a row is what
    /// something being worked through looks like. The smooth curve this replaces was
    /// honest about there being nothing behind it in the worst way: a ring that eases
    /// evenly from nothing to everything is a ring that knew the answer when it started,
    /// which is the one thing a progress bar can never be.
    @Sendable
    private func run() async {
        let tap = UIImpactFeedbackGenerator(style: .medium)
        tap.prepare()

        // Where the ring has got to for good — the foot of the step being worked on.
        var landed = 0.0
        for (index, share) in Self.weights.enumerated() {
            let start = ContinuousClock.now
            let span = Self.duration * share
            while true {
                let t = min(Self.elapsed(since: start) / span, 1)
                // Off fast and then asymptotic: most of the step is covered in the
                // first third of its time and the rest is spent not quite arriving.
                progress = landed + share * Self.crawl * (1 - pow(1 - t, 3))
                if t >= 1 { break }
                try? await Task.sleep(for: .milliseconds(16))
                // Cancelled means the screen went away underneath us — nothing to
                // finish.
                if Task.isCancelled { return }
            }

            // The step lands: what the crawl held back arrives in one go, and the line
            // under the ring ticks with it.
            landed += share
            progress = landed
            done = index + 1
            tap.impactOccurred()
            tap.prepare()

            try? await Task.sleep(for: .seconds(Self.beat))
            if Task.isCancelled { return }
        }

        try? await Task.sleep(for: .seconds(0.3))
        if Task.isCancelled { return }
        onFinish()
    }

    /// Seconds since a mark on the monotonic clock.
    private static func elapsed(since start: ContinuousClock.Instant) -> Double {
        let since = start.duration(to: .now)
        return Double(since.components.seconds)
            + Double(since.components.attoseconds) / 1e18
    }
}
