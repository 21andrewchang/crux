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

    /// Whether this go is the last one under its climb — the row the group's closing
    /// gap belongs to.
    private func isLastInClimb(_ block: NoteBlock) -> Bool {
        block.parent?.orderedChildren.last?.id == block.id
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
                        row(block, previous: index > 0 ? rows[index - 1] : nil)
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
        .onAppear {
            foldHaptic.prepare()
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

    @ViewBuilder
    private func row(_ block: NoteBlock, previous: NoteBlock?) -> some View {
        switch block.kind {
        case .section:
            SectionHeadingView(block: block,
                               isFolded: block.isFolded,
                               isFirst: block.order == 0,
                               climbTints: climbTints(under: block),
                               focus: $namingHeading,
                               onToggleFold: { toggleFold(block) })
        case .climb:
            ClimbHeadingView(block: block,
                             attempts: block.children.filter { $0.kind == .attempt }.count,
                             isFolded: block.isFolded,
                             // A climb straight under its section keeps the room the
                             // section already left; anything else gets the gap.
                             opensGroup: previous == nil || previous?.kind == .section,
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
                    topGap: previous?.kind == .attempt
                        ? AttemptBlockView.stackedGap
                        : NoteDocument.blockLead
                )
                // The gap that ends a climb's group, hung on its last go rather than
                // above the name below it — `climbGroupTrail` has said so all along and
                // this page was not using it. Hung here rather than there because a
                // folded climb has no last go to hang it on, and so sits directly under
                // the one above it: a run of collapsed climbs reads as a list, and an
                // open one ends well clear of the next name.
                .padding(.bottom, isLastInClimb(block) ? NoteDocument.climbGroupTrail : 0)
            }
        case .prose:
            Text(block.text)
                .font(Font(NoteDocument.quoteFont))
                .foregroundStyle(Color(white: 0.75))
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
