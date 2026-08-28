import UIKit

/// The note's format: the marker characters a page's prose is written in, the type the
/// rows are set in, and the two rules about names.
///
/// This was an eleven-hundred-line converter — the thing that turned a session into an
/// `NSAttributedString` full of attachment views and back again. It went with
/// `NoteEditor`. A session is a tree of `NoteBlock`s drawn as real rows now, and none
/// of it needs an `NSTextStorage`.
///
/// The markers outlived the text view, and have to: they are still the on-disk shape of
/// every note written before the tree, and `ClimbSession.documentLines(for:)` renders
/// the tree back into them so that one reader serves both.
enum NoteDocument {
    // MARK: Markers
    //
    // A page's prose carries its structure as one invisible character at the head of a
    // line. Nothing types these — they are written by the parser and read by it, and by
    // everything that asks a session which climbs are in it.

    /// Where an attempt's row sits. The object replacement character, which is what
    /// `NSAttributedString` used for an attachment — the format outlived the text view.
    static let attachmentMarker = "\u{FFFC}"

    /// A climb heading.
    static let headingMarker = "\u{FFF9}"

    /// A folder heading, under the name it was written with — see `NoteBlock.Kind.folder`.
    static let sectionMarker = "\u{FFFA}"

    /// Filler a heading's line carried so that it had a character to be styled on.
    /// Rides along at the end of a name, which is why every read goes through
    /// `headingName`.
    static let headingFiller = " "

    /// A heading's name as it reads: the line's text with its break, its surrounding
    /// space, and any filler taken off.
    static func headingName(_ line: String) -> String {
        // The zero-width kind is gone from new notes but may sit in one already saved.
        line.replacingOccurrences(of: "\u{200B}", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: Type
    //
    // The rows are SwiftUI now, but they are set to these: a climb's name and a
    // folder's are the size they have always been, and a clip's note is still a footnote.

    static let headerFont = UIFont.systemFont(ofSize: 18, weight: .semibold)
    static let sectionFont = UIFont.systemFont(ofSize: 25, weight: .bold)
    static let quoteFont = UIFont.preferredFont(forTextStyle: .footnote)

    /// How far a climb's name is held off full white. The name labels what is under it
    /// rather than being a thing to read on its own — and "Blue V4" already says blue,
    /// so the dot at the head of the line carries the colour and the text does not.
    static let headerTintAlpha: CGFloat = 0.85

    // MARK: Metrics

    /// Text sits flush with the title, at the page's own margin, wherever it is filed.
    static let textIndent: CGFloat = 0

    /// The room a heading keeps under itself, before the first line of what it heads.
    static let headingSpacing: CGFloat = 10

    /// Air above a folder heading — the largest break a note has. The climbs under the
    /// one before it run right up to where the next starts; this gap is what says the
    /// list ended rather than carried on.
    static let sectionHeadingLead: CGFloat = 36

    /// The gap a row leaves before the next one.
    static let blockLead: CGFloat = 2

    /// The slack a row's line leaves under its card: the block sits on the baseline and
    /// the body font's descent hangs below it as nobody's-space.
    static let rowDescent: CGFloat = ceil(-UIFont.preferredFont(forTextStyle: .body).descender)

    /// Where a clip's note starts, measured off the mark beside it rather than guessed:
    /// flush with the row's name above it, a clear step past the mark's edge.
    static let bookmarkGutter: CGFloat = NoteMark.iconLead + NoteMark.iconSize.width + 9

    /// Trailing space under a note's last line — the card's own bottom padding plus the
    /// slack a row leaves under it.
    static let quoteEndSpacing: CGFloat = NoteMark.cardBottomPadding + rowDescent

    /// Marks the run of text that is an attempt's own notes.
    static let noteQuote = NSAttributedString.Key("climbNoteQuote")

    // MARK: What an empty thing says

    /// What an unnamed heading shows: the thing it is, rather than an example of one.
    /// There were two sets of these — these, and worked examples the walkthrough asked
    /// for by name. The walkthrough is gone.
    static let newSectionPlaceholder = "New Folder"
    static let newClimbPlaceholder = "New Climb"

    static var sectionExample: String { newSectionPlaceholder }
    static var climbExample: String { newClimbPlaceholder }

    /// What the header shows while a session is unnamed.
    static let titlePlaceholder = "Workout Name"

    // MARK: Names

    /// Where one word ends and the next begins, for title-casing. Wider than
    /// whitespace: a climb's name is as likely to be broken by a slash or a dash.
    private static let wordBreaks: CharacterSet = {
        var set = CharacterSet.whitespacesAndNewlines
        set.formUnion(CharacterSet(charactersIn: "-–—/\\([{\"“·,;:"))
        return set
    }()

    /// Title-cases a name — the session's, or a heading's.
    ///
    /// Raised a letter at a time rather than by `capitalized`, which lowers everything
    /// else: "Blue V4" has to stay "Blue V4" rather than passing through "blue v4".
    /// Only single-UTF-16 uppercase forms are taken, so nothing grows a character on
    /// the way through.
    static func capitalizedName(_ name: String) -> String {
        var raised = ""
        var startsWord = true
        for scalar in name.unicodeScalars {
            let letter = String(scalar)
            let upper = letter.uppercased()
            raised += (startsWord && upper.utf16.count == 1) ? upper : letter
            startsWord = wordBreaks.contains(scalar)
        }
        return raised
    }
}
