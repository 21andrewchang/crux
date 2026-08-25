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
    var topInset: CGFloat = 0
    /// Record a go on this climb. Handed up so capture stays where it already lives.
    var onRecord: (NoteBlock) -> Void
    var onOpenAttempt: (UUID) -> Void
    var onDeleteAttempt: (UUID) -> Void
    /// A tapped clip: open the attempt with its video at that moment.
    var onSeekAttempt: (UUID, TimeInterval) -> Void
    /// A climb being added: a row on the page with a field in it, and no block behind
    /// it until it is named — the same deal the section draft has always had. This
    /// used to be a sheet, and a sheet is the wrong shape for it: you leave the page to
    /// add a row to the page, you cannot see where the row will land, and committing
    /// is a trip to a toolbar while your hands are on the keyboard.
    @Binding var addingClimb: Bool
    /// Names a climb for real. Called only when there is a name to write.
    var onCreateClimb: (String) -> Void
    /// Takes a climb off the page. Asked for from the heading's own menu.
    var onDeleteClimb: (NoteBlock) -> Void
    /// Takes any other block off the page — today only a focus, which deletes itself
    /// when it is left empty.
    var onDeleteBlock: (NoteBlock) -> Void = { _ in }
    /// A focus just added, handed in so the card opens with the caret already in it.
    /// Cleared as soon as it has been used: a focus you come back to later is opened by
    /// tapping it, not by this.
    @Binding var focusToEdit: UUID?
    /// A section being added: a row on the page with a field in it, and no block
    /// behind it until it is named.
    @Binding var addingSection: Bool
    /// Names a section for real. Called only when there is a name to write.
    var onCreateSection: (String) -> Void
    /// How much of the page the keyboard covers right now. The room under the last
    /// row is measured off this, the way `NoteTextView.updateBottomInset` did it —
    /// without it the page has nowhere to scroll to and the thing being typed into
    /// stays under the keyboard.
    var keyboardHeight: CGFloat = 0
    /// How far the page has been scrolled from its own top, zero at rest. The head of
    /// the note — name and pills both — travels on this, so without it the header sits
    /// still and the page slides underneath it instead of moving with it.
    var onScroll: (CGFloat) -> Void = { _ in }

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
    @FocusState private var namingHeading: UUID?
    @State private var draftName = ""
    private static let draftID = UUID()
    private static let draftClimbID = UUID()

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
        /// The first row on the page. A section gets a little air so it does not read as
        /// chrome pinned under the header; anything else starts flush.
        static let firstSection = NoteDocument.headingSpacing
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
        guard let above else {
            return below.kind == .section ? Gap.firstSection : 0
        }
        return switch (above.kind, below.kind) {
        case (_, .section): Gap.beforeSection
        case (.section, _): Gap.underSection
        case (.attempt, .climb): Gap.endOfGroup
        case (.climb, .climb): Gap.betweenClimbs
        case (.climb, .attempt): Gap.climbToGo
        case (.attempt, .attempt): Gap.betweenGoes
        default: NoteDocument.blockLead
        }
    }

    /// The colour of every climb filed under a section, in the order they were
    /// climbed — what its heading shows instead of them while it is shut.
    private func climbTints(under section: NoteBlock) -> [Color] {
        section.orderedChildren
            .filter { $0.kind == .climb }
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
        return true
    }

    private func toggleFold(_ block: NoteBlock) {
        guard !dismissNaming() else { return }
        foldHaptic.impactOccurred()
        block.isFolded.toggle()
    }

    private var roots: [NoteBlock] {
        session.blocks
            .filter { $0.tab == .main && $0.parent == nil }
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
            for block in blocks {
                out.append(block)
                guard !block.isFolded else { continue }
                walk(block.orderedChildren)
            }
        }
        walk(roots)
        return out
    }

    /// What the keyboard or the parked bar covers, plus half a screen of empty room
    /// under it. The room is what makes the end of the page reachable: without it the
    /// last row can only ever be dragged as far as the bottom edge.
    private var bottomRoom: CGFloat {
        let obscured = max(keyboardHeight, Self.parkedBarClearance)
        return obscured + UIScreen.main.bounds.height / 3
    }

    private static let parkedBarClearance: CGFloat = 88

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    Color.clear.frame(height: topInset)
                    ForEach(Array(rows.enumerated()), id: \.element.id) { index, block in
                        let previous = index > 0 ? rows[index - 1] : nil
                        Color.clear.frame(height: gap(after: previous, before: block))
                        row(block, previous: previous)
                    }
                    if addingSection { draftSection.id(Self.draftID) }
                    if addingClimb { draftClimb.id(Self.draftClimbID) }
                    Color.clear.frame(height: bottomRoom)
                }
                .padding(.horizontal, 16)
                // Anywhere that is not a row: the empty column beside a heading, the
                // gap between climbs, the room under the last one. A tap gesture on
                // the container only fires where no row took the touch first, so this
                // costs the rows nothing — they still get their own taps, and while a
                // field is up `dismissNaming` is what those taps spend themselves on.
                .contentShape(Rectangle())
                .onTapGesture { dismissNaming() }
            }
            .onChange(of: addingSection) { _, adding in
                guard adding else { return }
                // A beat, so the row is on the page before it is scrolled to.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                    withAnimation { proxy.scrollTo(Self.draftID, anchor: .center) }
                }
            }
            .onChange(of: addingClimb) { _, adding in
                guard adding else { return }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                    withAnimation { proxy.scrollTo(Self.draftClimbID, anchor: .center) }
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
        .onChange(of: addingSection) { _, adding in
            draftName = ""
            namingHeading = adding ? Self.draftID : nil
        }
        .onChange(of: addingClimb) { _, adding in
            draftName = ""
            namingHeading = adding ? Self.draftClimbID : nil
        }
        .onChange(of: focusToEdit) { _, _ in openNewFocus() }
        .onAppear {
            foldHaptic.prepare()
            openNewFocus()
        }
    }

    /// The climb being added. A heading row like any other, except that backing out of
    /// it writes nothing — there is no block here to delete afterwards.
    private var draftClimb: some View {
        DraftHeadingView(name: $draftName,
                         isFirst: false,
                         kind: .climb,
                         focus: $namingHeading,
                         id: Self.draftClimbID,
                         onCommit: { named in
                             addingClimb = false
                             guard !named.isEmpty else { return }
                             onCreateClimb(named)
                         })
    }

    /// The section being added: a heading row like any other, except that backing out
    /// of it writes nothing. There is no block here to delete afterwards.
    private var draftSection: some View {
        DraftHeadingView(name: $draftName,
                         isFirst: rows.isEmpty,
                         kind: .section,
                         focus: $namingHeading,
                         id: Self.draftID,
                         onCommit: { named in
                             addingSection = false
                             guard !named.isEmpty else { return }
                             onCreateSection(named)
                         })
    }

    /// Puts the caret in a focus the moment one is added.
    private func openNewFocus() {
        guard let id = focusToEdit else { return }
        focusToEdit = nil
        // Next turn of the run loop: the block was inserted a moment ago and its card
        // is not on screen yet, and focus handed to a view that does not exist is
        // dropped without complaint.
        DispatchQueue.main.async { namingHeading = id }
    }

    @ViewBuilder
    private func row(_ block: NoteBlock, previous: NoteBlock?) -> some View {
        switch block.kind {
        case .section:
            SectionHeadingView(block: block,
                               isFolded: block.isFolded,
                                 climbTints: climbTints(under: block),
                               focus: $namingHeading,
                               onToggleFold: { toggleFold(block) })
        case .climb:
            ClimbHeadingView(block: block,
                             attempts: block.children.filter { $0.kind == .attempt }.count,
                             isFolded: block.isFolded,
                             // A climb straight under its section keeps the room the
                             // section already left; anything else gets the gap.
                             focus: $namingHeading,
                             onRecord: { onRecord(block) },
                             onToggleFold: { toggleFold(block) },
                             onDelete: { onDeleteClimb(block) })
        case .attempt:
            if let attempt = block.attempt {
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
            }
        case .focus:
            FocusBlockView(block: block,
                           focus: $namingHeading,
                           onDelete: { onDeleteBlock(block) })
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
        let attempts = siblings.filter { $0.kind == .attempt }
        return (attempts.firstIndex { $0.id == block.id } ?? 0) + 1
    }
}
