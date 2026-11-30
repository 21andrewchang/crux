import CoreGraphics
import SwiftUI
import UIKit

/// One surface for the whole app: pure black, no separators, no card fills. Anything
/// that needs to read as a distinct block lifts off the background by a few percent
/// rather than by a line around it.
extension Color {
    // MARK: The neutrals
    //
    // Five steps, and everything that is not saying something is drawn in one of them.
    // The app had about thirty greys before this — eight `white:` literals, nineteen
    // opacities, and Apple's own four-step label ramp on top — which is why the same
    // "faint" read differently on three pages. Apple's ramp is the one to watch for:
    // `.secondary` and friends resolve against the system's background, not against
    // black, so they were never the colour they looked like here.

    /// The ground. Every screen in the app sits on this and nothing else.
    static let ink = Color.black

    /// A card: one step off the ground, no border. What used to be 0.06, 0.062 and
    /// 0.07 in three different files.
    static let raise = Color(white: 0.06)

    /// A panel: the Today page's blocks, and the card the session list's rows sit in.
    /// `1C1C1E` — a step brighter than `raise`, which is the difference between a card
    /// that is a card and one you have to go looking for on a black page.
    ///
    /// Written out rather than taken from `secondarySystemGroupedBackground`, which is
    /// the same colour today and is a system value that belongs to a system list: the
    /// panels here are not in one, and a fill that moves when Apple changes its grouped
    /// table styling is not a decision this app has made.
    static let panel = Color(red: 0.110, green: 0.110, blue: 0.118)

    /// Hairlines, dividers, the edge of a chip. Never text.
    static let hairline = Color(white: 0.12)

    /// Everything supporting: labels, captions, the question above an answer. Two text
    /// steps rather than four — something that needs to be quieter than this probably
    /// should not be on the screen.
    static let dim = Color(red: 0.549, green: 0.545, blue: 0.518)

    /// Primary text. Names, answers, numbers, anything you actually read.
    ///
    /// White, a few percent off. Pure white on pure black is a harder edge than any
    /// screen needs — text glares and a filled button reads as a light source rather
    /// than as a surface.
    static let paper = Color(white: 0.92)
    /// Sessions' section headings, Today and This Month: a step above `dim`, well
    /// below the page title.
    static let sectionHeading = Color(white: 0.66)

    /// Kept while call sites move over; `raise` is the one to use.
    static let surface = Color.white.opacity(0.07)

    // MARK: The pointer

    /// The one accent, and it has exactly one meaning: **Crux is talking, act on
    /// this.** The focus on the camera, the mark on a clip, the single figure in a
    /// summary that is off your normal.
    ///
    /// Yellow because yellow already means something: a highlighter, and the middle
    /// light. Red stops you, green sends you, and yellow says *look here, slow down* —
    /// which is the whole of what this colour is for. It is the third of the analytical
    /// three, not a decoration picked to be visible.
    ///
    /// A signal yellow rather than the gold it was, and the difference is the point.
    /// Linear's tape yellow is a warm, muted gold; this is pure — full value, almost no
    /// blue in it — so the two separate on brightness and purity even though their hues
    /// are only a couple of degrees apart. That is the two families doing their job:
    /// analytical colours are the plain, saturated versions everybody reads without a
    /// legend, and tape gets the tinted ones.
    ///
    /// They also never take the same form. Tape is a filled circle at the head of a
    /// climb; this is a bubble glyph on a clip and text on the camera. Same hue family,
    /// different shapes, different places.
    ///
    /// Nothing else in the app is allowed to be this colour. That scarcity is the whole
    /// mechanism: the day a second thing borrows it, the first thing stops meaning
    /// anything.
    static let focusYellow = Color(red: 1.000, green: 0.875, blue: 0.169)
    /// A bookmark's ribbon, wherever one is drawn. Red, like a book's ribbon — and off
    /// yellow, which already means "look at this" (the limiter, a volume spike).
    static let bookmark = Color(.systemRed)

    // MARK: The mark

