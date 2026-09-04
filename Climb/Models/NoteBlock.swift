import Foundation
import SwiftData

/// One thing in a note: a section, a climb, an attempt, or a paragraph.
///
/// The note used to be a string that its own structure was guessed from — a climb was
/// a `\u{FFF9}` sentinel on a line, and which climb an attempt belonged to was
/// whichever heading happened to sit above it in the text. This is that structure
/// written down: a block knows its parent, so grouping is a pointer rather than a scan,
/// and moving a climb carries its attempts because they hang off it.
///
/// The tree is at most three deep — section → climb → leaf — which is the shape the
/// old fold logic already scanned for. Nothing nests further: a section holds climbs
/// and prose, a climb holds attempts and prose, and neither holds another of itself.
@Model
final class NoteBlock {
    var id: UUID = UUID()

    /// `Kind.rawValue`. Stored raw so a block written by a later build — one that
    /// knows a kind this one doesn't — loads as `.prose` instead of failing.
    var kindRaw: String = Kind.prose.rawValue

    /// Position among its siblings. Explicit rather than leaning on the relationship
    /// array's order, which SwiftData does not promise to keep.
    var order: Int = 0

    /// The block's own words: a section or climb's name, or a paragraph. Empty for an
    /// attempt, whose text is the attempt's — this is the only place text lives, and
    /// the only place a caret can go.
    var text: String = ""

    /// Whether this block's children are drawn. A fold is now nothing but this: the
    /// children aren't rendered. No hidden text, so no caret can land in them.
    ///
    /// Persisted, and the only thing that changes it is someone tapping a heading.
    /// Sections and climbs open by default; an attempt starts shut — see `init`.
    var isFolded: Bool = false

    /// Which page of the note this block is on. `NoteTab.rawValue`; only meaningful on
    /// a top-level block, since a child is on whatever page its parent is.
    var tabRaw: Int = NoteTab.session.rawValue

    var parent: NoteBlock?

    /// Cascade: a climb taken out of the note takes its attempts' blocks with it. The
    /// `Attempt` records themselves are not touched — those are deleted deliberately,
    /// through the confirmation, because a recording cannot be made again.
    /// Optional for CloudKit's sake — see `ClimbSession.blockList`. `childList` is the
    /// one to read.
    @Relationship(deleteRule: .cascade, inverse: \NoteBlock.parent)
    var children: [NoteBlock]? = []

    /// The children, as a list rather than as a maybe.
    var childList: [NoteBlock] {
        get { children ?? [] }
        set { children = newValue }
    }

    /// Set on top-level blocks only; a child reaches the session through its parent.
    var session: ClimbSession?


    /// The go this block stands for, for an `.attempt`.
    ///
    /// The inverse is `Attempt.block`, and it is not optional decoration: CloudKit
    /// refuses a model with a one-sided relationship outright, and because the store
    /// falls back to unsynced rather than crashing, the refusal was silent — sync was
    /// simply never happening. Declared here, on the side that owns the edge.
    @Relationship(inverse: \Attempt.block)
    var attempt: Attempt?

    /// The goes taken under this focus, for a `.focus`. Empty on every other kind.
    ///
    /// `.nullify`, and this is the one delete rule on the model that is not a matter
    /// of taste: cascade here would mean deleting a line of the note deletes the
    /// recordings taken under it, and a recording cannot be made again. A focus
    /// deleted leaves its goes exactly where they are — they keep `focusText`, which
    /// is why the words are written onto the attempt as well as pointed at.
    ///
    /// Optional for CloudKit's sake, like every other to-many here.
    @Relationship(deleteRule: .nullify, inverse: \Attempt.focusBlock)
    var goes: [Attempt]? = []

    /// The goes, as a list rather than as a maybe.
    var goList: [Attempt] {
        get { goes ?? [] }
        set { goes = newValue }
    }

