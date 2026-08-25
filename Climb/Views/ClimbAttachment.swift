import UIKit

/// Draws the mark on a climb heading line: a filled circle in the climb's colour,
/// standing in the gutter before the name — the colour said once, quietly, instead of
/// a chip wrapped around the whole heading. The name is plain text in the note,
/// edited in place like anything else.
///
/// Drawn inside the fragment's own rendering pass rather than as a view positioned
/// over the text, so whatever moves the text carries the dot with it.
final class ClimbHeaderLayoutFragment: NSTextLayoutFragment {
    /// The heading's text, breaks trimmed — already reflected in `tint` by whoever
    /// vended the fragment.
    var name: String = ""
    var tint: UIColor = ClimbTint.fallback
    /// A climb heading folds like a section: chevron at the trailing edge, group
    /// hidden under it while folded.
    var isFolded = false
    /// How far through its quarter turn the fold chevron is — 0 open, 1 folded. Set
    /// from `FoldAnimator` when the fragment is vended.
    var foldProgress: CGFloat = 0
    var containerWidth: CGFloat = 0
    /// Attempts recorded under this heading in the note — drawn plain at the line's
    /// trailing edge, "0 attempts" included, so a fresh heading reads as one too.
    var attemptCount = 0

    /// The colour dot before the name, and the lane held open for it. The dot stands
    /// on the note's own left edge — flush with the "A" of an attempt row's name — and
    /// the heading's words start a clear step past it, the same way a bookmark sits
    /// before the words of a clip.
    /// Sized against the name beside it, which went from 15 to 18 — at 10 the dot had
    /// quietly shrunk against a heading that grew around it.
    static let dotSide: CGFloat = 12
    /// A hair in off the page's margin — enough that the dot doesn't read as pinned to
    /// the edge of the card under it, not so much that the heading looks indented.
    static let dotLead: CGFloat = 2.5
    static let dotGutter: CGFloat = dotLead + dotSide + 6

    private var countText: NSString {
        (attemptCount == 1 ? "1 attempt" : "\(attemptCount) attempts") as NSString
    }

    /// The example name an empty heading shows — see `HeadingPlaceholder`.
    private var example: String { name.isEmpty ? NoteDocument.climbExample : "" }

    private var placeholderRect: CGRect {
        HeadingPlaceholder.rect(example, font: NoteDocument.headerFont, in: self)
    }

    /// Centred on the name's own capitals rather than on its line box, so the dot
    /// reads as the first mark of the heading and not as something floating beside it.
    private var dotRect: CGRect {
        guard let line = textLineFragments.first else { return .null }
        let font = NoteDocument.headerFont
        let baseline = line.typographicBounds.minY + line.glyphOrigin.y
        return CGRect(x: NoteDocument.textIndent + Self.dotLead - layoutFragmentFrame.minX,
                      y: baseline - font.capHeight / 2 - Self.dotSide / 2,
                      width: Self.dotSide,
                      height: Self.dotSide)
    }

    override var renderingSurfaceBounds: CGRect {
        let icon = HeadingChevron.icon()
        let chevron = HeadingChevron.rect(for: icon, containerWidth: containerWidth, in: self)
        return super.renderingSurfaceBounds
            .union(dotRect)
            .union(chevron)
            .union(HeadingCount.rect(countText, before: chevron, in: self))
            .union(placeholderRect)
    }

    override func draw(at point: CGPoint, in context: CGContext) {
        let rect = dotRect
        UIGraphicsPushContext(context)
        if !rect.isNull {
            // The name's own strength, not full: the dot is the first mark of the
            // heading, and a brighter one detached itself from the words after it.
            tint.withAlphaComponent(NoteDocument.headerTintAlpha).setFill()
            UIBezierPath(ovalIn: rect.offsetBy(dx: point.x, dy: point.y)).fill()
        }
        let icon = HeadingChevron.icon()
        let iconRect = HeadingChevron.rect(for: icon, containerWidth: containerWidth, in: self)
        HeadingChevron.draw(icon, in: iconRect, progress: foldProgress, at: point, in: context)
        HeadingCount.draw(countText, in: HeadingCount.rect(countText, before: iconRect, in: self),
                          at: point)
        // The name's own colour, faded — the example says what the line would say,
        // in the colour the name it stands for would be written in.
        HeadingPlaceholder.draw(example, font: NoteDocument.headerFont,
                                color: tint.withAlphaComponent(0.5),
                                in: placeholderRect, at: point)
        UIGraphicsPopContext()
        super.draw(at: point, in: context)
    }
}

