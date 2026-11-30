import Foundation

/// The check-in a session opens with: five things you can answer honestly in ten
/// seconds, averaged into one number that says what kind of day today should be.
///
/// Readiness is not training load, and the two are asked at opposite ends of a
/// session. Load is what a session *cost* — the validated form of it is session RPE
/// multiplied by how long the session ran — and none of that can be known until the
/// session is over. Readiness is what you brought *to* it, and it is asked before
/// anything has happened. This is the second one.
///
/// Four of the five are the Hooper Index's, unchanged. Hooper asks sleep, stress,
/// fatigue and muscle soreness, sums them unweighted, and has been the standard
/// wellness questionnaire in sport for thirty years — it tracks match-fatigue recovery
/// more sensitively than heart rate variability does. Fingers is the addition: a tendon
/// is the injury climbing actually hands out, it is not muscle soreness, and nothing
/// else here would catch it.
enum CheckIn {
    /// One question. `options` run best answer first, every question, so the colour
    /// down the list is always blue at the top and red at the bottom — the shape of a
    /// question is then something you know before you have read it. `quality` runs
    /// index-for-index beside them: 1 is the best answer there is, 0
    /// the worst. None of these numbers are measurements — they are a curve someone
    /// chose — but it is the same curve every time, which is the whole of what a score
    /// like this is for: today against your own last month, not against anyone.
    ///
    /// Five options, and the same five everywhere: none, low, medium, high, severe.
    /// Sleep keeps hours because hours are the one thing on this card you actually
    /// know, but it is the same five steps underneath.
    ///
    /// Every question asks how much of a bad thing you have, which is Hooper's own
    /// design and not a stylistic choice: all four of its items run 1 "very very low
    /// or good" to 7 "very very high or bad". This asked for energy instead of fatigue
    /// for a while, and one item pointing the other way is what made "None" an answer
    /// that read as terrible on a question where it is the best one there is.
    ///
    /// It briefly asked in each question's own words — fine, mild, achy, sore, sharp —
    /// and the trouble with that is that nobody can tell achy from sore. A scale you
    /// cannot answer honestly is worse than a coarse one, because it gets answered
    /// anyway and the noise goes into the score looking like signal. One vocabulary
    /// across all five means the answer is a level rather than a word to be read
    /// differently per question.
    ///
    /// Five steps rather than Hooper's seven, and rather than the four this had for an
    /// afternoon. Seven is the 1995 paper's convention and not a psychometric finding —
    /// four-, five- and seven-point forms come out with much the same reliability, and
    /// the five-point form is the one people complete most readily and skip least. What
    /// the step count buys is resolution, `(options - 1) x questions + 1` distinct
    /// scores: five questions of five is 21 of them, against 13 for four of four. That
    /// is the whole argument for the extra step — a score that cannot move cannot show
    /// you a trend, and a trend is the only thing a number like this is for.
    struct Field {
        /// What the answer is filed under afterwards — one word, for the summary.
        let title: String
        /// The symbol that word travels with, so the five rows can be told apart at a
        /// glance rather than read one at a time.
        let icon: String
        /// What the question actually asks, for the screen it gets to itself.
        let prompt: String
        let options: [String]
        let quality: [Double]

        /// How good one answer to this question was, 0–1, or nothing if it was never
        /// given. What the row it lands on is coloured by: the five steps land one to
        /// a colour, worst to best, red through green and then blue for the top.
        func score(for option: Int) -> Double? {
            quality.indices.contains(option) ? quality[option] : nil
        }
    }