    /// Whether a go has already been taken under this focus.
    ///
    /// A focus covers one go — the next one — and is spent once that go exists. It is
    /// not a heading that everything after it belongs to: you decide a thing, you try
    /// it, and the next go is a new decision even when it is the same words. A go
    /// deleted or retaken hands the focus back, since the go it was spent on is no
    /// longer in the note.
    var isSpent: Bool { goList.contains { $0.deletedAt == nil } }

    init(kind: Kind, tab: NoteTab = .session, order: Int = 0, text: String = "") {
        self.id = UUID()
        self.kindRaw = kind.rawValue
        self.tabRaw = tab.rawValue
        self.order = order
        self.text = text
        // An attempt starts shut and everything else starts open. A go is a row plus
        // whatever was written under it, and the row is the part you scan — a session
        // with twenty attempts open is a page you have to scroll past rather than read.
        // A climb is the opposite: it is the thing you came to the page for.
        self.isFolded = kind == .attempt
    }

    /// What a block is. Raw strings rather than an integer so a store dumped to SQL
    /// reads without a lookup table.
    enum Kind: String {
        /// The largest break a note has — "Warmup". Holds climbs and prose.
        ///
        /// Stored as `"section"` on every row written before it was called a folder;
        /// `Kind.stored(_:)` is what reads those back, so the rename cost no data.
        case folder
        /// A problem worked. Holds attempts and prose. A climb *is* its heading — the
        /// name written here — and nothing else points at it.
        case climb
        /// One go, drawn as the inline row. Holds nothing.
        case attempt
        /// A written line. Holds nothing.
        case prose
        /// What you are trying on the next go. Holds nothing.
        ///
        /// Appended, never inserted: `kindRaw` is a stored string and an older build
        /// reads a kind it does not know as `.prose`, so a focus written today comes
        /// back as the line of text it says rather than as nothing at all.
        case focus

        /// What was written in the column, read back under today's names.
        ///
        /// A folder's rows say `"section"` — that is what the kind was called when they
        /// were written, and renaming a case does not go back and rewrite a database.
        /// A row edited from here on stores `"folder"`; both read the same, which is the
        /// whole job. Anything genuinely unrecognised is prose, because a block is
        /// always *something* on the page.
        static func stored(_ raw: String) -> Kind {
            if let known = Kind(rawValue: raw) { return known }
            return raw == "section" ? .folder : .prose
        }
    }

    /// Unknown kinds read as prose: a block is always *something* on the page, and a
    /// paragraph is the kind that loses the least by being wrong.
    var kind: Kind {
        get { Kind.stored(kindRaw) }
        set { kindRaw = newValue.rawValue }
    }

    /// The retired warm-up page reads as the session page, which is what it was
    /// merged into. That is not only belt-and-braces for a block
    /// `ClimbSession.mergeWarmUpIfNeeded` has not reached yet — it is also what a block
    /// written by a *later* build, on a page this one has never heard of, falls back to,
    /// which is better than it vanishing off every page at once.
    var tab: NoteTab {
        get { NoteTab(rawValue: tabRaw) ?? .session }
        set { tabRaw = newValue.rawValue }
    }

    /// Whether this kind can hold anything. Only the two heading kinds group.
    var groups: Bool { kind == .folder || kind == .climb }

    /// The children in the order they are written, which is the order they are drawn.
    var orderedChildren: [NoteBlock] {
        childList.sorted { $0.order < $1.order }
    }

}

extension NoteBlock {
    /// The attempt block standing for `id`, anywhere under these roots.
    static func find(attempt id: UUID, under roots: [NoteBlock]) -> NoteBlock? {
        for block in roots {
            if block.kind == .attempt, block.attempt?.id == id { return block }
            if let found = find(attempt: id, under: block.orderedChildren) { return found }
        }
        return nil
    }

    /// This go's number within its own climb — "Attempt 3" of Blue V4, not the 23rd
    /// attempt of the session. Counted off the tree, which is the only thing that
    /// knows which climb a go belongs to now.
    var attemptOrdinal: Int {
        guard let siblings = parent?.orderedChildren else { return 1 }
        let attempts = siblings.filter { $0.kind == .attempt }
        return (attempts.firstIndex { $0.id == id } ?? 0) + 1
    }
}
