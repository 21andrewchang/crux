import SwiftData
import SwiftUI
import UIKit

/// The payoff at the end of onboarding: the quiz's answers drawn as one shape.
///
/// Six pillars, because a shape you can read at a glance is the whole point — a chart
/// with nine spokes is a table wearing a costume. What each one is, and why these six:
///
/// - **Fingers** is its own pillar rather than part of strength because finger strength
///   is the single biggest predictor of what you climb, and it trains and injures
///   completely differently from everything else on here.
/// - **Strength** is slow force — max pull, lock-offs, compression, body tension.
/// - **Power** is fast force — dynos, coordination, catching. Every boulderer knows
///   someone strong who can't jump, and someone springy who can't lock anything off;
///   collapsing the two would draw them the same shape.
/// - **Endurance** is the bouldering kind: how many quality goes you get before the
///   wheels come off, not whether you can hang on for forty metres.
/// - **Technique** is footwork, positioning, efficiency.
/// - **Mind** carries tactics as well as nerve. They are genuinely different things —
///   tactics is knowledge, nerve is disposition — but tactics is the one nobody rates
///   honestly about themselves, and an axis everyone scores well on is a dead axis.
///
/// The rings are the grade ladder the quiz already asked in, so the shape is read in
/// grades rather than in points out of a hundred: how far a spoke reaches *is* what you
/// climb on that axis. A number out of 99 would have to be explained; V6–V8 doesn't.
///
/// **Your grade is the floor of the shape, not its average.** You climb at the level of
/// whatever is holding you back — so nothing on here can sit far below what you climb,
/// because if it did you wouldn't be climbing it. What sits *above* your grade is
/// headroom: strength you already have and aren't getting anything for yet.
///
/// This is the correction that matters most, and it took a wrong version of the screen
/// to see it. Averaging the six meant that measuring somebody's pull-ups as excellent
/// forced something else down to compensate — a climber with a big pull was told their
/// technique was three grades below what they climb, which is not a diagnosis, it's an
/// insult, and it isn't true. A big pull doesn't imply a matching hole somewhere. It
/// implies you could be climbing harder than you are.
///
/// So a measured spoke says what it measures, and everything unmeasured sits at your
/// grade — nudged by what you said you were good at, up more readily than down, because
/// the floor is the floor. The reading is in the overhang: a spoke well past the others
/// is capacity you haven't cashed in.
///
/// The rungs themselves go unlabelled. The grade a spoke reaches is already written at
/// the end of it, so numbering the rings as well would be the same scale printed twice —
/// and the second printing lands in the middle of the chart, where the shape is.
struct ProfileView: View {
    /// One spoke. `sources` are the quiz's own words for it — every attribute offered
    /// on the strengths and weaknesses screens has to land on exactly one pillar or the
    /// answer goes nowhere.
    struct Pillar {
        let name: String
        let sources: [String]
    }

    /// Clockwise from the top. Ordered so the three physical pillars take the right
    /// side and the skill and head ones take the left — which means a shape that leans
    /// right belongs to someone climbing on power, and one that leans left to someone
    /// climbing on craft. The lean is the first thing read, so it should mean something.
    static let pillars: [Pillar] = [
        Pillar(name: "Fingers", sources: ["Finger strength"]),
        Pillar(name: "Strength", sources: ["Body tension", "Flexibility"]),
        Pillar(name: "Power", sources: ["Power"]),
        Pillar(name: "Endurance", sources: ["Endurance", "Recovery"]),
        Pillar(name: "Technique", sources: ["Footwork", "Movement"]),
        Pillar(name: "Mind", sources: ["Mentality", "Route reading"]),
    ]

    /// The rings, innermost out. The quiz asks for a grade rather than a band, so this
    /// ladder is now the reading rather than the asking: a spoke's label is an estimate
    /// and a range is the honest shape for one, where the grade that went in was a fact
    /// and went in exact.
    static let bands = ["V0–V2", "V3–V5", "V6–V8", "V9–V11", "V12+"]

    /// How much of the gap between what you can pull once and what you can pull for
    /// reps counts as power. Load without reps behind it is a fast-force build; reps
    /// without load is the other one. Half, so that two spokes coming out of the same
    /// pair of numbers read differently rather than one being a louder copy of the other.
    private static let bias = 0.5

    /// A spoke never reaches the middle. A zero-length arm reads as a broken chart, and
    /// nobody's fingers are worth nothing.
    private static let floor = 0.7

    /// How far a measured spoke is allowed to sit from your grade, in rings.
    ///
    /// A pull-up number is real evidence and it is not *strong* evidence: plenty of V7
    /// climbers do twenty of them and plenty of V10 climbers do twelve. Left uncapped, a
    /// good set of numbers pushes two spokes to the rim, and because the six of them
    /// have to average out at your grade, everything else gets shoved into the middle —
    /// which is how somebody who climbs V7 ends up being told their technique is V0.
    /// Capping what one measurement is worth is what keeps the shape a reading of you
    /// rather than a reading of your pull-ups.
    private static let reach = 1.25

    /// Whether the card of answers is in the screen at all. Off, the chart and the two
    /// grades have it to themselves — the card, everything that builds it and its beat
    /// in the reveal are all still here, just not on.
    private static let showsInfo = false

    /// Whether Continue starts the whole run over from the first question rather than
    /// buying anything. On while onboarding is what is being worked on — walking the
    /// flow end to end is the only way to see it, and it shouldn't cost a relaunch.
    /// It puts back only where you are in the flow: whatever the last pass left in the
    /// practice note is still there at the start of the next.
#if DEBUG
    // Flip to true to make the wall's button replay the flow instead of buying.
    private static let restartsForDevelopment = false
    #else
    // Release — TestFlight and the App Store — can never carry a development switch,
    // whatever the line above happens to say when a build is cut.
    private static let restartsForDevelopment = false
    #endif

    /// Whether the way out plays the screen again instead of leaving it. On while the
    /// ritual is what is being worked on: the pledge is three seconds of animation at
    /// the end of a reveal that takes another three, and the only way to judge either
    /// is to watch them — which at a relaunch a go is most of a minute for six seconds
    /// of screen.
    ///
    /// Nothing is undone by it but this screen. The quiz's answers are untouched, so
    /// the grade it plays back to is the same grade every time.
#if DEBUG
    // Flip to true to have the button play the screen again instead of opening the app.
    private static let replaysForDevelopment = false
    #else
    // Release — TestFlight and the App Store — can never carry a development switch,
    // whatever the line above happens to say when a build is cut.
    private static let replaysForDevelopment = false
    #endif

    /// Opened from the app rather than walked into at the end of the first run: the
    /// same chart and the same numbers, settled rather than played, with nothing asked
    /// for underneath. Somebody coming back to read their profile has already sat
    /// through the animation once, and once is what it is worth.
    var isReview = false

    /// Which side of the card is being drawn. The profile reads as one object with two
    /// faces — the shape and what it comes to on the front, the answers it was built
    /// from on the back — so the two are the same view rather than two screens.
    enum Face { case front, back }
    var face: Face = .front

    var onFinish: () -> Void = {}

    @State private var onboarding = Onboarding.shared
    @Query private var allSessions: [ClimbSession]
    @Query private var allAttempts: [Attempt]
    /// Whether the empty chart — rings, spokes, and the green core that is about to be
    /// pushed out into a shape — has come up yet.
    @State private var chartIn = false
    /// How far out each corner has been pushed, as a fraction of the radius. One entry
    /// per pillar, animated one at a time.
    @State private var reaches: [Double] = []
    /// Which corners have landed. Drives the dot and the label at each one, so a
    /// pillar's name arrives with its corner rather than on a timer of its own.
    @State private var landed: [Bool] = Array(repeating: false, count: pillars.count)
    /// Whether the whole thing has played out — the dream included. Until it has, a
    /// tap does nothing: there is no skipping to the end of a screen this short.
    @State private var finished = false
    /// How far through the screen's three placings it is: 0 the chart on its own in
    /// the middle, 1 the chart and the grades centred as a block, 2 the block at the
    /// top with the chart a size down and the price under it.
    @State private var stage = 0
    /// How tall the grades are, measured rather than guessed, so centring the block
    /// they are half of is exact at whatever size the numbers came out.
    @State private var gradesHeight: CGFloat = 140
    /// The height of the column, so the chart's starting place can be the middle of the
    /// screen measured rather than guessed at.
    @State private var columnHeight: CGFloat = 800
    /// Whether what the chart was built from has arrived. It comes up between the last
    /// corner and the grade: the evidence, and then what it comes to.
    @State private var infoIn = false
    /// Whether the grade under the chart has arrived. It waits for the whole shape:
    /// six corners are six things being said, and the grade is what they come to.
    @State private var gradeIn = false
    /// Whether the dream shape is on the chart at all. It comes up as a dot in the
    /// middle before it opens, and this is what puts the dot there.
    @State private var dreamIn = false
    /// Whether the goal grade itself has arrived — a beat behind the room being made
    /// for it, which is what the move to the left is.
    @State private var goalIn = false
    /// Which of the two beats is up: the profile on its own, or the profile against the
    /// one your goal grade would need. Continue is what moves between them.
    @State private var slide = 0
    /// How far the grade already on screen is thrown off its place by the shudder, in
    /// points. Nothing at rest; a few points either side of nothing while the screen is
    /// working up to what it is about to say.
    @State private var shake: CGFloat = 0
    /// The dream shape's corners. Empty until the second beat, when it opens out of the
    /// middle of the same chart — even all the way round, because a goal grade is not a
    /// shape you have to guess at: it is what all six of these have to reach.
    @State private var dreamReaches: [Double] = []
    /// Which plan the footer has selected. It lives here rather than in the footer so
    /// the screen owns the choice, the same way the paywall does.
    @State private var plan: Store.Plan = .yearly

    // MARK: The pledge