    /// Where the words you typed landed, and nothing else ever.
    ///
    /// Search used to wash its matches in `focusYellow`, which broke the one rule that
    /// colour has: it means *Crux is talking, act on this*, and a query is you talking.
    /// Worse, a search marks twenty words at once — the accent's whole mechanism is
    /// being the only coloured thing on the screen, and twenty of them is none of them.
    ///
    /// Blue because blue is the one hue with no job here. It is the colour every text
    /// field on the platform already uses for a selection, so a band of it reads as
    /// *the machine found this* without having to be learned. Tape has a blue, but tape
    /// is only ever a filled dot at the head of a climb and this is only ever behind
    /// words — the same separation by form that keeps the accent apart from a gold tape.
    ///
    /// macOS's own selection on a dark page, taken as measured rather than invented: a
    /// dusty slate-indigo, nowhere near a saturated blue. That is the whole character
    /// of it. A bright blue behind twenty words is twenty bright blues, and the page
    /// stops being a note with something found in it and becomes a page of highlighter.
    /// This is dark enough to sit under `paper` without the text having to fight it and
    /// light enough to find at a glance — a band you notice, not a colour that shouts.
    ///
    /// Flat and opaque rather than a wash at an opacity: it lands on the black page and
    /// on a go's card fill, and a translucent mark would be two different colours in
    /// the same list.
    static let searchMark = Color(red: 0.255, green: 0.306, blue: 0.424)
}

/// Crux runs two colour families on purpose, and they are meant to read as different
/// *kinds* of colour rather than as different hues.
///
/// **Analytical** — `Readiness` and `focusYellow`. The standard red, green and yellow
/// everyone already reads without a legend: a warning, a go-ahead, a pointer. Plain,
/// semantic, instrument colours. These are Crux's own voice.
///
/// **Climb** — `Exertion` and `ClimbTint`. Softer and more chromatic, nearer a pastel.
/// These describe the climbing itself, which is not a diagnosis and should not be
/// dressed as one.
///
/// Keeping the two apart is what lets effort have a colour at all. A red effort pill
/// would say "bad" in a language the app already uses to mean back off; a violet one
/// cannot be mistaken for a verdict, because nothing analytical is ever violet.
///
/// Both families answer to the same rule: **colour only to emphasize.** A scale starts
/// at the neutral ground and earns its hue toward the end that is worth noticing.

extension UIColor {
    /// The accent for the parts of the note drawn in UIKit — the clip mark on an
    /// attempt row, and the bookmark in a note line's gutter. One value shared with
    /// `Color.focusYellow`, so the same mark cannot come out a different yellow
    /// depending on which renderer drew it.
    static let uiFocusYellow = UIColor(red: 1.000, green: 0.875, blue: 0.169, alpha: 1)
}

/// How ready you turned up, as one scale: red, through grey, to green.
///
/// Loud at both ends and quiet in the middle, because **both ends are instructions**.
/// Red is back off — today should be lighter than you planned. Green is the other
/// instruction and it is just as real: you turned up well, this is the day to go at
/// the project. Grey is a normal Tuesday, and the app has nothing to add.
///
/// This replaces a five-hue ramp borrowed straight out of `ClimbTint` — red, orange,
/// yellow, green and a blue on top. Two things were wrong with it. Borrowing the hold
/// table meant a good night's sleep was drawn in exactly the green a green climb is
/// tagged in, so the screen had no way left to say which marks were Crux's verdict and
/// which were facts about the wall. And running five hues meant every day was
/// coloured, which is the same as no day being coloured.
///
/// There is no grey rung any more, and there was one for a while. Two of the five bands
/// drawn in the same grey meant a capped 80 and a middling 45 came out the same colour,
/// and a scale where the good day and the mediocre day are indistinguishable is not a
/// scale — it is a warning light with extra steps.
///
/// So it is five rungs of two hues, and the shape is the cadence chart's, because the
/// two are the same reading and should not have to be learned twice. **Green steps
/// down, red steps up, and every rung moves away from the middle as the day gets
/// worse.** Value carries the greens — `steady` and `fading` are `high` giving up
/// value, nothing else — and the break to red is the one place a hue changes, which is
/// what makes it the thing you see first.
///
/// What keeps that from being the five-hue confetti this replaced is exactly that:
/// two hues, not five, and the wall's tape never gets to mean a fact about your body.
/// `high` and `fading` are the cadence chart's own send and ordinary greens, the same
/// values and not merely the same family — a good day is the same green whether you
/// are reading today's number or last March's square.
enum Readiness {
    /// Back off. The one red in the app, and a pure one: this is the traffic light,
    /// not a shade of it. Tape's red is a coral several steps off it.
    static let low = Color(red: 1.000, green: 0.271, blue: 0.227)
    /// Below par. A step down from `low`, and still unmistakably the same red.
    ///
    /// This was mixed toward grey to make it quieter, which put its green and blue
    /// channels close enough to its red that it came out brown — mud, not a softer
    /// warning. A red made quiet by desaturation stops being red; the honest way down
    /// is to keep the hue and give up value.
    static let dipping = Color(red: 0.769, green: 0.239, blue: 0.204)
    /// The last green day. `CadenceGrid`'s ordinary-day green, shared outright.
    ///
    /// It is the dimmest thing on this scale, dimmer than either red, and that is the
    /// scale working rather than a mistake in it: this is the rung where the app has
    /// least to say, and the two rungs below it are instructions.
    static let fading = Color(red: 0.070, green: 0.520, blue: 0.174)
    /// A good day. The step between `high` and `fading`, and the only rung here that
    /// belongs to no other screen.
    static let steady = Color(red: 0.131, green: 0.679, blue: 0.223)
    /// Project day. The one green in the app, and `CadenceGrid`'s send green, shared
    /// outright — tape's green is a mint, cooler and well clear of this.
    static let high = Color(red: 0.341, green: 0.831, blue: 0.392)

