import PostHog
import SwiftUI

/// The check-in, asked the way the onboarding quiz asks things: one question to a
/// screen, answered with a tap, and a score at the end of it.
///
/// It was a card inside the note before this, six rows deep on the session's first
/// page, and the trouble with that was never the card — it was that a form embedded in
/// a document is a form you scroll past. A session begins with this or it does not
/// begin, so it gets the screen: nothing else on it, one thing to answer, and the
/// number arriving as a result rather than as a field that quietly filled in.
///
/// The advice at the end is the point of the whole thing. The number is what makes the
/// advice comparable to last week's.
struct CheckInFlow: View {
    /// What the end of this flow is for — the only thing that differs between the two
    /// places the screen is opened from.
    enum Ending {
        /// On the way into a session that has not started yet. The score is read and
        /// then acted on, and both answers to it are live: climbing now, or not yet.
        case startingSession
        /// Opened again from inside a session already running, to change an answer.
        /// There is nowhere for this screen to send you that you are not already, so
        /// the end of it is a door and not a decision.
        case revising
    }

    let ending: Ending
    /// Where the answers go, and what running off the end of the questions does.
    let onFinish: ([Int]) -> Void
    /// Backing out of the first question — the session still opens, unchecked. Revising,
    /// it is the way out with the answers left as they were.
    let onSkip: () -> Void
    /// False for the day's first check-in, which is the way into the app: there is no
    /// backing out of the first question, only answering it.
    let canSkip: Bool
    /// What is already stored, so reopening this to change one answer starts from what
    /// was said rather than from nothing.
    @State private var answers: [Int]
    /// Which question is on screen, or `CheckIn.fields.count` for the score.
    @State private var index: Int

    private let picked = UISelectionFeedbackGenerator()

    /// The quiz's own entrance, to the number: a row comes in from 88% and clear, one
    /// after another down the list. The check-in is the same screen asked again later,
    /// so it moves the same way.
    static let rowEntrance = Animation.spring(response: 0.48, dampingFraction: 0.78)
    static let rowStagger = 0.075

    /// The column the summary's symbols sit in, kept in step with the text size the
    /// rows are set at.
    @ScaledMetric(relativeTo: .subheadline) private var iconColumn: CGFloat = 18
    @ScaledMetric(relativeTo: .subheadline) private var iconGlyph: CGFloat = 13

    init(answers: [Int] = [],
         ending: Ending,
         onFinish: @escaping ([Int]) -> Void,
         onSkip: @escaping () -> Void,
         canSkip: Bool = true) {
        _answers = State(initialValue: CheckIn.migrating(answers))
        // Always the first question, answered or not.
        //
        // Reopening used to land on the score, which meant tapping the card in the note
        // put a full-screen copy of that same card over the top of it — the same number,
        // the same verdict, the same five rows — with no way from there to change any of
        // it. A tap on a filled-in form means edit it. So the questions come back with
        // the old answers already ticked, and the score is where they lead, not where
        // they start: the card behind the cover is the score, and it does not need
        // saying twice.
        _index = State(initialValue: 0)
        self.ending = ending
        self.onFinish = onFinish
        self.onSkip = onSkip
        self.canSkip = canSkip
    }

    private var isScoring: Bool { index >= CheckIn.fields.count }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            progress