    /// How far through the hold, 0 to 1. Everything the ritual does is read off this
    /// one number — the rays, the spokes, the fill on the button — so letting go can
    /// simply run it backwards and get the whole thing back rather than having to undo
    /// four animations in the right order.
    @State private var holdProgress: Double = 0
    /// Whether a thumb is on the button right now.
    @State private var holding = false
    /// Whether the pledge is made. One way only: nothing on this screen takes it back.
    @State private var committed = false
    /// How many spokes have been pushed out to the goal so far.
    @State private var pushed = 0
    /// Where the six spokes sat before any of this — what letting go puts them back to.
    @State private var resting: [Double] = []
    /// Whether the shape has taken the goal's colour, which happens on the last spoke.
    @State private var recoloured = false
    /// Whether the number has become the grade they just committed to.
    @State private var showsGoal = false
    /// How bright the rays are, kept apart from `holdProgress` so they can be held up
    /// through the moment the grade changes and then faded on their own.
    @State private var rayFade: Double = 1
    /// Whether the way out is up. It replaces the button that was held, once there is
    /// nothing left to hold it for.
    @State private var wayOut = false
    /// How far the shockwave has got, 0 before it goes and 1 once it is spent.
    @State private var shock: Double = 0
    /// The size the new grade arrives at before it settles. Over one, so it comes out
    /// of the light bigger than it means to be and drops into place — the difference
    /// between a number appearing and a number landing.
    @State private var punch: Double = 1
    /// The chart's own flinch on the same beat.
    @State private var chartPunch: Double = 1
    /// The orb's size once the finale has taken it off the hold. Nil while the hold
    /// still owns it.
    @State private var orbFinale: Double?
    /// What is left of the grade's own light. One on the way up, and pulled to nothing
    /// at the moment the pledge lands.
    @State private var bloomCollapse: Double = 1
    /// The hold, winding or unwinding — held so a thumb landing mid-unwind stops it
    /// dead rather than racing it.
    @State private var ritual: Task<Void, Never>?

    /// How long the hold takes end to end — set by the six spokes rather than chosen:
    /// with `spokesBy` of it spent on them, this comes to a little over four tenths of
    /// a second a corner.
    ///
    /// Found by walking down from a second each and then back up from a third. Both
    /// ends are real. Two things need about a third of a second between them to be
    /// counted rather than fused, so six corners have a floor somewhere near two
    /// seconds and anything under it is a blur however clearly each one is drawn. The
    /// ceiling is the pledge rather than the chart: a hold is a decision up to about
    /// three seconds and a wait after it, and past that people start checking whether
    /// the thing is broken instead of deciding anything. Four tenths a corner sits
    /// clear of the floor with the whole hold still under the ceiling.
    private static let holdTime: TimeInterval = 3
    /// How much faster it drains than it fills. Letting go should undo the thing far
    /// quicker than making it, so backing out never feels like a second commitment —
    /// and at seven seconds an even-handed release would be a punishment.
    private static let releaseRate: Double = 4
    /// The share of the hold the six spokes are spread across. The last of it is left
    /// clear so the grade has a beat of its own to change in rather than arriving in
    /// the middle of the chart still moving.
    private static let spokesBy: Double = 0.86

    /// Where a spoke goes when it is pushed out: the goal's ring, the same for all six,
    /// because a goal grade is not a shape to be guessed at — it is what every one of
    /// them has to reach.
    private var goalReach: Double { dreamBase / Double(Self.bands.count) }

    /// What the grade reads, and what colour it is in. One number rather than a pair:
    /// the distance between the two is shown by watching one become the other, and an
    /// arrow saying the same thing underneath would be the screen explaining its own
    /// best moment.
    private var shownGrade: String {
        showsGoal ? grade(for: "goalGrade") : grade(for: "grade")
    }
    private var shownTier: GradeTier { showsGoal ? dreamTier : tier }

    /// The shape's colour, which turns over on the last spoke rather than creeping
    /// across all six. A gradual recolour reads as a slider being dragged; all at once,
    /// on the beat the last corner lands, reads as the thing having changed.
    private var liveTint: Color { recoloured ? dreamTier.color : tint }

    /// Where the grade's light starts, as a share of the hold. Not at nothing.
    ///
    /// The thumb is answered instantly, but by the shake rather than by the glow. Those
    /// are two different jobs and they were being done by one thing. A tremble is a
    /// reaction — it says *felt that*, and it can start at full strength on the first
    /// frame because a reaction has no build to it. Light is a consequence, and a
    /// consequence that is already there before anything has happened is not a
    /// consequence at all; it is just the screen looking different while you hold it.
    ///
    /// So nothing glows for the first fifth. The grade shakes on its own, and only once
    /// it has been shaking a while does it start to give off anything — which is also
    /// the order the thing being depicted would happen in.
    private static let glowFrom: Double = 0.2

    /// How far past that start the hold has got, 0 to 1.
    private var glowAfter: Double {
        guard holdProgress > Self.glowFrom else { return 0 }
        return (holdProgress - Self.glowFrom) / (1 - Self.glowFrom)
    }

    /// How bright it is. Bent towards the start of what is left, so that once it does
    /// begin it arrives rather than creeps.
    private var glowIn: Double { pow(glowAfter, 0.55) }

    /// How big the orb is. Nothing at all until the pledge lands, and then the finale
    /// owns it outright.
    ///
    /// It does not grow into the hold, and this is the one thing worth getting right
    /// about it. Every version that had the light building — a dot that opened, crept,
    /// and threw itself wide — was reasoning about what light *does*, and the reference
    /// does the opposite: the flash is not the end of a build, it is an event with
    /// nothing in front of it. One frame there is an egg and the next there is a ball
    /// of light the size of the screen. What makes that land is precisely that nothing
    /// warned you.
    private var orbScale: Double { orbFinale ?? 0 }

    // MARK: Holding it down

    /// A thumb has landed. Anything already running — the idle glitch, an unwind still
    /// draining — is stopped first, so the two can never be moving the same numbers in
    /// opposite directions.
    private func beginHold() {
        guard !committed else { return }
        ritual?.cancel()
        holding = true
        ritual = Task { @MainActor in await wind() }
    }

    /// And has come off it. Everything runs backwards from wherever it got to.
    private func endHold() {
        guard !committed else { return }
        ritual?.cancel()
        holding = false
        ritual = Task { @MainActor in await unwind() }
    }

    /// The hold itself: the number climbs, the spokes go out behind it, and the taps
    /// under the thumb come closer together the further in it gets — which is the only
    /// way the phone can say "keep going" without a word on screen.
    private func wind() async {
        let tick = UIImpactFeedbackGenerator(style: .light)
        let land = UIImpactFeedbackGenerator(style: .rigid)
        tick.prepare()
        land.prepare()
        var nextTick = holdProgress + 0.04

        while holdProgress < 1 {
            try? await Task.sleep(for: .milliseconds(16))
            if Task.isCancelled { return }
            holdProgress = min(1, holdProgress + 0.016 / Self.holdTime)
            // The whole of the answer to the thumb, and it starts at once. Not from
            // nothing and up: a reaction that fades in is not a reaction. There is a
            // real tremble on the first frame the finger is down, and it grows from
            // there — so the screen says *felt that* immediately, and then says it
            // harder for three seconds.
            shake = .random(in: -1...1) * (3.5 + 4.5 * holdProgress)
            push(to: holdProgress, using: land)

            if holdProgress >= nextTick {
                tick.impactOccurred(intensity: 0.25 + 0.55 * holdProgress)
                tick.prepare()
                nextTick = holdProgress + max(0.010, 0.045 - 0.033 * holdProgress)
            }
        }
        await complete()
    }

    /// Letting go. The same run backwards and quicker, spokes falling back in the order
    /// they went out — nothing is left half-committed, and nothing has to be undone in
    /// a different shape from the way it was done.
    private func unwind() async {
        let land = UIImpactFeedbackGenerator(style: .soft)
        land.prepare()
        while holdProgress > 0 {
            try? await Task.sleep(for: .milliseconds(16))
            if Task.isCancelled { return }
            orbFinale = nil
            bloomCollapse = 1
            holdProgress = max(0, holdProgress - 0.016 / Self.holdTime * Self.releaseRate)
            shake = .random(in: -1...1) * (3.5 + 4.5 * holdProgress) * (holdProgress > 0 ? 1 : 0)
            push(to: holdProgress, using: land)
        }
        withAnimation(.linear(duration: 0.06)) { shake = 0 }
    }

    /// The chart kept in step with the hold, both ways. Reading the count off the
    /// progress rather than counting up as it goes is what lets the release use exactly
    /// the same code: the spokes are a function of how far in you are, not a tally of
    /// what has happened.
    private func push(to progress: Double, using feedback: UIImpactFeedbackGenerator) {
        let across = min(1, progress / Self.spokesBy)
        let want = min(Self.pillars.count, Int(across * Double(Self.pillars.count)))
        guard want != pushed else { return }
        let goingOut = want > pushed
        withAnimation(.spring(response: 0.34, dampingFraction: 0.7)) {
            for index in min(want, pushed)..<max(want, pushed) {
                reaches[index] = goingOut ? goalReach : resting[index]
            }
        }
        feedback.impactOccurred(intensity: goingOut ? 0.75 : 0.4)
        feedback.prepare()
        pushed = want
    }

