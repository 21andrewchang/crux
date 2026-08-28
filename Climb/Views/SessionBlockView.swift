import SwiftUI
import SwiftData
import UIKit

/// The main page, rendered from the note's structure instead of from its prose.
///
/// Nothing here is a text field. A climb is a row you tap, an attempt is a card you
/// tap, and the caret does not exist on this page at all — which is the whole point.
/// Adding to a climb in the middle of the session is opening that climb and adding to
/// it, rather than getting a cursor to the right place in a document.
///
/// Read-only against the tree for now: this is the side-by-side, built to answer
/// whether the structured page still reads like the note you liked before anything
/// else gets built on it.
struct SessionBlockView: View {
    let session: ClimbSession
    /// Which page's blocks this is. The warm-up and the main page are the same view
    /// over two filings of the same tree — see `NoteTab.usesBlocks`.
    let tab: NoteTab
    var topInset: CGFloat = 0
    /// Record a go on this climb. Handed up so capture stays where it already lives.
    var onRecord: (NoteBlock) -> Void
    var onOpenAttempt: (UUID) -> Void
    var onDeleteAttempt: (UUID) -> Void
    /// A tapped clip: open the attempt with its video at that moment.
    var onSeekAttempt: (UUID, TimeInterval) -> Void
    /// The heading being added, if any: `.folder`, `.climb`, or nothing.
    ///
    /// One draft, not one per kind. Two independent flags meant pressing New Climb with
    /// a New Folder already open added a second row and left the first sitting there
    /// empty — two carets' worth of intent on screen for one decision. As a single kind
    /// the second press is what it obviously means: the row you are already typing into
    /// changes what it is going to be, keeping its name and its caret.
    ///
    /// A draft is a row on the page with a field in it and no block behind it until it
    /// is named. This used to be a sheet, and a sheet is the wrong shape for it: you
    /// leave the page to add a row to the page, you cannot see where the row will land,
    /// and committing is a trip to a toolbar while your hands are on the keyboard.
    @Binding var draftKind: NoteBlock.Kind?
    /// The same answer as `draftKind`, as an object — see `commitDraft`, which is the
    /// one place that has to be able to trust it.
    let draftBox: DraftBox
    /// The words typed into that row so far. The note owns them — see
    /// `SessionDetailView.draftText` — because the bar has to be able to finish a draft
    /// from outside the page: pressing the camera with a focus half-written has to land
    /// the card before the camera opens, and words the page keeps to itself are words a
    /// button press can only throw away.
    @Binding var draftName: String
    /// The climb the open draft belongs under — the one the caret was in when the bar
    /// was pressed.
    ///
    /// A draft used to be drawn at the foot of the page always, whatever you were doing
    /// when you asked for it. For a climb that is right: a new problem comes after the
    /// last one. For a focus it is two bugs in one. The card appeared a screenful away
    /// from the climb it was about, so the keyboard dropped rather than travelling to a
    /// row nothing had built yet — press Focus while naming a climb and the note simply
    /// went quiet. And what it committed to landed under the *last* climb on the page
    /// rather than the one you were on.
    ///
    /// A focus is about the go you are about to take on the climb you are on, so it is
    /// drawn there and filed there. Nil is the foot of the page, which is where a focus
    /// asked for with the keyboard down still belongs.
    @Binding var draftAnchor: UUID?
    /// Writes the draft for real: what it is, what it says, and the climb it was asked
    /// for from — which is where a focus is filed. Called only when there is something
    /// to write.
    var onCreateDraft: (NoteBlock.Kind, String, NoteBlock?) -> Void
    /// Takes a climb off the page. Asked for from the heading's own menu.
    var onDeleteClimb: (NoteBlock) -> Void
    /// Takes a folder off the page and leaves its climbs where it was.
    var onUngroupSection: (NoteBlock) -> Void = { _ in }
    /// Takes any other block off the page — today only a focus, which deletes itself
    /// when it is left empty.
    var onDeleteBlock: (NoteBlock) -> Void = { _ in }
    /// Puts a block somewhere else: under `parent` — a climb, a section, or the page
    /// itself when nil — following the sibling `after` names, or at the head of that
    /// group when *that* is nil. The page works out where; the session owns the edit.
    var onMoveBlock: (NoteBlock, NoteBlock?, UUID?) -> Void = { _, _, _ in }
    /// A row the bar has asked to put the caret in — today always the draft. Cleared as
    /// soon as it has been used: a card you come back to later is opened by tapping it,
    /// not by this.
    @Binding var caretWanted: UUID?
    /// How much of the page the keyboard covers right now. The room under the last
    /// row is measured off this, the way `NoteTextView.updateBottomInset` did it —
    /// without it the page has nowhere to scroll to and the thing being typed into
    /// stays under the keyboard.
    var keyboardHeight: CGFloat = 0
    /// How far the page has been scrolled from its own top, zero at rest. The head of
    /// the note — name and pills both — travels on this, so without it the header sits
    /// still and the page slides underneath it instead of moving with it.
    var onScroll: (CGFloat) -> Void = { _ in }
    /// A place on this page that has been asked for by name — a climb, a go, a focus —
    /// and what to call when it has been arrived at.
    ///
    /// Handed in only to the page it names. Search is the one caller: a result is not a
    /// note, it is somewhere inside one, and opening it has to mean landing there. Until
    /// this existed the note opened at the top and you did the finding a second time by
    /// hand, which made every result that was not a go a signpost rather than an answer.
    var reveal: NoteReveal?
    var onRevealed: () -> Void = {}

    /// Folds live on the block now, so a climb you shut stays shut — across a scroll,
    /// a tab change, a relaunch. `NoteBlock.isFolded` was already there and already
    /// persisted; this page was keeping its own `Set<UUID>` beside it and throwing it
    /// away on every appearance.
    ///
    /// Nothing folds itself any more either. An ended session used to come back with
    /// every climb shut, on the argument that a finished page reads better as the list
    /// of problems worked than as the whole log of them — but it also meant the note
    /// you had just spent an hour writing was hidden the moment you stopped, and every
    /// fold you had set yourself was overwritten on the way. Default open, and the only
    /// thing that closes a climb is you closing it.

    /// The heading being named, if any. `nil` is nobody; `draftID` is the section
    /// being added, which has no block of its own yet.
    ///
    /// Plain `@State`, and it has to be. This was `@FocusState`, which looks like the
    /// right tool and is not: SwiftUI *owns* a `@FocusState`, and it drives one back to
    /// nil the moment it points at a value no `.focused(_:equals:)` in the tree claims.
    /// Nothing on this page has ever called `.focused` — the fields are UIKit, and
    /// `AccessoryTextField` asks for the caret itself — so every write here was undone
    /// before the next update could read it. Setting a draft's id focused it for one
    /// frame and then unfocused it; tapping a field made it first responder, wrote its
    /// id, had the write reverted, and was told to resign on the very next pass. Which
    /// is exactly the symptom: the keyboard flashing and dying, on every field, always.
    @State private var namingHeading: UUID?

