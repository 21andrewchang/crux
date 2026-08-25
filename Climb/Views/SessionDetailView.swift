import Combine
import PostHog
import SwiftData
import SwiftUI
import UIKit

/// The note. Type freely; "Start Attempt" drops a recorded go into the document.
struct SessionDetailView: View {
    @Bindable var session: ClimbSession
    /// Raise the keyboard as the note opens — true only for a note just created.
    var startsEditing = false
    /// The note is standing in for the whole app during onboarding. Its own top-bar
    /// actions — the ellipsis, and Delete under it — are not part of the walkthrough,
    /// so the corner is left to whoever is hosting it (see `RootView`).
    var isOnboarding = false
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    /// Only consulted for notes saved before climbs became plain text: an old stored
    /// climb's marker resolves to its name and comes back as an inline bubble.
    @Query private var climbs: [Climb]

    /// One handle per page — each tab is its own editor, with its own cursor and its
    /// own undo stack, and the bar's buttons act on whichever is open.
    @State private var controllers = NoteTab.allCases.map { _ in NoteEditorController() }
    /// The page on screen. Turned by the pills above or by swiping the page itself.
    @State private var tab: NoteTab
    /// Which page holds the keyboard, if any. A page turn hands focus from one editor
    /// to the next, so this is the pair of them rather than a single flag.
    @State private var focusedTab: NoteTab?
    /// The check-in, back over the note — what tapping the card on the check-in page
    /// asks for, when you want to change an answer or read what you said.
    @State private var isCheckingIn = false
    /// The name in the header, which is the session's rather than any page's.
    @FocusState private var isTitleFocused: Bool

    /// How far the open page is scrolled, which is how far the head of the note has
    /// been carried up with it. Its own object rather than a `@State` number so a
    /// scroll redraws the header alone and not the four editors under it.
    @State private var headerScroll = HeaderScroll()
    /// How far the structured page is scrolled. Held here because that page is not an
    /// editor and has no controller to be asked on the way back to it.
    @State private var mainScroll: CGFloat = 0
    /// The line the head of the note rests on the bottom edge of — where every page
    /// starts its text. A position on the screen rather than a height, so the page and
    /// the header are measuring their top off the same thing and cannot come apart.
    @State private var headerBottom: CGFloat = 0

    /// The global bar's model — the bar and the timer live above the whole
    /// navigation stack (see SessionListView); this page just registers its
    /// actions with it while on screen.
    @Environment(BottomBarModel.self) private var barModel
    private var stopwatch: StopwatchModel { barModel.stopwatch }
    @State private var pendingAttemptID: UUID?
    /// The climb the recording about to start belongs to, when it was started from
    /// that climb's own page. This is what lets a go land in the middle of the
    /// session instead of only at the end of it.
    @State private var pendingClimbBlock: NoteBlock?
    /// The climb whose page is open over the structured note.
    /// Whether the page is showing the row a section is named in. No block exists
    /// while this is up.
    @State private var isAddingSection = false
    /// Adding a climb: a draft row on the page with a field in it. Nothing is written
    /// while this is up — an unnamed draft never becomes a block.
    @State private var isAddingClimb = false
    /// A focus just written, handed to the page so its card opens with the caret in it.
    @State private var focusToEdit: UUID?
    /// A climb named in that sheet and headed for the camera. The block is made when
    /// the recording lands, so backing out of the camera leaves nothing behind.
    @State private var pendingNewClimbName: String?
    @State private var climbPendingDelete: NoteBlock?
    /// A retake asked for from the replay page, waiting for that sheet to close.
    @State private var retakeAfterClose = false
    /// When the attempt being reviewed stopped recording — what its rest is measured
    /// from once the page closes.
    @State private var attemptRestStart: Date?
    @State private var openedAttemptID: UUID?
    /// Outlives `openedAttemptID`, which is already nil by the time the sheet's dismissal
    /// handler runs.
    @State private var editedAttemptID: UUID?
    /// Where the opened attempt's player starts — set by tapping a timestamp in the note.
    @State private var openedAttemptStart: TimeInterval?
    /// Times the swap between the parked system bar and the keyboard bar.
    @State private var barPark = BarParkModel()
    /// Tracked off the keyboard notifications to tell rises from dismissals.
    @State private var keyboardHeight: CGFloat = 0
    @State private var isConfirmingDelete = false
    @State private var isConfirmingRowDelete = false
    /// Camera tapped while the rest countdown is still running.
    @State private var doomedRowCount = 0
    /// Attempts whose rows have been removed but whose deletion is still undoable.
    @State private var detached: [DetachedAttempt] = []
    /// Where in the note this open should land — set when the note was opened from a
    /// search result. Nil every other time, which is a note opened at its own start.
    var opening: SessionOpening?
    /// Whether that landing has happened. Once only: coming back to the note from the
    /// attempt it just opened must not open it again.
    @State private var didLand = false

    /// The tutorial's walkthrough. Built with the session rather than started on
    /// appearance, so the very first bar this page draws is already the right one.
    @State private var guide: TutorialGuide

    init(session: ClimbSession,
         startsEditing: Bool = false,
         isOnboarding: Bool = false,
         opening: SessionOpening? = nil) {
        self.session = session
        self.startsEditing = startsEditing
        self.isOnboarding = isOnboarding
        self.opening = opening
        _guide = State(initialValue: TutorialGuide(session: session))
        // Before anything reads a page: a note written before the tabs kept its name
        // as its first line, and the header has to be handed it rather than the main
        // page opening with the title still sitting in it. Does nothing the second
        // time, which is every time after this one.
        session.splitTitleIfNeeded()
        // The check-in happens over the whole screen before the note is ever on it
        // (`CheckInFlow`), so by the time a note opens there is nothing left to answer
        // — a session begins where a session begins, which is the warm-up. The
        // walkthrough is taught on the main page and opens there instead, and a
        // session already ended opens on the last page: there is nothing left to log
        // in one, so it is opened to be read rather than written in.
        // Arrived at from search, the note opens on the page the thing found is
        // written on rather than where a session would start.
        _tab = State(initialValue: opening?.tab ?? Self.openingTab(for: session))
    }