            if isScoring {
                score
            } else {
                questionScreen(CheckIn.fields[index])
            }
        }
        .font(.body)
        .foregroundStyle(.white)
        .padding(.horizontal, 24)
        .padding(.top, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color.black)
        .safeAreaInset(edge: .bottom) { footer }
        .animation(.easeInOut(duration: 0.2), value: index)
        .onAppear { picked.prepare() }
    }

    // MARK: - Questions

    private func questionScreen(_ field: CheckIn.Field) -> some View {
        let question = index
        return VStack(alignment: .leading, spacing: 0) {
            prompt()
                .padding(.top, 48)
                .padding(.bottom, 28)

            VStack(spacing: 12) {
                ForEach(Array(field.options.enumerated()), id: \.offset) { option, title in
                    Button { answer(option, to: question) } label: {
                        row(title, chosen: answers[safe: question] == option)
                    }
                        .buttonStyle(.plain)
                        // Each row runs its own entrance from the moment it appears, so
                        // the order is always top to bottom however fast you tap.
                        .modifier(RowEntrance(order: option))
                }
            }
            // Fresh rows for every question, so a fast tap can't carry the last
            // question's tapped row — mid-entrance, still pressed — into this one.
            .id(index)
            .transition(.identity)
            // The rows sit in the middle of whatever the question and the footer leave
            // them, which is also where the thumb is — lifted, because the middle of
            // the leftovers is not the middle of the screen. The question pushes the
            // gap down by its own height, so half of that comes back off the bottom
            // and the rows land where the eye was already looking.
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            .padding(.bottom, 72)
        }
    }

    /// The question, in a slot as tall as the longest question in the set.
    ///
    /// Every question is stacked here and only the current one is drawn, so the block
    /// measures to the tallest of them whichever one is showing. The five rows below it
    /// then start at the same line on every screen: without this, a question that wraps
    /// to two lines pushed the whole answer block down, and answering five questions in
    /// a row meant the option you were aiming at moved between taps.
    private func prompt() -> some View {
        ZStack(alignment: .topLeading) {
            ForEach(Array(CheckIn.fields.enumerated()), id: \.offset) { position, question in
                Text(question.prompt)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    // Hidden rather than absent: the tallest question has to lay out to
                    // reserve its height, and only the one being asked is inked in.
                    .opacity(position == index ? 1 : 0)
                    .accessibilityHidden(position != index)
            }
        }
        .font(.largeTitle.weight(.semibold))
    }

    /// The same row the quiz uses, so a choice looks like a choice everywhere in the
    /// app: flat on the surface unticked, outlined in white once it counts.
    private func row(_ title: String, chosen: Bool) -> some View {
        Text(title)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 18)
            .padding(.horizontal, 20)
            .background(Color.surface, in: .rect(cornerRadius: 14))
            .background(Color.white.opacity(chosen ? 0.16 : 0), in: .rect(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14)
                .stroke(.white, lineWidth: chosen ? 1.5 : 0))
            .contentShape(.rect)
    }

    /// Answering moves on by itself. There is one answer to a question here and no
    /// reason to confirm it — a tap and then a tap on an arrow is the same decision
    /// charged twice, and the back arrow is what a mis-tap is for.
    ///
    /// A tap only counts for the question on screen. Tapped fast, the rows on their way
    /// out still take touches — the last question's rows could answer a sixth question
    /// that doesn't exist, which was the crash.
    private func answer(_ option: Int, to question: Int) {
        guard question == index, answers.indices.contains(question) else { return }
        answers[question] = option
        picked.selectionChanged()
        withAnimation(.easeInOut(duration: 0.2)) { index += 1 }
    }

    // MARK: - Score

    private var score: some View {
        VStack(alignment: .leading, spacing: 0) {
            Spacer(minLength: 0)

            if let value = CheckIn.readiness(answers), let verdict = CheckIn.verdict(for: answers) {
                Text("\(value)")
                    .font(.system(size: 96, weight: .heavy))
                    .tracking(-2)
                    .foregroundStyle(Readiness.color(for: value, verdict: verdict))
                    .contentTransition(.numericText())

                Text(verdict.headline)
                    .font(.title2.weight(.semibold))
                    .padding(.top, 4)

                Text(verdict.advice)
                    .font(.body)
                    .foregroundStyle(Color.dim)
                    .padding(.top, 10)

                answerSummary
                    .padding(.top, 32)
            }

            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// What the number was made of, under it. Small on purpose: the five answers are
    /// the receipt for the score, and nobody reads a receipt first.
    ///
    /// Each answer is drawn in the colour of how good it was, on the same ladder the
    /// number itself is drawn on. It is what turns the receipt into a reading: a 62
    /// made of five fair answers and a 62 made of three good ones and a red one are the
    /// same score and completely different days, and the second one is legible here
    /// without reading a word of it.
    private var answerSummary: some View {
        VStack(spacing: 10) {
            ForEach(Array(CheckIn.fields.enumerated()), id: \.offset) { field, question in
                if let answer = answers[safe: field], question.options.indices.contains(answer) {
                    HStack(spacing: 10) {
                        // A square box each, at one point size: symbols are drawn to
                        // wildly different widths, and left to themselves they sit at
                        // four different sizes down four different margins.
                        Image(systemName: question.icon)
                            .font(.system(size: iconGlyph))
                            .frame(width: iconColumn, height: iconColumn)
                        Text(question.title)
                        Spacer(minLength: 12)
                        Text(question.options[answer])
                            .foregroundStyle(Color.dim)
                    }
                    .font(.subheadline)
                    // Icon and question in `paper`, the answer a step back in `dim` —
                    // the same reading as the card in the note, which draws these very
                    // rows. They had drifted apart: this screen ran the question at
                    // white 0.45 and the answer at 0.8, so the two halves of one row
                    // were lit backwards from the card's.
                    .foregroundStyle(Color.paper)
                }
            }
        }
    }

    // MARK: - Chrome

    private var progress: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.surface)
                Capsule()
                    .fill(Color.paper)
                    .frame(width: geometry.size.width * filled)
            }
        }
        .frame(height: 3)
        .animation(.spring(response: 0.45, dampingFraction: 0.9), value: filled)
    }

    private var filled: CGFloat {
        CGFloat(min(index, CheckIn.fields.count)) / CGFloat(CheckIn.fields.count)
    }

    @ViewBuilder
    private var footer: some View {
        Group {
            if isScoring { verdictFooter } else { questionFooter }
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 8)
    }

    /// The end of the flow: the number has been read, and the door out is the same door
    /// whichever way you came in. One word, "Continue", starting a session and revising
    /// one alike — the button does not name what is on the other side of it, because on
    /// the way in that is the note and on the way back it is the note as well.
    ///
    /// It used to say "Start session" here and "Done" there. Two words for one door, and
    /// the first of them made the screen read as a decision about whether to climb —
    /// which, with Later gone, it no longer is.
    ///
    /// The primary takes the rest of the width because it is what the whole flow was
    /// for; a capsule sized to its own words reads as one option among several.
    ///
    /// There is no Later. A check-in answered without climbing left a session sitting on
    /// the list with a reading on it and nothing under it, and the duration it would
    /// eventually claim was whatever the wall clock had done in between. The way out is
    /// still there — it is the back arrow off the first question, which skips the
    /// check-in rather than banking half of one.
    ///
    /// The back arrow keeps the seat it has on every question — same margin, same
    /// baseline — so crossing from the last question into the score does not move it.
    /// Without it the last question was unanswerable twice: it advances on the tap that
    /// answers it, and a mis-tap there could only be undone by leaving the flow.
    private var verdictFooter: some View {
        VStack(spacing: 2) {
            HStack(spacing: 12) {
                arrow("chevron.left", enabled: true, action: back)
                Button(action: finish) {
                    Text("Continue")
                        .font(.headline)
                        .foregroundStyle(.black)
                        .frame(maxWidth: .infinity)
                        .frame(height: 56)
                        .background(Color.paper, in: .capsule)
                }
                .buttonStyle(.plain)
            }
        }
    }

    /// One question to a screen answers itself on a tap, so the only thing the bar
    /// carries on the way down is the way back up it.
    private var questionFooter: some View {
        HStack {
            arrow("chevron.left", enabled: true, action: back)
                // Nothing behind the first question when it cannot be skipped.
                .opacity(index == 0 && !canSkip ? 0 : 1)
                .allowsHitTesting(index > 0 || canSkip)
            Spacer()
        }
    }

    private func arrow(_ symbol: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 56, height: 56)
                .glassEffect(.regular.interactive(), in: .circle)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.25)
    }

    /// Back off the first question and the session opens anyway, unchecked. A check-in
    /// you cannot decline is one that gets answered dishonestly to get past it, which
    /// is worse than not having it — the questions only mean anything volunteered.
    private func back() {
        if index == 0 {
            guard canSkip else { return }
            // PostHog: track check-in skip (backed out on the first question). Only on
            // the way in — backing out of a revision skips nothing, the answers already
            // stand.
            if ending == .startingSession {
                PostHogSDK.shared.capture("check_in_skipped")
            }
            onSkip()
        } else {
            withAnimation(.easeInOut(duration: 0.2)) { index -= 1 }
        }
    }

    private func finish() {
        // PostHog: track check-in completion with the readiness score. An amended
        // check-in is its own event — counted as a completion it would put a second
        // check-in on a session that only ever had one, and every score after the first
        // is a correction rather than a reading.
        let readiness = CheckIn.readiness(answers)
        PostHogSDK.shared.capture(ending == .startingSession ? "check_in_completed" : "check_in_revised",
                                  properties: ["readiness_score": readiness as Any])
        onFinish(answers)
    }
}