    /// A row the page is still travelling to, which is therefore not allowed the caret
    /// yet.
    ///
    /// Two movements in a row rather than two at once. A field taking the caret is what
    /// raises the keyboard, and UIKit scrolls a first responder clear of the keys on its
    /// own — so a row asked for from the bar got both: the page's own travel to the
    /// reading strip, and UIKit's shove landing on top of it a few frames later. Two
    /// scrolls that disagree about where the row goes read as a hiccup, because that is
    /// what they are.
    ///
    /// So the travel happens first, against a page already laid out for a keyboard that
    /// has not arrived (see `expectedKeyboard`), and the caret is handed over when the
    /// page gets there — by which time the row is where it belongs and UIKit has nothing
    /// left to correct.
    ///
    /// Only ever set for a row asked for from the bar. A row you tapped is first
    /// responder in UIKit before SwiftUI hears about it, and holding that back would put
    /// the keyboard straight back down.
    @State private var seating: UUID?

    /// What the rows see. The caret is held back while the page is travelling to the row
    /// that is going to get it; writes go straight through, because a field setting this
    /// is announcing a tap it has already taken, not asking for one.
    private var caret: Binding<UUID?> {
        Binding(get: { seating == nil ? namingHeading : nil },
                set: { namingHeading = $0 })
    }

    /// How the page travels to a row it is about to put the caret in. Quick, because a
    /// keyboard is waiting behind it.
    private static let caretTravel: Animation = .snappy(duration: 0.26)

    /// The row that has just been arrived at, lit for as long as it takes to see it.
    @State private var flashing: UUID?

    /// What is in the air right now, if anything. Set the moment a row is lifted and
    /// read by the page's drop delegate, which is how the page knows whether the finger
    /// over it is carrying a climb — the thing that slots between rows — or a card,
    /// which joins one. Left set after a drag that was cancelled rather than dropped;
    /// nothing is drawn from it on its own, so a stale one costs nothing.
    @State private var lifted: UUID?

    /// Where what you are holding would land if you let go now. Nil whenever nothing is
    /// over the page, which is also what takes the line and the highlight back off it.
    @State private var landing: Landing?

    /// Rows that have gone as far as the page is concerned, and are still in the store
    /// until it is worth writing that down.
    ///
    /// The two halves of taking a row off the page cost wildly different amounts. Not
    /// drawing it is a layout pass; deleting it is a store write and a save, which used
    /// to land under a moving finger and wear the whole scroll. So they happen at
    /// different times — the row stops being drawn the instant it is walked away from,
    /// and the writing down waits for the page to stand still. Waiting for both is what
    /// left a dead card sitting there for the length of a deceleration.
    ///
    /// Ids rather than blocks: what is held is the intention, and the block is looked up
    /// again when it is acted on — by then it may have been typed into, taken back up,
    /// or already off the page by some other route.
    @State private var retiring: [UUID] = []

    /// Whether the page is moving under its own steam or a finger's. Every scroll phase
    /// but idle counts, an animated `scrollTo` included.
    @State private var isScrolling = false

    /// Every drawn row's frame, in the column's own coordinates — what the drop is hit
    /// tested against, since a drop reports a point and nothing else.
    ///
    /// Collected only while something is lifted. A `GeometryReader` behind every row
    /// republishes on every frame of every scroll, and the page does far more scrolling
    /// than dragging.
    @State private var rowFrames: [UUID: CGRect] = [:]

    /// The column's coordinate space. The frames above and the point a drop reports
    /// have to be measured against the same thing or the line draws somewhere else.
    private static let pageSpace = "notePage"

    /// A place a climb can slot into: a boundary between two siblings, somewhere on the
    /// page or inside a section.
    ///
    /// `after` is the sibling it would follow — nil for the head of its group. Stated
    /// as "after this one" rather than as an index because the page is rebuilt between
    /// the drag and the drop, and an index into a list that has moved means nothing.
    private struct Slot: Equatable {
        /// The middle of the gap, not the top edge of the row under it. It used to be
        /// the edge, which put the whole of a 14- or 25-point join above the line and
        /// nothing below it — the line read as belonging to the row it was touching
        /// rather than to the space between two rows. The same number is what the
        /// finger is measured against, so aiming at a boundary now means aiming at the
        /// middle of the gap you can see.
        let y: CGFloat
        let parent: UUID?
        let after: UUID?
        /// A boundary that would put the held row back exactly where it already is.
        ///
        /// The two joins either side of a lifted row are one place, not two: dropping
        /// after the row above and dropping after the row itself both leave the page
        /// as it was. Drawn, they were two lines a row apart offering the same nothing.
        /// They stay in the list so the nearest-boundary arithmetic is unchanged, and
        /// are refused as a landing — over its own row nothing draws, nothing knocks,
        /// and letting go puts the row down where it started.
        let movesNothing: Bool
    }

    /// What a drop would do.
    private enum Landing: Equatable {
        /// A climb — or a focus over open page — slotting in at a boundary.
        case slot(Slot)
        /// A row joining the group it is dropped onto — a go onto a climb, or a climb
        /// onto a folder. The whole heading lights up, because what is being said is
        /// "into this", not "between these two".
        case join(UUID)
    }
    /// One id for the draft row whatever kind it is — which is what lets a folder turn
    /// into a climb without the caret, the scroll or the text going anywhere.
    ///
    /// Not private: the bar asks for the caret by id, through `caretWanted`, and a draft
    /// is one of the rows it can ask for.
    static let draftID = UUID()

    private let foldHaptic = UIImpactFeedbackGenerator(style: .light)

    /// Every vertical gap on the page, in one table.
    ///
    /// A gap belongs to the *boundary* between two rows, not to either of them. The
    /// rows used to hang their own top and bottom padding, so what you actually saw at
    /// any join was the sum of two numbers chosen independently by two views that could
    /// not see each other — and the sums were wrong in ways nobody could read off
    /// either view. A folded climb followed by a climb came to 7 while an open one with
    /// no goes in it came to 14, from the same pair, because they reached the boundary
    /// by different addition paths.
    ///
    /// One function, one number per join, and the rows carry no vertical padding at all.
    private enum Gap {
        /// The first row on the page, whatever it happens to be.
        ///
        /// A section used to be the only row that got this, on the reasoning that a
        /// heading needs air under the header and anything else can start flush. But
        /// the header does not move — so what changed was where the page began: a note
        /// opening on a climb sat a few points higher than one opening on a folder, and
        /// one opening on a focus higher still. The room belongs to the top of the
        /// page, not to what happens to be sitting in it.
        static let pageTop = NoteDocument.headingSpacing
        /// Before any section: the largest break the note has.
        static let beforeSection = NoteDocument.sectionHeadingLead
        /// A section and the first thing filed under it.
        static let underSection = NoteDocument.headingSpacing
        /// One climb to the next, open or folded — the gap does not depend on whether
        /// the climb above happens to be showing its goes.
        static let betweenClimbs: CGFloat = 14
        /// A climb's last go to the next climb's name: the end of a group.
        static let endOfGroup: CGFloat = 25
        /// A climb's name to its first go.
        static let climbToGo: CGFloat = 9
        /// One go to the next, stacked under the same climb.
        static let betweenGoes = AttemptBlockView.stackedGap
    }

    private func gap(after above: NoteBlock?, before below: NoteBlock) -> CGFloat {
        gap(after: above?.kind, before: below.kind)
    }

