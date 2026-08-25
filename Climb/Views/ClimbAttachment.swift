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
    /// Kept so the dot on a climb's own page has something to read, but no longer set
    /// from the climb's name: a heading in the note draws in `paper` like everything
    /// else. See `NoteDocument.headerTintAlpha`.
    var tint: UIColor = UIColor(white: 0.92, alpha: 1)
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
    static let dotSide: CGFloat = 10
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
            // Full strength. It used to be let down to the name's own alpha, on the
            // argument that a brighter dot detached itself from the words after it —
            // but that was written when the dot was a system colour, and a systemRed
            // at full opacity really did jump off the line. Linear's are already
            // pitched to sit still, and knocking them back only made the one mark that
            // carries the tape read as a smudge.
            tint.setFill()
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
enum ClimbTint {
    /// The eleven, and nothing outside them.
    ///
    /// These were Apple's system colours — `.systemRed`, `.systemGreen`, `.systemBlue`
    /// — which is the most saturated palette on the platform and the reason a column
    /// of climbs read as neon. Worse than loud, they were the *wrong family*: the same
    /// register Crux uses to say back off or go, spent on a fact about the wall.
    ///
    /// These are Linear's, taken at full strength rather than re-derived. Muting them
    /// myself produced exactly the failure a pastel is supposed to avoid: colours that
    /// had given up enough chroma to read as dust. Linear's are light *and* alive,
    /// which is the combination worth copying.
    ///
    /// Their fourth swatch measures hue 192° — cyan, not blue — so it is `teal` here
    /// and their indigo does `blue`. `purple` and `black` are derived: their set has no
    /// distinct purple and no dark neutral, and a gym has both.
    ///
    /// Red, yellow and green are pulled further off Linear's own toward coral, butter
    /// and mint. Those three are the traffic lights as well as the three commonest
    /// tapes, so they are the only place the two families can be confused — and the
    /// separation is **purity**: the analytical three are the pure signal versions and
    /// these are the tinted ones. A gym's yellow tape is a gold anyway; nothing on a
    /// wall is ever the yellow of a highlighter.
    ///
    /// The family still reads as unmistakably not-Crux: cooler, softer-edged, more
    /// varied in value than the readiness red and green and the focus yellow, which
    /// stay plain and saturated because they are the app talking. KAYA does the same
    /// thing, and it is why their brand lime is none of their climb greens.
    ///
    /// Tuned to survive being a dot: eleven of these have to stay apart at the size of
    /// a full stop, because a mark beside the heading is the only place tape is ever
    /// drawn. The name carries the colour everywhere else — "Blue V4" already says
    /// blue — so nothing is ever painted twice.
    ///
    /// `black` is a light warm grey and `white` is cooled a step off `paper`: both are
    /// the name of the tape rather than an instruction to the renderer, and a white dot
    /// at the same value as the heading beside it is not a dot.
    enum Swatch {
        case red, orange, yellow, green, teal, blue, purple, pink, white, gray, black

        var color: UIColor {
            switch self {
            case .red: UIColor(red: 0.910, green: 0.459, blue: 0.420, alpha: 1)      // #E8756B · coral
            case .orange: UIColor(red: 0.890, green: 0.608, blue: 0.310, alpha: 1)   // #E39B4F
            case .yellow: UIColor(red: 0.890, green: 0.808, blue: 0.416, alpha: 1)   // #E3CE6A · butter
            case .green: UIColor(red: 0.337, green: 0.761, blue: 0.635, alpha: 1)    // #56C2A2 · mint
            case .teal: UIColor(red: 0.298, green: 0.706, blue: 0.808, alpha: 1)     // #4CB4CE
            case .blue: UIColor(red: 0.357, green: 0.416, blue: 0.835, alpha: 1)     // #5B6AD5
            case .purple: UIColor(red: 0.718, green: 0.608, blue: 0.910, alpha: 1)   // #B79BE8 · lavender, derived
            case .pink: UIColor(red: 0.910, green: 0.482, blue: 0.620, alpha: 1)     // #E87B9E · rose
            case .white: UIColor(red: 0.765, green: 0.780, blue: 0.808, alpha: 1)    // #C3C7CE
            case .gray: UIColor(red: 0.588, green: 0.627, blue: 0.686, alpha: 1)     // #96A0AF
            case .black: UIColor(red: 0.420, green: 0.459, blue: 0.514, alpha: 1)    // #6B7583 · derived
            }
        }
    }

    static let fallback = Swatch.gray.color

    /// Every word that means a swatch, including the ones that mean it loosely. The
    /// near-synonyms share a swatch rather than getting their own nearly-identical
    /// value — that is how the old table ended up with a systemPurple and an
    /// systemIndigo a few percent apart, doing the same job.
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