    /// A score as one colour on a smooth ramp: red at the bottom, through orange and
    /// yellow, to green at the top — so a 62 and a 68 read as neighbours rather than
    /// as two different bands. The stops sit where the bands change, so the ramp and
    /// the verdicts still agree about where a day turns.
    static func color(for score: Int) -> Color {
        let stops: [(at: Double, r: Double, g: Double, b: Double)] = [
            (0,   1.000, 0.271, 0.227),   // low red
            (35,  1.000, 0.478, 0.180),   // orange
            (55,  1.000, 0.780, 0.200),   // warm yellow
            (72,  0.600, 0.820, 0.260),   // yellow-green
            (100, 0.341, 0.831, 0.392),   // high green
        ]
        let x = min(max(Double(score), 0), 100)
        guard let upper = stops.firstIndex(where: { $0.at >= x }), upper > 0 else {
            let first = stops[0]
            return Color(red: first.r, green: first.g, blue: first.b)
        }
        let a = stops[upper - 1], b = stops[upper]
        let t = (x - a.at) / (b.at - a.at)
        return Color(red: a.r + (b.r - a.r) * t,
                     green: a.g + (b.g - a.g) * t,
                     blue: a.b + (b.b - a.b) * t)
    }

    /// The colour a check-in is drawn in: its score on the ramp, except that the one
    /// answer that outranks the average — fingers — keeps it red whatever the score.
    static func color(for score: Int, verdict: CheckIn.Verdict) -> Color {
        verdict.band == .rest ? low : color(for: score)
    }

    static let uiLow = UIColor(low)
    static let uiDipping = UIColor(dipping)
    static let uiFading = UIColor(fading)
    static let uiSteady = UIColor(steady)
    static let uiHigh = UIColor(high)
}

/// The grade ladder as ranks: bronze, silver, gold, platinum, diamond, elite, ruby, and
/// pearl at the very top. Two grades to a rank up to elite, which puts V0–V1 in bronze
/// and V10–V11 in elite; ruby takes three on its own and pearl finishes the scale.
///
/// Ranks rather than words like "intermediate" because a rank is a thing you are and a
/// description is a thing someone says about you — and because the ladder is read at a
/// glance, in colour, far more often than it is read as a name. The metals run in the
/// order everyone already knows them in, so the order needs no explaining; purple sits
/// past the last of them and nothing else in the app is allowed to be purple, which is
/// what makes a purple V11 mean something.
///
/// Above purple the steps get wider rather than finer, because the grades do: V12 to
/// V14 is a decade of climbing for anyone who gets there, so it is one rank — red, the
/// only red in the app — and V15 and up, which perhaps a few dozen people alive have
/// touched, is pearl.
enum GradeTier: Int, CaseIterable {
    case bronze, silver, gold, platinum, diamond, elite, ruby, pearl