    /// The same table, read off kinds alone — because the draft row has no block yet
    /// and still sits at a join like every other row. It used to hang its own top
    /// padding instead, which is how a climb spawned 7 points under the row above and
    /// then dropped to the 14 or 25 the committed row was owed: the same boundary,
    /// measured two ways.
    private func gap(after above: NoteBlock.Kind?, before below: NoteBlock.Kind) -> CGFloat {
        guard let above else { return Gap.pageTop }
        return switch (above, below) {
        case (_, .folder): Gap.beforeSection
        case (.folder, _): Gap.underSection
        // A focus is the last thing under a climb as often as a go is — you come down,
        // you write what you are trying next, and then you walk to the next problem. So
        // it ends the group exactly the way a go does. Left out, it fell to the default
        // lead and the next climb's name sat right up against it.
        case (.attempt, .climb), (.focus, .climb): Gap.endOfGroup
        case (.climb, .climb): Gap.betweenClimbs
        case (.climb, .attempt): Gap.climbToGo
        case (.attempt, .attempt): Gap.betweenGoes
        // A focus sits in the column exactly as a go does. It is the same card at the
        // same width, and left on the default lead it tucked itself closer to the row
        // above than two goes ever sit to each other — which read as the focus
        // belonging to that one attempt rather than to the climb.
        case (.climb, .focus): Gap.climbToGo
        case (.attempt, .focus), (.focus, .attempt), (.focus, .focus): Gap.betweenGoes
        default: NoteDocument.blockLead
        }
    }

    /// The block being held, if anything is.
    private var liftedBlock: NoteBlock? { lifted.flatMap(block) }

    /// Every boundary the thing in the air could slot into, top to bottom.
    ///
    /// Read off the drawn rows rather than off the tree, because a boundary you cannot
    /// see is not one you can drop on: a folded section's children are not on the page,
    /// and neither are the rows scrolled off the end of it.
    ///
    /// What is being held decides how fine the boundaries are. A climb slots between
    /// groups only — a climb cannot hold another climb, so the joins inside one are not
    /// places it could go. A focus slots at *every* gap the page draws, including the
    /// ones between two goes, because a focus is about the go it sits in front of and
    /// putting it there is the whole point.
    private var slots: [Slot] {
        liftedBlock?.kind == .focus ? fineSlots : groupSlots
    }

    /// The joins between groups: a row on the page itself, or one filed straight under
    /// a section.
    ///
    /// "After X" and "before the next sibling" are the same boundary, so only the
    /// *before* of each group-level row is listed — every join is covered exactly once,
    /// which is what stops two slots a pixel apart from fighting over the finger. The
    /// one boundary with no row after it is the end of the page, added last.
    private var groupSlots: [Slot] {
        var out: [Slot] = []
        var previous: [UUID?: UUID] = [:]
        for (index, block) in rows.enumerated() {
            guard block.parent == nil || block.parent?.kind == .folder,
                  let frame = rowFrames[block.id] else { continue }
            let parent = block.parent?.id
            let after = previous[parent]
            // The gap drawn above this row, off the same table the page laid it out
            // with — the line cannot be centred in a join it is guessing the size of.
            let lead = gap(after: index > 0 ? rows[index - 1] : nil, before: block)
            out.append(Slot(y: frame.minY - lead / 2,
                            parent: parent,
                            after: after,
                            movesNothing: block.id == lifted || (after != nil && after == lifted)))
            previous[parent] = block.id
        }
        if let last = rows.last, let frame = rowFrames[last.id] {
            // Nothing under the end of the page to measure against, so it takes the
            // join it would become: the room a climb landing there would be given.
            let after = roots.last?.id
            out.append(Slot(y: frame.maxY + gap(after: last.kind, before: .climb) / 2,
                            parent: nil,
                            after: after,
                            movesNothing: after != nil && after == lifted))
        }
        return out
    }

    /// Every gap on the page, each one meaning the place directly under the row above
    /// it — which is how a focus finds its way in front of one particular go.
    ///
    /// Depth comes from the row above, not the row below. Under an open heading means
    /// the first thing inside it; under anything else means beside it. That is one
    /// meaning per gap and no two slots on the same pixel, and it makes the gap at the
    /// end of a climb's goes read as "last thing on this climb" rather than as "loose
    /// on the page between two climbs" — which is the one everybody aims at. Getting a
    /// focus back out to the page is `Take out of climb` on its menu, which is a thing
    /// you mean rather than a millimetre you have to hit.
    private var fineSlots: [Slot] {
        var out: [Slot] = []
        for (index, block) in rows.enumerated() {
            guard let frame = rowFrames[block.id] else { continue }
            let above = index > 0 ? rows[index - 1] : nil
            let place = place(under: above)
            out.append(Slot(y: frame.minY - gap(after: above, before: block) / 2,
                            parent: place.parent,
                            after: place.after,
                            movesNothing: block.id == lifted || above?.id == lifted))
        }
        if let last = rows.last, let frame = rowFrames[last.id] {
            let place = place(under: last)
            out.append(Slot(y: frame.maxY + gap(after: last.kind, before: .focus) / 2,
                            parent: place.parent,
                            after: place.after,
                            movesNothing: last.id == lifted))
        }
        return out
    }

    /// The place directly under a drawn row: the head of it when it is an open heading,
    /// the sibling slot beside it otherwise. Nil row means the head of the page.
    private func place(under row: NoteBlock?) -> (parent: UUID?, after: UUID?) {
        guard let row else { return (nil, nil) }
        if row.groups, !row.isFolded { return (row.id, nil) }
        return (row.parent?.id, row.id)
    }

    /// The climb whose group a point falls in: the last row that starts at or above it,
    /// and then the climb that row belongs to. Nil over a section, over a loose focus,
    /// or over the open page under the note.
    private func climbGroup(at y: CGFloat) -> NoteBlock? {
        var current: NoteBlock?
        for block in rows {
            guard let frame = rowFrames[block.id] else { continue }
            if frame.minY > y { break }
            current = block
        }
        guard let current else { return nil }
        if current.kind == .climb { return current }
        return current.parent?.kind == .climb ? current.parent : nil
    }

    /// The folder heading a point is on — the row itself, not the space around it.
    ///
    /// A hit on the row rather than the nearest boundary to it, because these two
    /// answers mean different things: the boundary under a folder's name is "loose on
    /// the page, below this folder", and the row is "in it". A near-miss on a boundary
    /// is a row an inch off; a near-miss between those two is a climb that looks filed
    /// and isn't.
    private func folderRow(at y: CGFloat) -> NoteBlock? {
        rows.first { block in
            guard block.kind == .folder, let frame = rowFrames[block.id] else { return false }
            return y >= frame.minY && y <= frame.maxY
        }
    }

