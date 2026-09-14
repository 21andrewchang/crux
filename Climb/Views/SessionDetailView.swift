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
    /// Whether the pause on the clock is one leaving the page put there, and so one
    /// coming back should lift. A pause thrown by hand on the review page is not.
    @State private var wasPausedByLeaving = false
    /// The note is standing in for the whole app during onboarding. Its own top-bar
    /// actions — the ellipsis, and Delete under it — are not part of the walkthrough,
    /// so the corner is left to whoever is hosting it (see `RootView`).
    var isOnboarding = false
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    /// One handle per page — each tab is its own editor, with its own cursor and its
    /// own undo stack, and the bar's buttons act on whichever is open.
    /// The page on screen. Turned by the pills above or by swiping the page itself.
    @State private var tab: NoteTab
    /// The place inside the note this was opened at, until the page it is on has landed
    /// there. Cleared the moment it has, so nothing goes looking for it twice — coming
    /// back to a note you have scrolled since should leave it where you left it.
    @State private var pendingReveal: NoteReveal?
    /// Which page holds the keyboard, if any. A page turn hands focus from one editor
    /// to the next, so this is the pair of them rather than a single flag.
    @State private var focusedTab: NoteTab?
    /// The check-in, back over the note — what tapping the card on the check-in page
    /// asks for, when you want to change an answer or read what you said.
    @State private var isCheckingIn = false
    /// The name in the header, which is the session's rather than any page's. Plain
    /// state rather than `@FocusState` because the field is UIKit — that is what lets it
    /// carry the bar over the keyboard like every other field in the note. See
    /// `AccessoryTextView`.
    @State private var isTitleFocused = false

    /// How far the open page is scrolled, which is how far the head of the note has
    /// been carried up with it. Its own object rather than a `@State` number so a
    /// scroll redraws the header alone and not the four editors under it.
    @State private var headerScroll = HeaderScroll()
    /// How far the structured page is scrolled. Held here because that page is not an
    /// editor and has no controller to be asked on the way back to it.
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
    /// What the page is showing a draft row for, if anything — a section, a climb, or
    /// nothing. Nothing is written while it is up: an unnamed draft never becomes a
    /// block. One value rather than a flag each, so pressing the other button turns the
    /// row you are typing into rather than opening a second one beside it.
    @State private var draftKind: NoteBlock.Kind?
    /// What the draft row is, again, as an object.
    ///
    /// Not redundancy for its own sake. A closure that escapes a body pass carries the
    /// view struct it was made in, and `@State` read back through one of those answers
    /// with the value it had when the closure was made — writes still land, reads go
    /// stale. The commit a text field fires as it is torn down is exactly such a read,
    /// and it is the one that has to be able to tell "the row I belong to is gone" from
    /// "I am the row". A reference has no snapshot: whoever holds the box sees now.
    @State private var draftBox = DraftBox()
    /// What is typed into that row so far. Held here rather than inside the page for
    /// the same reason the kind is: the bar's buttons act on the draft from outside it.
    /// Pressing the camera with a focus half-written has to be able to finish the card
    /// before the camera opens — see `finishDraft` — and a value the page owns
    /// privately is one the bar can only clear by throwing away, which is a written
    /// focus lost to a button press.
    @State private var draftText = ""
    /// The climb the open draft belongs under — the row the caret was in when the bar
    /// was pressed. Written by the page, which is the only thing that knows where the
    /// caret was; read here, because the camera can finish a draft the page never got
    /// to. Nil is the foot of the note.
    @State private var draftAnchor: UUID?
    /// A focus just written, handed to the page so its card opens with the caret in it.
    @State private var caretWanted: UUID?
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
    /// Attempts whose rows have been removed but whose deletion is still undoable.
    @State private var detached: [DetachedAttempt] = []
    /// Where in the note this open should land — set when the note was opened from a
    /// search result. Nil every other time, which is a note opened at its own start.
    var opening: SessionOpening?
    /// Whether that landing has happened. Once only: coming back to the note from the
    /// attempt it just opened must not open it again.
    @State private var didLand = false

    /// Which of the bar's four buttons are live yet — see `TutorialGate`. One per note,
    /// built as the note opens, because dev mode's answer depends on whether the note
    /// was empty when it was reached rather than on what it says a minute later.
    @State private var gate: TutorialGate


    init(session: ClimbSession,
         startsEditing: Bool = false,
         isOnboarding: Bool = false,
         opening: SessionOpening? = nil) {
        self.session = session
        self.startsEditing = startsEditing
        self.isOnboarding = isOnboarding
        self.opening = opening
        // Before anything reads a page: a note written before the tabs kept its name
        // as its first line, and the header has to be handed it rather than the main
        // page opening with the title still sitting in it. Does nothing the second
        // time, which is every time after this one.
        session.splitTitleIfNeeded()
        // The check-in happens over the whole screen before the note is ever on it
        // (`CheckInFlow`), so by the time a note opens there is nothing left to answer
        // — a session begins where a session begins, which is the session page. The
        // walkthrough is taught on the main page and opens there instead, and a
        // session already ended opens on the last page: there is nothing left to log
        // in one, so it is opened to be read rather than written in.
        // Arrived at from search, the note opens on the page the thing found is
        // written on rather than where a session would start.
        _tab = State(initialValue: opening?.tab ?? Self.openingTab(for: session))
        _pendingReveal = State(initialValue: opening?.reveal)
        _gate = State(initialValue: TutorialGate())
    }

    /// Where the note opens. A finished session opens on its summary — there is
    /// nothing left to log in one, so it is opened to be read. Everything else opens on
    /// the page a session is climbed on.
    private static func openingTab(for session: ClimbSession) -> NoteTab {
        return session.endedAt != nil ? .summary : .session
    }

    /// Whether the note is being typed in at all — a page, or the name above them.
    ///
    /// The name counts. It is the field the keyboard comes up on first, and everything
    /// that answers the keyboard rising reads this: the bar swap, and where the global
    /// timer capsule sits. While it did not count, naming a session raised the keyboard
    /// over a bar that stayed parked underneath it.
    private var isEditing: Bool { focusedTab != nil || isTitleFocused }

    /// The top of the note's tree — what an attempt's climb, and so its number within
    /// that climb, is read off.
    private var rootBlocks: [NoteBlock] {
        session.blockList.filter { $0.parent == nil }.sorted { $0.order < $1.order }
    }

    /// Every attempt row in the note, wherever it sits.
    ///
    /// `session.blockList` is the roots only — a child block reaches the session through
    /// its parent — and an attempt row is always a child of the climb it was recorded
    /// under. Looking for one there found nothing, which is why deleting a go took its
    /// record and its video and left the row on the page: a gap that draws nothing, and
    /// a crash the next time the page was built, because the row was still asking a
    /// model that no longer exists how long it ran for.
    private var attemptRows: [NoteBlock] {
        var found: [NoteBlock] = []
        func walk(_ blocks: [NoteBlock]) {
            for block in blocks where !block.isDeleted {
                if block.kind == .attempt { found.append(block) }
                walk(block.orderedChildren)
            }
        }
        walk(rootBlocks)
        return found
    }

    /// The rows standing for one go. More than one is not a shape the page makes, but
    /// deleting is the place a duplicate would show itself, so all of them go.
    private func attemptBlocks(for id: UUID) -> [NoteBlock] {
        attemptRows.filter { $0.attempt?.id == id }
    }

    /// What the reveal reads the note for — see `TutorialGate`. Named climbs anywhere
    /// on the note, and whether any focus on it has words in it.
    ///
    /// One walk for both, and only while there is still a button left to hand over:
    /// past that the ladder is finished and this is never called again, so the cost of
    /// it belongs to the first session and to nothing else.
    private var gateReading: (climbs: Int, focus: Bool) {
        var climbs = 0
        var focus = false
        func walk(_ blocks: [NoteBlock]) {
            for block in blocks where !block.isDeleted {
                let written = !block.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                if block.kind == .climb, written { climbs += 1 }
                if block.kind == .focus, written { focus = true }
                walk(block.orderedChildren)
            }
        }
        walk(rootBlocks)
        return (climbs, focus)
    }

    /// The one value the reveal watches. Constant — and free — once the ladder is done,
    /// which matters because this is read on every pass through `body`, and `body` runs
    /// on scroll.
    private var gateSignature: String {
        guard !gate.isFinished else { return "" }
        let reading = gateReading
        return "\(reading.climbs)|\(reading.focus)|\(draftKind?.rawValue ?? "")|\(draftText.isEmpty)"
    }

    /// Takes a block out of the tree and then deletes it, in that order.
    ///
    /// Detaching first is the half that matters: a block deleted from the context is
    /// still in its parent's `children` until the save lands, and anything read off it
    /// in the meantime — its kind, its text, the attempt it points at — traps.
    private func remove(_ block: NoteBlock) {
        if let parent = block.parent {
            parent.childList.removeAll { $0.id == block.id }
        } else {
            session.blockList.removeAll { $0.id == block.id }
        }
        modelContext.delete(block)
    }

    /// Takes a block out of whichever list holds it, without deleting it — the first
    /// half of a move. The caller puts it back somewhere; until it does, the block is
    /// in the store and on no page.
    private func detach(_ block: NoteBlock) {
        if let parent = block.parent {
            parent.childList.removeAll { $0.id == block.id }
        } else {
            session.blockList.removeAll { $0.id == block.id }
        }
    }

    /// The handle for the page on screen — what the bar's buttons and the attempt
    /// sheets act through.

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
                       placeholder: NoteDocument.titlePlaceholder,
                       isTitleFocused: $isTitleFocused,
                       onBottom: { headerBottom = $0 })
        }
        .background(Color.black)
        .background(BarParkAnchor(model: barPark))
        // What the bar over the keyboard does, for whichever field on the note is being
        // typed into. Over the whole note rather than over the pages: the name at the
        // top is a field too, and it is a sibling of the pages rather than inside one.
        // Applied to the pages alone, the header's field read the default actions — a
        // `NoteBarActions()` with no stopwatch in it, which `makeNoteAccessory` answers
        // with nothing at all — so naming a session raised a bare keyboard however
        // carefully the field was built to carry a bar.
        .environment(\.noteBarActions, NoteBarActions(
            stopwatch: stopwatch,
            onAddClimb: { askForDraft(.climb) },
            onAddSection: { askForDraft(.folder) },
            onStartAttempt: startAttempt,
            onAddFocus: { askForDraft(.focus) },
            gate: gate))
        // The reveal, re-read from the note rather than driven by the taps that changed
        // it — so a button is live because the thing it was waiting for is written down.
        // `initial` because a note opened with two climbs already in it must arrive with
        // the folder button lit rather than waiting for the next keystroke.
        // The bar belongs to the session page. Both bars read this off the gate — see
        // `TutorialGate.pageTakesRows` — so the keyboard's clone, which is hosted once
        // and never rebuilt, dims and goes deaf with the parked one.
        .onChange(of: tab, initial: true) { _, page in
            gate.pageTakesRows = page.usesBlocks
        }
        .onChange(of: gateSignature, initial: true) { _, _ in
            guard !gate.isFinished else { return }
            gate.draft(kind: draftKind, text: draftText)
            let reading = gateReading
            gate.read(namedClimbs: reading.climbs, hasWrittenFocus: reading.focus)
        }
        // The timer renders globally, above the navigation stack
        // (SessionListView); this page mirrors the state it positions itself
        // off, and wires the keyboard swap: the global capsule gets the same
        // flip the bar chrome does — hidden the instant the keyboard bar
        // lifts, back when the clone lands or the screen exits.
        .confirmationDialog("Delete this climb?",
                            isPresented: Binding(get: { climbPendingDelete != nil },
                                                 set: { if !$0 { climbPendingDelete = nil } }),
                            titleVisibility: .visible) {
            if let block = climbPendingDelete, !block.isDeleted {
                let attempts = block.childList.filter { !$0.isDeleted && $0.kind == .attempt }.count
                Button("Delete climb and \(attempts) attempt\(attempts == 1 ? "" : "s")",
                       role: .destructive) {
                    // Let go of it first: the dialog rebuilds as it dismisses, and by
                    // then the block it was holding is gone.
                    climbPendingDelete = nil
                    deleteClimb(block)
                }
            }
            Button("Cancel", role: .cancel) { climbPendingDelete = nil }
        } message: {
            Text("The recordings on it go too, and they cannot be made again.")
        }
        .onAppear {
            // The structured page reads the tree, so the tree has to exist. Additive
            // and once-only: `bodyText` is left exactly as it is, and clearing
            // bumping `blocksVersion` builds it again from scratch.
            // The warm-up is a folder on the session page now, not a page of its own.
            // Before the tree is read, so a note built here is built off the merged
            // prose rather than off a page nothing will ever draw again.
            session.mergeWarmUpIfNeeded()
            if session.blocksVersion < NoteBlockMigration.version {
                NoteBlockMigration.build(for: session, in: modelContext)
                try? modelContext.save()
            }
            tidyEmptyHeadings()
            // Opening the note is starting the session, wherever it was opened from.
            // `SessionListView` starts the clock as the check-in closes onto the note,
            // which covers every session begun in one go — but a check-in answered with
            // Later deliberately does not start anything, and nothing started it when
            // the session was finally opened either. The clock then fell back to
            // `createdAt` (see `elapsed(at:)`), so a session checked in at nine and
            // climbed at six read nine hours long the moment it opened. Once only, and
            // never for a session that has already ended: that one is opened to be read.
            if session.endedAt == nil { session.startIfNeeded() }
            // Back on the page, so the clock is moving again. A no-op on a session
            // that was never paused, and on one paused by hand from the review page —
            // that switch is the user saying stop, and walking back in does not undo
            // it. See `onDisappear` for the other half.
            if session.endedAt == nil, wasPausedByLeaving {
                wasPausedByLeaving = false
                session.resume()
                saveChanges()
            }
            barPark.onParkedVisibilityChange = { barModel.parkedVisible = $0 }
            // Attempts are here, so rest is here. See `onDisappear` for the other half.
            barModel.restsHere = true
            sweepStrayBars()
            // A note opened by the new-note button lands typing at its name, the way
            // Notes does — except the name is in the header now, not the first line.
            if startsEditing { isTitleFocused = true }
            // TEMPORARY: the probe run focuses the page itself after a beat, which is
            // the tap the header bug is reported against.
            if ProcessInfo.processInfo.arguments.contains("-headerProbe") {
                DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                    isTitleFocused = false
                }
            }
        }
        // The name is the one thing above the tabs, so it saves on its own rather than
        // through a page's editor.
        // Focusing the title is the one thing that summons the stray bar, so it is
        // swept the moment the header takes or gives up the keyboard as well.
        .onChange(of: isTitleFocused) { _, focused in
            // The name is a field like any other now, so the bar answers it like any
            // other: the clone comes up with the keyboard and the parked chrome gets
            // out from under it. The keyboard notification asks for the lift too, but
            // focus can arrive after the keyboard is already up — dismissing the attempt
            // sheet hands it straight back — and the notification has been and gone.
            barModel.isEditing = isEditing
            if focused { barPark.lift() }
            sweepStrayBars(after: 0.4)
        }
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
            guard let attemptID = opening.attemptID else { return }
            // A beat after the note has landed on the row, so the page is already at
            // the right place when the player comes down over it.
            try? await Task.sleep(for: .milliseconds(250))
            openedAttemptStart = opening.start
            openedAttemptID = attemptID
        }
        .onDisappear {
            // Off the page, so the clock stops. The session is what you are doing while
            // you are in here — the wall clock kept running while the phone was in a
            // bag and the app was showing a dashboard, and a session that reads four
            // hours because you looked at the calendar after tea is a number that is
            // not slightly wrong but worse than none.
            //
            // Only a pause this put in is lifted on the way back (see `onAppear`): a
            // session paused by hand stays paused.
            if session.isRunning {
                wasPausedByLeaving = true
                session.pause()
                saveChanges()
            }
            barPark.stopSweeping()
            barPark.restore()
            barModel.isEditing = false
            barModel.isRestLocked = false
            barModel.restsHere = false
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
        // A sheet, same as the replay page, so recording and replaying an attempt are
        // one shape on screen. The flow decides for itself when swipe-to-dismiss is
        // allowed — free before recording starts, off once a take is on the line.
        .fullScreenCover(isPresented: $isCheckingIn) {
            // Reopened from inside the note, so the flow opens on the first question
            // with what was said already ticked, and ends on one door: the session is
            // running behind the cover, and there is nothing left for it to start.
            CheckInFlow(
                answers: session.checkIn,
                ending: .revising,
                onFinish: { answers in
                    session.checkIn = answers
                    session.updatedAt = Date()
                    isCheckingIn = false
                    saveChanges()
                },
                onSkip: { isCheckingIn = false })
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
            
                        ?? session.ordinal(of: id),
                    // Every go on the structured page belongs to a climb, so the page
                    // is headed by it and the go's number reads underneath.
                    climbName: climbName(forAttempt: id),
                    // What this go was for, in its own words. The card it came from
                    // may have been reworded or deleted since; the go keeps what stood
                    // when it was taken.
                    focus: attempt.focusText,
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
        if page.parksScroll { headerScroll.parked[page] = max(0, distance) }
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

    /// The draft, narrowed to one page.
    ///
    /// The pager keeps the page either side of the open one alive, so both structured
    /// pages exist at once and would both read the same `draftKind` — one tap on New
    /// Climb, two draft rows, on two pages. The value stays single, since only one page
    /// is ever being typed on; what is scoped is who is allowed to believe it.
    private func draft(on page: NoteTab) -> Binding<NoteBlock.Kind?> {
        Binding(get: { tab == page ? draftKind : nil },
                set: { draftKind = $0 })
    }

    /// The draft's words, scoped the same way and for the same reason — the page that
    /// is not holding the draft must not be able to clear what the page that is has
    /// typed into it.
    private func draftWords(on page: NoteTab) -> Binding<String> {
        Binding(get: { tab == page ? draftText : "" },
                // Both, always. The state is what the page draws from; the box is what
                // a commit fired by a field on its way out is allowed to believe — see
                // `DraftBox.text`. Every keystroke comes through here, so this is the
                // one place the two can be kept from drifting.
                set: { if tab == page { draftText = $0; draftBox.text = $0 } })
    }

    /// And the climb it belongs under, scoped the same way.
    private func draftUnder(on page: NoteTab) -> Binding<UUID?> {
        Binding(get: { tab == page ? draftAnchor : nil },
                set: { if tab == page { draftAnchor = $0 } })
    }

    /// The climb the open draft will be filed under. Nil is the foot of the note, which
    /// is what a focus asked for with the keyboard down gets.
    private var draftClimb: NoteBlock? {
        guard let draftAnchor else { return nil }
        return rootBlocks.isEmpty ? nil : findBlock(draftAnchor)
    }

    /// The block an id names, anywhere in the note.
    private func findBlock(_ id: UUID) -> NoteBlock? {
        func walk(_ blocks: [NoteBlock]) -> NoteBlock? {
            for block in blocks where !block.isDeleted {
                if block.id == id { return block }
                if let hit = walk(block.orderedChildren) { return hit }
            }
            return nil
        }
        return walk(rootBlocks)
    }

    /// The same, for the row the bar has asked to put the caret in. Scoped for a second
    /// reason too: both pages clear it on sight, and the one that was not asked would get
    /// there first and clear it out from under the one that was.
    private func caret(on page: NoteTab) -> Binding<UUID?> {
        Binding(get: { tab == page ? caretWanted : nil },
                set: { caretWanted = $0 })
    }

    /// One page. Four pages, four kinds of thing: a form, a tree, a count, and a
    /// document. Only the last of them has a caret in it.
    @ViewBuilder
    private func page(for page: NoteTab) -> some View {
        if page == .summary {
            SessionReviewView(session: session,
                              topInset: headerBottom,
                              onChange: saveChanges,
                              onEnd: {})
        } else if page.usesBlocks {
            // The one page a session is logged on, built from the tree.
            SessionBlockView(
                session: session,
                tab: page,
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
                draftKind: draft(on: page),
                draftBox: draftBox,
                draftName: draftWords(on: page),
                draftAnchor: draftUnder(on: page),
                onCreateDraft: { kind, name, under in
                    switch kind {
                    case .climb: makeClimbBlock(named: name)
                    case .focus: addFocusBlock(named: name, under: under)
                    default: addSectionBlock(named: name)
                    }
                },
                onDeleteClimb: { askToDeleteClimb($0) },
                onUngroupSection: { ungroupSection($0) },
                onDeleteBlock: { deleteBlock($0) },
                onMoveBlock: { block, parent, after in
                    // Animated from here rather than inside: the rows are built from the
                    // tree, so the change to the tree is the thing the page animates
                    // from — the climb and everything under it slide to the new join
                    // together, because they are one group in the layout.
                    withAnimation(.spring(response: 0.34, dampingFraction: 0.86)) {
                        moveBlock(block, into: parent, after: after)
                    }
                },
                caretWanted: caret(on: page),
                keyboardHeight: keyboardHeight,
                onScroll: { pageScrolled($0, from: page) },
                // Only the page it names. The pager builds all four, and a reveal
                // handed to every one of them would be answered by whichever happened
                // to be built first.
                reveal: page == tab ? pendingReveal : nil,
                onRevealed: { pendingReveal = nil }
            )
        } else if page == .journal {
            SessionJournalView(session: session,
                               topInset: headerBottom,
                               keyboardHeight: keyboardHeight,
                               onChange: saveChanges,
                               onScroll: { pageScrolled($0, from: page) },
                               onFocusChange: { focusChanged(page, focused: $0) },
                               isCurrent: page == tab)
        } else {
            // The check-in, and the only page left that is neither a document nor
            // counted: one card, hosted directly. See `CheckInPage`.
            CheckInPage(session: session,
                        topInset: headerBottom,
                        onOpen: { isCheckingIn = true })
        }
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
    /// How far down a bar mark is drawn while the reveal is still holding it back.
    ///
    /// The system bar will not be told this with a modifier: it re-renders a toolbar
    /// item's label its own way, and an `.opacity` on the button is discarded along with
    /// a `.font`. The fade is baked into the raster instead — which is exactly what
    /// `systemBarGlyph`'s `opacity` is for, and the reason it exists at all.
    private func lockedFade(_ tool: TutorialGate.Tool) -> Double {
        gate.isLit(tool) ? 1 : TutorialGate.lockedOpacity
    }

    /// Runs a bar button's action only if the reveal has handed that button over.
    ///
    /// The lock has to live in the action, not on the view. `allowsHitTesting` is
    /// discarded by the system bottom bar for exactly the reason `.opacity` and `.font`
    /// are — the bar re-renders a toolbar item its own way — so the four items were
    /// dark and still fully tappable. Which meant somebody on their first ever session
    /// could press the barely-visible camera and open a recorder the app had not taught
    /// them yet, in a state (no climb, no focus) nothing downstream had ever been walked
    /// through. Invisible-but-live is the worst of both: nothing on screen says the
    /// button is there, and pressing it does something anyway.
    ///
    /// Not `.disabled`, which would work but dims a second time by an amount of the
    /// system's choosing — the exact drift between the two bars that `systemBarGlyph`'s
    /// baked-in fade exists to avoid. This changes nothing about how the bar draws.
    private func locked(_ tool: TutorialGate.Tool, _ action: @escaping () -> Void) -> () -> Void {
        { if gate.isLit(tool) { action() } }
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        // Onboarding owns both corners itself — back to the quiz, and Skip/Done — so
        // the note contributes nothing up top while it is the walkthrough.
        if isOnboarding {
            ToolbarItem(placement: .topBarTrailing) { EmptyView() }
        } else if isEditing || isTitleFocused {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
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
            Button(action: locked(.folder) { askForDraft(.folder) }) {
                Label { Text("New Folder") } icon: {
                    // A folder, not "AA": a section is a group of climbs, and the old
                    // mark named the typographic operation that happened to make one.
                    // Dark until the reveal hands it over — see `TutorialGate`. The
                    // folder is last of the four: it groups climbs, so it waits for the
                    // second one. The fade is drawn INTO the raster because an
                    // `.opacity` on a toolbar item never reaches its mark — see
                    // `systemBarGlyph`.
                    systemBarGlyph("folder.fill", opacity: lockedFade(.folder))
                }
            }
            .labelStyle(.iconOnly)
            .dampedToolbarMorph()
            .allowsHitTesting(gate.isLit(.folder))
            Button(action: locked(.climb) { askForDraft(.climb) }) {
                Label { Text("New Climb") } icon: {
                    // A circle, not a plus: it is the mark a climb wears on the page,
                    // so the button shows the thing it makes. The rest of this bar
                    // names nouns too — a section is `textformat.size`, a go is a
                    // camera — and `plus` was the one verb in the row.
                    // Live from the very first launch: on a first session it is the
                    // only thing on the screen that answers a tap, which is the whole
                    // instruction.
                    systemBarGlyph("circle.fill", opacity: lockedFade(.climb))
                }
            }
            .labelStyle(.iconOnly)
            .dampedToolbarMorph()
            .allowsHitTesting(gate.isLit(.climb))
            Button(action: locked(.attempt) { startAttempt() }) {
                Label { Text("Record Attempt") } icon: {
                    systemBarGlyph("video.fill", opacity: lockedFade(.attempt))
                }
            }
            .labelStyle(.iconOnly)
            .dampedToolbarMorph()
            .allowsHitTesting(gate.isLit(.attempt))
            // Last in the group, past the camera: a focus is what you set once the go
            // is behind you and you are sitting the rest out, so it sits at the end of
            // the row rather than in the middle of the things you reach for first.
            Button(action: locked(.focus) { askForDraft(.focus) }) {
                Label { Text("New Focus") } icon: {
                    // Second of the four, ahead of the camera: `FocusBanner` draws
                    // over the camera preview, so learning it first is what puts a
                    // focus over the first go anyone ever records.
                    systemBarGlyph("target", opacity: lockedFade(.focus))
                }
            }
            .labelStyle(.iconOnly)
            .dampedToolbarMorph()
            .allowsHitTesting(gate.isLit(.focus))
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
        }
        .sharedBackgroundVisibility(.hidden)
    }

    /// Takes down the second bottom bar SwiftUI leaves behind whenever the keyboard
    /// has been up: watched for frame by frame across the keyboard's own animation,
    /// which is when the stray one turns up.
    private func sweepStrayBars(after delay: TimeInterval = 0) {
        barPark.sweepStrayToolbars(for: delay + 0.6)
    }


    // MARK: Building the structured page

    /// The page the bar's buttons write onto: whichever structured page is open.
    ///
    /// There is only one of them now — the warm-up and the main page were folded
    /// together — so the fallback is the same page as the answer. It stays as a name
    /// rather than being written out at every call site: the tree is filed by tab, and
    /// which tab that is has already changed once.
    private var blockTab: NoteTab { .session }

    /// Where a new top-level thing goes: under the last section on the page, or at the
    /// page's own end when there isn't one. A section is top-level and everything
    /// written after it belongs to it, so the last one is the open group.
    private var openSection: NoteBlock? {
        rootBlocks.last { $0.kind == .folder && $0.tab == blockTab }
    }

    private func nextOrder(under parent: NoteBlock?) -> Int {
        (parent?.childList.count ?? rootBlocks.filter { $0.tab == blockTab }.count)
    }

    /// One past the last order among a set of siblings, which is not the same number as
    /// how many of them there are. Moving a block out of a group leaves a hole in its
    /// orders, and `count` after that collides with the row already holding it — two
    /// blocks at the same order sort against each other arbitrarily, so the row lands
    /// in the middle of the group instead of at its end.
    private func endOrder(under parent: NoteBlock?) -> Int {
        let siblings = parent?.childList ?? rootBlocks.filter { $0.tab == blockTab }
        return (siblings.filter { !$0.isDeleted }.map(\.order).max() ?? -1) + 1
    }

    /// Writes a climb onto the page. Called only once there is something to write —
    /// a name, or a go that has actually been recorded.
    @discardableResult
    private func makeClimbBlock(named name: String) -> NoteBlock {
        let parent = openSection
        let block = NoteBlock(kind: .climb, tab: blockTab,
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
        let goes = block.childList.filter { $0.kind == .attempt }.count
        if goes == 0 {
            deleteClimb(block)
        } else {
            climbPendingDelete = block
        }
    }

    private func deleteClimb(_ block: NoteBlock) {
        // Snapshotted first: each `discardAttempt` takes its row out of this same array,
        // and walking a relationship while it is being emptied skips half of it.
        for id in block.orderedChildren.filter({ $0.kind == .attempt }).compactMap({ $0.attempt?.id }) {
            discardAttempt(id: id)
        }
        remove(block)
        saveChanges()
        Haptics.selection()
    }

    /// Takes a folder off the page and leaves what was in it where the folder stood,
    /// in the order it was. A folder is only a grouping — the climbs and their
    /// recordings are the record, and this touches none of them — so there is no
    /// dialog: nothing is being lost. An empty folder simply goes.
    private func ungroupSection(_ block: NoteBlock) {
        guard block.kind == .folder else { return }
        // Each child steps out to the page just below the one before it, the first
        // just below the folder itself — the same move a drag makes, so the page
        // renumbers the same way.
        var after = block.id
        for child in block.orderedChildren.filter({ !$0.isDeleted }) {
            moveBlock(child, into: nil, after: after)
            after = child.id
        }
        remove(block)
        saveChanges()
        Haptics.selection()
    }

    /// Writes a section onto the page. Called only once it has a name — an unnamed
    /// one never becomes a block at all.
    private func addSectionBlock(named name: String) {
        let block = NoteBlock(kind: .folder, tab: blockTab,
                              order: rootBlocks.filter { $0.tab == blockTab }.count,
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
                   block.childList.isEmpty {
                    doomed.append(block)
                }
                walk(block.orderedChildren)
            }
        }
        walk(rootBlocks)
        guard !doomed.isEmpty else { return }
        for block in doomed { remove(block) }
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
        pendingClimbBlock ?? (tab.usesBlocks ? lastClimbBlock : nil)
    }

    /// The climb the recording in flight belongs to — its block if it has one, or the
    /// name typed on the way to the camera.
    private var pendingClimbName: String? {
        if let block = recordingClimb { return named(block.text) }
        return pendingNewClimbName.map(named)
    }

    /// The number the go about to be recorded will carry within its climb.
    private var recordingOrdinal: Int? {
        recordingClimb.map { $0.childList.filter { $0.kind == .attempt }.count + 1 }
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
        walk(rootBlocks.filter { $0.tab == blockTab })
        return found
    }

    // MARK: Attempt lifecycle

    /// Writes a focus onto the page — what you are trying on the next go.
    ///
    /// It lands at the end of the last climb on the page, which is the climb you are
    /// on and the one the next go will be filed under. A focus is about that go, so it
    /// goes where that go is going. With no climb written yet it lands at the end of
    /// the page instead, where it stands for the session until there is a problem to
    /// pin it to. Dragging it puts it anywhere else — in front of one particular go,
    /// or back out onto the page.
    ///
    /// It has been filed three ways now. Under the last climb, which was right but
    /// arrived as inheritance — every later go took it too. Then at the top level,
    /// which fixed the disappearing card and put it beside the climb rather than on it.
    /// The climb again, now that a focus is spent by one go: the placement was never
    /// the problem, the standing-forever part was.
    ///
    /// Whatever it lands in is opened. A card filed into something folded is a button
    /// that does nothing you can see, which is how the note came to be collecting blank
    /// targets inside a fold: nothing appeared, so you pressed again.
    /// Asks the open page for a draft row of this kind — a heading, or a focus card —
    /// with the caret in it.
    ///
    /// Two asks, not one. Pressing a button while its own draft is already open means
    /// "put me back in it", and setting `draftKind` to the kind it already holds tells
    /// the page nothing. The caret is asked for separately, by the draft's own id.
    ///
    /// One draft between the three of them: pressing Focus with a New Climb open is the
    /// change of mind those two buttons already handle between themselves. Nothing is
    /// lost by it — a draft has nothing written behind it.
    private func askForDraft(_ kind: NoteBlock.Kind) {
        // The name at the top gives the keyboard up here, and nowhere else does it.
        //
        // The bar belongs to whichever field is being typed into, and the first field
        // in any note is the session's name — so New Climb is very often pressed from
        // the header. The draft row that opens takes first responder for itself a
        // moment later, which UIKit answers by ending the title's edit; but the flag
        // SwiftUI drives that field from was never told, so it still said "the title
        // holds the keyboard". The next pass through `body` — the first letter typed
        // into the draft is one, since the reveal lights the Focus button on it — read
        // that flag, found the title not first responder, and dutifully took the
        // keyboard *back* from the row being typed into. The draft's field, ended from
        // inside a SwiftUI update, wrote its climb to the store and lost every piece of
        // view state the same commit sets: a climb named for the one letter you had
        // typed, and the draft row still sitting there holding that letter.
        //
        // So the title lets go at the moment it hands over, which is now, rather than
        // finding out afterwards from the field it no longer owns.
        isTitleFocused = false
        // Focus is the one button that is not a change of mind about the row being
        // typed into. New Climb and New Folder swap what the row is going to be and
        // keep the name — you are still deciding what you are writing. Focus is the
        // thing that comes *after* a climb: it is about the go you are about to take on
        // it, so it cannot be that climb instead. Pressing it halfway through naming a
        // problem used to turn the name into the focus and lose the climb entirely.
        //
        // So the climb is written first, with the words already in the field, and the
        // card opens filed under it — the sequence you were going to type out anyway,
        // in one press. An empty row has nothing to write and goes on being a change of
        // mind.
        // An empty row has nothing to write and goes on being a change of mind, so it
        // is never finished — finishing it would take the row down and put it straight
        // back up, which is a keyboard blink for no reason.
        if kind == .focus, let open = draftKind, open != .focus,
           !draftBox.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           let climb = finishDraft() {
            draftAnchor = climb.id
        }
        draftKind = kind
        draftBox.kind = kind
        caretWanted = SessionBlockView.draftID
    }

    /// Writes a focus onto the page. Called only once there are words in it — an empty
    /// one never becomes a block at all, the same rule a heading follows.
    ///
    /// It used to be inserted the moment the button was pressed and deleted again if you
    /// left it empty. The usual way to leave one is to scroll away: the keyboard goes
    /// down with the drag, the card commits nothing, and a store write plus its save
    /// landed on whatever frame the scroll happened to be on — a hitch you could feel
    /// for the length of it. There was a whole apparatus for reusing the blanks that
    /// left behind, too. Nothing to delete is faster than any amount of care about when
    /// to delete it. See `DraftFocusView`.
    private func addFocusBlock(named text: String, under climb: NoteBlock? = nil) {
        // The climb the card was asked for from, when it was asked for from inside one
        // — a focus set while you are looking at a problem is about that problem. The
        // last climb on the page is the fallback and used to be the only answer, which
        // filed a focus written halfway up the note under whatever happened to be at the
        // bottom of it.
        let parent = climb ?? lastClimbBlock
        // Ordered before it is in the tree, so the end of the group is measured against
        // everything except the card being put there.
        let block = NoteBlock(kind: .focus, tab: blockTab,
                              order: endOrder(under: parent), text: text)
        modelContext.insert(block)
        block.parent = parent
        // A child reaches the session through its parent; only a root holds it itself.
        block.session = parent == nil ? session : nil
        reveal(parent)
        saveChanges()
        Haptics.selection()
    }

    /// Opens everything a block is filed inside, so a card put there is on the page
    /// rather than behind a fold.
    private func reveal(_ block: NoteBlock?) {
        var above = block
        while let current = above {
            current.isFolded = false
            above = current.parent
        }
    }

    /// Every focus on a page, in the order the page draws them — wherever they sit,
    /// loose or filed under a climb.
    private func focusBlocks(on tab: NoteTab) -> [NoteBlock] {
        var found: [NoteBlock] = []
        func walk(_ blocks: [NoteBlock]) {
            for block in blocks where !block.isDeleted {
                if block.kind == .focus { found.append(block) }
                walk(block.orderedChildren)
            }
        }
        walk(rootBlocks.filter { $0.tab == tab })
        return found
    }

    /// Puts a block somewhere else on the page.
    ///
    /// Under `parent` — a climb, a section, or the page itself when nil — following the
    /// sibling `after` names, or at the head of that group when that is nil. One method
    /// for both halves of a move, because they are the same edit: a climb dragged two
    /// rows up and a go dragged onto a different climb both come down to "take it out
    /// of the list it is in and put it into this one, here".
    ///
    /// Stated as *after this sibling* rather than as an index. The page hands over a
    /// boundary it read off the rows on screen, and by the time this runs those rows
    /// have been rebuilt — an index into a list that has moved names the wrong gap,
    /// while a sibling names the same join however the list around it has changed.
    private func moveBlock(_ block: NoteBlock, into parent: NoteBlock?, after: UUID?) {
        // A climb inside a climb is not a shape the tree has, and a go belongs to a
        // climb or to nothing.
        guard parent?.kind != .attempt, parent?.kind != .focus, parent?.id != block.id else { return }
        if block.kind == .climb, parent?.kind == .climb { return }
        if block.kind == .attempt, parent?.kind != .climb { return }
        // "After itself" is the boundary just below the group it already occupies —
        // where it is. Left to the renumbering below it would read as a sibling that
        // is not in the list, fall back to the head of the group, and send a climb
        // dropped an inch below itself all the way to the top of the page.
        if after == block.id { return }

        // Out of its old container before it goes into the new one, the way `remove`
        // does it. A block still listed by the group it left while the group it joined
        // holds it too is a row the page draws twice.
        if let old = block.parent {
            old.childList.removeAll { $0.id == block.id }
        } else {
            session.blockList.removeAll { $0.id == block.id }
        }
        block.parent = parent
        // A child reaches the session through its parent; only a root holds it itself.
        // Leaving both set would put the row at the top level *and* inside the group.
        block.session = parent == nil ? session : nil

        // The whole group renumbered rather than one number picked to sit between two
        // others. Orders are integers, so there is not always a number between them —
        // and a gap left by an earlier move is exactly where a `count` collides with
        // the row already holding it.
        var siblings = (parent?.childList ?? session.blockList.filter { $0.parent == nil && $0.tab == blockTab })
            .filter { !$0.isDeleted && $0.id != block.id }
            .sorted { $0.order < $1.order }
        let index = after.flatMap { id in siblings.firstIndex { $0.id == id }.map { $0 + 1 } } ?? 0
        siblings.insert(block, at: min(index, siblings.count))
        for (position, sibling) in siblings.enumerated() { sibling.order = position }

        // The go's own record of which problem it was on, which is read off the tree
        // would otherwise still name the climb it was dragged off.
        // Dropped onto a climb that is shut, the card would land somewhere you cannot
        // see it. Opening the climb is the only answer the page can give: you put it
        // there, so it shows you where "there" is.
        // Whatever it landed in opens, so you can see it land. A folder shut when a
        // climb was dropped onto it would otherwise swallow the climb whole: the row
        // lights up, the finger comes up, and nothing on the page has visibly changed.
        if parent?.groups == true { parent?.isFolded = false }
        saveChanges()
        Haptics.selection()
    }

    /// Takes a block off the page. Only a focus for now, which asks for this itself
    /// when it is committed empty.
    private func deleteBlock(_ block: NoteBlock) {
        remove(block)
        saveChanges()
    }

    /// The focus the go about to be recorded will be taken under, or nil for a go
    /// taken with nothing standing.
    ///
    /// A focus covers one go. The one that counts is the last one written that no go
    /// has been taken under yet — under the climb being recorded first, since a focus
    /// filed under a climb is about that problem, then whatever is loose on the page,
    /// which stands for the session rather than for one climb.
    ///
    /// It used to be "the last focus written, forever": every go after it inherited it,
    /// so one line at the top of a session quietly claimed twenty recordings. A focus
    /// is a decision about the next go, not a heading the rest of the day sits under.
    private var pendingFocus: NoteBlock? {
        let climb = pendingClimbBlock ?? lastClimbBlock
        // Read in the order the page draws, so "last" means furthest down it. Two
        // blocks in different groups number themselves independently — a climb's first
        // child and the page's first row are both zero — so `order` cannot tell.
        let waiting = focusBlocks(on: blockTab).filter { written($0) && !$0.isSpent }
        if let climb, let own = waiting.last(where: { $0.parent?.id == climb.id }) { return own }
        return waiting.last { $0.parent?.kind != .climb }
    }

    /// The same focus as the words the camera page shows across its top.
    private var focusForNextAttempt: String { pendingFocus?.text ?? "" }

    /// Whether anything was actually written in a block. An empty focus deletes itself
    /// on the way out, but one still open with the caret in it is on the page.
    private func written(_ block: NoteBlock) -> Bool {
        !block.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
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
        page.parksScroll ? (headerScroll.parked[page] ?? 0)
                         : 0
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
                // The number the go carries within its climb. Nothing outside a climb
                // is numbered any more — the page-wide count came off the prose, and
                // a go with no heading over it is not the *n*th of anything.
                ordinal: recordingOrdinal ?? 1,
                // The heading this attempt will land under, so the recording page is
                // headed like the replay page.
                focus: focusForNextAttempt,
                climbName: pendingClimbName,
                // The rest clock is started by the flow itself, the moment the
                // recording stops — the page that follows shows it running.
                stopwatch: stopwatch,
                attempt: { attempt(for: id) },
                onCapture: { saveAttempt(id: id, captured: $0) },
                onDiscard: { discardAttempt(id: id) },
                onClose: { pendingAttemptID = nil }
            )
            }

    /// Puts down whatever draft row is open, the way tapping away from it would.
    ///
    /// Written, it lands on the page; empty, it simply goes. Pressing the camera with a
    /// half-written focus up is the ordinary way round: you decide the thing, then you
    /// film the go — so the card has to be on the page before the camera covers it. And
    /// an empty one has to go, or it comes back from the camera still sitting there,
    /// an unfilled row above the go you just took.
    /// Hands back the climb it wrote, when it wrote one — so whatever asked for the
    /// draft to be finished can go on to file something under it.
    @discardableResult
    private func finishDraft() -> NoteBlock? {
        guard let kind = draftKind else { return nil }
        // The box, not the state — the words are read here the way the kind is, and
        // emptied in the same breath, so a row finished from outside cannot be finished
        // a second time by the field it left behind.
        let written = draftBox.text.trimmingCharacters(in: .whitespacesAndNewlines)
        let under = draftClimb
        draftKind = nil
        draftBox.kind = nil
        draftBox.text = ""
        draftText = ""
        guard !written.isEmpty else { return nil }
        switch kind {
        // Title-cased on the way in, the same as the draft row itself does it — the
        // words take the same path whichever side of the page finishes them.
        case .climb: return makeClimbBlock(named: NoteDocument.capitalizedName(written))
        case .focus: addFocusBlock(named: written, under: under)
        default: addSectionBlock(named: NoteDocument.capitalizedName(written))
        }
        return nil
    }

    private func startAttempt() {
        // Whatever was being typed is finished first — see `finishDraft`.
        finishDraft()
        // On the structured page a go always belongs to a climb, so one is chosen (or
        // made) before the camera opens rather than the row landing loose at the end.
        if tab.usesBlocks, pendingClimbBlock == nil, pendingNewClimbName == nil {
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
        session.attemptList.append(attempt)
        modelContext.insert(attempt)
        // PostHog: track new attempt recording
        PostHogSDK.shared.capture("attempt_recorded", properties: [
            "attempt_count": session.attemptList.count,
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
            let row = NoteBlock(kind: .attempt, tab: blockTab,
                                order: climbBlock.childList.count)
            row.attempt = attempt
            row.parent = climbBlock
            climbBlock.childList.append(row)
            modelContext.insert(row)
        }

        // What this go was for, taken now and never recomputed. Read before the
        // pending climb is let go of, since a focus filed under that climb is the one
        // that counts. The card is spent by this: the next go is a new decision.
        //
        // Both halves written together — the card, and the words as they read at this
        // moment. See `Attempt.focusText` for why the words are worth storing twice.
        if let focus = pendingFocus {
            attempt.focusBlock = focus
            attempt.focusText = focus.text
        }
        pendingClimbBlock = nil

        // Inserting rebuilds the rows, which also refreshes the heading's now-stale
        // "7 attempts · 3 sessions" line and renumbers the group.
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
        detached.removeAll { $0.attempt.id == id }
        session.attemptList.removeAll { $0.id == id }
        // The block that stood for it goes too. The old page's row *is* its marker, so
        // `removeMarker` was the whole job there; on the structured page the row is a
        // `NoteBlock` holding a reference to the attempt, and deleting only the attempt
        // left the block behind pointing at nothing — a row that renders as an empty
        // gap and comes back on every relaunch.
        for block in attemptBlocks(for: id) { remove(block) }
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
    }

    /// Takes a row out of the note from the attempt page itself.
    ///
    /// Clearing the edited id is the whole point: the sync that runs when the page is
    /// dismissed writes that attempt's notes back into the document, and with its row
    /// gone they land as ordinary text — clip clocks and all — with nothing left to
    /// bind them to. `discardAttempt` clears it for the same reason.
    private func removeAttemptRow(id: UUID) {
        // The structured page has no marker and no reconcile-on-dismiss, so removing
        // the marker removed nothing here: Retake and Delete from the review sheet were
        // no-ops on the tree, and a retake then recorded a *second* attempt beside the
        // one it was meant to replace. The block is the row on this page, so the block
        // is what has to go.
        for block in attemptBlocks(for: id) { remove(block) }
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

        saveChanges()
    }

    /// The note *is* the session, so deleting it takes every attempt and video with it.
    /// Pop first and delete once the push animation is over: the editor is still bound to
    /// the session on the way out, and laying out against a deleted model traps.
    private func deleteSession() {
        // PostHog: track session deletion
        PostHogSDK.shared.capture("session_deleted", properties: [
            "attempt_count": session.attemptList.count,
        ])
        let session = session
        let context = modelContext
        dismiss()
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(400))
            session.attemptList.forEach(VideoStore.delete)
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
        // The tree's rows count as references too. A typed page says which attempts
        // exist with the markers in its text; a structured page has no text and writes
        // no markers, so reconciling against `allAttachmentIDs` alone read every go
        // recorded on the main page as a row that had been deleted, and detached it the
        // moment it was saved.
        let rows = attemptRows
        let referenced = Set(session.allAttachmentIDs)
            .union(rows.compactMap { $0.attempt?.id })

        // Putting back what that rule took. A note reconciled while it was true has
        // goes the page still draws and the session no longer holds — unlinked, and
        // stamped deleted on the way out, so they counted towards nothing. The row is
        // the evidence the go is real, so the row is what restores it.
        for block in rows {
            guard let attempt = block.attempt, !attempt.isDeleted,
                  session.attempt(with: attempt.id) == nil,
                  !detached.contains(where: { $0.attempt.id == attempt.id })
            else { continue }
            attempt.deletedAt = nil
            attempt.session = session
        }

        for orphan in session.attemptList where !referenced.contains(orphan.id) {
            detached.append(DetachedAttempt(attempt: orphan))
            orphan.session = nil
        }
        session.attemptList.removeAll { !referenced.contains($0.id) }

        for entry in detached where referenced.contains(entry.attempt.id) {
            entry.attempt.session = session
            session.attemptList.append(entry.attempt)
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
private struct DetachedAttempt {
    let attempt: Attempt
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