/// Maps a climb's name to the hold colour it is named after. Anything with no colour
/// word in it — "Cave Traverse", "The Arete" — comes back gray.
///
/// Eight hues and three neutrals, with every other colour word bucketed into them:
/// lime and olive are green, turquoise and aqua are teal, navy and sky are blue, brown
/// and tan are orange, indigo and violet are purple. A gym that tapes both blue and
/// navy gets one blue here and the names still read differently, which is how a fixed
/// palette behaves anywhere it is used.
///
/// The buckets are the point. Twenty-one entries meant a session note could show eight
/// climbs in eight colours that were each *nearly* another one — a navy next to a blue,
/// a mint next to a teal — which reads as noise rather than as a set. Collapsing them
/// makes colours repeat down a page, and repetition is what a dense page needs to stay
/// calm: eleven of the same blue reads as a group, eleven slightly different blues do
/// not.
///
/// Volume is the other half. Chroma runs 0.08–0.12 in OKLCH against the 0.18–0.23 the
/// iOS system colours here before them arrive at — those are tuned to be seen on white
/// at arm's length, and against pure black they shout. Lightness is left exactly where
/// each hue naturally sits, which is what keeps these dark: pastel normally means light
/// *and* desaturated, and taking only the second half of that is what makes a colour
/// read as dusty rather than as washed out.
///
/// The chroma is not flat across the set, which the first version of this was. A cyan
/// at a yellow's chroma is glassy and a yellow at a cyan's is mud — the eye expects
/// different hues to carry different intensity, and one number applied to all of them
/// is most of what makes a generated palette read as generated. Teal sits at 0.080 and
/// yellow at 0.120 for the same reason Linear's do.
///
/// The hues also step off the iOS anchors they were derived from — red to 22, green to
/// 158, blue to 245 — because keeping systemRed's hue and only turning its chroma down
/// still reads as systemRed with the volume off.
enum ClimbTint {
    /// The set. Eleven swatches, and nothing outside them.
    enum Swatch: String, CaseIterable {
        case red, orange, yellow, green, teal, blue, purple, pink
        case white, gray, black

        /// Tuned for black: every entry has to stay legible as both a 22%-alpha fill and
        /// as label text on top of it, which is why `black` is a light gray and not
        /// black — it is the name of the tape, not an instruction to the renderer.
        var color: UIColor {
            switch self {
            case .red: UIColor(red: 0.820, green: 0.451, blue: 0.443, alpha: 1)
            case .orange: UIColor(red: 0.871, green: 0.600, blue: 0.412, alpha: 1)
            case .yellow: UIColor(red: 0.910, green: 0.765, blue: 0.396, alpha: 1)
            case .green: UIColor(red: 0.502, green: 0.761, blue: 0.612, alpha: 1)
            case .teal: UIColor(red: 0.435, green: 0.757, blue: 0.773, alpha: 1)
            case .blue: UIColor(red: 0.376, green: 0.624, blue: 0.824, alpha: 1)
            case .purple: UIColor(red: 0.663, green: 0.557, blue: 0.851, alpha: 1)
            case .pink: UIColor(red: 0.831, green: 0.522, blue: 0.671, alpha: 1)
            case .white: UIColor(red: 0.875, green: 0.871, blue: 0.859, alpha: 1)
            case .gray: UIColor(red: 0.584, green: 0.596, blue: 0.616, alpha: 1)
            case .black: UIColor(red: 0.471, green: 0.467, blue: 0.451, alpha: 1)
            }
        }
    }

    static let fallback = Swatch.gray.color

    /// Every word that means a swatch, including the ones that mean it loosely.
    private static let colors: [String: Swatch] = [
        "red": .red, "crimson": .red, "scarlet": .red, "maroon": .red,
        "orange": .orange, "salmon": .orange, "coral": .orange, "peach": .orange,
        "brown": .orange, "tan": .orange, "beige": .orange, "bronze": .orange,
        "yellow": .yellow, "gold": .yellow, "cream": .yellow,
        "green": .green, "lime": .green, "olive": .green, "mint": .green,
        "chartreuse": .green, "emerald": .green,
        "teal": .teal, "turquoise": .teal, "aqua": .teal, "cyan": .teal,
        "blue": .blue, "navy": .blue, "sky": .blue, "azure": .blue, "cobalt": .blue,
        "purple": .purple, "violet": .purple, "lavender": .purple, "indigo": .purple,
        "pink": .pink, "magenta": .pink, "fuchsia": .pink, "rose": .pink,
        "white": .white, "ivory": .white,
        "gray": .gray, "grey": .gray, "silver": .gray,
        "black": .black,
    ]

    /// First colour word wins: "Blue V4" and "V4 blue slab" both read as blue.
    static func color(for name: String) -> UIColor {
        for word in name.lowercased().split(whereSeparator: { !$0.isLetter }) {
            if let swatch = colors[String(word)] { return swatch.color }
        }
        return fallback
    }
}