    /// Where the thing in the air would land if the finger came up at this point.
    ///
    /// One hit test for the whole page rather than a drop target per row. A row-sized
    /// target can say "the finger is inside me" and nothing else — `isTargeted` is a
    /// bool — and a line that shows *which side* of a row you are on needs the point.
    private func landing(at point: CGPoint) -> Landing? {
        guard let id = lifted, let block = block(id) else { return nil }
        switch block.kind {
        case .climb:
            // On a folder's own row, the whole row lights and the climb goes *in* —
            // the same answer a go gets over a climb, because it is the same question.
            // It used to be boundaries all the way down, and the nearest boundary to a
            // folder heading is the one under it: you aimed at the folder, you got a
            // line a few points below its name, and the climb landed beside the folder
            // rather than in it. Worse when the folder was shut, where "under it" is
            // the only boundary there is and filing into it was simply unreachable.
            if let folder = folderRow(at: point.y) { return .join(folder.id) }
            return nearestSlot(to: point.y).map(Landing.slot)
        case .focus:
            // The line, everywhere — never the highlight a go gets. A focus is not
            // joining a climb, it is taking a place in the column: in front of the go
            // it is about, at the end of the climb you are on, or loose on the page.
            // Lighting a whole climb said "this climb's", which is the thing it stopped
            // meaning when a focus became about one go.
            return nearestSlot(to: point.y).map(Landing.slot)
        case .attempt:
            // A go is always some climb's. Held over anything else it has nowhere to
            // land, so nothing is drawn and letting go springs it back.
            return climbGroup(at: point.y).map { .join($0.id) }
        default:
            return nil
        }
    }

    /// The finger has moved. Works out where the row would land, and knocks once every
    /// time that answer changes.
    ///
    /// The knock is the whole point of the notches. A line you have to watch is a line
    /// you have to hold still for, and holding a finger still on a page you are also
    /// dragging is the hard part — the tap says "this one" without you looking, so you
    /// can stop as soon as you feel the right join go by. The picker's own tap, because
    /// this is the same event: a value crossed into, not a thing done.
    private func moved(to point: CGPoint) {
        let next = landing(at: point)
        if next != landing, next != nil { Haptics.selection() }
        landing = next
    }

    private func nearestSlot(to y: CGFloat) -> Slot? {
        guard let slot = slots.min(by: { abs($0.y - y) < abs($1.y - y) }) else { return nil }
        return slot.movesNothing ? nil : slot
    }

    /// The block an id names, anywhere on the page — folded away included.
    private func block(_ id: UUID) -> NoteBlock? {
        func find(_ blocks: [NoteBlock]) -> NoteBlock? {
            for block in blocks where !block.isDeleted {
                if block.id == id { return block }
                if let hit = find(block.orderedChildren) { return hit }
            }
            return nil
        }
        return find(roots)
    }

    /// The climb a row belongs to: itself if it is one, its parent if it is filed under
    /// one, nothing otherwise.
    private func enclosingClimb(of id: UUID?) -> NoteBlock? {
        guard let id, let block = block(id) else { return nil }
        if block.kind == .climb { return block }
        return block.parent?.kind == .climb ? block.parent : nil
    }

    /// The climb the open draft will be filed under, if any.
    private var draftClimb: NoteBlock? { draftAnchor.flatMap(block) }

    /// Where in the drawn rows the draft sits: after the climb it belongs to and
    /// everything already under it, or at the foot of the page when it belongs to no
    /// climb.
    ///
    /// Only a focus is placed. A new climb goes where a new climb goes — after the last
    /// one — and putting a draft heading in the middle of the page because that is where
    /// the caret happened to be would file it inside the climb above it.
    private var draftRowIndex: Int {
        guard draftKind == .focus, let climb = draftClimb,
              let start = rows.firstIndex(where: { $0.id == climb.id })
        else { return rows.count }
        var end = start + 1
        while end < rows.count, isUnder(rows[end], climb) { end += 1 }
        return end
    }

    /// Whether a row is drawn inside a group — at any depth, since a go sits under a
    /// climb and a climb can sit under a folder.
    private func isUnder(_ block: NoteBlock, _ group: NoteBlock) -> Bool {
        var above = block.parent
        while let current = above {
            if current.id == group.id { return true }
            above = current.parent
        }
        return false
    }

    /// Puts down what is being held, wherever `landing` last said it would go.
    private func drop() -> Bool {
        defer { landing = nil; lifted = nil }
        guard let id = lifted, let block = block(id), let landing else { return false }
        switch landing {
        case .join(let groupID):
            guard let group = self.block(groupID) else { return false }
            // At the head of it, which is where the finger was: straight under the
            // heading it lit up.
            onMoveBlock(block, group, nil)
        case .slot(let slot):
            onMoveBlock(block, slot.parent.flatMap { self.block($0) }, slot.after)
        }
        return true
    }

    /// Whether this heading is the one the row in the air would land inside.
    private func isJoinTarget(_ block: NoteBlock) -> Bool {
        landing == .join(block.id)
    }

    /// The colour of every climb filed under a section, in the order they were
    /// climbed — what its heading shows instead of them while it is shut.
    private func climbTints(under section: NoteBlock) -> [Color] {
        section.orderedChildren
            .filter { !$0.isDeleted && $0.kind == .climb }
            .map { Color(ClimbTint.color(for: $0.text)) }
    }

    /// Puts the keyboard down if it is up, and says whether it did.
    ///
    /// A tap while a heading is being named means "done naming it" and nothing else —
    /// so the row that was tapped does not also fold, and the climb that was tapped
    /// does not also open. One tap, one thing: the first gets you out of the field,
    /// and the second does whatever you tapped.
    @discardableResult
    private func dismissNaming() -> Bool {
        guard namingHeading != nil else { return false }
        namingHeading = nil
        seating = nil
        return true
    }

    // MARK: Arriving somewhere

    /// Open whatever the asked-for row is inside, put it in the readable strip, and
    /// light it long enough to be seen.
    ///
    /// The unfolding is not animated and the scroll is. A fold opening is the page
    /// changing height under a scroll that is trying to land on a moving target, and
    /// what you get is the row overshot and dragged back; done flat, the page is the
    /// shape it will be before anything travels. The scroll waits a turn of the run
    /// loop for that layout to exist.
    private func land(_ reveal: NoteReveal, with proxy: ScrollViewProxy) {
        guard let target = block(for: reveal) else {
            DispatchQueue.main.async { onRevealed() }
            return
        }
        open(target)
        DispatchQueue.main.async {
            withAnimation(.smooth(duration: 0.4)) {
                proxy.scrollTo(target.id, anchor: revealAnchor)
            }
            flash(target.id)
            onRevealed()
        }
    }

    /// The row a reveal names, on this page and nowhere else.
    ///
    /// A climb is found by its name because that is all a climb is — the heading and
    /// the rows filed under it — and a name is what a result carries. Case and accents
    /// are ignored for the same reason search ignores them: the note was written in a
    /// hurry and the query was typed in one.
    private func block(for reveal: NoteReveal) -> NoteBlock? {
        let here = session.blockList.filter { !$0.isDeleted && $0.tab == tab }
        switch reveal {
        case .climb(let name):
            return here.first {
                $0.kind == .climb
                    && $0.text.compare(name, options: [.caseInsensitive, .diacriticInsensitive])
                        == .orderedSame
            }
        case .attempt(let id):
            return here.first { $0.kind == .attempt && $0.attempt?.id == id }
        case .line(let text):
            return here.first {
                ($0.kind == .focus || $0.kind == .prose)
                    && $0.text.trimmingCharacters(in: .whitespaces) == text
            }
        }
    }