    /// Which rank a V-grade falls in. Two to a rank up to V11, then ruby holds V12–V14
    /// whole and pearl takes everything past it — the top of the ladder is scarcer, so
    /// its ranks are wider.
    static func of(_ grade: Double) -> GradeTier {
        switch Int(grade) {
        case ..<12: GradeTier(rawValue: max(0, Int(grade) / 2)) ?? .bronze
        case 12...14: .ruby
        default: .pearl
        }
    }

    var name: String {
        switch self {
        case .bronze: "Bronze"
        case .silver: "Silver"
        case .gold: "Gold"
        case .platinum: "Platinum"
        case .diamond: "Diamond"
        case .elite: "Elite"
        case .ruby: "Ruby"
        case .pearl: "Pearl"
        }
    }

    /// The grades it covers, written the way the profile labels a spoke.
    var band: String {
        switch self {
        case .ruby: "V12–V14"
        case .pearl: "V15+"
        default: "V\(rawValue * 2)–V\(rawValue * 2 + 1)"
        }
    }

    /// Each metal as the thing itself rather than as a hue: bronze warm and dark enough
    /// to read as metal, silver a grey steel, gold the yellow already in the app,
    /// platinum a pale steel with the cold in it, diamond the ice blue past that, elite
    /// purple, ruby the one red in the app, and pearl an off-white with the warmth left
    /// in it.
    ///
    /// Silver is grey and a good way down from white rather than the bright near-white
    /// it started as, because pearl is the near-white now and two ranks cannot both be
    /// that. It costs silver nothing — a real silver is a dark metal that happens to be
    /// a mirror, and the light one was only ever reading as "light grey".
    ///
    /// Pearl is the only one of them that is a poor flat colour — a pearl is what light
    /// does to a surface, not a value — so anything drawing a grade at size should take
    /// `fill` instead and let the nacre ramp do the work.
    var color: Color {
        switch self {
        case .bronze: Color(red: 0.80, green: 0.51, blue: 0.28)
        case .silver: Color(red: 0.61, green: 0.63, blue: 0.66)
        case .gold: Color(red: 1, green: 0.78, blue: 0.26)
        case .platinum: Color(red: 0.55, green: 0.88, blue: 0.83)
        case .diamond: Color(red: 0.36, green: 0.71, blue: 1)
        case .elite: Color(red: 0.66, green: 0.44, blue: 1)
        case .ruby: Color(red: 0.94, green: 0.24, blue: 0.31)
        case .pearl: Color(red: 0.93, green: 0.90, blue: 0.92)
        }
    }

    /// The rank as a face: every rank but pearl is its colour shaded, and pearl is
    /// nacre, which no single colour can stand in for.
    var fill: LinearGradient {
        self == .pearl ? .nacre : .metal(color)
    }
}

extension ShapeStyle where Self == LinearGradient {
    /// A rank's colour as a face rather than a flat fill: the colour itself lifted a
    /// touch towards white at the top and let down towards black at the bottom.
    ///
    /// Two stops and a small range — enough that a glyph set in it has a direction to
    /// the light, not enough to be a second colour. The full chrome ramp — highlight,
    /// shadow, second highlight — reads as a sticker at any size worth using it at.
    static func metal(_ tint: Color) -> LinearGradient {
        LinearGradient(colors: [tint.mix(with: .white, by: 0.14),
                                tint.mix(with: .black, by: 0.24)],
                       startPoint: .top, endPoint: .bottom)
    }

