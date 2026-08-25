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
        // A focus sits in the column exactly as a go does. It is the same card at the
        // same width, and left on the default lead it tucked itself closer to the row
        // above than two goes ever sit to each other — which read as the focus
        // belonging to that one attempt rather than to the climb.
        case (.climb, .focus): Gap.climbToGo
        case (.attempt, .focus), (.focus, .attempt), (.focus, .focus): Gap.betweenGoes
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
        return namingHeading != nil ? lastKeyboardHeight : 0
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

    private static let parkedBarClearance: CGFloat = 88

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    emptySpace(topInset)
                    ForEach(Array(rows.enumerated()), id: \.element.id) { index, block in
                        let previous = index > 0 ? rows[index - 1] : nil
                        emptySpace(gap(after: previous, before: block))
                        row(block, previous: previous)
                    }
                    if addingSection { draftSection.id(Self.draftID) }
                    if addingClimb { draftClimb.id(Self.draftClimbID) }
                    emptySpace(bottomRoom)
                }
                .padding(.horizontal, 16)
            }
            // `NoteTextView.keepCaretVisible`, in SwiftUI's vocabulary — and in one
            // place, for the same reason. The editor does not have a rule for scrolling
            // to a new section and another for scrolling to a focus: whatever holds the
            // caret gets brought into the strip, and the caret is only ever in one
            // thing. This page had two ad-hoc handlers instead, one per draft, so a
            // focus and a rename — which take the caret without either flag moving —
            // scrolled to nothing at all.
            .onChange(of: namingHeading) { _, id in
                guard let id else { return }
                // Next turn, not a timed beat: the room under the page has just grown to
                // the keyboard's height and the scroll should leave with that, not after
                // it. The row does not have to be built yet — it is in the tree, which is
                // all `scrollTo` needs, and `CaretSeekingField` picks up the caret when
                // the scroll puts it in a window.
                DispatchQueue.main.async {
                    withAnimation { proxy.scrollTo(id, anchor: stripAnchor) }
                }
            }
            // The keyboard confirming its height. Usually this changes nothing, because
            // the page was already laid out for it — it is here for the launch where the
            // guess was wrong, and for a keyboard that is not the size it was last time.
            .onChange(of: keyboardHeight) { _, height in
                guard height > 0 else { return }
                lastKeyboardHeight = height
                guard let id = namingHeading else { return }
                DispatchQueue.main.async {
                    withAnimation { proxy.scrollTo(id, anchor: stripAnchor) }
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