    /// Everything the row is inside, opened — and the row itself when it is a climb.
    ///
    /// A folded block's children are never built, so a go inside a shut climb is not a
    /// row that is hidden, it is a row that does not exist and cannot be scrolled to.
    /// And a climb arrived at shut is its own name and nothing else, which is not what
    /// was asked for: you searched for the problem, so the problem is what opens.
    private func open(_ block: NoteBlock) {
        var node = block.parent
        while let current = node {
            current.isFolded = false
            node = current.parent
        }
        if block.kind == .climb { block.isFolded = false }
    }

    /// Where an arrived-at row sits: near the top of the readable strip rather than at
    /// `caretSeat`. A caret has a note under it you want to see; a thing you were
    /// looking for has whatever it contains under it, and the room belongs down there.
    private var revealAnchor: UnitPoint {
        guard pageHeight > 0 else { return .top }
        return UnitPoint(x: 0.5, y: (topInset + visibleHeight * 0.16) / pageHeight)
    }

    /// The row lights, holds, and goes out.
    ///
    /// The same grey the page lifts a drop target with, and deliberately not the search
    /// mark: the band in the results says *these are the words you typed*, and nothing
    /// here is a word you typed — this is the page saying *this row is the one*. It is
    /// the same thing the note already says when a finger is over a row it could join.
    private func flash(_ id: UUID) {
        withAnimation(.easeOut(duration: 0.22)) { flashing = id }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.1) {
            guard flashing == id else { return }
            withAnimation(.easeInOut(duration: 0.45)) { flashing = nil }
        }
    }

    @ViewBuilder
    private func revealFlash(_ block: NoteBlock) -> some View {
        RoundedRectangle(cornerRadius: AttemptRowView.cardRadius, style: .continuous)
            .fill(Color.white.opacity(flashing == block.id ? 0.10 : 0))
            .padding(.vertical, -6)
            .padding(.horizontal, -8)
    }

    private func toggleFold(_ block: NoteBlock) {
        guard !dismissNaming() else { return }
        foldHaptic.impactOccurred()
        // A go's card animates its own height from the inside, which is enough for the
        // card and not enough for the page. `LazyVStack` re-places the rows under it in
        // whatever transaction the change arrived in, and a bare mutation arrives in
        // none — so the focus filed after a go jumped straight to its new place while
        // the go was still shrinking under it. Toggling inside the card's own animation
        // hands the rows below the same curve, and the column travels as one.
        //
        // Only a go. A section or a climb folds by taking its children off the page
        // rather than by changing height, and rows that leave under an animation leave
        // by fading, which is a different thing from what was asked for here.
        guard block.kind == .attempt else {
            block.isFolded.toggle()
            return
        }
        withAnimation(block.isFolded
                      ? AttemptRowView.foldMotion.delay(AttemptRowView.countDuration)
                      : AttemptRowView.foldMotion) {
            block.isFolded.toggle()
        }
    }

    private var roots: [NoteBlock] {
        session.blockList
            .filter { !$0.isDeleted && $0.tab == tab && $0.parent == nil }
            .sorted { $0.order < $1.order }
    }

    /// The tree walked out into the order it draws in. Flat rather than recursive:
    /// a view that renders its own children can't infer its own type, and a flat list
    /// is what `LazyVStack` wants anyway.
    ///
    /// A folded block's children are never walked, so a fold is not a thing that hides
    /// text — it is rows that were never built.
    private var rows: [NoteBlock] {
        var out: [NoteBlock] = []
        func walk(_ blocks: [NoteBlock]) {
            // Deleted blocks are still in their parent's `children` until the save
            // lands, and a row built out of one traps the moment it reads anything.
            for block in blocks where !block.isDeleted && !retiring.contains(block.id) {
                out.append(block)
                guard !block.isFolded else { continue }
                walk(block.orderedChildren)
            }
        }
        walk(roots)
        return out
    }

    /// The page's own height. It runs edge to edge under the bars — see the two
    /// `ignoresSafeArea(.all, edges: .vertical)` on the pager — so the screen is it.
    private var pageHeight: CGFloat { UIScreen.main.bounds.height }

    /// How tall the keyboard is going to be — which is not the same question as how
    /// tall it is right now, and the right one to lay the page out against.
    ///
    /// A field taking the caret and the keyboard arriving are two events a few frames
    /// apart, and sizing the page off the second one meant it settled twice: the row
    /// scrolled to the middle of a strip measured with no keyboard in it, and then the
    /// keyboard landed, the strip halved, and everything shifted again. That second
    /// shift is the hiccup — the page correcting itself in public.
    ///
    /// So the moment anything is focused, the page is laid out as though the keyboard
    /// were already there. It is about to be, and its height is not a surprise: it is
    /// whatever it was last time, seeded with a plausible one for the very first focus
    /// of a launch. The real notification still arrives and still gets the last word,
    /// but by then it is confirming a number the page already used.
    @State private var lastKeyboardHeight: CGFloat = 336

    private var expectedKeyboard: CGFloat {
        if keyboardHeight > 0 { return keyboardHeight }
        return namingHeading != nil || seating != nil ? lastKeyboardHeight : 0
    }

    /// How much of the bottom is covered: the keyboard if it is up or on its way, the
    /// parked bar if it is not. Below this line nothing is readable.
    /// `NoteTextView.obscuredBottom`, with the look-ahead above.
    private var obscuredBottom: CGFloat { max(expectedKeyboard, Self.parkedBarClearance) }

    /// The strip of the page a row can actually be read in: what is left between the
    /// head of the note and whatever covers the bottom.
    private var visibleHeight: CGFloat { max(0, pageHeight - topInset - obscuredBottom) }

    /// How far down the readable strip the row being typed into sits.
    ///
    /// Above halfway rather than on it. The editor centres the caret in its strip and is
    /// right to — a caret has a note under it that you want to see. A draft heading has
    /// nothing under it at all, so the same number left it sitting just off the toolbar
    /// with the whole page empty above it.
    private static let caretSeat: CGFloat = 0.38

    /// The covered strip, plus enough empty scroll room under it to actually seat the
    /// last row where `stripAnchor` asks for it — `NoteTextView.updateBottomInset`, with
    /// the half replaced by whatever the seat above implies. The two are one number: too
    /// little room and the scroll clamps at the end of the page, which is the other way
    /// a draft ends up pinned above the keyboard.
    ///
    /// Measured against the *readable strip* rather than the whole screen, so it shrinks
    /// as the keyboard rises. A fixed third of the screen does not, which is where the
    /// dead black space under the last row came from.
    private var bottomRoom: CGFloat {
        obscuredBottom + visibleHeight * (1 - Self.caretSeat)
    }

    /// Where a row being typed into should land, as a fraction of the page — because a
    /// fraction is the only anchor `scrollTo` speaks, and `.center` is the wrong one.
    /// `.center` means the middle of the *scroll view*, and this page ignores the
    /// keyboard, so its middle is behind the keys. That is why a draft added from the
    /// top of the page was faithfully scrolled to somewhere you could not see.
    private var stripAnchor: UnitPoint {
        guard pageHeight > 0 else { return .center }
        return UnitPoint(x: 0.5, y: (topInset + visibleHeight * Self.caretSeat) / pageHeight)
    }

    /// How much of the bottom the parked bar covers. Shared with `CheckInPage`, which
    /// has to centre its card in the same strip this page reads its rows in.
    static let parkedBarClearance: CGFloat = 88

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    emptySpace(topInset)
                    ForEach(Array(rows.enumerated()), id: \.element.id) { index, block in
                        let previous = index > 0 ? rows[index - 1] : nil
                        emptySpace(gap(after: previous, before: block))
                        row(block, previous: previous)
                            .background { frameReader(block) }
                            .background { revealFlash(block) }
                        // A focus asked for from inside a climb is drawn there rather
                        // than at the foot of the page — see `draftAnchor`. Everything
                        // else still lands at the end, which is where `draftRowIndex`
                        // puts it.
                        if let kind = draftKind, index + 1 == draftRowIndex, draftRowIndex < rows.count {
                            emptySpace(gap(after: block.kind, before: kind))
                            draftRow(kind).id(Self.draftID)
                        }
                    }
                    if let kind = draftKind, draftRowIndex >= rows.count {
                        emptySpace(gap(after: rows.last?.kind, before: kind))
                        draftRow(kind).id(Self.draftID)
                    }
                    emptySpace(bottomRoom)
                }
                // The line, drawn over the column rather than pushed into it. A row
                // inserted between two others to stand for the gap would move every row
                // under it as the finger passed each boundary — the page reflowing
                // under the thing you are trying to aim at.
                //
                // The note's width, margin to margin — the same left and right edges
                // every row on the page is set between, so it lines up with the things
                // it is going between. Not the screen's: past the margins it stops
                // belonging to the document and starts reading as chrome laid over it.
                .overlay(alignment: .topLeading) { insertionLine }
                .padding(.horizontal, 16)
                .coordinateSpace(.named(Self.pageSpace))
                // One target for the whole page. A drop reports a point, and a point is
                // the only thing that can say which *side* of a row you are on.
                .onDrop(of: [.plainText], delegate: PageDrop(
                    onMove: { point in moved(to: point) },
                    onLeave: { landing = nil },
                    onDrop: drop))
            }
            // `NoteTextView.keepCaretVisible`, in SwiftUI's vocabulary — and in one
            // place, for the same reason. The editor does not have a rule for scrolling
            // to a new section and another for scrolling to a focus: whatever holds the
            // caret gets brought into the strip, and the caret is only ever in one
            // thing. This page had two ad-hoc handlers instead, one per draft, so a
            // focus and a rename — which take the caret without either flag moving —
            // scrolled to nothing at all.
            // Somewhere on this page was asked for. Once, on the way in: `initial`
            // fires as the page is built, which is when a note opened from a result
            // should already know where it is going.
            .onChange(of: reveal, initial: true) { _, wanted in
                guard let wanted else { return }
                land(wanted, with: proxy)
            }
            .onChange(of: namingHeading) { _, id in
                guard let id else { return }
                // Taken back up while it was waiting to be written off — tapped, or
                // brought back down to the end of the page by pressing the button again.
                // The row was still in the store the whole time, so it simply draws
                // again; only the intention to delete it is dropped.
                retiring.removeAll { $0 == id }
                // Next turn, not a timed beat: the room under the page has just grown to
                // the keyboard's height and the scroll should leave with that, not after
                // it. The row does not have to be built yet — it is in the tree, which is
                // all `scrollTo` needs, and `CaretSeekingField` picks up the caret when
                // the scroll puts it in a window.
                DispatchQueue.main.async {
                    withAnimation(Self.caretTravel) {
                        proxy.scrollTo(id, anchor: stripAnchor)
                    } completion: {
                        // Arrived. A row that was waiting on the page to get here can
                        // have the caret now — and the keyboard it brings with it finds
                        // the row already sitting clear of the keys.
                        if seating == id { seating = nil }
                    }
                }
            }
            // The keyboard confirming its height, and only ever a correction: the page
            // was laid out for a keyboard this tall before it arrived, and the row was
            // seated against that. A second animated scroll to a place the page is
            // already at is the hiccup — it restarts the first one from wherever it had
            // got to. So this fires for the launch where the guess was wrong, and for a
            // keyboard that is not the size it was last time, and otherwise not at all.
            .onChange(of: keyboardHeight) { _, height in
                guard height > 0 else { return }
                let assumed = lastKeyboardHeight
                lastKeyboardHeight = height
                guard height != assumed, let id = namingHeading else { return }
                DispatchQueue.main.async {
                    withAnimation(Self.caretTravel) {
                        proxy.scrollTo(id, anchor: stripAnchor)
                    }
                }
            }
        }
        .scrollIndicators(.hidden)
        // Dragging the page puts the keyboard down with it, the way the old editor's
        // `.interactiveWithAccessory` did — the name being typed goes away under the
        // finger rather than the page moving out from under a keyboard that stays.
        .scrollDismissesKeyboard(.interactively)
        // The same number the old page reported: the offset plus whatever inset is
        // held open above it, so it reads zero at rest however the page is inset.
        .onScrollGeometryChange(for: CGFloat.self) { geometry in
            geometry.contentOffset.y + geometry.contentInsets.top
        } action: { _, distance in
            onScroll(distance)
        }
        // The page coming to rest is when whatever was walked away from is written off.
        .onScrollPhaseChange { _, phase in
            isScrolling = phase.isScrolling
            guard !phase.isScrolling else { return }
            // The page has stopped, however it stopped. Belt to the completion's braces:
            // a travel cut short by a finger still ends with a row that wants the caret.
            seating = nil
            for id in retiring { drop(id) }
            retiring = []
        }
        // Leaving the note with something still queued. Nothing is on screen to be
        // disturbed by it, and a blank card left in the store outlives the scroll it
        // was waiting on.
        .onDisappear {
            for id in retiring { drop(id) }
            retiring = []
        }
        // The draft opening and closing. A kind *changing* is deliberately not this:
        // the row keeps its name and its caret while it decides what it is going to be.
        .onChange(of: draftKind == nil) { _, gone in
            draftName = ""
            // Where the caret was standing when the button was pressed, read before it
            // is handed over to the draft. A focus asked for from inside a climb is
            // about that climb.
            draftAnchor = gone ? nil : enclosingClimb(of: namingHeading)?.id
            // Only ever let go of here. Taking the caret is the bar's ask and goes
            // through `takeCaret`, so that the travel to the row happens before the
            // keyboard rather than under it.
            if gone { namingHeading = nil; seating = nil }
        }
        .onPreferenceChange(RowFrames.self) { rowFrames = $0 }
        .onChange(of: caretWanted) { _, _ in takeCaret() }
        .onAppear {
            foldHaptic.prepare()
            takeCaret()
        }
    }

    /// A row telling the page where it is, for as long as something is in the air.
    ///
    /// Behind the row and only during a drag. A `GeometryReader` under every row
    /// republishes on every frame of every scroll, and this page scrolls far more than
    /// it is dragged — the frames are wanted for the few seconds a finger is down.
    @ViewBuilder
    private func frameReader(_ block: NoteBlock) -> some View {
        if lifted != nil {
            GeometryReader { geometry in
                Color.clear.preference(key: RowFrames.self,
                                       value: [block.id: geometry.frame(in: .named(Self.pageSpace))])
            }
        }
    }

    /// The gaps between rows, the room held open above the first one and the room left
    /// under the last: nothing is drawn in them, and tapping one means "done typing".
    ///
    /// The tap lives on the empty space itself rather than on the stack that holds it.
    /// It used to be a `contentShape` + `onTapGesture` wrapped around the whole column,
    /// on the reasoning that a container's tap only fires where no row took the touch
    /// first — which is true of SwiftUI rows, and not true of the UIKit fields this
    /// page is now built out of. A `UITextField` inside a representable takes its touch
    /// through UIKit, and a SwiftUI tap recogniser on an ancestor cancels that touch out
    /// from under it. Hence: the whole column could not be typed into.
    private func emptySpace(_ height: CGFloat) -> some View {
        Color.clear
            .frame(height: height)
            .contentShape(Rectangle())
            .onTapGesture { dismissNaming() }
    }

    /// Where what you are holding would slot in: one hairline across the column, at the
    /// boundary the finger is nearest.
    ///
    /// A line and not a gap opening up. The page is a list of things that already have
    /// somewhere to be, and pushing them apart to show a hole moves the very rows you
    /// are aiming between; the line says the same thing without touching them.
    ///
    /// It slides between boundaries rather than cutting to them, so the boundary you
    /// crossed is legible as a *move* — the eye follows the line down to the join it
    /// arrived at instead of hunting for where it reappeared.
    @ViewBuilder
    private var insertionLine: some View {
        if case .slot(let slot) = landing {
            Capsule()
                // White, and the only white thing on the page while it is up. Yellow is
                // the focus's colour and spending it here said the wrong thing twice
                // over — the line is not about a focus, and the page already keeps one
                // colour for the thing you are about to act on.
                .fill(Color.white)
                // The whole of that width, every time — a slot inside a folder
                // included. The line was stepped in for those, on the reasoning that an
                // indent says which group you are landing in; it does not. Where the
                // line *is* says that already, and a line that changes length as the
                // finger passes between two joins reads as the line itself moving
                // sideways rather than as the boundary under it changing.
                .frame(maxWidth: .infinity)
                .frame(height: 2)
                .offset(y: slot.y - 1)
                .animation(.spring(response: 0.22, dampingFraction: 0.85), value: slot.y)
                .transition(.opacity)
                .allowsHitTesting(false)
        }
    }



    /// The thing being added: a heading row like any other, except that backing out of
    /// it writes nothing — there is no block here to delete afterwards.
    @ViewBuilder
    private func draftRow(_ kind: NoteBlock.Kind) -> some View {
        // A focus is a card, not a heading — and a draft has to be the shape of the
        // thing it becomes or you are typing into a promise.
        if kind == .focus {
            DraftFocusView(text: $draftName,
                           focus: caret,
                           id: Self.draftID,
                           onCommit: { _ in commitDraft(kind) },
                           onCancel: closeDraft)
        } else {
            DraftHeadingView(name: $draftName,
                             kind: kind,
                             focus: caret,
                             id: Self.draftID,
                             onCommit: { _ in commitDraft(kind) },
                             // Backspace with nothing typed. The row goes, and there is
                             // nothing written to undo.
                             onCancel: closeDraft)
        }
    }

    /// Leaving the draft row, however it was left.
    ///
    /// Written down if there is anything to write, gone if there is not — and gone is
    /// free either way, because a draft is a row on the page and not a block in the
    /// store. That is the whole reason a focus is drafted now rather than inserted the
    /// moment the button is pressed: walking away costs a layout pass instead of a
    /// delete and a save.
    /// Takes the draft row off the page. Both halves together, always: the binding is
    /// what the page draws from and the box is what an escaped closure can trust, and a
    /// write to one without the other is the two of them disagreeing.
    private func closeDraft() {
        draftKind = nil
        draftBox.kind = nil
        // The words go down with the row. Left in the box they are a spent draft's
        // text waiting for the next field to be torn down over it, and that field
        // writes them again — see `DraftBox.text`. Cleared here rather than only in
        // `onChange(of: draftKind == nil)`, which never runs when a draft is finished
        // and another opened in the same breath: the kind goes nil and back inside one
        // turn, so the page is never told it was ever gone.
        draftBox.text = ""
        draftName = ""
    }

    private func commitDraft(_ kind: NoteBlock.Kind) {
        // A commit from a row that is no longer the row on the page is a ghost, and has
        // to be refused rather than obeyed.
        //
        // Leaving a field is what commits it, and a field being torn down counts as
        // leaving — which is exactly what happens when the note finishes a draft itself
        // and immediately asks for a different one. Pressing Focus halfway through
        // naming a climb writes the climb (`SessionDetailView.askForDraft`) and swaps
        // the heading row for a focus card; the heading's field goes away, says on its
        // way out that it was committed, and the climb gets written a *second* time —
        // and the `draftKind = nil` below took the focus card down with it. Two climbs
        // and no keyboard, from one press.
        //
        // The kind is the test because it is what changed: the row on the page is a
        // focus now, and a commit still calling itself a climb belongs to a row that has
        // already been dealt with. A change of mind between the two heading kinds never
        // reaches here — that row keeps its field and its caret — so nothing legitimate
        // is refused.
        //
        // Asked of `draftBox` and not of the binding, and that is the whole reason the
        // box exists. This runs from a closure that escaped a body pass, and a closure
        // that escapes carries the view struct it was made in — so `@State` read back
        // through one is the value it had *then*. The binding here answers "climb" a
        // frame after the note set it to "focus", which is exactly how the guard was
        // walked straight past. Writing through it still lands, which is how the ghost
        // went on to take the focus card down with it. A reference has no snapshot to be
        // stale: the box is the same object whenever it is asked.
        guard draftBox.kind == kind else { return }
        // And the words come out of the box for exactly the same reason the kind does.
        // A field hands over its own text as it goes, and that text is what the binding
        // said in the body pass the closure was made in — so a row whose words have
        // already been written down still says them, convincingly, to whoever asks
        // next. Pressing Focus halfway through naming a climb writes the climb and
        // opens an empty focus card under it; the card, asked what it holds, answered
        // with the climb's name and wrote it down a second time as a focus. The box is
        // emptied by whoever spends it, so the second answer is nothing.
        let written = draftBox.text.trimmingCharacters(in: .whitespacesAndNewlines)
        let under = draftClimb
        closeDraft()
        guard !written.isEmpty else { return }
        onCreateDraft(kind, written, under)
    }

    /// A row walked away from empty, taken off the page — but never while the page is
    /// moving.
    ///
    /// Leaving a blank focus deletes it, and the usual way to leave one is to scroll:
    /// the keyboard goes down with the drag and the card commits nothing, so a SwiftData
    /// delete and its save landed on the main thread under a finger that was still
    /// moving. The scroll wore it for its whole length. The row is dead either way —
    /// what waits is the writing down of it, until the page is standing still and has a
    /// whole frame to spend on it. Nothing is queued if the page is already at rest.
    private func retire(_ id: UUID) {
        guard isScrolling else {
            drop(id)
            return
        }
        // Off the page now — this is only a layout pass — and out of the store when the
        // scroll has finished.
        guard !retiring.contains(id) else { return }
        retiring.append(id)
    }

    /// Writing a queued abandonment down, having asked again whether it still holds.
    ///
    /// It often does not: a card taken back up while it was waiting — tapped, or brought
    /// back down to the end of the page by pressing Focus again — is not a card that was
    /// walked away from, and neither is one that has since been typed into. Both are
    /// reachable in the seconds a scroll takes to settle, so both are checked here
    /// rather than trusted from when the queue was written.
    private func drop(_ id: UUID) {
        guard namingHeading != id,
              let block = session.blockList.first(where: { $0.id == id && !$0.isDeleted }),
              block.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { return }
        onDeleteBlock(block)
    }

    /// Puts the caret in the row the bar has just asked for, which asks by id.
    ///
    /// A draft asks through here rather than off `draftKind` changing, because pressing
    /// New Climb with a New Climb draft already lying on the page changes nothing about
    /// the kind and everything about where the caret should be. A value set to what it
    /// already holds says nothing; this is the ask itself, cleared once it is answered.
    private func takeCaret() {
        guard let id = caretWanted else { return }
        caretWanted = nil
        // Already the row with the caret. The draft has only changed what *kind* of row
        // it is — New Climb into Focus — so there is nowhere to travel to, and holding
        // the caret back for a journey of zero is not a pause, it is a dead end: the
        // travel is started by `namingHeading` changing, `namingHeading` is not going to
        // change, and `seating` is only ever cleared by a travel arriving. The caret
        // would be withheld for good, and the keyboard would go down and stay down.
        guard namingHeading != id else { return }
        // Travelling, not yet typing. Cleared when the page arrives, which is what hands
        // the row its caret. Set in the same breath as the row it names, so the scroll
        // that follows knows it is a travel and not a correction.
        seating = id
        namingHeading = id
    }

    @ViewBuilder
    private func row(_ block: NoteBlock, previous: NoteBlock?) -> some View {
        switch block.kind {
        case .folder:
            SectionHeadingView(block: block,
                               isFolded: block.isFolded,
                               climbTints: climbTints(under: block),
                               focus: caret,
                               isDropTarget: isJoinTarget(block),
                               onToggleFold: { toggleFold(block) },
                               onUngroup: { onUngroupSection(block) })
        case .climb:
            ClimbHeadingView(block: block,
                             attempts: block.childList.filter { !$0.isDeleted && $0.kind == .attempt }.count,
                             isFolded: block.isFolded,
                             // A climb straight under its section keeps the room the
                             // section already left; anything else gets the gap.
                             focus: caret,
                             isDropTarget: isJoinTarget(block),
                             onRecord: { onRecord(block) },
                             onToggleFold: { toggleFold(block) },
                             onDelete: { onDeleteClimb(block) })
                // A climb travels as its whole group — the goes and the focus under it
                // hang off it, so moving the heading moves the problem, not just its
                // name.
                .modifier(Liftable(id: block.id, lifted: $lifted) {
                    DragLiftView(text: block.text.isEmpty ? NoteDocument.climbExample : block.text,
                                 icon: "circle.fill",
                                 tint: Color(ClimbTint.color(for: block.text)))
                })
        case .attempt:
            // A row whose go is gone draws nothing rather than asking it questions:
            // the block is on its way out, and the page is built again without it.
            if let attempt = block.attempt, !attempt.isDeleted {
                AttemptBlockView(
                    attempt: attempt,
                    ordinal: ordinal(of: block),
                    isFolded: block.isFolded,
                    onTap: { onOpenAttempt(attempt.id) },
                    onToggleFold: { toggleFold(block) },
                    onDelete: { onDeleteAttempt(attempt.id) },
                    onSeek: { onSeekAttempt(attempt.id, $0) },
                    topGap: 0
                )
                // A go recorded under the wrong climb is the repair this page most
                // needs — the shutter files it under whichever climb was last, and
                // that is not always the one you were on. Press and hold, drop it on
                // the right name.
                .modifier(Liftable(id: block.id, lifted: $lifted) {
                    DragLiftView(text: "Attempt \(ordinal(of: block))",
                                 icon: "video.fill",
                                 tint: Color.paper)
                })
            }
        case .focus:
            FocusBlockView(block: block,
                           focus: caret,
                           lifted: $lifted,
                           // Asked for — from the menu, or by backspacing an empty one —
                           // so it happens now. Only walking away is deferred.
                           onDelete: { onDeleteBlock(block) },
                           onAbandon: { retire(block.id) },
                           // Only offered on a focus that is inside something. Loose on
                           // the page there is nothing to come out of.
                           onTakeOut: block.parent?.kind == .climb
                               ? { onMoveBlock(block, nil, block.parent?.id) } : nil)
        case .prose:
            Text(block.text)
                .font(Font(NoteDocument.quoteFont))
                .foregroundStyle(Color.paper)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, AttemptRowView.cardPadding)
                .padding(.bottom, 8)
        }
    }


    /// An attempt's number within its own climb, counted off the tree rather than off
    /// the note's text.
    private func ordinal(of block: NoteBlock) -> Int {
        guard let siblings = block.parent?.orderedChildren else { return 1 }
        let attempts = siblings.filter { !$0.isDeleted && $0.kind == .attempt }
        return (attempts.firstIndex { $0.id == block.id } ?? 0) + 1
    }
}

