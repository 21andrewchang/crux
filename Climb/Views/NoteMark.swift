import UIKit

/// The mark drawn beside a clip's note in the session, and the room its card leaves
/// underneath. Not `ClipMark`, which is a mark on the scrubber's timeline.
///
/// This was `BookmarkLayoutFragment`, an `NSTextLayoutFragment` that painted the card
/// and the little bubble inside the editor's text layout. The drawing is gone with the
/// editor — the block row draws its own — and what is left is the measurements the
/// SwiftUI row squares itself off.
///
/// Called a clip rather than a bookmark because that is what it is: the app has said
/// "clip" everywhere else for a long time.
enum NoteMark {
    private static let icon: UIImage = {
        let config = UIImage.SymbolConfiguration(pointSize: 15, weight: .semibold)
        // A comment bubble: the clearest "there is a note here" glyph SF Symbols has.
        // Neutral rather than tinted — every clip carries the identical mark, so a
        // colour was distinguishing nothing and ran a second colour system down the
        // margin against the climb dots, which are referential and have no other carrier.
        return UIImage(systemName: "bubble.left.fill", withConfiguration: config)!
    }()

    static var iconSize: CGSize { icon.size }

    /// A step in off the page's margin — the mark labels the clip rather than being
    /// the first letter of it, and standing dead on the edge it read as one.
    static let iconLead: CGFloat = 5

    /// Room under the last line of a note, inside the card.
    static let cardBottomPadding: CGFloat = 8
}

/// The coloured dot at the head of a climb's name, as measurements.
///
/// Was `ClimbHeaderLayoutFragment`, which drew the dot into the editor's text layout.
/// The heading row draws its own dot now; these are what it places it by.
enum ClimbDot {
    static let side: CGFloat = 10
    /// A step in off the margin, so the dot sits under the title's own left edge.
    static let lead: CGFloat = 2.5
    /// The lane the dot occupies, name included — what the text after it is indented by.
    static let gutter: CGFloat = lead + side + 6
}
