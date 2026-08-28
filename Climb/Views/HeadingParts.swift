import UIKit

/// The fold chevron a heading wears: down while the group under it is open, right
/// once it is folded away. A climb keeps its own out at the trailing edge, in the
/// column its attempt count runs down; a section carries a bigger one right beside
/// its name, where the eye already is.
/// Drawn by the heading's own layout fragment, so whatever moves the text carries
/// the chevron with it.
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
    /// against is the same at every angle. Public, because the attempt row hangs its
    /// own chevron in the same column and has to match it.
    static let side: CGFloat = {
        let icon = HeadingChevron.icon()
        return max(icon.size.width, icon.size.height)
    }()

    /// How long a chevron takes to turn, wherever it is drawn.
    static let spinDuration: TimeInterval = 0.24

    /// Where the chevron sits in a fragment's coordinates: against the text's own
    /// right edge, centred on the first line. The fragment's frame hugs the indented
    /// text, so right-alignment measures against the container's width, handed in by
    /// whoever vended the fragment.
    static func rect(for icon: UIImage, containerWidth: CGFloat,
                     in fragment: NSTextLayoutFragment) -> CGRect {
        let midY = fragment.textLineFragments.first.map(\.typographicBounds.midY)
            ?? fragment.layoutFragmentFrame.height / 2
        let side = Self.side
        return CGRect(x: containerWidth - NoteDocument.textIndent - side
                          - fragment.layoutFragmentFrame.minX,
                      y: midY - side / 2,
                      width: side, height: side)
    }

    /// Draws the chevron centred in `rect`, turned by `progress`: 0 points it down at
    /// an open group, 1 points it right at a folded one, everything between is the
    /// spin.
    static func draw(_ icon: UIImage, in rect: CGRect, progress: CGFloat,
                     at origin: CGPoint, in context: CGContext) {
        context.saveGState()
        context.translateBy(x: origin.x + rect.midX, y: origin.y + rect.midY)
        context.rotate(by: -.pi / 2 * progress)
        icon.draw(at: CGPoint(x: -icon.size.width / 2, y: -icon.size.height / 2))
        context.restoreGState()
    }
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

    /// A step past the name — measured off the text rather than off the line box, so
    /// it follows the name as it is typed and stands beside the faint example while
    /// the heading is still unnamed. Centred on the name's capitals rather than on its
    /// line box, so it sits with the words instead of floating under them.
    ///
    /// Clamped inside the text's own right edge: a name long enough to wrap would
    /// otherwise carry the chevron off the page, since the heading is measured against
    /// its first line's text however many lines it takes.
    static func rect(after name: String, font: UIFont, containerWidth: CGFloat,
                     in fragment: NSTextLayoutFragment) -> CGRect {
        guard let line = fragment.textLineFragments.first else { return .null }
        let baseline = line.typographicBounds.minY + line.glyphOrigin.y
        let x = line.typographicBounds.minX + line.glyphOrigin.x
            + HeadingPlaceholder.width(of: name, font: font) + gap
        let limit = containerWidth - NoteDocument.textIndent - side
            - fragment.layoutFragmentFrame.minX
        return CGRect(x: min(x, limit),
                      y: baseline - font.capHeight / 2 - side / 2,
                      width: side, height: side)
    }
}


/// The example name a heading — section or climb — shows while nothing is typed into
/// it: what the line would say, said faintly. Drawn by the heading's own fragment
/// rather than written into the document, like the title's placeholder above it, so
/// it can never be typed over, serialized, or left behind in a heading since named.
enum HeadingPlaceholder {
    static func width(of text: String, font: UIFont) -> CGFloat {
        text.isEmpty ? 0 : ceil((text as NSString).size(withAttributes: [.font: font]).width)
    }

    /// Exactly where the first character of a typed name would sit: the line's own
    /// left edge, on the line's own baseline — so the example reads as the heading
    /// itself rather than as a label sitting near it.
    static func rect(_ text: String, font: UIFont, in fragment: NSTextLayoutFragment) -> CGRect {
        guard let line = fragment.textLineFragments.first, !text.isEmpty else { return .null }
        let size = (text as NSString).size(withAttributes: [.font: font])
        let baseline = line.typographicBounds.minY + line.glyphOrigin.y
        return CGRect(x: line.typographicBounds.minX + line.glyphOrigin.x,
                      y: baseline - font.ascender,
                      width: size.width, height: size.height)
    }

    static func draw(_ text: String, font: UIFont, color: UIColor,
                     in rect: CGRect, at origin: CGPoint) {
        guard !rect.isNull else { return }
        (text as NSString).draw(at: CGPoint(x: origin.x + rect.minX, y: origin.y + rect.minY),
                                withAttributes: [.font: font, .foregroundColor: color])
    }
}