/// Where every drawn row is, gathered up the column.
///
/// A dictionary rather than a list: rows come and go as the page is folded and
/// scrolled, and a merge by id survives that where a positional array does not.
private struct RowFrames: PreferenceKey {
    static let defaultValue: [UUID: CGRect] = [:]
    static func reduce(value: inout [UUID: CGRect], nextValue: () -> [UUID: CGRect]) {
        value.merge(nextValue()) { _, latest in latest }
    }
}

/// Picking a row up.
///
/// `onDrag` rather than `draggable` for one reason: its closure runs at the moment the
/// finger lifts the row, which is the page's only chance to learn *what* is in the air.
/// `draggable` takes a value and tells nobody. The payload is still just the id — the
/// page looks the block up rather than a copy of it travelling and being written back.
///
/// The menu is left to the row itself. Drag and context menu share the long press —
/// a finger that stays put opens the menu, a finger that moves lifts the row — and
/// UIKit runs the two side by side, the way every row in Files does.
struct Liftable<Preview: View>: ViewModifier {
    let id: UUID
    @Binding var lifted: UUID?
    @ViewBuilder let preview: () -> Preview

    func body(content: Content) -> some View {
        content.onDrag {
            lifted = id
            return NSItemProvider(object: id.uuidString as NSString)
        } preview: {
            preview()
        }
    }
}

/// The page's single drop target.
///
/// One for the whole column rather than one per row, because `isTargeted` on a row can
/// only ever say "the finger is inside me" — and the question this page asks is which
/// *side* of a row it is on, which needs the point. `dropUpdated` gives that point
/// continuously, which is what lets the line follow the finger instead of snapping
/// between rows as they take and lose the drag in turn.
private struct PageDrop: DropDelegate {
    let onMove: (CGPoint) -> Void
    let onLeave: () -> Void
    let onDrop: () -> Bool

    func validateDrop(info: DropInfo) -> Bool { true }

    func dropEntered(info: DropInfo) { onMove(info.location) }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        onMove(info.location)
        // Move, not copy: the row is going somewhere, not being duplicated — and the
        // badge under the finger says so.
        return DropProposal(operation: .move)
    }

    func dropExited(info: DropInfo) { onLeave() }

    func performDrop(info: DropInfo) -> Bool { onDrop() }
}