    /// Where the note opens. The walkthrough owns the main page; a finished session
    /// opens on its review; everything else opens where a session starts.
    private static func openingTab(for session: ClimbSession) -> NoteTab {
        if session.id == Tutorial.id { return .main }
        return session.endedAt != nil ? .review : .warmUp
    }

    /// The page holding the keyboard, if the note is being typed in at all.
    private var isEditing: Bool { focusedTab != nil }

    /// The top of the note's tree — what an attempt's climb, and so its number within
    /// that climb, is read off.
    private var rootBlocks: [NoteBlock] {
        session.blocks.filter { $0.parent == nil }.sorted { $0.order < $1.order }
    }

    /// The handle for the page on screen — what the bar's buttons and the attempt
    /// sheets act through.
    private var editorController: NoteEditorController { controllers[tab.rawValue] }

    var body: some View {
        ZStack(alignment: .top) {
            // The pages run the whole height of the screen, under the bars at both
            // ends and under the header itself — they hold the room open with their
            // own content inset, so what is chrome is chrome and what is page is the
            // whole screen.
            pages
            NoteHeader(session: session,
                       scroll: headerScroll,
                       tab: $tab,
                       placeholder: guide.isRunning ? NoteDocument.workoutName : NoteDocument.titlePlaceholder,
                       isTitleFocused: $isTitleFocused,
                       onBottom: { headerBottom = $0 })
        }
        .background(Color.black)
        .background(BarParkAnchor(model: barPark))
        // The timer renders globally, above the navigation stack
        // (SessionListView); this page mirrors the state it positions itself
        // off, and wires the keyboard swap: the global capsule gets the same
        // flip the bar chrome does — hidden the instant the keyboard bar
        // lifts, back when the clone lands or the screen exits.
        // The rest capsule is drawn globally, over the whole stack, so the walkthrough
        // reaches it through the bar's model rather than directly.
        .onChange(of: guide.isRestUnlocked, initial: true) {
            barModel.isRestLocked = !guide.isRestUnlocked
        }
        // Every ask answered is worth feeling — the button pressed and the name given
        // both count, which is what `reached` counts. Only going forward: walking the
        // walkthrough back is a correction, not an achievement.
        .onChange(of: guide.reached) { was, now in
            guard now > was else { return }
            Haptics.stepDone()
        }
        // The walkthrough's last step, and the only one that leaves nothing behind in
        // the note: opening the rest panel is a tap and nothing else, so it is watched
        // here rather than read back out of the document.
        .onChange(of: stopwatch.isChoosing) { _, isChoosing in
            if isChoosing { guide.restOpened() }
        }
        .confirmationDialog("Delete this climb?",
                            isPresented: Binding(get: { climbPendingDelete != nil },
                                                 set: { if !$0 { climbPendingDelete = nil } }),
                            titleVisibility: .visible) {
            if let block = climbPendingDelete {
                let goes = block.children.filter { $0.kind == .attempt }.count
                Button("Delete climb and \(goes) \(goes == 1 ? "go" : "goes")",
                       role: .destructive) {
                    deleteClimb(block)
                    climbPendingDelete = nil
                }
            }
            Button("Cancel", role: .cancel) { climbPendingDelete = nil }
        } message: {
            Text("The recordings on it go too, and they cannot be made again.")
        }
        .onAppear {
            // The structured page reads the tree, so the tree has to exist. Additive
            // and once-only: `bodyText` is left exactly as it is, and clearing
            // `didBuildBlocks` builds it again from scratch.
            if session.blocksVersion < NoteBlockMigration.version {
                NoteBlockMigration.build(for: session, in: modelContext, library: climbs)
                try? modelContext.save()
            }
            tidyEmptyHeadings()
            if guide.isRunning { Haptics.warmUp() }
            barPark.onParkedVisibilityChange = { barModel.parkedVisible = $0 }
            sweepStrayBars()
            // A note opened by the new-note button lands typing at its name, the way
            // Notes does — except the name is in the header now, not the first line.
            if startsEditing { isTitleFocused = true }
            // TEMPORARY: the probe run focuses the page itself after a beat, which is
            // the tap the header bug is reported against.
            if ProcessInfo.processInfo.arguments.contains("-headerProbe") {
                DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                    isTitleFocused = false
                    editorController.focus()
                }
            }
        }
        // The name is the one thing above the tabs, so it saves on its own rather than
        // through a page's editor.
        // Focusing the title is the one thing that summons the stray bar, so it is
        // swept the moment the header takes or gives up the keyboard as well.
        .onChange(of: isTitleFocused) { _, _ in sweepStrayBars(after: 0.4) }
        .onChange(of: session.title) {
            // A title is one line. `axis: .vertical` lets it wrap, which also lets
            // Return put a break in it — so the break is taken as the Done it meant.
            if session.title.contains("\n") {
                session.title = session.title.replacingOccurrences(of: "\n", with: " ")
                    .trimmingCharacters(in: .whitespaces)
                isTitleFocused = false
            }
            session.updatedAt = Date()
            saveChanges()
        }
        // Turning a page with the keyboard up would leave it up over a page nobody
        // asked to type in.
        // Felt here rather than on the pills, so a page turned by swiping lands the
        // same as one turned by tapping — it is the page arriving that is worth a tap
        // of the phone, not the gesture that asked for it.
        .onChange(of: tab) { left, arrived in
            Haptics.selection()
            // The page being left is the one holding the keyboard, so it is the one
            // asked to give it up.
            controllers[left.rawValue].endEditing()
            isTitleFocused = false
            // The page arrived at has its own scroll position, and nothing will report
            // it until someone touches it — so it is asked, and the head of the note
            // travels to where that page has it rather than cutting to it. A page turn
            // is a move between two places, not a place appearing.
            withAnimation(.snappy(duration: 0.3)) {
                headerScroll.travel = scrollPosition(of: arrived)
            }
        }

        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillChangeFrameNotification)) { note in
            guard let frame = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else { return }
            keyboardHeight = max(0, UIScreen.main.bounds.maxY - frame.minY)
            barModel.keyboardHeight = keyboardHeight
            // The bar swap: rising (only for the note's own keyboard, not a
            // sheet's) hides the parked items this instant and starts tracking
            // the clone's position; the swap back fires off where the clone
            // actually is mid-slide, with the duration only as a backstop.
            let duration = note.userInfo?[UIResponder.keyboardAnimationDurationUserInfoKey] as? TimeInterval ?? 0.25
            if keyboardHeight > 0 {
                if isEditing { barPark.lift() }
            } else {
                barPark.parkBy(duration)
            }
            // The keyboard is what makes SwiftUI build its second bar — see
            // `hideStrayToolbars`. Swept as it moves, either way, and again a beat
            // later: the toolbar is put up alongside the keyboard rather than with
            // the notification that announces it.
            sweepStrayBars(after: duration)
        }
        // Without this, the bottom bar would dodge the keyboard and briefly float
        // over it during focus transitions; the accessory already covers that case.
        .ignoresSafeArea(.keyboard)
        // The page it opens on is handed over in the init. The rest of the arrival
        // happens here, once the push has actually finished: the editor is laid out by
        // then, and a sheet raised mid-transition is a sheet that never appears.
        .task {
            guard !didLand, let opening else { return }
            didLand = true
            try? await Task.sleep(for: .milliseconds(350))
            if let reveal = opening.reveal {
                editorController.reveal(reveal)
            }
            guard let attemptID = opening.attemptID else { return }
            // A beat after the note has landed on the row, so the page is already at
            // the right place when the player comes down over it.
            try? await Task.sleep(for: .milliseconds(250))
            openedAttemptStart = opening.start
            openedAttemptID = attemptID
        }
        .onDisappear {
            barPark.stopSweeping()
            barPark.restore()
            barModel.isEditing = false
            barModel.isRestLocked = false
            discardDetachedAttempts()
        }
        // No date in the top bar — it lives in the note itself, above the title.
        .navigationBarTitleDisplayMode(.inline)
        // Both bars are their own floating buttons and nothing else: no backdrop
        // behind either of them, so the page is one surface from the top edge of the
        // screen to the bottom rather than a top, a middle and a bottom.
        .toolbarBackgroundVisibility(.hidden, for: .navigationBar)
        .toolbarBackgroundVisibility(.hidden, for: .bottomBar)
        .scrollEdgeEffectHidden(true, for: .all)
        .toolbar { toolbarContent }
        .confirmationDialog("Delete this session?", isPresented: $isConfirmingDelete, titleVisibility: .visible) {
            Button("Delete Session", role: .destructive, action: deleteSession)
        } message: {
            Text("This deletes the note and every attempt recorded in it.")
        }
        // An alert, not a sheet: it lands in the middle of the note with the keyboard
        // still up, where the row being deleted is.
        .alert(doomedRowCount == 1 ? "Delete this attempt?" : "Delete \(doomedRowCount) attempts?",
               isPresented: $isConfirmingRowDelete) {
            Button("Cancel", role: .cancel) { editorController.cancelPendingDeletion() }
            Button("Delete", role: .destructive) { editorController.confirmPendingDeletion() }
        } message: {
            Text(doomedRowCount == 1
                 ? "The video will not be deleted."
                 : "Their videos will not be deleted.")
        }
        // A sheet, same as the replay page, so recording and replaying an attempt are
        // one shape on screen. The flow decides for itself when swipe-to-dismiss is
        // allowed — free before recording starts, off once a take is on the line.
        .fullScreenCover(isPresented: $isCheckingIn) {
            CheckInFlow(
                answers: session.checkIn,
                onFinish: { answers in
                    session.checkIn = answers
                    session.updatedAt = Date()
                    isCheckingIn = false
                    saveChanges()
                    // The card is a view onto the model and never a copy of it, but it
                    // is UIKit inside the text view and nothing tells it the model
                    // moved — so it is asked to read itself again.
                    editorController.refreshCheckIn()
                },
                onSkip: { isCheckingIn = false },
                // Reopened from inside the note there is nowhere else for either button
                // to go: the session is already open behind the cover, so Later and
                // Start session are the same door from here.
                onLater: { answers in
                    session.checkIn = answers
                    session.updatedAt = Date()
                    isCheckingIn = false
                    saveChanges()
                    editorController.refreshCheckIn()
                })
        }
        .sheet(item: $pendingAttemptID, onDismiss: closeAttemptSheet, content: attemptFlow)
        // A native sheet, so dragging the page around comes from the system. On dismiss
        // rather than on Done: the note has to come back showing what the page ended up
        // saying.
        .sheet(item: $openedAttemptID, onDismiss: {
            syncEditedAttempt()
            // A retake can't open the camera until this sheet is actually gone — two
            // sheets swapping in one turn of the run loop leaves neither on screen.
            if retakeAfterClose {
                retakeAfterClose = false
                pendingAttemptID = UUID()
            }
        }) { id in
            if let attempt = attempt(for: id) {
                AttemptDetailView(
                    attempt: attempt,
                    // The tree first: the main page has no editor to ask any more, and
                    // its controller's `groupOrdinal` returns nil there — which is what
                    // dropped the sheet back to the session-wide number.
                    ordinal: NoteBlock.find(attempt: id, under: rootBlocks)?.attemptOrdinal
                        ?? editorController.groupOrdinal(of: id)
                        ?? session.ordinal(of: id),
                    // Every go on the structured page belongs to a climb, so the page
                    // is headed by it and the go's number reads underneath.
                    climbName: climbName(forAttempt: id),
                    startAt: openedAttemptStart,
                    stopwatch: stopwatch,
                    // Both do exactly what deleting the row in the note does — the
                    // reconcile on dismiss detaches the attempt, and Undo in the
                    // corner covers it until the note is left. Retake then opens the
                    // camera on the way out.
                    actions: AttemptActions(
                        onRetake: {
                            removeAttemptRow(id: id)
                            retakeAfterClose = true
                            openedAttemptID = nil
                        },
                        onDelete: {
                            removeAttemptRow(id: id)
                            openedAttemptID = nil
                        }
                    ),
                    onDone: { openedAttemptID = nil }
                )
            }
        }
    }

    // MARK: Header

    /// Scrolling on the page that is open. Straight through, no thresholds and no
    /// latching: the head of the note is being carried by the page under it, so it
    /// moves exactly as far as the page does until the pills reach the top.
    ///
    /// Pulling past the top is not travel — the head stays where it is rather than
    /// being dragged further down than it belongs.
    private func pageScrolled(_ distance: CGFloat, from page: NoteTab) {
        // Kept whether or not this page is the current one: it is what the head travels
        // to when the page is turned back to, and by then nothing is reporting.
        if page == .main { mainScroll = max(0, distance) }
        guard page == tab else { return }
        headerScroll.travel = max(0, distance)
    }

    // MARK: Pages

    /// The four documents, swipeable. Each is a real editor of its own, so turning a
    /// page keeps the cursor, the scroll and the undo stack of the one you left.
    private var pages: some View {
        TabView(selection: $tab) {
            ForEach(NoteTab.allCases) { page in
                self.page(for: page)
                    // On the page itself, not on the `TabView` around it: the paging
                    // view lays its children out inside the bars whatever the
                    // container was told, and a page inset by them is a page cut off
                    // in a straight line at both ends.
                    //
                    // The keyboard is in there with the bars deliberately. Left out,
                    // SwiftUI slides the whole page up to keep the caret clear of the
                    // keyboard — and the head of the note, which ignores the keyboard,
                    // stays where it is, so the note ends up printed behind the pills.
                    // The page handles the keyboard itself, in its own bottom inset.
                    .ignoresSafeArea(.all, edges: .vertical)
                    .tag(page)
            }
        }
        .tabViewStyle(.page(indexDisplayMode: .never))
        // Both here and on each page, and both are load-bearing: this one is what
        // stops the paging view clipping its children at the bars — measured with the
        // editor tinted, which showed its frame ending exactly at the nav bar and the
        // toolbar — and the one inside is what stops each page laying itself out
        // inside them.
        .ignoresSafeArea(.all, edges: .vertical)
    }

    /// One page. Three of the four are editors; the review is not a document at all —
    /// it is counted off what the other three logged, so it is built rather than typed
    /// into. See `SessionReviewView`.
    @ViewBuilder
    private func page(for page: NoteTab) -> some View {
        if page == .review {
            SessionReviewView(session: session,
                              topInset: headerBottom,
                              onChange: saveChanges,
                              onEnd: {})
        } else if page == .main {
            // The structured page, on the tab that matters most. The other two are
            // still the old editor: this is the comparison, not the replacement.
            SessionBlockView(
                session: session,
                topInset: headerBottom,
                onRecord: { climb in
                    pendingClimbBlock = climb
                    startAttempt()
                },
                onOpenAttempt: {
                    openedAttemptStart = nil
                    openedAttemptID = $0
                    editedAttemptID = $0
                },
                onDeleteAttempt: { discardAttempt(id: $0) },
                onSeekAttempt: { id, seconds in
                    openedAttemptStart = seconds
                    openedAttemptID = id
                    editedAttemptID = id
                },
                addingClimb: $isAddingClimb,
                onCreateClimb: { name in makeClimbBlock(named: name) },
                onDeleteClimb: { askToDeleteClimb($0) },
                onDeleteBlock: { deleteBlock($0) },
                focusToEdit: $focusToEdit,
                addingSection: $isAddingSection,
                onCreateSection: { name in addSectionBlock(named: name) },
                keyboardHeight: keyboardHeight,
                onScroll: { pageScrolled($0, from: .main) }
            )
            // What the bar over the keyboard does, for whichever field on this page is
            // being typed into.
            .environment(\.noteBarActions, NoteBarActions(
                stopwatch: stopwatch,
                guide: guide,
                onAddClimb: { isAddingClimb = true },
                onAddSection: { isAddingSection = true },
                onStartAttempt: startAttempt,
                onAddFocus: addFocusBlock))
        } else {
            editor(for: page)
        }
    }

    private func editor(for page: NoteTab) -> some View {
        NoteEditor(
            session: session,
            tab: page,
            controller: controllers[page.rawValue],
            onStartAttempt: startAttempt,
            onAddClimb: { editorController.insertClimbHeader() },
            onAddSection: { editorController.insertSectionHeader() },
            onAddFocus: addFocusBlock,
            stopwatch: stopwatch,
            guide: guide,
            barPark: barPark,
            onOpenAttempt: {
                openedAttemptStart = nil
                openedAttemptID = $0
                editedAttemptID = $0
            },
            onSeekAttempt: { id, seconds in
                openedAttemptStart = seconds
                openedAttemptID = id
                editedAttemptID = id
            },
            legacyClimbName: { id in climbs.first { $0.id == id }?.name },
            onConfirmDelete: { count in
                doomedRowCount = count
                isConfirmingRowDelete = true
            },
            onChange: saveChanges,
            onFocusChange: { focused in focusChanged(page, focused: focused) },
            onOpenCheckIn: { isCheckingIn = true },
            onScroll: { pageScrolled($0, from: page) },
            topInset: headerBottom
        )
    }

    /// A page taking or giving up the keyboard. Two pages can report in one turn of the
    /// run loop — a swipe hands focus straight over — so a page only ever clears the
    /// flag it set itself.
    private func focusChanged(_ page: NoteTab, focused: Bool) {
        if focused {
            focusedTab = page
        } else if focusedTab == page {
            focusedTab = nil
        }
        barModel.isEditing = isEditing
        // The keyboard can come back without the will-change notification
        // arriving in a useful order — dismissing the attempt sheet hands
        // focus straight back — so the bar swap keys off focus too.
        if focused { barPark.lift() }
    }

    // MARK: Toolbar

    /// Split out of `body` purely for the type-checker: inlined, the toolbar's
    /// branches plus the sized glyphs push the one-expression body past what it
    /// will solve in reasonable time.
    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        // Onboarding owns both corners itself — back to the quiz, and Skip/Done — so
        // the note contributes nothing up top while it is the walkthrough.
        if isOnboarding {
            ToolbarItem(placement: .topBarTrailing) { EmptyView() }
        } else if isEditing || isTitleFocused {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    editorController.endEditing()
                    isTitleFocused = false
                } label: {
                    Label { Text("Done") } icon: { topBarGlyph("checkmark") }
                }
                .labelStyle(.iconOnly)
            }
        } else {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("Delete", systemImage: "trash", role: .destructive) {
                        isConfirmingDelete = true
                    }
                } label: {
                    Label { Text("More") } icon: { topBarGlyph("ellipsis") }
                        .labelStyle(.iconOnly)
                }
            }
        }

        // The leading pill: real system bottom-bar items, which is what
        // buys the Notes push transition — the search field morphs into
        // these. Only the timer stays out of the system bar (rendered
        // globally over the stack; it could never be chromed right here);
        // the trailing stand-in below holds its slot open and relays its
        // taps, since the bar band swallows touches aimed at overlays.
        // While editing, the keyboard accessory clone in NoteEditor takes
        // over at the same metrics; `barPark` snaps the bar's chrome and
        // the global capsule in step with the keyboard.
        //
        // Left alone, these draw at the system's own ~27pt bar metric, and a
        // `.font` on the item does NOT move them — the bar re-applies its own
        // metric to a `systemImage` label. So the mark is handed over as a
        // finished raster from `barGlyph` instead, the very same call the
        // keyboard clone makes: not an SF Symbol as far as the bar is
        // concerned, so nothing downstream can resize it. Both bars therefore
        // draw one identical image, and the icons hold their size through the
        // keyboard swap.
        ToolbarItemGroup(placement: .bottomBar) {
            Button {
                if tab == .main { isAddingSection = true } else { editorController.insertSectionHeader() }
            } label: {
                Label { Text("New Folder") } icon: {
                    // A folder, not "AA": a section is a group of climbs, and the old
                    // mark named the typographic operation that happened to make one.
                    systemBarGlyph("folder.fill", opacity: lockedFade(guide.isSectionUnlocked))
                }
            }
            .labelStyle(.iconOnly)
            .dampedToolbarMorph()
            .allowsHitTesting(guide.isSectionUnlocked)
            // Darkened out while the tutorial's walkthrough is still working up to
            // them — see `TutorialGuide`. Both bars dim the same buttons, so the
            // keyboard swap lands on the same pill either way. Held back by hit
            // testing rather than `disabled`, which the system dims a second time
            // on top of ours and would leave this bar darker than the clone.
            Button {
                if tab == .main { isAddingClimb = true } else { editorController.insertClimbHeader() }
            } label: {
                Label { Text("New Climb") } icon: {
                    // A circle, not a plus: it is the mark a climb wears on the page,
                    // so the button shows the thing it makes. The rest of this bar
                    // names nouns too — a section is `textformat.size`, a go is a
                    // camera — and `plus` was the one verb in the row.
                    systemBarGlyph("circle.fill", opacity: lockedFade(guide.isClimbUnlocked))
                }
            }
            .labelStyle(.iconOnly)
            .dampedToolbarMorph()
            .allowsHitTesting(guide.isClimbUnlocked)
            Button(action: startAttempt) {
                Label { Text("Record Attempt") } icon: {
                    systemBarGlyph("video.fill", opacity: lockedFade(guide.isAttemptUnlocked))
                }
            }
            .labelStyle(.iconOnly)
            .dampedToolbarMorph()
            .allowsHitTesting(guide.isAttemptUnlocked)
            // Last in the group, past the camera: a focus is what you set once the go
            // is behind you and you are sitting the rest out, so it sits at the end of
            // the row rather than in the middle of the things you reach for first.
            Button(action: addFocusBlock) {
                Label { Text("New Focus") } icon: {
                    systemBarGlyph("target", opacity: lockedFade(guide.isAttemptUnlocked))
                }
            }
            .labelStyle(.iconOnly)
            .dampedToolbarMorph()
            .allowsHitTesting(guide.isAttemptUnlocked)
        }
        ToolbarSpacer(.flexible, placement: .bottomBar)
        ToolbarItem(placement: .bottomBar) {
            Button {
                stopwatch.toggleMenu()
            } label: {
                // Under-sized by the system's ~14-per-side label padding so
                // the slot matches the capsule; hit area grown back out.
                // No measuring here — the capsule's position is pinned once
                // off the settled list, and tracking it across transitions
                // made it jump.
                Color.clear
                    .frame(width: max(20, barModel.capsuleWidth - 28 + 16), height: 48)
                    .contentShape(Rectangle().inset(by: -14))
            }
            .buttonStyle(.plain)
            // The capsule it stands in for is dark and deaf during the walkthrough;
            // the relay has to be too, or the panel opens from behind it.
            .disabled(!guide.isRestUnlocked)
        }
        .sharedBackgroundVisibility(.hidden)
    }

    /// Takes down the second bottom bar SwiftUI leaves behind whenever the keyboard
    /// has been up: watched for frame by frame across the keyboard's own animation,
    /// which is when the stray one turns up.
    private func sweepStrayBars(after delay: TimeInterval = 0) {
        barPark.sweepStrayToolbars(for: delay + 0.6)
    }

    /// How far down a bar glyph is drawn for a step the walkthrough has not reached.
    private func lockedFade(_ isUnlocked: Bool) -> Double {
        isUnlocked ? 1 : TutorialGuide.lockedOpacity
    }

    // MARK: Building the structured page

    /// Where a new top-level thing goes: under the last section on the page, or at the
    /// page's own end when there isn't one. A section is top-level and everything
    /// written after it belongs to it, so the last one is the open group.
    private var openSection: NoteBlock? {
        rootBlocks.last { $0.kind == .section && $0.tab == .main }
    }

    private func nextOrder(under parent: NoteBlock?) -> Int {
        (parent?.children.count ?? rootBlocks.filter { $0.tab == .main }.count)
    }

    /// Writes a climb onto the page. Called only once there is something to write —
    /// a name, or a go that has actually been recorded.
    @discardableResult
    private func makeClimbBlock(named name: String) -> NoteBlock {
        let parent = openSection
        let block = NoteBlock(kind: .climb, tab: .main,
                              order: nextOrder(under: parent), text: name)
        modelContext.insert(block)
        if let parent { block.parent = parent } else { block.session = session }
        saveChanges()
        Haptics.selection()
        return block
    }

    /// A climb the heading's menu has asked to delete, held until it is confirmed.
    /// Only ever set for a climb with goes on it — an empty one goes straight away,
    /// since there is nothing to lose and a dialog for nothing is just a dialog.
    ///
    /// The confirmation is about the recordings. A climb's block cascades to its
    /// attempts' blocks, and the videos those point at exist nowhere else.
    private func askToDeleteClimb(_ block: NoteBlock) {
        let goes = block.children.filter { $0.kind == .attempt }.count
        if goes == 0 {
            deleteClimb(block)
        } else {
            climbPendingDelete = block
        }
    }

    private func deleteClimb(_ block: NoteBlock) {
        for child in block.children where child.kind == .attempt {
            if let id = child.attempt?.id { discardAttempt(id: id) }
        }
        modelContext.delete(block)
        saveChanges()
        Haptics.selection()
    }

    /// Writes a section onto the page. Called only once it has a name — an unnamed
    /// one never becomes a block at all.
    private func addSectionBlock(named name: String) {
        let block = NoteBlock(kind: .section, tab: .main,
                              order: rootBlocks.filter { $0.tab == .main }.count,
                              text: name)
        modelContext.insert(block)
        block.session = session
        saveChanges()
        Haptics.selection()
    }

    /// Clears headings that were written before the page stopped making them up front:
    /// a section or climb with no name and nothing under it stands for nothing, and
    /// there is now no way to make another.
    private func tidyEmptyHeadings() {
        var doomed: [NoteBlock] = []
        func walk(_ blocks: [NoteBlock]) {
            for block in blocks {
                if block.groups,
                   block.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                   block.children.isEmpty {
                    doomed.append(block)
                }
                walk(block.orderedChildren)
            }
        }
        walk(rootBlocks)
        guard !doomed.isEmpty else { return }
        for block in doomed { modelContext.delete(block) }
        saveChanges()
    }


    /// The climb a go is filed under, as the attempt page heads itself. An unnamed
    /// climb still reads as one — the page says which climb you are on either way.
    /// An attempt by id, from wherever it actually is.
    ///
    /// `session.attempt(with:)` alone was not enough. A go recorded on the structured
    /// page lives in two places — the session's `attempts` and the `NoteBlock` that
    /// draws its row — and when those disagreed the review sheets fell through their
    /// `if let` and presented nothing at all, which is a grey screen and no way to tell
    /// what went wrong. The tree is asked as well, and `detached` after it, so a sheet
    /// opens on the attempt if the attempt exists anywhere.
    private func attempt(for id: UUID) -> Attempt? {
        session.attempt(with: id)
            ?? NoteBlock.find(attempt: id, under: rootBlocks)?.attempt
            ?? detached.first { $0.attempt.id == id }?.attempt
    }

    private func climbName(forAttempt id: UUID) -> String? {
        guard let block = NoteBlock.find(attempt: id, under: rootBlocks),
              let climb = block.parent, climb.kind == .climb
        else { return nil }
        return named(climb.text)
    }

    /// The climb the camera is recording into.
    ///
    /// Derived rather than read straight off `pendingClimbBlock`: the sheet's content
    /// is built from the view as it stood when `pendingAttemptID` flipped, and both are
    /// set in the same turn — so the state could still read nil there and the page
    /// opened headed "Attempt 1" with no climb on it. The last climb on the page is
    /// the answer either way, which is what the bar's camera means.
    private var recordingClimb: NoteBlock? {
        pendingClimbBlock ?? (tab == .main ? lastClimbBlock : nil)
    }

    /// The climb the recording in flight belongs to — its block if it has one, or the
    /// name typed on the way to the camera.
    private var pendingClimbName: String? {
        if let block = recordingClimb { return named(block.text) }
        return pendingNewClimbName.map(named)
    }

    /// The number the go about to be recorded will carry within its climb.
    private var recordingOrdinal: Int? {
        recordingClimb.map { $0.children.filter { $0.kind == .attempt }.count + 1 }
    }

    /// A climb's name as a heading reads it: an empty one is still a climb, and says so.
    private func named(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? NoteDocument.newClimbPlaceholder
            : text
    }

    /// The last climb written on the structured page, wherever it sits in the tree.
    private var lastClimbBlock: NoteBlock? {
        var found: NoteBlock?
        func walk(_ blocks: [NoteBlock]) {
            for block in blocks {
                if block.kind == .climb { found = block }
                walk(block.orderedChildren)
            }
        }
        walk(rootBlocks.filter { $0.tab == .main })
        return found
    }

    // MARK: Attempt lifecycle

    /// Writes a focus onto the page — what you are trying on the next go.
    ///
    /// It lands where you are rather than at the end: under the climb you are on if
    /// there is one, so a focus reads as belonging to that problem, and at the top
    /// level otherwise.
    private func addFocusBlock() {
        let parent = lastClimbBlock
        let block = NoteBlock(kind: .focus, tab: .main,
                              order: parent?.children.count ?? rootBlocks.filter { $0.tab == .main }.count)
        block.parent = parent
        if parent == nil { block.session = session }
        modelContext.insert(block)
        saveChanges()
        focusToEdit = block.id
    }

    /// Takes a block off the page. Only a focus for now, which asks for this itself
    /// when it is committed empty.
    private func deleteBlock(_ block: NoteBlock) {
        modelContext.delete(block)
        saveChanges()
    }

    /// What the go about to be recorded is for.
    ///
    /// The focus written under the climb it will belong to, newest first — a climb you
    /// come back to later in the session keeps whatever you last decided about it. With
    /// nothing there, the last focus written anywhere in the session, which is what a
    /// go on a fresh climb inherits.
    private var focusForNextAttempt: String {
        let climb = pendingClimbBlock ?? lastClimbBlock
        if let own = climb?.orderedChildren.last(where: { $0.kind == .focus })?.text,
           !own.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return own
        }
        var latest: NoteBlock?
        func walk(_ blocks: [NoteBlock]) {
            for block in blocks {
                if block.kind == .focus,
                   !block.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    if latest == nil || block.order >= latest!.order { latest = block }
                }
                walk(block.orderedChildren)
            }
        }
        walk(rootBlocks.filter { $0.tab == .main })
        return latest?.text ?? ""
    }

    /// How far a page is scrolled, for the head of the note to travel to when that page
    /// is turned to.
    ///
    /// The structured page has no editor to ask. Reading its controller gave an
    /// untouched one's zero, so arriving at it put the head back at the top of a page
    /// that was scrolled halfway down — and the first flick reported the truth and threw
    /// it away again.
    ///
    /// Its own method rather than a ternary inline: `body` was already close enough to
    /// the type-checker's budget that one more argument on the attempt sheet tipped it
    /// into "unable to type-check in reasonable time".
    private func scrollPosition(of page: NoteTab) -> CGFloat {
        page == .main ? mainScroll : max(0, controllers[page.rawValue].scrolledDistance)
    }

    /// The camera and the page that follows it, as a method rather than inline in the
    /// sheet.
    ///
    /// `body` had grown large enough that adding one argument here put the whole
    /// expression past the type-checker's budget — "unable to type-check in reasonable
    /// time", reported against an unrelated line further up, which is how that failure
    /// always presents. Lifted out, it is checked on its own.
    @ViewBuilder
    private func attemptFlow(for id: UUID) -> some View {
            AttemptFlowView(
                attemptID: id,
                // Recording from a climb's page: the number is that climb's next, not
                // the page's.
                ordinal: recordingOrdinal ?? editorController.nextAttemptOrdinal(),
                // The heading this attempt will land under, so the recording page is
                // headed like the replay page.
                focus: focusForNextAttempt,
                climbName: pendingClimbName ?? editorController.currentClimbName(),
                // The rest clock is started by the flow itself, the moment the
                // recording stops — the page that follows shows it running.
                stopwatch: stopwatch,
                attempt: { attempt(for: id) },
                onCapture: { saveAttempt(id: id, captured: $0) },
                onDiscard: { discardAttempt(id: id) },
                onClose: { pendingAttemptID = nil }
            )
            }

    private func startAttempt() {
        // On the structured page a go always belongs to a climb, so one is chosen (or
        // made) before the camera opens rather than the row landing loose at the end.
        if tab == .main, pendingClimbBlock == nil, pendingNewClimbName == nil {
            if let existing = lastClimbBlock {
                pendingClimbBlock = existing
            } else {
                // Nothing on the page to file it under yet. The climb is made when the
                // go lands rather than now, so a camera backed out of leaves the page
                // empty rather than holding an unnamed climb nobody asked for.
                pendingNewClimbName = ""
            }
        }
        // Mid-countdown or not, the camera opens straight away — cutting a rest short
        // is the shutter's business, not the door's, so the question is asked there
        // (see `AttemptFlowView`) by the button that actually does it.
        pendingAttemptID = UUID()
    }

    /// A recording becomes an attempt the moment it lands — there is no "save" step.
    /// The attempt joins the session first, then the row is inserted: the inline view
    /// reads its data straight out of the session as it lays out. The sheet stays up
    /// on the attempt's own page, where it can be annotated, retaken or deleted.
    private func saveAttempt(id: UUID, captured: CapturedAttempt) {
        let attempt = Attempt(id: id)
        attempt.videoFilename = captured.videoFilename
        attempt.thumbnailFilename = captured.thumbnailFilename
        attempt.videoDuration = captured.duration
        // Appended only. `attempts` declares `inverse: \Attempt.session`, so the append
        // sets `attempt.session` itself — assigning it first as well wrote both ends of
        // the same relationship in one turn, which is how the attempt ended up in the
        // array twice and the array ended up inconsistent.
        session.attempts.append(attempt)
        modelContext.insert(attempt)
        // PostHog: track new attempt recording
        PostHogSDK.shared.capture("attempt_recorded", properties: [
            "attempt_count": session.attempts.count,
            "duration_seconds": Int(captured.duration),
        ])

        // Notes are typed into the page over the next while, so the sheet closing is
        // what puts them into the document (`closeAttemptSheet`).
        editedAttemptID = id
        attemptRestStart = captured.stoppedAt

        // Filed under the climb it was recorded from, wherever that climb sits in the
        // page. The relationship is the filing — there is no position to insert at.
        // A climb named on the way to the camera is written now, not then: a capture
        // backed out of leaves the page as it was.
        if pendingClimbBlock == nil, let named = pendingNewClimbName {
            pendingClimbBlock = makeClimbBlock(named: named)
            pendingNewClimbName = nil
        }
        if let climbBlock = pendingClimbBlock {
            let row = NoteBlock(kind: .attempt, tab: .main,
                                order: climbBlock.children.count)
            row.attempt = attempt
            row.parent = climbBlock
            climbBlock.children.append(row)
            modelContext.insert(row)
            attempt.climb = climbBlock.climb
            pendingClimbBlock = nil
        }

        // Inserting rebuilds the rows, which also refreshes the heading's now-stale
        // "7 attempts · 3 sessions" line and renumbers the group.
        editorController.insertAttempt(id: id)
        saveChanges()
    }

    /// Retake and Delete both land here. The attempt was saved the instant it was
    /// recorded, so taking it back means unwinding all of it — row, record and video.
    /// Held onto first: pulling the row detaches the attempt from the session before
    /// the delete gets a look at it.
    private func discardAttempt(id: UUID) {
        // PostHog: track attempt deletion
        PostHogSDK.shared.capture("attempt_deleted")
        let doomed = session.attempt(with: id) ?? detached.first { $0.attempt.id == id }?.attempt
        editorController.removeMarker(for: id)
        detached.removeAll { $0.attempt.id == id }
        session.attempts.removeAll { $0.id == id }
        // The block that stood for it goes too. The old page's row *is* its marker, so
        // `removeMarker` was the whole job there; on the structured page the row is a
        // `NoteBlock` holding a reference to the attempt, and deleting only the attempt
        // left the block behind pointing at nothing — a row that renders as an empty
        // gap and comes back on every relaunch.
        for block in session.blocks where block.attempt?.id == id {
            modelContext.delete(block)
        }
        if let doomed {
            VideoStore.delete(doomed)
            modelContext.delete(doomed)
        }
        editedAttemptID = nil
        attemptRestStart = nil
        try? modelContext.save()
    }

    /// The sheet is gone: the rest this attempt got is however long the page was up,
    /// counted from the moment the recording stopped, and the notes written on it go
    /// into the document. Then back to typing under the new row — UIKit only restores
    /// the keyboard by itself when the note was being edited at present time, so
    /// asking makes it every time.
    private func closeAttemptSheet() {
        if let id = editedAttemptID, let start = attemptRestStart,
           let attempt = session.attempt(with: id) {
            attempt.restSeconds = Date().timeIntervalSince(start)
        }
        attemptRestStart = nil
        syncEditedAttempt()
        editorController.focus()
    }

    /// Takes a row out of the note from the attempt page itself.
    ///
    /// Clearing the edited id is the whole point: the sync that runs when the page is
    /// dismissed writes that attempt's notes back into the document, and with its row
    /// gone they land as ordinary text — clip clocks and all — with nothing left to
    /// bind them to. `discardAttempt` clears it for the same reason.
    private func removeAttemptRow(id: UUID) {
        editorController.removeMarker(for: id)
        // The structured page has no marker and no reconcile-on-dismiss, so removing
        // the marker removed nothing here: Retake and Delete from the review sheet were
        // no-ops on the tree, and a retake then recorded a *second* attempt beside the
        // one it was meant to replace. The block is the row on this page, so the block
        // is what has to go.
        for block in session.blocks where block.attempt?.id == id {
            modelContext.delete(block)
        }
        editedAttemptID = nil
        openedAttemptStart = nil
    }

    /// Notes written in the sheet are on the attempt already; this is what puts them
    /// into the note's own text. A deleted attempt has nothing to sync.
    private func syncEditedAttempt() {
        guard let id = editedAttemptID else { return }
        editedAttemptID = nil
        openedAttemptStart = nil
        guard let attempt = session.attempt(with: id) else { return }

        editorController.setNotes(attempt.notes, for: id)
        saveChanges()
        editorController.refreshRows()
    }

    /// The note *is* the session, so deleting it takes every attempt and video with it.
    /// Pop first and delete once the push animation is over: the editor is still bound to
    /// the session on the way out, and laying out against a deleted model traps.
    private func deleteSession() {
        // PostHog: track session deletion
        PostHogSDK.shared.capture("session_deleted", properties: [
            "attempt_count": session.attempts.count,
        ])
        let session = session
        let context = modelContext
        dismiss()
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(400))
            session.attempts.forEach(VideoStore.delete)
            context.delete(session)
            try? context.save()
        }
    }

    private func saveChanges() {
        reconcileAttempts()
        try? modelContext.save()
    }

    /// The document decides which attempts exist. A row that is gone from it detaches
    /// its attempt — unlinked so it stops counting, but not destroyed, because undo can
    /// put the row back and the attempt has to come back whole. A marker that reappears
    /// re-links the attempt it stands for, climb and all.
    private func reconcileAttempts() {
        let referenced = Set(session.allAttachmentIDs)

        for orphan in session.attempts where !referenced.contains(orphan.id) {
            detached.append(DetachedAttempt(attempt: orphan, climb: orphan.climb))
            orphan.climb = nil
            orphan.session = nil
        }
        session.attempts.removeAll { !referenced.contains($0.id) }

        for entry in detached where referenced.contains(entry.attempt.id) {
            entry.attempt.session = session
            entry.attempt.climb = entry.climb
            session.attempts.append(entry.attempt)
        }
        detached.removeAll { referenced.contains($0.attempt.id) }
    }

    /// Leaving the note ends the undo window, so anything still detached is now deleted
    /// as far as the app is concerned. The record and the video file stay on disk: a
    /// recording is the one thing here that cannot be made again.
    private func discardDetachedAttempts() {
        guard !detached.isEmpty else { return }
        for entry in detached {
            entry.attempt.deletedAt = Date()
        }
        detached.removeAll()
        try? modelContext.save()
    }
}

/// An attempt whose row is out of the document but whose deletion is still undoable.
/// The climb is held alongside it because detaching has to clear the link — otherwise
/// the climb keeps counting a go the note no longer shows.
private struct DetachedAttempt {
    let attempt: Attempt
    let climb: Climb?
}

/// Lets `UUID` drive `sheet(item:)` / `fullScreenCover(item:)`.
extension UUID: @retroactive Identifiable {
    public var id: UUID { self }
}

/// Where a note should open, for the one caller that has an opinion about it: search.
///
/// A result is a place in a note — a page, and sometimes an attempt and a moment
/// inside it — so opening one is not opening the note, it is arriving at that place.
struct SessionOpening {
    /// The page the thing found is written on.
    var tab: NoteTab?
    /// The thing itself, so the note can open folded over nothing and carry the page
    /// to it — a climb comes up expanded, not as a name with its attempts shut away.
    var reveal: NoteReveal?
    /// The attempt a clip belongs to. Raised over the note as it lands.
    var attemptID: UUID?
    /// Where in that attempt's video the clip starts — the player opens parked there.
    var start: TimeInterval?
}
