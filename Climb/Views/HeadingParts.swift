import UIKit

/// The fold chevron a heading wears: down while the group under it is open, right
/// once it is folded away. A climb keeps its own out at the trailing edge, in the
/// column its attempt count runs down; a section carries a bigger one right beside
/// its name, where the eye already is.
///
/// A `UIImage` rather than a SwiftUI symbol: `.font(.system(size:))` and a
/// `UIImage.SymbolConfiguration` at the same point size do not render the same glyph,
/// and this is the one both chevrons and the intro's mock are measured against.
enum HeadingChevron {
    /// One glyph for both states, spun rather than swapped: down at rest, a quarter
    /// turn anticlockwise once folded. Swapping in `chevron.right` instead would
    /// change the icon's width mid-fold, and everything laid out against its leading
    /// edge — the attempt count on a climb heading — would jump sideways with it.
    /// Drawn a step fainter than the counts beside it: with a chevron on every
    /// heading and every row, a column of them at label strength reads as clutter
    /// down the right edge. Faint enough to fall back, still there when looked for.
    static func icon(pointSize: CGFloat = 12) -> UIImage {
        let config = UIImage.SymbolConfiguration(pointSize: pointSize, weight: .semibold)
        return UIImage(systemName: "chevron.down", withConfiguration: config)!
            .withTintColor(.tertiaryLabel, renderingMode: .alwaysOriginal)
    }

    /// The square the chevron turns inside: wide enough for the glyph lying down and
    /// tall enough for it standing up, so the box the rest of the line measures
    /// against is the same at every angle.
    static let side: CGFloat = {
        let icon = HeadingChevron.icon()
        return max(icon.size.width, icon.size.height)
    }()

    /// How long a chevron takes to turn, wherever it is drawn.
    static let spinDuration: TimeInterval = 0.24
}

/// The section heading's own chevron: the same glyph, the same grey, sized to stand
/// with a 21pt bold name instead of beside 13pt of counts, and set a step past the end
/// of that name rather than out at the margin — a section has nothing else on its
/// line, and a mark alone at the far edge reads as unattached to the words it belongs
/// to.
enum SectionChevron {
    static let pointSize: CGFloat = 17

    /// The step between the end of the name and the chevron's box: close enough to
    /// belong to the name, clear enough not to touch its last letter.
    static let gap: CGFloat = 8

    static func icon() -> UIImage { HeadingChevron.icon(pointSize: pointSize) }

    static let side: CGFloat = {
        let icon = SectionChevron.icon()
        return max(icon.size.width, icon.size.height)
    }()
}

/// How wide a name is set — the heading's own, or the faint example standing in for
/// it. What the chevron beside it is placed off, so the mark follows the words as
/// they are typed rather than sitting out at the margin.
enum HeadingPlaceholder {
    static func width(of text: String, font: UIFont) -> CGFloat {
        text.isEmpty ? 0 : ceil((text as NSString).size(withAttributes: [.font: font]).width)
    }
}