    /// Pearl, which is not a colour but an interference: cream where the light lands,
    /// a rose blush under it, a green flash through the middle and lilac in the shade.
    ///
    /// Getting this wrong is easy in both directions and it was got wrong both ways
    /// before it was got right. Too much colour and too few stops and it reads as
    /// sherbet — you see the stripes and the edges between them. Back the colour off
    /// far enough for the edges to disappear and what is left is silver, because a
    /// near-neutral ramp from white to grey *is* silver, whatever it is called.
    ///
    /// So the colour is kept — the green flash especially, which is the thing people
    /// actually recognise a pearl by — and the edges are dealt with instead. The ramp
    /// is a smooth curve through eight control points, sampled at nineteen stops, so no
    /// two neighbouring stops are far apart even where the hue is turning hardest.
    /// That is what a gradient can't do with four stops and big steps between them: the
    /// eye finds a straight line where two of them meet, and once it has found one it
    /// finds all of them.
    ///
    /// The flake on top of this matters as much as the ramp does — grain breaks up
    /// whatever banding is left the way dithering does, and no flat gradient of any
    /// smoothness reads as paint without it.
    ///
    /// It is lit top-down like `metal`, so a pearl grade sits in the same light as
    /// every other rank on the ladder and the shift between them is the surface, not
    /// the direction the light comes from.
    static var nacre: LinearGradient {
        LinearGradient(stops: [.init(color: Color(red: 0.990, green: 0.978, blue: 0.950), location: 0.0000),
                               .init(color: Color(red: 0.985, green: 0.967, blue: 0.949), location: 0.0556),
                               .init(color: Color(red: 0.976, green: 0.947, blue: 0.948), location: 0.1111),
                               .init(color: Color(red: 0.972, green: 0.938, blue: 0.948), location: 0.1667),
                               .init(color: Color(red: 0.967, green: 0.927, blue: 0.943), location: 0.2222),
                               .init(color: Color(red: 0.959, green: 0.910, blue: 0.936), location: 0.2778),
                               .init(color: Color(red: 0.955, green: 0.904, blue: 0.933), location: 0.3333),
                               .init(color: Color(red: 0.934, green: 0.903, blue: 0.918), location: 0.3889),
                               .init(color: Color(red: 0.913, green: 0.901, blue: 0.902), location: 0.4444),
                               .init(color: Color(red: 0.897, green: 0.901, blue: 0.894), location: 0.5000),
                               .init(color: Color(red: 0.857, green: 0.900, blue: 0.873), location: 0.5556),
                               .init(color: Color(red: 0.840, green: 0.899, blue: 0.864), location: 0.6111),
                               .init(color: Color(red: 0.831, green: 0.878, blue: 0.862), location: 0.6667),
                               .init(color: Color(red: 0.824, green: 0.862, blue: 0.860), location: 0.7222),
                               .init(color: Color(red: 0.817, green: 0.836, blue: 0.857), location: 0.7778),
                               .init(color: Color(red: 0.806, green: 0.799, blue: 0.853), location: 0.8333),
                               .init(color: Color(red: 0.799, green: 0.786, blue: 0.848), location: 0.8889),
                               .init(color: Color(red: 0.777, green: 0.754, blue: 0.831), location: 0.9444),
                               .init(color: Color(red: 0.762, green: 0.734, blue: 0.820), location: 1.0000)],
                       startPoint: .top, endPoint: .bottom)
    }
}

/// The flake in a metallic paint: a fixed field of fine noise, tiled and laid over a
/// colour so the surface has a grain to it instead of being a clean ramp. A pearl or a
/// candy is a coat of flake under a clear coat — take the flake out and what is left is
/// a gradient, which is what every flat "silver" on a screen is and why none of them
/// read as paint.
///
/// One image, built once and reused everywhere: it is a texture, not a state, and a
/// grain that changed between two numbers on the same screen would read as movement.
enum Flake {
    /// A square of grey noise, mid-grey on average so that laying it over a colour in
    /// `.overlay` blend lightens and darkens the surface in equal measure and leaves
    /// the hue where it was.
    ///
    /// Deterministic rather than random: the same field every launch, off a fixed seed,
    /// so nothing about the app's surface depends on the order things were drawn in.
    static let texture: Image = {
        let side = 96
        var pixels = [UInt8](repeating: 255, count: side * side * 4)
        var seed: UInt64 = 0x9E37_79B9_7F4A_7C15
        for i in 0..<(side * side) {
            seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            // The top bits of the state rather than the bottom ones — the low bits of a
            // linear congruential generator cycle short enough to see as a pattern.
            let raw = Int(truncatingIfNeeded: seed >> 33) & 0xFF
            // Pulled halfway back to mid-grey: full-range noise over type reads as
            // dirt on the screen, and the flake in a paint is a glint, not a speckle.
            let value = UInt8(128 + (raw - 128) / 2)
            pixels[i * 4] = value
            pixels[i * 4 + 1] = value
            pixels[i * 4 + 2] = value
        }
        let context = CGContext(data: &pixels, width: side, height: side,
                                bitsPerComponent: 8, bytesPerRow: side * 4,
                                space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        guard let image = context?.makeImage() else { return Image(systemName: "circle") }
        return Image(decorative: image, scale: 2)
    }()
}

extension View {
    /// Flake laid over whatever this is, kept inside its own shape.
    ///
    /// The overlay is masked by the view itself rather than clipped to its frame, so on
    /// a number the grain sits in the glyphs and not in the box around them. That costs
    /// drawing the thing twice, which is why this is on the pearl grade and not on
    /// every rank: the grain is the top of the ladder saying it is a different material,
    /// and a grain on all of them would just be a filter over the app.
    func flake(_ strength: Double = 0.5) -> some View {
        overlay {
            Flake.texture
                .resizable(resizingMode: .tile)
                .blendMode(.overlay)
                .opacity(strength)
                .allowsHitTesting(false)
        }
        .compositingGroup()
        .mask(self)
    }

