import UIKit
import SwiftUI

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
    static func color(for name: String) -> UIColor { swatch(for: name).color }

    /// The same lookup, stopping one step short of the colour. A view that has to
    /// notice the tape *changing* — the dot under a name being typed — needs something
    /// it can compare, and two `UIColor`s built from the same components are equal by
    /// luck rather than by definition. The swatch is the identity; the colour is what
    /// it looks like.
    static func swatch(for name: String) -> Swatch {
        for word in name.lowercased().split(whereSeparator: { !$0.isLetter }) {
            if let swatch = colors[String(word)] { return swatch }
        }
        return .gray
    }
}
