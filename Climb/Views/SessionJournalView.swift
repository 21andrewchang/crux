import SwiftUI
import UIKit

/// The journal: one page of plain writing about the session, and nothing else.
///
/// The other three pages each have a shape. The check-in is a form, the session is a
/// tree of climbs and goes, the summary is counted. This one deliberately has none —
/// it is where the thing that does not fit any of those goes: how it felt, what you
/// noticed, the thing to try next week. Structure is what the rest of the note is for.
///
/// So it is a text view and a scroll view and that is the whole page. No blocks, no
/// markers, no attachments: a `\u{FFFC}` typed here would be a row pointing at nothing,
/// and the rows all live one page to the left.
struct SessionJournalView: View {
    @Bindable var session: ClimbSession
    /// Where the head of the note comes to rest — the line every page starts its
    /// content on, so the first line is under the pills rather than behind them.
    var topInset: CGFloat
    /// How much of the page the keyboard covers, which is what the room under the last
    /// line is measured off. Without it there is nowhere to scroll to and the line
    /// being typed sits under the keys.
    var keyboardHeight: CGFloat = 0
    var onChange: () -> Void = {}
    /// How far the page is scrolled from its own top. The head of the note travels on
    /// this, the same as it does over the session page.
    var onScroll: (CGFloat) -> Void = { _ in }
    /// The page taking or giving up the keyboard — what swaps the parked bar for the
    /// one that rides the keys.
    var onFocusChange: (Bool) -> Void = { _ in }
    /// Whether this is the page on screen.
    ///
    /// The pager builds all four at once, so `onAppear` here fires for a page nobody
    /// has turned to yet — and a page that takes the keyboard on appearance would take
    /// it while you are reading the summary next door. Arriving is this going true.
    var isCurrent: Bool = true

    @State private var isFocused = false
    /// What was on the page the last time it was written off.
    ///
    /// A save here is not free — it reconciles the note's attempts and then writes the
    /// store, on the main thread, and the store is CloudKit-backed. Leaving the journal
    /// did that unconditionally, which put the whole of it inside the page transition:
    /// swipe off a journal you had only read and the swipe stalled for the length of a
    /// save that had nothing to write. So the page remembers what it last saved and
    /// says nothing when the answer has not changed.
    @State private var saved: String?

    /// The page's own type. Body rather than the footnote a clip's note is set in: this
    /// is somewhere you write paragraphs, and a page of footnote is a page you skim
    /// instead of reading.
    private static let font = UIFont.preferredFont(forTextStyle: .body)

    /// Air between the head of the note and the first line.
    ///
    /// The session page starts its first row right under the pills, and it is right to:
    /// the rows are a list and a list starts at the top. A page of writing is not a
    /// list — the first line is the only thing on it for a while, and printed hard
    /// against the pills it reads as part of the header rather than as the start of the
    /// page.
    private static let firstLineLead: CGFloat = 10

    /// What the keyboard covers, or the parked bar when it is down — the same two
    /// numbers the session page measures its bottom room off.
    private var obscuredBottom: CGFloat {
        max(keyboardHeight, SessionBlockView.parkedBarClearance)
    }

    /// Writes the page off, if there is anything to write off.
    private func save() {
        guard saved != session.reviewText else { return }
        saved = session.reviewText
        onChange()
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Color.clear.frame(height: topInset + Self.firstLineLead)
                ZStack(alignment: .topLeading) {
                    // Behind the field rather than inside it: a `UITextView` has no
                    // notion of a placeholder, and this way it is set in the page's own
                    // type instead of in whatever the text view would allow.
                    if session.reviewText.isEmpty {
                        Text(NoteTab.journal.placeholder ?? "")
                            .font(Font(Self.font))
                            .foregroundStyle(Color.dim)
                    }
                    AccessoryTextView(text: $session.reviewText,
                                      font: Self.font,
                                      ink: UIColor(Color.paper),
                                      isFocused: $isFocused,
                                      // The commit fires when the page is left, since
                                      // Return no longer ends the edit.
                                      onCommit: save,
                                      takesNewlines: true,
                                      capitalization: .sentences)
                }
                // Enough empty page under the words to scroll the last line clear of
                // the keyboard. A page that ends where its text does clamps its scroll
                // at the bottom, which is how a caret ends up pinned behind the keys.
                //
                // Tappable: the field is only as tall as its words, and everything under
                // the last line is page you would reasonably aim at to get back to
                // writing after putting the keyboard down.
                Color.clear
                    .frame(height: obscuredBottom + 160)
                    .contentShape(.rect)
                    .onTapGesture { isFocused = true }
            }
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollIndicators(.hidden)
        // The keyboard goes down under the finger that drags the page, the way it does
        // everywhere else in the note.
        .scrollDismissesKeyboard(.interactively)
        .onScrollGeometryChange(for: CGFloat.self) { geometry in
            geometry.contentOffset.y + geometry.contentInsets.top
        } action: { _, distance in
            onScroll(distance)
        }
        // An empty journal opens with the caret in it; one with writing in it does not.
        //
        // The difference is what the page is for at that moment. Nothing written means
        // you turned to this page to write — the keyboard is the next thing you were
        // going to ask for either way. Something written means you turned to it to read
        // what you wrote, and a keyboard that comes up uninvited covers half of it and
        // puts a caret in the middle of a paragraph you were not editing.
        //
        // `initial: true` because the note can open straight onto this page.
        .onChange(of: isCurrent, initial: true) { _, current in
            guard current else {
                // The keyboard belongs to the page it was raised on. Swiping away
                // without this leaves it up over whatever is next door.
                isFocused = false
                return
            }
            if session.reviewText.isEmpty { isFocused = true }
        }
        .onAppear { if saved == nil { saved = session.reviewText } }
        .onChange(of: isFocused) { _, focused in
            onFocusChange(focused)
            // Written off as the page is left rather than on every keystroke: the text
            // is bound straight to the model, so what a save buys is the reconcile, and
            // that has nothing to do until the typing stops.
            if !focused { save() }
        }
        .onDisappear {
            isFocused = false
            save()
        }
    }
}