    /// The surface a rank is made of: pearl is flake under a clear coat, and every
    /// other rank is its own ramp and nothing else. Written as one modifier so a call
    /// site can hand it a tier and not carry the exception around itself.
    @ViewBuilder
    func flaked(_ tier: GradeTier) -> some View {
        if tier == .pearl { flake(0.55) } else { self }
    }
}

extension View {
    /// Black behind a `List`/`ScrollView`, with the system's own background suppressed.
    func blackBackground() -> some View {
        scrollContentBackground(.hidden)
            .background(Color.black)
    }

    /// Rows that carry no fill and no separator — the list becomes plain text on black.
    func plainRow() -> some View {
        listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
    }
}

/// How hard a go felt, as one hue that grows out of the ground.
///
/// The neutral version of this blended into everything, which was the honest cost of
/// giving effort no colour at all: it is one of the few things you record every single
/// go, and the go you took at your limit is the one worth finding again.
///
/// Red was the first instinct and it is wrong for a reason worth writing down — red is
/// the app's warning colour, and **a Limit go is the best thing you did all day**.
/// Purple instead, and in the analytical register: saturated and plain, because this is
/// a reading, not a fact about the wall. Tape's purple is a lavender well clear of it.
///
/// One hue at four strengths rather than four hues, because effort is one axis. The
/// white/pink/red/purple it replaces was four unrelated colours standing in for a
/// scale, and nothing about pink says it is easier than purple. Limit is the loudest
/// thing on the page, which is exactly what it should be.
///
/// The ramp is built the way a contribution graph's is: **dark to bright at one hue,
/// with nothing grey in it.** Easy used to be a neutral, and a neutral is not a step on
/// a scale — it is the absence of one, so the bottom of the ramp read as "no answer"
/// next to the unrated grey it was meant to be distinguishable from. Dark purple says
/// the same quiet thing while staying on the axis: four values of one colour, which the
/// eye orders without a legend.
///
/// The lightness steps are GitHub's own — its greens run at roughly 27, 51, 75 and 100
/// per cent of the brightest — because that curve is tuned for small marks on a dark
/// ground, which is what every one of these is: a 9-point bar, a 10-point dot, a
/// 20-point disc. Evenly spaced values would put two of the four steps in the same
/// register at that size.
enum Exertion {
    static let easy = Color(red: 0.192, green: 0.051, blue: 0.314)
    static let medium = Color(red: 0.408, green: 0.110, blue: 0.643)
    static let hard = Color(red: 0.604, green: 0.247, blue: 0.867)
    /// The top of the ramp, and the loudest colour the app is allowed apart from the
    /// pointer yellow. Lifted past the purple it was — blue held at full, green opened
    /// up — because the whole ramp moved dark underneath it: with Easy down at a near-
    /// black purple and Hard already bright, the old Limit was only a step above Hard
    /// rather than the end of a scale. A Limit go is the best thing you did all day and
    /// it should be the thing your eye lands on first.
    static let limit = Color(red: 0.796, green: 0.482, blue: 1.000)
}