extension CheckIn {

    /// An answer's own colour: none.
    ///
    /// One coloured thing per card. Five tinted words under a tinted number is the
    /// same verdict said five times, and it was the repetition that read as confetti
    /// rather than the saturation of any one of them. The score keeps its hue — it is
    /// the thing you should be able to read without reading — and the rows underneath
    /// give theirs up entirely.
    ///
    /// Contrast does the work the tint was doing: the answer is the content and the
    /// question is the scaffolding, so they sit a long way apart on the neutral ladder
    /// rather than a half-step.
    static func tint(forQuality quality: Double) -> Color { .dim }

    static func uiTint(forQuality quality: Double) -> UIColor { UIColor(Color.dim) }
}

extension CheckIn.Band {
    /// Where this verdict sits on the readiness scale — see `Readiness`.
    ///
    /// One rung per band, and the cadence chart's shape: three greens stepping down,
    /// then red for the one day the app says don't load it. Red is scarce on purpose —
    /// a volume day is still a day you turned up, and it draws as the dimmest green. Same reading, same colours, so the block on the profile
    /// and the number on this card do not have to be learned separately — see
    /// `Readiness`, which owns the ramp both of them draw from.
    ///
    /// "Good to go" and "Easy session" shared a grey until it turned out that meant an
    /// 80 held down to "Good to go" by a sore finger was drawn in exactly the grey a 45
    /// gets — the number said one thing and the colour said another, and the colour is
    /// the half that gets read first.
    var tint: Color {
        switch self {
        case .send: Readiness.high
        case .training: Readiness.steady
        case .volume: Readiness.fading
        case .rest: Readiness.low
        }
    }

    var uiTint: UIColor { UIColor(tint) }
}

/// One answer row's arrival: from 88% and clear, a beat after the row above it. Owned
/// by the row rather than switched for all five at once — a shared switch flipped
/// mid-entrance by a fast tap left some rows done, some halfway and some never moving.
/// The rows are rebuilt for each question, so every question runs this afresh.
private struct RowEntrance: ViewModifier {
    let order: Int
    @State private var shown = false

    func body(content: Content) -> some View {
        content
            .scaleEffect(shown ? 1 : 0.88)
            .opacity(shown ? 1 : 0)
            .onAppear {
                withAnimation(CheckInFlow.rowEntrance.delay(Double(order) * CheckInFlow.rowStagger)) {
                    shown = true
                }
            }
    }
}
