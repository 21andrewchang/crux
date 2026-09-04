import Foundation

/// The four pages a session note is written across.
///
/// A session runs in the same order every time — how you turned up, what you climbed,
/// what it added up to, what you make of it — so the note is four documents rather
/// than one long scroll. Each tab holds its own text and its own attachments; the
/// title above them belongs to the session, not to any one page.
///
/// There used to be a warm-up page between the check-in and the main one. Folders took
/// that job: a warm-up is a folder at the top of the session, the same as any other
/// break in it, and once it could be that, a whole tab whose only meaning was "the bit
/// before the real bit" was a page you had to swipe past to log a go. The two are one
/// page now, and the slot it freed is the journal.
///
/// `rawValue` is what a block's `tabRaw` stores, so the numbers are never reused: the
/// warm-up's `1` is retired rather than handed to something else, and
/// `ClimbSession.mergeWarmUpIfNeeded` is what carries the notes written on it over.
/// The order here is the order the pages are swiped through.
enum NoteTab: Int, CaseIterable, Identifiable, Hashable {
    case checkIn = 0
    /// Everything climbed. `2` because this is the old main page under a new name —
    /// every block already filed on it stays exactly where it is.
    case session = 2
    /// Counted rather than written: `3`, which the old review page had.
    case summary = 3
    /// Plain writing about the session. New page, new number.
    case journal = 4

    var id: Int { rawValue }

    /// What the tab says on its pill.
    var title: String {
        switch self {
        case .checkIn: "Check-in"
        case .session: "Session"
        case .summary: "Summary"
        case .journal: "Journal"
        }
    }

    /// Whether this page is drawn from the note's structure rather than typed into as
    /// a document.
    ///
    /// Only the session page. You walk up to a climb, you pull on, you write down what
    /// happened — that is the one page a session is actually logged on. The check-in is
    /// a form, the summary is counted, and the journal is plain prose; each of those
    /// three has its own view.
    var usesBlocks: Bool { self == .session }

    /// Whether the readiness card opens this page. Only the check-in's — the card is
    /// the reason that tab exists.
    var showsCheckIn: Bool { self == .checkIn }

    /// Whether the page keeps its scroll position for the head of the note to travel
    /// back to. The two pages that are scrolled through and report how far: the session
    /// and the journal. The check-in holds still, and the summary is one screen.
    var parksScroll: Bool { self == .session || self == .journal }

    /// Whether the page scrolls at all.
    ///
    /// Every page but the check-in's. The others are written into or read down and grow
    /// past the screen. The check-in is not a document — it is one card, sized to fit,
    /// and it holds still: drag it and nothing moves.
    ///
    /// That is not only about feel. A row you answer by dragging cannot live on a
    /// page that scrolls, because the two want the same gesture and the scroll wins
    /// every ambiguous one. Holding the page still is what buys the rows their drag.
    var scrolls: Bool { self != .checkIn }

    /// Whether the page can be written into. Only the journal: the session page has no
    /// caret on it at all, the check-in is a form, and the summary is counted.
    var editable: Bool { self == .journal }

    /// Whether the page's content sits in the middle of the screen rather than at the
    /// top of it. Only the check-in's: it is one card of a known size on a page that
    /// does not scroll, so there is no reason for it to hang off the top edge with the
    /// rest of the screen empty under it.
    var centersContent: Bool { self == .checkIn }

    /// Whether an empty page here says what the bar's buttons do. Only the session
    /// page: the hints are about recording climbs, which is what that page is for.
    var showsHints: Bool { self == .session }

    /// What an empty page says behind its first line. Nothing on the check-in page:
    /// the card is already sitting on its first line, and a placeholder would be drawn
    /// straight over it. Nothing on the summary either, which is never empty and never
    /// typed into.
    ///
    /// The journal's is a question rather than a label. An empty journal comes up with
    /// the caret already in it — see `SessionJournalView` — so there is nothing to
    /// instruct; what is left to do is ask, and a question is the thing a blank page is
    /// worst at supplying for itself.
    var placeholder: String? {
        switch self {
        case .checkIn, .summary: nil
        case .session: "The session"
        case .journal: "How was today's session?"
        }
    }
}