    /// Held all the way. The colour turns, the number becomes the one it has been
    /// straining at since it landed, and the light that did it fades off it.
    private func complete() async {
        committed = true
        withAnimation(.linear(duration: 0.08)) { shake = 0 }
        // Everything the phone has, once. It is the only full-strength knock in the
        // whole first run, and this is the moment it was being saved for.
        UIImpactFeedbackGenerator(style: .heavy).impactOccurred(intensity: 1)
        withAnimation(.linear(duration: 0.08)) { shake = 0 }

        // First the grade's own light is pulled in. Everything that has been building
        // for three seconds goes, fast, and for a tenth of a second there is less on
        // the screen than there was — which is the only way an explosion has anywhere
        // to come from. A new light growing out of an old one still glowing is two
        // lights; a new light out of a point that has just gone dark is one event.
        withAnimation(.easeIn(duration: 0.14)) { bloomCollapse = 0 }
        try? await Task.sleep(for: .milliseconds(130))
        if Task.isCancelled { return }

        // And then the blue comes out of that point. Set small and thrown wide in an
        // eighth of a second — eased *out*, so it is at its fastest in the first frame
        // and has already covered most of the distance before the eye has caught up.
        orbFinale = 0.18
        withAnimation(.easeOut(duration: 0.13)) { orbFinale = 1.28 }
        withAnimation(.easeInOut(duration: 0.35)) { recoloured = true }
        shock = 0
        withAnimation(.easeOut(duration: 0.85)) { shock = 1 }
        withAnimation(.spring(response: 0.18, dampingFraction: 0.5)) { chartPunch = 1.05 }

        // Then it keeps going, slowly, for the best part of a second. The second rate
        // is what stops it reading as a single pop: something that bursts and then
        // holds is a shape that appeared, while something that bursts and then *keeps
        // swelling* is under pressure, and the difference between the two is most of
        // what makes this feel like anything at all.
        try? await Task.sleep(for: .milliseconds(130))
        if Task.isCancelled { return }
        withAnimation(.easeOut(duration: 0.8)) { orbFinale = 1.58 }

        try? await Task.sleep(for: .milliseconds(560))
        if Task.isCancelled { return }

        // The new grade arrives *inside* the light rather than after it, which is the
        // thing the reference gets right and every version of this before it got wrong.
        // It is put there while it is still washed out — barely visible, and already
        // present — so what follows is the light uncovering something rather than
        // delivering it.
        showsGoal = true
        // Set small, and left small while the light comes down on top of it. The number
        // is inside the orb at this point and washed out anyway, so nothing is seen —
        // what this buys is the direction it will travel when it is.
        punch = 0.45

        // The light comes down hard, and it comes down *to the number*. Not to nothing:
        // an orb that shrinks straight out of existence from full width is a thing being
        // switched off, and the eye has nowhere to be while it happens. Landing on the
        // grade's own size first makes the collapse point at something — for two frames
        // the light is exactly as big as the answer, which is the moment the whole
        // screen has been walking towards.
        withAnimation(.easeIn(duration: 0.17)) { orbFinale = 0.32 }
        withAnimation(.easeOut(duration: 0.4)) { rayFade = 0 }
        try? await Task.sleep(for: .milliseconds(170))
        if Task.isCancelled { return }

        // And then the last of it goes in a tenth of a second with the grade popping on
        // the same frame. These two are one event and have to be timed as one: the light
        // does not vanish and then the number arrive, the number is what the light turns
        // into. Anything between them and it reads as two animations queued up.
        //
        // The two go opposite ways, and that is the whole of it. Both shrinking is one
        // thing settling — a light and a number arriving at their resting sizes
        // together, which is a screen finishing an animation. The light closing while
        // the number opens is one thing *becoming* another: the size the orb gives up
        // is the size the grade takes, and for a frame in the middle they are the same
        // size going in opposite directions.
        withAnimation(.easeIn(duration: 0.1)) { orbFinale = 0 }
        withAnimation(.spring(response: 0.4, dampingFraction: 0.5)) { punch = 1 }
        withAnimation(.spring(response: 0.4, dampingFraction: 0.7)) { chartPunch = 1 }
        UINotificationFeedbackGenerator().notificationOccurred(.success)

        try? await Task.sleep(for: .milliseconds(420))
        if Task.isCancelled { return }
        withAnimation(.easeInOut(duration: 0.35)) { wayOut = true }
    }


    private var answers: [String: String] { onboarding.answers }

    /// The line over the plans. It says nothing about the trial, because the row under
    /// it already does and the button under that says it a third time; what it is for
    /// is the one thing neither of them says — that what is being bought is the tool,
    /// and not the grade the chart just gave you.
    private static let headline = "Unlock Crux to start improving"