    /// The questions, in the order they are asked and in the order their answers are
    /// stored. Positional: appending is safe, and anything else needs a migration
    /// alongside it — see `migrating`.
    static let fields: [Field] = [
        Field(title: "Sleep",
              icon: "moon.fill",
              prompt: "How long did you sleep?",
              // The ends are where the evidence is: under six is the night that shows
              // up as injury risk, and past eight is the extension the sleep studies
              // measured their gains against. The three in between are just the walk
              // from one to the other.
              options: [">8h", "8h", "7h", "6h", "<6h"],
              quality: [1.00, 0.75, 0.50, 0.25, 0]),
        Field(title: "Fatigue",
              // A battery running down: fatigue is how much is left in the tank.
              icon: "battery.25percent",
              prompt: "How fatigued are you?",
              options: ["None", "Low", "Medium", "High", "Severe"],
              quality: [1.00, 0.75, 0.50, 0.25, 0]),
        Field(title: "Stress",
              icon: "cloud.fill",
              prompt: "How stressed are you?",
              options: ["None", "Low", "Medium", "High", "Severe"],
              quality: [1.00, 0.75, 0.50, 0.25, 0]),
        Field(title: "Sore",
              // SF Symbols has no flexed arm; a stretch is muscles being looked after.
              icon: "figure.cooldown",
              prompt: "How sore are you?",
              options: ["None", "Low", "Medium", "High", "Severe"],
              quality: [1.00, 0.75, 0.50, 0.25, 0]),
        Field(title: "Fingers",
              icon: "hand.raised.fill",
              prompt: "How much finger pain?",
              options: ["None", "Low", "Medium", "High", "Severe"],
              quality: [1.00, 0.75, 0.50, 0.25, 0]),
    ]

    /// Where the two questions that can overrule the score sit in `fields`.
    static let soreness = 3
    static let fingers = 4

    /// What an unanswered question is stored as.
    static let unanswered = -1

    // MARK: - Migration

    /// A stored answer set, read under the current questions.
    ///
    /// Nothing is carried across from the shapes this had before — the questions, the
    /// option counts and the direction of one of them all changed, and there is no
    /// honest way to read an old answer under the new questions. What is left is the
    /// defensive part: a set of the wrong length is padded or cut to fit, and an index
    /// past the end of its question comes back unanswered rather than crashing on it.
    static func migrating(_ stored: [Int]) -> [Int] {
        var answers = stored.prefix(fields.count).map { $0 }
        while answers.count < fields.count { answers.append(unanswered) }
        return zip(answers, fields).map { answer, field in
            field.options.indices.contains(answer) ? answer : unanswered
        }
    }

    // MARK: - Scoring

    /// The score, 0–100 — or nothing at all until every question has an answer. A
    /// partial score would move as the remaining questions were answered, and a
    /// number that climbs while you fill a form in teaches you to game the form.
    ///
    /// A plain average, deliberately. The weighted version this replaces was inventing
    /// its own coefficients, and the literature is clear that weighting a wellness
    /// questionnaire does not make it more sensitive than summing it — Hooper has been
    /// an unweighted sum since 1995. What the weights were really trying to say was
    /// that fingers and soreness matter more, and that belongs in `verdict` as a rule
    /// that can cap the day outright, not smeared into a mean where a good night's
    /// sleep can average it away.
    static func readiness(_ answers: [Int]) -> Int? {
        guard answers.count == fields.count else { return nil }
        var total = 0.0
        for (field, answer) in zip(fields, answers) {
            guard field.quality.indices.contains(answer) else { return nil }
            total += field.quality[answer]
        }
        return Int((total / Double(fields.count) * 100).rounded())
    }

    /// What a score comes to, as one of five. The thresholds live here and nowhere
    /// else: the words, the colour the number is drawn in, and the advice underneath
    /// are all read off this, so they cannot drift apart from each other.
    enum Band {
        case send, training, volume, rest

        var headline: String {
            switch self {
            case .send: "Send day"
            case .training: "Training day"
            case .volume: "Volume day"
            case .rest: "Rest day"
            }
        }

        /// How bad the day is, worst highest. Only for folding two check-ins on one
        /// day down to one: the worse reading wins, because the point of the reading
        /// is the load you were under and a good evening does not undo a bad morning.
        var rank: Int {
            switch self {
            case .send: 0
            case .training: 1
            case .volume: 2
            case .rest: 3
            }
        }