    /// The way off the profile when there is nothing to buy: the same button in the
    /// same place the purchase footer's Continue sat, without the rows above it.
    private var freeContinue: some View {
        Button(action: way) {
            Text("Let's Go")
                .font(.headline)
                .foregroundStyle(.black)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 18)
                .background(Color.paper, in: .capsule)
        }
        .buttonStyle(.plain)
    }

    /// What the way out does: leave, start the whole first run over, or — while the
    /// ritual is being worked on — play this screen again.
    private func way() {
        if Self.replaysForDevelopment { replay() }
        else if Self.restartsForDevelopment { onboarding.reset() }
        else { onFinish() }
    }

    /// Back to the top of the screen, with everything the reveal and the pledge touched
    /// put back where it started.
    ///
    /// Written out rather than swapped for a fresh view behind an `id`, which would do
    /// the same thing in one line: the fresh view would arrive with the chart already
    /// drawn for a frame before its task got going, and a replay that flashes the answer
    /// before playing it is no use for judging the thing it is meant to be showing.
    private func replay() {
        ritual?.cancel()
        chartIn = false
        landed = Array(repeating: false, count: Self.pillars.count)
        reaches = []
        dreamReaches = []
        stage = 0
        infoIn = false
        gradeIn = false
        dreamIn = false
        goalIn = false
        slide = 0
        shake = 0
        finished = false

        holdProgress = 0
        holding = false
        committed = false
        pushed = 0
        resting = []
        recoloured = false
        showsGoal = false
        rayFade = 1
        orbFinale = nil
        bloomCollapse = 1
        wayOut = false
        shock = 0
        punch = 1
        chartPunch = 1

        Task { @MainActor in await run() }
    }

    /// How far the light sits above the middle of the box the number is laid out in.
    ///
    /// A line of type is not centred on its own glyphs. The box runs from the ascender
    /// down past the descender, and "V8" uses all of the first and none of the second —
    /// so the middle of the box is a good deal below the middle of the number, and a
    /// light centred on the box hangs off the bottom of what it is supposed to be coming
    /// out of. Measured off the grade size rather than set in points, because the number
    /// shrinks when a grade runs to three characters and the light has to come up with
    /// it.
    private var lightRise: CGFloat { gradeSize * 0.19 }

    /// How far the whole column is dropped off the top of the screen.
    private static let columnDrop: CGFloat = 48

    /// Where the chart-and-grades block sits, as a drop from the top of the column.
    ///
    /// Centred on the chart alone while the chart is all there is to look at, then
    /// centred on the pair once the grade is under it — which is the small rise the
    /// grade's arrival is paid for with — and flush to the top once the price is due.
    private var blockOffset: CGFloat {
        switch stage {
        case 0: max(0, (columnHeight - Self.chartHeight) / 2 - 8)
        case 1: max(0, (columnHeight - Self.chartHeight - gradesHeight) / 2 - 8)
        default: 0
        }
    }

    var body: some View {
        // The screen builds itself: the chart alone in the middle, then up to the top,
        // then what it was read out of under it, and the grade last of all at the
        // bottom — which is the order the three of them were arrived at.
        if isReview { reviewColumn } else { salesColumn }
    }

    /// The card's front: the shape at full size with what it comes to under it.
    ///
    /// Nothing is shared with the wall's copy of this screen but the drawing. There the
    /// chart is a thing being revealed and then sold against; here it is a thing being
    /// looked up, so it arrives whole and stays put.
    private var reviewColumn: some View {
        Group {
            switch face {
            case .front: reviewFront
            case .back: reviewBack
            }
        }
        .foregroundStyle(Color.paper)
        .task { await settle() }
    }

    private var reviewFront: some View {
        VStack(alignment: .leading, spacing: 0) {
            // The grade first and hard into the corner, the way a card carries its
            // value: it is the one thing on here read at a glance and from across a
            // room, and centring it under the chart made it a caption on the drawing
            // rather than the headline the drawing explains.
            grades
                .frame(maxWidth: .infinity, alignment: .leading)

            chart
                .frame(height: Self.chartHeight)
                // A breath between the number and the shape, now the card is tall
                // enough to afford one.
                .padding(.top, 28)

            Spacer(minLength: 0)
        }
        // Up alongside the disc rather than below it: the grade is short enough to sit
        // level with the turn button instead of starting a row of its own under it.
        .padding(.top, -30)
    }

    /// The card's back: the mark, and nothing else.
    ///
    /// Every attempt at putting information here — sessions and height as a table,
    /// the goal shape as a second chart — either looked like a settings page or like
    /// the front again. The back of a card is not a second page; it is the side that
    /// says whose card it is. So: the logo, centred, in the same metal the rank badges
    /// are drawn in, on empty stock.
    private var reviewBack: some View {
        CruxMark()
            .fill(.metal(Color.paper))
            .overlay {
                CruxMark()
                    .stroke(Color.white.opacity(0.5), lineWidth: 1)
            }
            .frame(width: 88, height: 88)
            .shadow(color: .black.opacity(0.45), radius: 12, y: 5)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// The one decision on the screen: buy, continue, or the pledge that stands in for
    /// both while the wall is off. Held apart from the column so it can be laid out
    /// against the window — see the inset that installs it.
    private var wayForward: some View {
        Group {
            if Onboarding.showsPaywall {
                PurchaseFooter(plan: $plan, onPurchase: onFinish,
                               replay: Self.restartsForDevelopment ? onboarding.reset : nil)
            } else if wayOut {
                freeContinue
                    .transition(.opacity)
            } else {
                HoldToCommit(progress: holdProgress, holding: holding)
                    .transition(.opacity)
            }
        }
        // One height for whatever is in it, anchored to the bottom. The two things that
        // live here are different sizes, and without this the swap between them moved
        // the plan and the spacing around it — a layout change dressed up as an
        // animation, at the exact moment the screen is meant to be still.
        .frame(height: HoldToCommit.height, alignment: .bottom)
        .frame(maxWidth: 430)
        .padding(.horizontal, 24)
        // Twelve points was the margin for as long as the bottom safe area could be
        // relied on to hold the home indicator's worth of room underneath it. In an iPad
        // compatibility window there is no such inset reported and the glass stops at the
        // window's own edge, so twelve points put the label into the frame. This is the
        // margin drawn rather than inherited.
        .padding(.bottom, 34)
        .opacity(finished ? 1 : 0)
        .offset(y: finished ? 0 : 16)
        .animation(.spring(response: 0.6, dampingFraction: 0.88), value: finished)
    }

    private var salesColumn: some View {
        VStack(spacing: 0) {
            // The chart and the grades under it travel together. On the first beat the
            // chart alone is centred, with the grades' room already held below it and
            // empty; when the grade arrives the pair centres as one, which is a small
            // rise rather than a jump; and only when the price is due does the block go
            // to the top and the chart take a size down with it.
            VStack(spacing: 0) {
                chart
                    .scaleEffect(chartPunch)
                    .padding(.top, 8)
                    // The labels come down with the rings because the whole chart is
                    // scaled rather than redrawn smaller.
                    .scaleEffect(stage >= 2 ? Self.movedScale : 1, anchor: .top)
                    // What the scaling leaves behind at the bottom, given back to the
                    // column: a view scaled down still lays out at its full height.
                    .padding(.bottom, stage >= 2 ? -Self.chartHeight * (1 - Self.movedScale) : 0)

                if Self.showsInfo {
                    info
                        .padding(.top, 24)
                        .opacity(infoIn ? 1 : 0)
                        .offset(y: infoIn ? 0 : 12)
                }

                grades
                    // Tucked up under the chart rather than set below it: the labels
                    // around the rings leave a margin of their own, and the gap read as
                    // a gap on top of that.
                    .padding(.top, -12)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: {
                        gradesHeight = $0
                    }
            }
            .offset(y: blockOffset)
            // Over everything under it. The light is drawn on the grade, and the grade
            // is the first thing in the column — so by the ordinary rules the plan and
            // the pledge, being later siblings, paint straight over the top of a burst
            // that is supposed to be washing them out. Nothing here takes a touch, so
            // lifting it costs nothing but the layer it should always have been on.
            .zIndex(1)

            Spacer(minLength: 8)

            // The one sentence on the screen, and it is about the tool rather than the
            // grade. Two enormous numbers sat straight on top of a price implies the
            // price is what moves you from one to the other; naming what is actually
            // being bought — the record, and getting there quicker for having kept it —
            // is both the honest framing and the one that sells.
            // Only when there is something to buy. It is a sentence about the purchase,
            // so with the wall off it is not a line to reword but a line with nothing
            // left to say — and the gap it held goes with it rather than staying open.
            if Onboarding.showsPaywall {
                Text(Self.headline)
                    .font(.system(size: 21, weight: .semibold))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity)
                    .padding(.bottom, 20)
                    .opacity(finished ? 1 : 0)
                    .animation(.easeInOut(duration: 0.45), value: finished)
            }

            // The asking, on the same screen as the thing being asked for. It arrives
            // last, under a gap that has just been drawn twice over — once as a shape
            // and once as two numbers — so the price is read against that rather than
            // against a page break. Nothing is written over it: a line of copy between
            // the grades and the plans was saying what the chart had just said better.
            // With the wall off the profile still ends on a button — it is the last
            // screen of the first run either way. What changes is only what the button
            // costs: the plans and their small print are gone and Continue opens the
            // app. Everything behind them — the store, the products, the purchase — is
            // untouched, waiting on the flag rather than removed.
            // Where the plans used to be, and doing their job. The wall was not just a
            // price — it was the screen's third beat, and the screen was built on three.
            if !Onboarding.showsPaywall, !Self.days.isEmpty, !chosenDays.isEmpty {
                week
                    // Faded up where it belongs rather than travelled into place. The
                    // rise was borrowed from the way the corners and the grade arrive,
                    // and it does not belong on this: those are the screen making its
                    // argument a piece at a time, and this is a fact that was already
                    // true before the screen opened. A block that slides on reads as
                    // being introduced; the plan is not being introduced, it is being
                    // shown back.
                    .opacity(finished ? 1 : 0)
                    .animation(.easeInOut(duration: 0.5).delay(0.15), value: finished)
                    // A fixed gap to the footer, and no spacer under it.
                    //
                    // It used to sit between two spacers, which centred it in whatever
                    // was left over — and "whatever was left over" is not a constant.
                    // The chart takes a size down on the last beat of the reveal and
                    // hands its space back, so the leftover grew, so the block centred
                    // in it slid down. That read as the plan animating for no reason
                    // anybody could name, at the exact moment the screen should be
                    // still.
                    //
                    // Measured off the button instead, which never moves. The plan is
                    // furniture at the foot of the screen next to the way out, and
                    // furniture should not be positioned by what the artwork above it
                    // happens to be doing.
                    .padding(.bottom, 76)
            }

        }
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { columnHeight = $0 }
        // Nothing to tap through: the screen plays itself, and what is under it when it
        // has finished playing is the one decision on it.
        .foregroundStyle(Color.paper)
        .padding(.horizontal, 24)
        // Everything from the top of the chart down, dropped. Taken off the top rather
        // than added to the block, so it moves the chart, the grade and the plan
        // together and leaves the way out where it is — the button is furniture at the
        // bottom of the glass and has nothing to do with how the screen above it is
        // composed. On a phone the block was sitting high enough that the chart's top
        // labels crowded the status bar and the whole thing read as having slipped.
        .padding(.top, Self.columnDrop)
        .padding(.bottom, 12)
        // The way out is measured off the screen, not off the artwork.
        //
        // It used to be the last row of the column, which is fine for as long as the
        // column is the height of a phone: everything above it is fixed furniture, the
        // spacer swallows the slack, and the pledge lands just inside the bottom margin.
        // On an iPad — where an iPhone app runs in a window the user can throw open to
        // 1180 points — the sums came out about ten points from the edge, and App Review
        // got the screen where "Hold to Commit" fell off the bottom of it. What they saw
        // was a print with no label and no way on, which is indistinguishable from a
        // hung app, and they were right to call it one.
        //
        // As an inset it is laid out against the window before the column is given what
        // is left, so the one control on the screen cannot be the thing that overflows,
        // whatever is stacked above it and whatever shape the glass turns out to be.
        // Phone-shaped wherever it is shown. The composition is drawn for a column about
        // this wide — the chart against the margins, the grade filling the width — and
        // stretched across an iPad it is not a bigger version of itself, it is the same
        // furniture adrift in a field of black. Clamped and centred, a big screen shows
        // the screen that was designed rather than a wider one nobody drew.
        .frame(maxWidth: 430)
        // And a ceiling on the height for the same reason as the width. The column is
        // composed against a phone's worth of room: the spacer between the chart and the
        // plan is there to take up the slack of a few dozen points, not of four hundred.
        // Let loose on an iPad it stretched into a void with the artwork stranded at one
        // end and the pledge at the other. Capped, the whole composition sits centred at
        // the proportions it was drawn at.
        .frame(maxHeight: 900)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // After the screen-filling frame, not before it: an inset applied to the column
        // alone lands on the column's own content box, which is the very thing that was
        // overflowing. It has to be the full glass it is measured against.
        .safeAreaInset(edge: .bottom, spacing: 0) { wayForward }
        .background(Color.black)
        // The whole screen is the button. There is exactly one thing to do here and
        // nowhere else to put a finger, so drawing a target around part of the glass
        // would be telling somebody to aim at something that cannot be missed.
        //
        // A day rather than `.infinity`: the point is only that the press never
        // completes, and an infinite duration is a number SwiftUI does arithmetic on —
        // given one, it reports nothing at all, on a pointer or a finger.
        .contentShape(.rect)
        .onLongPressGesture(minimumDuration: 86_400, maximumDistance: .infinity) {
            // Never reached — nobody holds it for a day.
        } onPressingChanged: { down in
            guard finished, !committed else { return }
            if down { beginHold() } else { endHold() }
        }
        .task(run)
        // The hold is driven from a task of its own rather than by the view, so it
        // outlives `run`'s unless it is told not to.
        .onDisappear { ritual?.cancel() }
    }

    // MARK: - The chart

    /// One chart, both shapes. The dream doesn't get a chart of its own — it opens out
    /// of the middle of this one, under the profile and past it, so the gap between the
    /// two is a distance on a single set of rings rather than something to be worked out
    /// by looking from one picture to another.
    private var chart: some View {
        GeometryReader { geometry in
            let side = min(geometry.size.width, geometry.size.height)
            // The labels live outside the rings, so the rings only get what is left of
            // the box after the widest of them has been allowed for on both sides.
            let radius = side / 2 - Self.labelRoom
            let center = CGPoint(x: geometry.size.width / 2, y: geometry.size.height / 2)

            ZStack {
                rings(radius: radius)
                // Behind the profile, because it is the bigger of the two and encloses
                // it — but drawn at full strength, because it is the one the screen is
                // about. Its outline carries a small glow that rises and falls on a slow
                // count: enough that the eye keeps coming back to it, not so much that
                // the chart is a light show.
                TimelineView(.animation) { timeline in
                    shape(radius: radius, reaches: dreamReaches, tint: dreamTint,
                          glow: Self.pulse(at: timeline.date))
                }
                .opacity(dreamIn ? 1 : 0)
                // And the profile taken back the moment the goal is up. On its own it is
                // the only shape on the chart and is drawn like it; next to what it is
                // being read against it is the smaller, dimmer of the two, which is the
                // whole point being made.
                shape(radius: radius, reaches: reaches, tint: liveTint)
                    .opacity(dreamIn ? 0.45 : 1)
                labels(radius: radius, center: center)
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
        }
        .frame(height: Self.chartHeight)
    }

    /// How tall the chart's box is — one size for the whole screen, whatever else is on
    /// it. It was shrinking to make room for the plans, and a chart that resizes under
    /// you reads as the screen giving way rather than as room being made: better to
    /// draw it at the size it will end up at and leave it there.
    private static let chartHeight: CGFloat = 320

    /// How much of itself the chart keeps once it is up at the top. One, as it turns
    /// out: with the price sat on the bottom of the screen rather than floating above
    /// its own empty strip, the room was already there — and a chart that shrinks to
    /// make room it didn't need is a chart that flinches. Kept as a number rather than
    /// taken out, because it is the first thing to reach for on a shorter phone.
    private static let movedScale: CGFloat = 1

    /// What the shapes come to, in grades. On its own the number is the size it is
    /// because it is the only writing on the screen; once the dream is up it steps down
    /// to make room for the one it is being read against.
    private var grades: some View {
        HStack(alignment: .lastTextBaseline, spacing: 0) {
            // A full-size number, drawn nowhere and no wider than nothing, that the row
            // is laid out against — so the line the grade sits on never moves, whatever
            // is in the row beside it.
            Text("V")
                .font(.system(size: gradeSize, weight: .bold))
                .frame(width: 0)
                .hidden()

            // Full strength when the profile is being read rather than sold. Dimming
            // is only ever relative — it is what makes this number recede next to the
            // goal grade arriving beside it — and on a sheet where no goal ever comes,
            // a number mixed halfway to black is just a grade drawn wrong. The wall's
            // copy of this screen is untouched: it still has something to recede for.
            grade(isReview ? grade(for: "grade") : shownGrade,
                  tier: isReview ? tier : shownTier,
                  // Full strength. The dimming was only ever relative — it made this
                  // number recede next to a goal grade arriving beside it — and there
                  // is no longer anything arriving beside it. What was two numbers and
                  // an arrow is one number that becomes the other.
                  dim: false, shining: !isReview && showsGoal)
                // Last of all, and on the same spring the corners land on, so it reads
                // as the seventh beat of the same reveal rather than as a caption.
                .scaleEffect(gradeIn ? 1 : 0.6)
                .opacity(gradeIn ? 1 : 0)
                // And the drop into place on the far side of the light.
                .scaleEffect(punch)
                .background {
                    if !isReview {
                        Shockwave(progress: shock, tint: dreamTier.color)
                            .frame(width: 300, height: 300)
                    }
                }
                // The grade's own light, behind it, pulled back in as the white takes
                // over.
                .background {
                    if !isReview {
                        HatchGlow(progress: glowIn, spread: glowAfter,
                                  tint: shownTier.color)
                            .frame(width: 380, height: 380)
                            .offset(y: -lightRise)
                            // Taken in rather than switched off. Scaled down as well as
                            // faded, so the last thing the old grade's light does is
                            // collapse into the number — which is the point the new
                            // light then comes out of.
                            .scaleEffect(0.2 + 0.8 * bloomCollapse)
                            .opacity(rayFade * bloomCollapse)
                    }
                }
                // And the white over the top of it, which is what the grade goes into
                // and comes out of. This is the whole trick, and it is the oldest one
                // there is: the number is not seen to change, because at the moment it
                // changes there is nothing there to watch.
                .overlay {
                    if !isReview {
                        HatchOrb(scale: orbScale, tint: dreamTier.color)
                            .offset(y: -lightRise)
                    }
                }
                // The tremble under the hold. It belongs to the hold and only the hold:
                // a number twitching at nobody reads as a rendering fault rather than
                // as tension.
                .offset(x: shake)
            // Taken into the row before it can be seen: the space it needs is what
            // carries the grade already there over to the left, and only once that has
            // happened does the goal itself turn up in it.
            if slide == 1 {
                // Between the two, so the pair reads as a distance rather than as two
                // facts stood next to each other. Faint, and much smaller than what it
                // joins: it is punctuation, not a third thing on the line.
                //
                // Drawn rather than set. Both the SF Symbol and the font's own arrow
                // glyph round their ends and their point, and that softness next to two
                // heavy, flat-cut numbers reads as a second typeface on the line.
                SharpArrow()
                    .stroke(Color.paper.opacity(0.3),
                            style: StrokeStyle(lineWidth: 3, lineCap: .butt,
                                               lineJoin: .miter, miterLimit: 12))
                    .frame(width: 30, height: 18)
                    // The row's spacing, carried here rather than set on the stack: the
                    // stack has a zero-width anchor at the front of it.
                    .padding(.horizontal, 16)
                    .offset(x: gradeSize * 0.04)
                    // A drawing has no baseline, so it is given one — below the middle
                    // of the taller number, which is where the eye expects a mark that
                    // is smaller than both.
                    .alignmentGuide(.lastTextBaseline) { $0[.bottom] + gradeSize * 0.18 }
                    .opacity(goalIn ? 1 : 0)
                    // Put into the row with no transition of its own: the fade is the
                    // one above, and SwiftUI's default insert fading underneath it was
                    // the hitch on the way in.
                    .transition(.identity)
                grade(grade(for: "goalGrade"), tier: dreamTier, shining: true)
                    .scaleEffect(goalIn ? 1 : 0.7)
                    .opacity(goalIn ? 1 : 0)
                    .transition(.identity)
            }
        }
        // The row is as tall as the taller number from the start, whether or not that
        // number is in it yet. Without it the row grew when the goal arrived and the
        // grade already there was re-centred in the new height — so what should have
        // been a step to the left was a step down and to the left.
        .frame(height: gradeSize * 1.24)
    }

    /// The week they promised, under the grades and above the way out.
    ///
    /// The same seven circles the quiz's last question was answered on, with nothing to
    /// tap — shown back rather than summarised, because "3 days a week" is a number and
    /// this is the shape they drew themselves one screen ago. Grey and white, no tint:
    /// everything with a colour on this screen is the grade ladder.
    private var week: some View {
        VStack(spacing: 16) {
            // Caps, and half again the size of the chart's axis labels — which are the
            // only other uppercase on the screen. They name a spoke; this names a
            // section, and at their size it read as a seventh spoke come loose.
            Text("Training Plan")
                .font(.system(size: 15, weight: .semibold))
                .tracking(1.4)
                .textCase(.uppercase)
                .foregroundStyle(Color.paper.opacity(0.5))

            HStack(spacing: Self.dayGap) {
                ForEach(Self.days, id: \.self) { day in
                    let isOn = chosenDays.contains(day)
                    Text(day.prefix(1))
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(isOn ? Color.black : Color.paper.opacity(0.3))
                        .frame(width: Self.dayCell, height: Self.dayCell)
                        .background(isOn ? Color.paper : Color.paper.opacity(0.07),
                                    in: .circle)
                }
            }
        }
    }

    private static let dayGap: CGFloat = 9
    private static let dayCell: CGFloat = 40

    /// The days the quiz offered, in the order it offered them — read off the question
    /// itself rather than written out a second time, so the week drawn here can never
    /// fall out of step with the week that was answered.
    private static var days: [String] {
        QuizView.questions.first { $0.id == "schedule" }?.options ?? []
    }

    /// The ones they ticked. Stored the way every list answer is, comma separated.
    private var chosenDays: Set<String> {
        Set((answers["schedule"] ?? "").components(separatedBy: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty })
    }

    /// Bold, tight, and the system face rather than the rounded one — a grade is a
    /// hard number and the soft face was reading as a toy. Bold rather than heavy: at
    /// this size the heaviest weight closes up the counters and the number reads as a
    /// block before it reads as a grade. The negative tracking is what keeps two
    /// characters at this size looking set rather than spaced.
    ///
    /// The two of them are not drawn the same way, because they are not the same kind of
    /// fact. What you climb now is set smaller and duller — it is the thing being left
    /// behind, and it should look like it. What you're after is the size it is and lit
    /// besides: a band of light crosses it, over and over.
    private func grade(_ text: String, tier: GradeTier,
                       dim: Bool = false, shining: Bool = false) -> some View {
        let label = Text(text)
            .font(.system(size: dim ? gradeSize * 0.7 : gradeSize, weight: .bold))
            .tracking(-2)
        return label
            // Shaded rather than plated: the colour itself at the top, a little of it
            // taken away by the bottom. The chrome ramp that was here first — highlight,
            // shadow, second highlight — read as a sticker, which is what happens when
            // type at this size pretends to be metal.
            // Pearl is the one rank a flat colour can't stand in for, so the fill
            // comes off the tier rather than off a colour — and the flake with it.
            // Dimmed, it drops back to a shaded colour: the number being left behind
            // is not the place to spend a surface.
            .foregroundStyle(dim ? AnyShapeStyle(LinearGradient.metal(tier.color.mix(with: .black, by: 0.45)))
                                 : AnyShapeStyle(tier.fill))
            .flaked(dim ? .bronze : tier)
            .overlay { if shining { sheen(label) } }
            // One soft shadow under it, black rather than coloured, so the number sits
            // above the screen instead of glowing on it. Lighter on the card: that
            // shadow was set to carry the number off a black screen, and the same
            // weight on a grey panel a few inches across reads as smudge under it
            // rather than as height above it.
            .shadow(color: .black.opacity(isReview ? 0.32 : 0.6),
                    radius: isReview ? 9 : 16,
                    y: isReview ? 4 : 8)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
    }

    /// The sweep across the goal grade: a slanted band of light that crosses it and
    /// comes round again. Masked to the glyphs, so what shines is the number rather than
    /// a strip of light passing over the screen behind it.
    ///
    /// Slanted, faint, and soft at both edges — the three things that separate a sheen
    /// from a highlighter. A band with hard sides at full strength doesn't read as light
    /// on a surface, it reads as a white rectangle sliding past.
    ///
    /// Driven off the clock rather than off a repeating animation started on appear:
    /// this number arrives in the middle of two other animations, and a `repeatForever`
    /// kicked off inside that was landing on its end value with nothing in between —
    /// which is a sheen that never crosses.
    private func sheen(_ label: Text) -> some View {
        TimelineView(.animation) { timeline in
            let seconds = timeline.date.timeIntervalSinceReferenceDate
            let travel = Self.sheenTravel(at: seconds)
            GeometryReader { geometry in
                let size = geometry.size
                LinearGradient(stops: [.init(color: .clear, location: 0),
                                       .init(color: Color.paper.opacity(0.03), location: 0.3),
                                       .init(color: Color.paper.opacity(0.22), location: 0.5),
                                       .init(color: Color.paper.opacity(0.03), location: 0.7),
                                       .init(color: .clear, location: 1)],
                               startPoint: .leading, endPoint: .trailing)
                    // Wider than the number, not narrower: a band you can see the ends
                    // of is a bar sliding past, however soft its edges are. At close to
                    // twice the width there are no ends to see — what crosses the glyphs
                    // is the bright middle of the gradient and nothing else. Taller than
                    // the number too, and turned off the vertical, so the light meets it
                    // at an angle and still covers it at both ends of the turn.
                    .frame(width: size.width * 1.9, height: size.height * 2.6)
                    .rotationEffect(.degrees(20))
                    .offset(x: travel * size.width)
                    .frame(width: size.width, height: size.height)
                    .blendMode(.plusLighter)
            }
        }
        .mask(label)
        .allowsHitTesting(false)
    }

    /// The breath the goal shape's glow is on, as a number between nothing and full.
    /// A cosine rather than a sawtooth, so it swells and settles instead of snapping
    /// back to dark at the end of every count.
    private static func pulse(at date: Date) -> Double {
        let phase = date.timeIntervalSinceReferenceDate
            .truncatingRemainder(dividingBy: pulseCycle) / pulseCycle
        return 0.5 - cos(phase * 2 * .pi) / 2
    }

    /// How long that breath takes. Slow — a pulse you can count is a heartbeat, and a
    /// pulse you can't is a flicker.
    private static let pulseCycle: Double = 2.2

    /// Where the sheen is, as a share of the number's width either side of it.
    ///
    /// Not a constant speed. A stripe crossing at one rate is a stripe; light glancing
    /// off something is slowest at the edges of the turn and quickest through the middle
    /// of it, which is what the quintic ease here does — it is at its fastest exactly
    /// where it is over the glyphs. And the sweep is only the first part of the count:
    /// the rest of it is spent parked off the far side, so what you see is a thing that
    /// goes past rather than a thing that is always going past.
    private static func sheenTravel(at seconds: Double) -> Double {
        let phase = seconds.truncatingRemainder(dividingBy: sheenCycle) / sheenCycle
        guard phase < sheenCrossing else { return sheenReach }
        let step = phase / sheenCrossing
        let eased = step * step * step * (step * (step * 6 - 15) + 10)
        return (eased * 2 - 1) * sheenReach
    }

    /// How long the whole count takes, sweep and wait together.
    private static let sheenCycle: Double = 1.6

    /// How much of that count the sweep itself gets. The rest is the wait.
    private static let sheenCrossing: Double = 0.58

    /// How far past the number each end of the sweep sits, as a share of its width —
    /// far enough that the bright middle of the band is clear of the glyphs before it
    /// stops, which takes more room now the band itself is wider than they are.
    private static let sheenReach: Double = 1.5

    /// One size for both grades, picked off the longer of the two and picked before
    /// either is on screen — so a V5 next to a V11 is set at the V11's size rather than
    /// scaled down to fit when the V11 turns up, and nothing on the line changes size
    /// once it is up. "V11" is half again as wide as "V5"; letting each find its own
    /// size was what made the pair look like two different fonts.
    ///
    /// Smaller on the card than on the wall. There the number is alone on a screen and
    /// is the size it is so it can be read across a room; on a card a few inches wide it
    /// is one of three things, and at wall size it was shouldering the chart off the
    /// panel.
    private var gradeSize: CGFloat {
        let long = max(grade(for: "grade").count, grade(for: "goalGrade").count) > 2
        if isReview { return long ? 62 : 86 }
        // Full size on the wall, whatever the grades are.
        //
        // This used to shrink by a third the moment either grade ran to three
        // characters, and that was right when the two of them shared a line: "V7 → V10"
        // at full size does not fit across a phone, and the pair had to be set to
        // whichever half was wider or the two numbers looked like two typefaces.
        //
        // There is no pair now. One number is on screen at a time and "V17" alone is
        // comfortably inside the margins at 116, so the rule was doing nothing but
        // punishing anybody whose goal happened to reach double figures — a smaller
        // number for a bigger ambition, which is precisely backwards on the one screen
        // where the number is the entire point.
        return 116
    }

    /// How much room outside the rings the axis labels need — two lines of text either
    /// side of the widest spoke, and enough of it that the widest word on the chart
    /// clears the outermost ring rather than sitting on it.
    private static let labelRoom: CGFloat = 62

    /// The ladder itself: five hexagons, the outermost one brighter because it is the
    /// end of the scale rather than another rung.
    private func rings(radius: CGFloat) -> some View {
        ZStack {
            ForEach(1...Self.bands.count, id: \.self) { ring in
                let outermost = ring == Self.bands.count
                Hexagon(fraction: Double(ring) / Double(Self.bands.count))
                    .stroke(Color.paper.opacity(outermost ? 0.22 : 0.11),
                            lineWidth: outermost ? 1.5 : 1)
                    .frame(width: radius * 2, height: radius * 2)
            }
            // The spokes, drawn faintly enough to guide the eye to a label without
            // turning the middle of the chart into a star.
            Spokes()
                .stroke(Color.paper.opacity(0.07), lineWidth: 1)
                .frame(width: radius * 2, height: radius * 2)
        }
        .opacity(chartIn ? 1 : 0)
        .animation(.easeInOut(duration: 0.4), value: chartIn)
    }

    /// The profile's colour is the tier its grade sits in — so the shape a V4 climber
    /// is shown is blue and the one a V10 climber is shown is red, and the colour is
    /// already telling them where they are before a single label is read.
    private var tint: Color { tier.color }

    /// The rank itself, for anything that wants the surface rather than the colour.
    private var tier: GradeTier { GradeTier.of(number(for: "grade")) }

    /// The same rank colour, off the answers on file rather than off an instance — so
    /// anything drawing around the profile can be lit in it without building the view.
    static var rankTint: Color { rankTier.color }

    /// The tier the saved grade sits in, for anything outside this view that wants
    /// to be made of the same thing the grade is.
    static var rankTier: GradeTier {
        let measure = BodyMeasure.grade
        let answer = Onboarding.shared.answers["grade"] ?? measure.answer(metric: measure.start)
        return GradeTier.of(measure.value(from: answer))
    }

    /// The dream's, likewise — which is what makes the goal grade's own tier the thing
    /// the second shape is drawn in rather than one aspirational purple for everybody.
    private var dreamTint: Color { dreamTier.color }

    /// The dream's rank, likewise.
    private var dreamTier: GradeTier { GradeTier.of(number(for: "goalGrade")) }

    /// A ladder answer as the number it is. The quiz writes both grades as "V6".
    private func number(for key: String) -> Double {
        let measure: BodyMeasure = key == "goalGrade" ? .goalGrade : .grade
        return measure.value(from: grade(for: key))
    }


    /// The profile. It arrives as a small hexagon and is then pushed out one corner at
    /// a time — which is why the corners are animated separately rather than the whole
    /// path being scaled up: a shape that grows uniformly says nothing about the six
    /// things it is made of, and this screen's whole job is that it is made of six
    /// things.
    private func shape(radius: CGFloat, reaches: [Double], tint: Color,
                       glow: Double = 0) -> some View {
        Radar(reaches: AnimatableVector(reaches))
            .fill(LinearGradient(colors: [tint.opacity(0.42), tint.opacity(0.16)],
                                 startPoint: .top, endPoint: .bottom))
            .overlay {
                ZStack {
                    if glow > 0 {
                        // The glow: the same line again, laid down thicker, blurred, and
                        // kept faint — a shadow in the shape's own colour rather than a
                        // second edge. It is under the real line and nothing else, so
                        // what rises and falls is the light off the outline and not the
                        // whole chart swelling.
                        Radar(reaches: AnimatableVector(reaches))
                            .stroke(tint, style: StrokeStyle(lineWidth: 6, lineJoin: .round))
                            .blur(radius: 7 + 4 * glow)
                            .opacity(0.3 + 0.3 * glow)
                    }
                    Radar(reaches: AnimatableVector(reaches))
                        .stroke(tint, style: StrokeStyle(lineWidth: 2, lineJoin: .round))
                }
            }
            .frame(width: radius * 2, height: radius * 2)
            .opacity(chartIn ? 1 : 0)
            .animation(.easeInOut(duration: 0.4), value: chartIn)
    }

    /// The name of each pillar and the grade its spoke reaches, sat outside the rings on
    /// its own axis. Aligned by which side of the chart it is on, so nothing leans in
    /// over the shape.
    private func labels(radius: CGFloat, center: CGPoint) -> some View {
        ForEach(Array(Self.pillars.enumerated()), id: \.offset) { index, pillar in
            let angle = Self.angle(index)
            let out = radius + 30
            // Pushed further out sideways than up and down. A label is centred on its
            // point and is much wider than it is tall, so on the four corner axes the
            // inner half of a long word — the back end of TECHNIQUE — was landing on the
            // ring while the two upright labels had room to spare. The extra only
            // applies where there is width to clear: it goes with the cosine, which is
            // nothing at the top and bottom of the chart and most at the corners.
            let point = CGPoint(x: center.x + CGFloat(cos(angle)) * (out + 22),
                                y: center.y + CGFloat(sin(angle)) * out)
            VStack(spacing: 2) {
                Text(pillar.name.uppercased())
                    .font(.system(size: 10, weight: .semibold))
                    .tracking(0.8)
                    .foregroundStyle(Color.paper.opacity(0.5))
                Text(band(at: index))
                    .font(.system(size: 15, weight: .bold))
            }
            .fixedSize()
            .position(point)
            // Each name comes up with its own corner rather than on a stagger of its
            // own, so the two are one event however the cadence below is retimed.
            .opacity(landed[index] ? 1 : 0)
            .animation(.easeOut(duration: 0.25), value: landed[index])
        }
    }

    /// What the quiz was told, printed back under the chart — small, in a grid, and
    /// only the answers the shape is actually built out of.
    ///
    /// It was a list of every question at full size first, and that was a page of its
    /// own under a screen that is meant to be one glance. A receipt is worth having and
    /// it is worth nothing at the size of the thing it is a receipt for: this is the
    /// numbers, three to a row, close enough to the chart to be read with it.
    private var info: some View {
        // Two columns read down rather than across: the body's three numbers on the
        // left, the three that were measured on the right, so what you are sits beside
        // what you can do instead of interleaved with it.
        let half = (stats.count + 1) / 2
        return VStack(alignment: .leading, spacing: 14) {
            // What the card is, said once and quietly — without it the block reads as
            // six loose numbers under a chart rather than as the thing they were all
            // given for.
            HStack(spacing: 6) {
                Image(systemName: "person.fill")
                    .font(.system(size: 11))
                Text("Profile")
                    .font(.footnote.weight(.semibold))
            }
            .foregroundStyle(Color.paper.opacity(0.4))

            HStack(alignment: .top, spacing: 16) {
                column(Array(stats.prefix(half)))
                column(Array(stats.dropFirst(half)))
            }
        }
        // No panel of its own. On the card these sit on glass, and a grey box inside
        // a glass one is a second card where there is only one thing — the glass is
        // already the edge, so drawing another inside it just makes the page busier.
        .padding(.horizontal, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func column(_ stats: [Stat]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(stats, id: \.label) { stat in
                // One line, not two: the label greyed and the number after it, the way
                // it would be said out loud. Set as one string rather than a label
                // stacked over a value — a caption in small capitals over every number
                // was more type than the numbers themselves.
                // One size down the whole card, and barely any room left for shrinking:
                // the longest answer here is "One arm, easily", and a line that scaled
                // itself to fit was setting half the card in a different size from the
                // other half.
                (Text("\(stat.label): ").foregroundStyle(Color.paper.opacity(0.4))
                    + Text(stat.value).fontWeight(.semibold))
                    .font(.footnote)
                    .lineLimit(1)
                    .minimumScaleFactor(0.9)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// One cell of the receipt.
    private struct Stat {
        let label: String
        let value: String
        /// White for everything except a grade, which is already coloured by the tier
        /// it lands in everywhere else in the app.
        var tint: Color = .white
    }

    /// The answers the chart is built out of, and nothing else — the body's three
    /// numbers and the three that were measured. The grades are already up in full size,
    /// the screens of opinion feed nothing here, and how long somebody has climbed and
    /// how often are facts about their week rather than about the shape. A question that was skipped — the
    /// added-weight one, for anybody who can't do a pull-up — leaves no cell behind
    /// rather than a cell saying nothing.
    private var stats: [Stat] {
        var rows: [Stat] = []

        // Read back in the units the ruler was showing rather than the metric they were
        // recorded in: what somebody set in feet should come back in feet.
        func ruler(_ key: String, _ label: String, _ measure: BodyMeasure) {
            guard let saved = answers[key] else { return }
            let scale = measure.scale
            let shown = scale.text(scale.fromMetric(measure.value(from: saved)))
            rows.append(Stat(label: label,
                             value: scale.unit.isEmpty ? shown : "\(shown) \(scale.unit)"))
        }

        ruler("height", "Height", .height)
        ruler("apeIndex", "Ape index", .apeIndex)
        // Weight and the hang are off the card. Weight drifts, and is the one number
        // nobody wants on a thing they hand to a friend; the hang is a sentence, and
        // a sentence in a row of numbers is the widest cell by half.
        //
        // The two pull-up answers are one stat: how many, and what was on top of
        // bodyweight for the hardest one — "12 · +20 kg". Two cells for one exercise
        // was the card saying the same thing twice.
        if let count = answers["pullUps"] {
            let pulls = BodyMeasure.pullUps.scale
            var value = pulls.text(pulls.fromMetric(BodyMeasure.pullUps.value(from: count)))
            if let added = answers["pullUpMax"] {
                let scale = BodyMeasure.pullUpMax.scale
                let extra = scale.fromMetric(BodyMeasure.pullUpMax.value(from: added))
                if extra > 0 {
                    value += " · +\(scale.text(extra)) \(scale.unit)"
                }
            }
            rows.append(Stat(label: "Pull-ups", value: value))
        }
        return rows
    }


    // MARK: - Scoring

    /// Where the quiz's grade answer sits on the ladder, as a ring number. This is the
    /// mean the six spokes have to come out at, not a starting point they each sit near.
    /// Unanswered reads as the middle rung rather than as nothing: a chart drawn at zero
    /// is not a profile.
    ///
    /// It lands between rings as readily as on one. V6 and V8 sit in the same band and
    /// are not the same climber — flooring the whole chart at the same ring for both was
    /// throwing away the most precise answer the quiz gets. Each ring is pinned at the
    /// middle grade of its band — V1, V4, V7, V10, V13 — and anything between two of
    /// them is read straight across, the same way a measured spoke is.
    private var base: Double {
        guard let answer = answers["grade"] else { return 3 }
        return Self.ring(BodyMeasure.grade.value(from: answer),
                         through: [(1, 1), (4, 2), (7, 3), (10, 4), (13, 5)])
    }

    /// What the quiz was told, printed back: the grade itself, exact, however wide the
    /// band its spoke lands in. The two ladder answers are already written as "V6" —
    /// there is nothing to convert, and converting is how a fact becomes an estimate.
    private func grade(for key: String) -> String {
        key == "goalGrade" ? goalGrade : projectGrade
    }

    /// The grade they said they are on.
    private var projectGrade: String {
        answers["grade"] ?? BodyMeasure.grade.answer(metric: BodyMeasure.grade.start)
    }

    /// The grade they said they are after — never at or under the one they are on.
    ///
    /// The quiz stopped offering those rungs, so nothing written today can land here;
    /// what can is an answer given before the ladder had a floor, and it would be read
    /// out as "V7 → V5" in the largest type anywhere in the app. So the reading is
    /// guarded as well as the writing.
    private var goalGrade: String {
        let measure = BodyMeasure.goalGrade
        let saved = answers["goalGrade"] ?? measure.answer(metric: measure.start)
        let now = BodyMeasure.grade.value(from: projectGrade)
        guard measure.value(from: saved) <= now else { return saved }
        return measure.answer(metric: min(now + 1, measure.scale.range.upperBound))
    }

    /// The ring the goal grade sits on — the whole dream shape, since every corner of it
    /// is the same. A goal that isn't past what you already climb is drawn at what you
    /// climb rather than inside it: the second chart is never smaller than the first.
    private var dreamBase: Double {
        let goal = Self.ring(BodyMeasure.goalGrade.value(from: grade(for: "goalGrade")),
                             through: [(1, 1), (4, 2), (7, 3), (10, 4), (13, 5)])
        return min(Double(Self.bands.count), max(base, goal))
    }

    /// The leading number off an answer the quiz wrote as "12 reps" or "+20 kg".
    private func number(_ key: String) -> Double? {
        guard let answer = answers[key] else { return nil }
        let digits = answer.prefix { $0.isNumber || $0 == "-" || $0 == "+" }
        return Double(digits)
    }

    /// What they weigh, which both weighted answers are read against. A quiz that
    /// somehow skipped the question falls back to the ruler's own starting point rather
    /// than dividing by nothing.
    private var bodyWeight: Double {
        let weight = number("weight") ?? 0
        return weight > 20 ? weight : BodyMeasure.weight.start
    }

    // MARK: The measured spokes

    /// Reps against the ladder. Rung by rung: a couple is where everyone starts, five is
    /// the first real set, and past twenty the number stops discriminating — which is
    /// exactly why the same movement is asked about twice, once for reps and once for
    /// load.
    private var enduranceRing: Double? {
        guard let reps = number("pullUps") else { return nil }
        return Self.ring(reps, through: [(0, 1), (5, 2), (11, 3), (17, 4), (25, 5)])
    }

    /// Load, as a share of what they weigh — which is the only way the number means
    /// anything, and the reason the weight screen is now load-bearing. Nobody who can't
    /// do a single rep is asked the question at all, so that case takes the bottom rung
    /// straight from the reps answer.
    private var strengthRing: Double? {
        guard let reps = number("pullUps") else { return nil }
        guard reps >= 1 else { return 1 }
        guard let added = number("pullUpMax") else { return nil }
        let share = added / bodyWeight * 100
        return Self.ring(share, through: [(0, 2), (10, 3), (25, 4), (50, 5)])
    }

    /// A measurement laid on the ring ladder, read straight between the anchors rather
    /// than bucketed into them: twelve reps and fourteen are not the same answer, and a
    /// chart that draws them identically is throwing away the only hard numbers it has.
    private static func ring(_ value: Double, through anchors: [(Double, Double)]) -> Double {
        if let first = anchors.first, value <= first.0 { return first.1 }
        for (low, high) in zip(anchors, anchors.dropFirst()) where value <= high.0 {
            let across = (value - low.0) / (high.0 - low.0)
            return low.1 + across * (high.1 - low.1)
        }
        return anchors.last?.1 ?? 1
    }

    /// The edge. Read by where the answer sits in the quiz's own list rather than by
    /// its words, because that list was written as the rings in order — five rungs, five
    /// rings, and a ladder that never has to be converted into anything.
    private var fingersRing: Double? {
        guard let answer = answers["hang"],
              let rungs = QuizView.questions.first(where: { $0.id == "hang" })?.options,
              let rung = rungs.firstIndex(of: answer) else { return nil }
        return Double(rung + 1)
    }

    /// Fast force, out of the same two pull-up answers Strength and Endurance come
    /// from — read for their *balance* rather than their size. A big single with few
    /// reps behind it is the shape of a powerful climber; twenty reps and nothing added
    /// is the shape of an enduring one, and they deserve different spokes even though
    /// there is only one movement being asked about.
    ///
    /// A proxy, and not a good one — nothing here has watched anybody jump. Still better
    /// than what it replaced, which was a tick box.
    private var powerRing: Double? {
        guard let load = strengthRing, let reps = enduranceRing else { return nil }
        return load + (load - reps) * Self.bias
    }

    /// Your head sits at your limit grade, and time never pushes it past that. Years on
    /// the wall don't make anyone's nerve V12 — if it were, they'd be on V12 — so this
    /// axis only ever reads down.
    ///
    /// What it reads down for is a mismatch: each answer carries the grade it plausibly
    /// gets you to, and somebody climbing well past it has gone up faster than the
    /// tactics and the head have had time to follow. A V7 in their first month is
    /// climbing on athleticism, and this is the one spoke that can say so. The `reach`
    /// cap keeps that a push rather than a shove — the drop is never more than a band
    /// and a quarter however far apart the two answers are.
    private var mindRing: Double? {
        let ceilings = ["Just started": 1.0, "Under a year": 2.0,
                        "1–3 years": 3.0, "3+ years": Double(Self.bands.count)]
        guard let answer = answers["experience"], let ceiling = ceilings[answer] else { return nil }
        return min(base, ceiling)
    }

    /// Which spokes are measurements rather than inferences, each held within `reach`
    /// of the grade. Four of the six now; Power is the one with no honest question
    /// behind it, and Technique the one whose question hasn't been asked yet.
    private func measured(_ pillar: Pillar) -> Double? {
        let raw: Double? = switch pillar.name {
        case "Fingers": fingersRing
        case "Strength": strengthRing
        case "Power": powerRing
        case "Endurance": enduranceRing
        case "Mind": mindRing
        default: nil
        }
        return raw.map { max(base - Self.reach, min(base + Self.reach, $0)) }
    }

    // MARK: The shape

    /// All six spokes, in rings.
    ///
    /// A measured spoke says what it measures. Anything unmeasured sits at your grade,
    /// full stop — no opinion moves it. What was ticked on the strengths and weaknesses
    /// screens deliberately does nothing here: a chart built out of numbers and a chart
    /// built out of self-assessment are two different products, and mixing them gets you
    /// the credibility of the second one.
    ///
    /// Nothing is conserved and nothing trades off. A spoke reaching past the rest isn't
    /// taken out of another one; it's headroom, and headroom is what this chart is for.
    private var spokes: [Double] {
        Self.pillars.map { pillar in
            max(Self.floor, min(Double(Self.bands.count), measured(pillar) ?? base))
        }
    }

    /// The grade a spoke reaches, for the label under its name.
    private func band(at index: Int) -> String { label(spokes[index]) }

    private func label(_ ring: Double) -> String {
        let rung = Int(ring.rounded()) - 1
        return Self.bands[max(0, min(Self.bands.count - 1, rung))]
    }

    // MARK: - Geometry

    /// Where the *n*th spoke points. Straight up for the first, then clockwise — a
    /// pointed top rather than a flat one, so the chart has a spoke where the eye lands.
    static func angle(_ index: Int) -> Double {
        -.pi / 2 + 2 * .pi * Double(index) / Double(pillars.count)
    }

    // MARK: - The reveal

    /// Where a corner sits before it is pushed out — the small green hexagon the shape
    /// grows from. `floor` rather than nothing, because a polygon with corners at the
    /// centre is a path with no area, and the first two would draw as a sliver rather
    /// than as a shape being built.
    private static var seed: Double { floor / Double(bands.count) }

    /// The dot the dream opens out of: far enough off zero to be drawn, small enough
    /// that what is drawn is a point rather than a shape.
    private static let dot = 0.018

    /// The wait between one corner landing and the next. Even, and far enough apart
    /// that no two are ever on screen at once — six corners is six things being said,
    /// and the screen is only worth having if each of them is read. Only just far
    /// enough, though: the gap that makes them countable is a good deal shorter than it
    /// sounds like, and everything past it is the reveal idling.
    private static let cadence: Double = 0.34

    /// Rings first, then the corners one at a time, each with a tap under the finger.
    @Sendable
    /// The end of `run`'s first beat, arrived at without walking through it — except
    /// for the shape itself, which still opens.
    ///
    /// The rings, the spokes and the labels are furniture: they say what the chart is,
    /// and animating furniture in is a loading screen wearing a costume. The coloured
    /// shape is the only thing on here that is *about* the person reading it, so it is
    /// the only thing worth watching arrive — out of the middle in one movement rather
    /// than a corner at a time, because on a second reading the drama is not in the
    /// order the six were measured.
    private func settle() async {
        chartIn = true
        landed = Array(repeating: true, count: Self.pillars.count)
        stage = 1
        infoIn = true
        gradeIn = true
        finished = true
        guard reaches.isEmpty || reaches.allSatisfy({ $0 <= Self.dot }) else { return }
        // A point, not a small hexagon. `seed` is sized so that a shape being built a
        // corner at a time has area to build from — which is the wall's reveal, not
        // this one. Here nothing is built: the whole shape opens at once, so what it
        // opens *from* wants to be as close to nothing as can still be drawn. At seed
        // the card arrives with a little green hexagon sitting in the middle of it,
        // which reads as the answer already being on screen and then changing its mind.
        reaches = Array(repeating: Self.dot, count: Self.pillars.count)
        // Held until the card has landed. The shape used to open a frame after the card
        // was inserted, which put the two movements on screen at once — the card still
        // rising while the chart grew out of it — and neither one read as itself: a
        // shape that expands on a surface that is also travelling is just more motion.
        // Waiting the card's own arrival out makes the chart something the card does
        // once it is still, rather than something it does on the way in.
        //
        // A beat past the landing rather than exactly on it. Timed to the frame, the
        // shape starts while the last of the ease-out is still being read, and it comes
        // off as the two having been meant to overlap and missed.
        try? await Task.sleep(for: .seconds(ProfileCard.arrival + 0.08))
        guard !Task.isCancelled else { return }
        withAnimation(.spring(response: 0.55, dampingFraction: 0.72)) {
            reaches = spokes.map { $0 / Double(Self.bands.count) }
        }
    }

    private func run() async {
        reaches = Array(repeating: Self.seed, count: Self.pillars.count)
        let tap = UIImpactFeedbackGenerator(style: .rigid)
        tap.prepare()

        withAnimation { chartIn = true }
        try? await Task.sleep(for: .milliseconds(420))
        if Task.isCancelled { return }

        let values = spokes.map { $0 / Double(Self.bands.count) }
        for index in Self.pillars.indices {
            withAnimation(.spring(response: 0.42, dampingFraction: 0.62)) {
                reaches[index] = values[index]
                landed[index] = true
            }
            tap.impactOccurred()
            tap.prepare()
            guard index < Self.pillars.count - 1 else { break }
            try? await Task.sleep(for: .seconds(Self.cadence))
            if Task.isCancelled { return }
        }

        try? await Task.sleep(for: .milliseconds(240))
        if Task.isCancelled { return }
        // Up by half the height of what is about to appear under it — the chart stays
        // full size, and the pair ends up centred where the chart alone just was.
        withAnimation(.spring(response: 0.6, dampingFraction: 0.86)) { stage = 1 }

        if Self.showsInfo {
            try? await Task.sleep(for: .milliseconds(280))
            if Task.isCancelled { return }
            withAnimation(.spring(response: 0.5, dampingFraction: 0.8)) { infoIn = true }
        }

        try? await Task.sleep(for: .milliseconds(220))
        if Task.isCancelled { return }
        withAnimation(.spring(response: 0.46, dampingFraction: 0.66)) { gradeIn = true }
        tap.impactOccurred()

        // Long enough to read what you climb, and no longer.
        try? await Task.sleep(for: .milliseconds(420))
        if Task.isCancelled { return }

        // Where the six of them are sitting, so letting go of the hold has somewhere
        // to put them back to.
        resting = reaches

        // The block gives up the middle of the screen, and the plan and the pledge come
        // up under it. Nothing else happens on its own from here. The screen used to
        // finish itself — it shuddered, the goal arrived beside the grade, and the
        // person watching had nothing to do but agree with it. Everything past this
        // point is now theirs: the goal is not shown to them, it is taken.
        withAnimation(.spring(response: 0.62, dampingFraction: 0.9)) { stage = 2 }
        try? await Task.sleep(for: .milliseconds(160))
        if Task.isCancelled { return }
        finished = true
    }
}

/// A list of numbers SwiftUI can interpolate, so a `Shape` can animate every corner at
/// once and each on its own timing. Without it a shape animates as one path, and the
/// corners could only ever grow together.
struct AnimatableVector: VectorArithmetic {
    var values: [Double]

    init(_ values: [Double]) { self.values = values }

    static var zero: AnimatableVector { AnimatableVector([]) }

    /// Paired up to the longer of the two, with the shorter read as zeros — the arrays
    /// are always the same length in practice, and padding is cheaper than trusting it.
    private static func zip(_ left: AnimatableVector, _ right: AnimatableVector,
                            _ combine: (Double, Double) -> Double) -> AnimatableVector {
        let count = max(left.values.count, right.values.count)
        return AnimatableVector((0..<count).map { index in
            combine(index < left.values.count ? left.values[index] : 0,
                    index < right.values.count ? right.values[index] : 0)
        })
    }

    static func + (left: AnimatableVector, right: AnimatableVector) -> AnimatableVector {
        zip(left, right, +)
    }

    static func - (left: AnimatableVector, right: AnimatableVector) -> AnimatableVector {
        zip(left, right, -)
    }

    mutating func scale(by rhs: Double) {
        values = values.map { $0 * rhs }
    }

    var magnitudeSquared: Double {
        values.reduce(0) { $0 + $1 * $1 }
    }
}

// MARK: - Shapes

/// One ring of the ladder, at `fraction` of the way out.
/// The arrow between the two grades: three straight strokes, butt-cut at every end and
/// mitred at the point. Nothing here is a curve, which is the whole reason it exists —
/// the drawn arrows in the system face are rounded off at the tip and the tails, and at
/// this size, beside type that is cut flat, that reads as soft rather than as neutral.
private struct SharpArrow: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let mid = rect.midY
        // The head is as deep as it is tall, so the two barbs meet the shaft at right
        // angles to each other — the plainest arrowhead there is, and the one that keeps
        // its point once the stroke is mitred.
        let head = rect.height / 2
        path.move(to: CGPoint(x: rect.minX, y: mid))
        path.addLine(to: CGPoint(x: rect.maxX, y: mid))
        path.move(to: CGPoint(x: rect.maxX - head, y: mid - head))
        path.addLine(to: CGPoint(x: rect.maxX, y: mid))
        path.addLine(to: CGPoint(x: rect.maxX - head, y: mid + head))
        return path
    }
}

private struct Hexagon: Shape {
    var fraction: Double

    func path(in rect: CGRect) -> Path {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let radius = min(rect.width, rect.height) / 2 * fraction
        var path = Path()
        for index in ProfileView.pillars.indices {
            let angle = ProfileView.angle(index)
            let point = CGPoint(x: center.x + CGFloat(cos(angle)) * radius,
                                y: center.y + CGFloat(sin(angle)) * radius)
            index == 0 ? path.move(to: point) : path.addLine(to: point)
        }
        path.closeSubpath()
        return path
    }
}

/// The lines from the middle out to each corner.
private struct Spokes: Shape {
    func path(in rect: CGRect) -> Path {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let radius = min(rect.width, rect.height) / 2
        var path = Path()
        for index in ProfileView.pillars.indices {
            let angle = ProfileView.angle(index)
            path.move(to: center)
            path.addLine(to: CGPoint(x: center.x + CGFloat(cos(angle)) * radius,
                                     y: center.y + CGFloat(sin(angle)) * radius))
        }
        return path
    }
}

/// The profile itself: one corner per pillar, each at its own distance out — and each
/// animating independently, which is what `AnimatableVector` is here for.
private struct Radar: Shape {
    var reaches: AnimatableVector

    var animatableData: AnimatableVector {
        get { reaches }
        set { reaches = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let radius = min(rect.width, rect.height) / 2
        var path = Path()
        for (index, value) in reaches.values.enumerated() {
            let angle = ProfileView.angle(index)
            let reach = radius * CGFloat(value)
            let point = CGPoint(x: center.x + CGFloat(cos(angle)) * reach,
                                y: center.y + CGFloat(sin(angle)) * reach)
            index == 0 ? path.move(to: point) : path.addLine(to: point)
        }
        path.closeSubpath()
        return path
    }
}