        var advice: String {
            switch self {
            case .send: "Go at the project. This is the day you saved it for."
            case .training: "Train as planned. Nothing here to work around."
            case .volume: "Mileage and technique. Nothing at a limit today."
            case .rest: "Nothing here says train. The session you skip is not the one that hurts you."
            }
        }
    }

    /// Four rungs, and the thresholds are not the even twenties they were.
    ///
    /// A rung has to name a different thing to do, and five did not. "Easy session —
    /// technique or endurance" and "Light day — movement quality only" were one
    /// instruction at two volumes, and nobody can act on the difference. Four is what
    /// there actually are, and each is a session you would plan on purpose: a send day,
    /// a training day, a volume day, a rest day. It is also what `CadenceGrid` draws,
    /// which used to have to fold two of the five together to get there.
    ///
    /// They are named as kinds of day for that reason. The set before this ran "Send
    /// day", "Good to go", "Back off", "Rest" — two of them naming a day and two of
    /// them phrases about you, and the odd one out was an order, which no other rung
    /// was. A day is also the thing you can go and have.
    ///
    /// The thresholds sit on the distribution rather than on round numbers, because
    /// this score is the mean of five bounded items and a mean piles up in the middle.
    /// Across all 3,125 answer sets the even twenties came out 4% / 28% / 46% / 20% /
    /// 1.8% — one band swallowing half of it and another that from the score alone
    /// essentially never fired, and that is with answers spread evenly, which real ones
    /// are not. These land nearer 4% / 54% / 34% / 8%: most days you train as planned,
    /// a third of them you ease off, and the two ends stay rare enough to mean
    /// something when they turn up.
    ///
    /// They can afford to be this generous because the mean is no longer the only thing
    /// with a say. `verdict` caps the day on fingers and on soreness whatever the
    /// average says, so the average does not have to hedge against the one bad answer
    /// it would otherwise have to smuggle in — it can be honest that most days are fine
    /// and let the caps catch the days that are not.
    static func band(for score: Int) -> Band {
        switch score {
        case 80...: .send
        case 45..<80: .training
        case 25..<45: .volume
        default: .rest
        }
    }

    struct Verdict {
        /// Two or three words, sitting beside the score.
        let headline: String
        /// What to actually do about it, in one sentence.
        let advice: String
        /// Which band the number is drawn in — the band the score falls in, except
        /// where a finger or a soreness cap overrules it.
        let band: Band
    }

    static func verdict(for answers: [Int]) -> Verdict? {
        guard let score = readiness(answers) else { return nil }

        // One answer outranks the average. A finger that is already talking to you is
        // specific damage, and no amount of sleep on the other side of the mean makes
        // today the day to load it — which is exactly what a single blended number
        // would otherwise let you conclude. It takes the colour with it: a number
        // drawn green over "no hangboard, no small crimps" is the card arguing with
        // itself, and the colour is the half that gets read first.
        // The bottom two answers, as it has always been — high and severe. Read it off
        // the colour if that is easier: an orange finger or a red one stops the
        // session, a yellow one does not.
        if answers[fingers] >= 3 {
            // `.rest`, not `.volume`: this is the strongest thing the card ever says,
            // and it has to be drawn as such. Filed under the lighter band it came out
            // in the muted red — the same step a merely middling day gets — which is
            // the card whispering the one verdict it should not whisper.
            return Verdict(headline: "Fingers first",
                           advice: "No hangboard, no small crimps. Feet and movement, or take the day.",
                           band: .rest)
        }

        let scored = band(for: score)

        // Everything the two loud questions have left to say, now that the answers that
        // stop a session outright are behind us. Both are asked as *symptoms*, and a
        // symptom is not a fifth of a mood — one 0.5 divided across five questions is a
        // rounding error, which is how four good answers and a middling finger used to
        // come to 90 and read as "Send day — go at the project". So they are rules
        // rather than terms in the mean, and each has a rung per answer: a question
        // offers five and a verdict that spends only three of them is asking for detail
        // it then throws away.
        //
        // Fingers first in the list, and the pick below keeps the first of equals: on a
        // tie both are telling you to back off, and the finger's sentence is the more
        // specific one about how.
        let capped = [
            (ceiling(forFinger: answers[fingers]), advice(forFinger: answers[fingers])),
            (ceiling(forSoreness: answers[soreness]), advice(forSoreness: answers[soreness])),
        ].compactMap { pair in pair.0.map { ($0, pair.1) } }

        // The worst thing either of them says. `max(by:)` replaces only on a strict
        // improvement, so an equal soreness never displaces the finger above it.
        guard let (cap, line) = capped.max(by: { $0.0.rank < $1.0.rank }) else {
            return Verdict(headline: scored.headline, advice: scored.advice, band: scored)
        }
        // A cap only speaks when it has something worse to say than the average already
        // did. Below these bands the card is telling you to back off anyway, in its own
        // words, and a soreness line stapled under "nothing anywhere near a limit" is
        // the card saying the same thing twice.
        guard cap.rank >= scored.rank else {
            return Verdict(headline: scored.headline, advice: scored.advice, band: scored)
        }
        return Verdict(headline: cap.headline, advice: line, band: cap)
    }

    /// The best today is allowed to be called, given what the fingers said — or nothing
    /// at all where they said nothing.
    ///
    /// Neither of these forces a rest day, and that is the point of having two of them.
    /// A low finger on a well-slept day is a normal training day, and a card that calls
    /// those off is a card that gets ignored on the day it matters. A medium one is not:
    /// it is the day to climb on big holds, which is a real session and not a rest day
    /// either.
    private static func ceiling(forFinger answer: Int) -> Band? {
        switch answer {
        // Low: no limit work on anything small, but the session stands.
        case 1: .training
        // Medium: the fingers come off the menu. Movement, technique, big holds.
        case 2: .volume
        // None, and the two that were already turned away above.
        default: nil
        }
    }

    /// The same, for soreness — the whole ladder one rung softer, and it never reaches
    /// `.rest`.
    ///
    /// Softer because sore muscles are residue and a sore tendon is damage: soreness is
    /// what training is supposed to leave behind, so the answer that stops a session on
    /// the finger question is a normal Tuesday on this one. But it is not nothing
    /// either, which is the whole reason it is here and not left to the mean. Severe
    /// soreness is a body that cannot produce force today, and no amount of sleep on
    /// the other side of the average makes that a good day to try — the mean would let
    /// four clean answers carry a wrecked one up into "Good to go", and that is the
    /// reading this exists to stop.
    private static func ceiling(forSoreness answer: Int) -> Band? {
        switch answer {
        // Medium: sore enough that today is not the day you spend a project attempt on.
        case 2: .training
        // High and severe both land here, and the band is as far as this question is
        // allowed to push the day — soreness never forces a rest. What separates them
        // is `advice(forSoreness:)`, which still has a line each: the colour says how
        // far to back off and the sentence says how far past that you are.
        case 3, 4: .volume
        // None and low: this is just what training feels like.
        default: nil
        }
    }

    /// What to do about a finger that is talking but not shouting. One line per answer
    /// rather than one per band, because the finger is the thing being spoken about.
    private static func advice(forFinger answer: Int) -> String {
        answer == 1
            ? "Fingers aren't quiet. Train as planned, but nothing at a limit on small holds."
            : "Big holds and movement. No hangboard, no small crimps, and stop if it sharpens."
    }

    /// The same for soreness, one line per answer. It talks about warm-ups and effort
    /// where the finger lines talk about hold size, because that is the lever soreness
    /// actually has.
    private static func advice(forSoreness answer: Int) -> String {
        switch answer {
        case 2: "Sore, but that's just training. Nothing at a limit today."
        case 3: "Warm up long and keep it submaximal. Volume and technique, nothing close to a limit."
        default: "Movement quality only. If it hasn't loosened off by the end of the warm-up, take the day."
        }
    }
}
