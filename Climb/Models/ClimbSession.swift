import Foundation
import SwiftData

/// A single journal entry — one climbing session, stored as four documents.
///
/// Each page of the note (see `NoteTab`) is plain text with a `\u{FFFC}` (object
/// replacement character) at each point where an attempt is embedded, mirroring how
/// `NSAttributedString` represents attachments. The ids run parallel to those markers:
/// the *n*th marker in a page's text refers to the *n*th id in that page's list.
/// Keeping the two in sync means a user deleting a row in the editor deletes the
/// attempt, and reordering just works.
///
/// The title is the session's, not any page's: it sits above the tabs and is the same
/// whichever one is open. Notes written before the tabs existed kept their title as
/// their first line, Apple Notes style — `splitTitleIfNeeded` lifts it out once.
@Model
final class ClimbSession {
    var id: UUID = UUID()
    var createdAt: Date = Date()
    var updatedAt: Date = Date()

    /// The session's name, written in the header above the tabs.
    var title: String = ""

    /// Whether the title has been lifted out of `bodyText`. Set once, on the first
    /// open after the tabs landed — without it, a user who clears the title would have
    /// their first body line lifted into it again on the next open.
    var didSplitTitle: Bool = false

    /// The main page — the one every note had before there were four. Kept under its
    /// old name so the sessions already written stay exactly where they are.
    var bodyText: String = ""
    var attachmentIDs: [UUID] = []

    var checkInText: String = ""
    var checkInIDs: [UUID] = []

    /// The retired warm-up page. Nothing writes here any more — the warm-up is a folder
    /// on the session page now — but the column stays, because a note written before the
    /// merge still has its prose in it until `mergeWarmUpIfNeeded` moves it. Dropping a
    /// property is also the one migration SwiftData does not do quietly.
    var warmUpText: String = ""
    var warmUpIDs: [UUID] = []

    /// The journal page. Named for the review, which is what this page was before the
    /// counting moved to its own tab and the writing stayed here.
    var reviewText: String = ""
    var reviewIDs: [UUID] = []

    /// The note as structure rather than as prose — see `NoteBlock`.
    ///
    /// This is the source of truth for the session page now: the block
    /// editor writes here and no longer writes the text above, which stays for the two
    /// pages that are still prose and for every note written before the tree existed.
    /// `documentLines(for:)` is what hands a page to a reader without it having to know
    /// which of the two it is getting.
    ///
    /// A page is still built from its prose the first time (`NoteBlockMigration`), and
    /// the prose is left exactly as it was — so a bad parse costs nothing: delete the
    /// blocks, bump the version, and read it again.
    ///
    /// Optional because CloudKit insists every relationship is — a non-optional
    /// to-many is refused outright, and the store's fallback made that refusal silent.
    /// `blockList` is what everything reads; this is only the column.
    @Relationship(deleteRule: .cascade, inverse: \NoteBlock.session)
    var blocks: [NoteBlock]? = []

    /// The blocks, as a list rather than as a maybe. Nil and empty mean the same thing
    /// here — a note with nothing filed in it — so nothing downstream has to care.
    var blockList: [NoteBlock] {
        get { blocks ?? [] }
        set { blocks = newValue }
    }


    /// Which parser built them. Below `NoteBlockMigration.version` the tree is read
    /// again from `bodyText`, so fixing the parser fixes every note already built.
    var blocksVersion: Int = 0

    /// The check-in's answers, one index into `CheckIn.fields[n].options` per
    /// question, `CheckIn.unanswered` for one not answered yet. Empty on a session
    /// from before the card existed, which reads as all four unanswered.
    ///
    /// Positional. Appending a question is safe on its own; anything else needs a
    /// remap in `CheckIn.migrating`, which is what carries the sessions answered
    /// while this asked six.
    var checkInAnswers: [Int] = []

    /// When the session actually began: stamped the moment the check-in is done with,
    /// answered or skipped, because that is the moment somebody is standing at the
    /// wall. `createdAt` is when the note was made, which is the same second today and
    /// is not for a session written up afterwards — so the clock hangs off this one.
    /// Nil for every note written before there was a clock.
    var startedAt: Date?

    /// When it was called. Nil while the session is still running, which is what the
    /// review page reads to decide whether the duration it shows is still moving.
    var endedAt: Date?

    /// When the clock was paused, nil while it is running. The moment the number on
    /// the review page froze at — everything after it is time the session is not
    /// being credited with.
    var pausedAt: Date?

    /// How much of the wall clock since `startedAt` was spent paused, in seconds.
    ///
    /// This is the whole reason a pause works: the duration is wall time *minus* this,
    /// so picking a session back up after a night's sleep continues at thirty minutes
    /// and one second rather than jumping to twenty hours. It is added to when a pause
    /// is lifted, never while one is open — an open pause is measured off `pausedAt`.
    var pausedSeconds: TimeInterval = 0

    @Relationship(deleteRule: .cascade, inverse: \Attempt.session)
    var attempts: [Attempt]? = []

    /// The goes recorded in this session. See `blockList` for why the column is
    /// optional and this is not.
    var attemptList: [Attempt] {
        get { attempts ?? [] }
        set { attempts = newValue }
    }

    /// The goes that still exist. Every count the user is shown runs through this, so
    /// a row, the review page's tiles and the cadence grid never disagree about how
    /// many times you pulled on.
    var liveAttempts: [Attempt] {
        attemptList.filter { $0.deletedAt == nil }
    }

    /// Whether anything actually happened here — a clock that started, or a go
    /// recorded. Deliberately the same test the cadence grid uses to call a day
    /// trained: a note you wrote and never climbed is a note, and a square that says
    /// otherwise is the chart lying about the one thing it exists to say.
    var didTrain: Bool {
        startedAt != nil || !liveAttempts.isEmpty
    }

    init(createdAt: Date = Date()) {
        self.id = UUID()
        self.createdAt = createdAt
        self.updatedAt = createdAt
        // Nothing to lift out of a note that starts empty.
        self.didSplitTitle = true
    }

    /// How long the session has run, as of now.
    ///
    /// Falls back to `createdAt` for a note whose clock never started — every session
    /// written before the clock existed, and any opened straight from the list rather
    /// than through the check-in. The note being made is the closest thing those have
    /// to a start, and it is a great deal closer to the truth than a dash.
    ///
    /// Ended, paused, or running: the mark the clock is read up to is the first of
    /// those that applies, and the seconds already spent paused come off whichever it
    /// is. A paused session hands back the same number every time it is asked.
    /// How long the session ran.
    ///
    /// Two different measurements wearing one face, and deliberately so. While the
    /// session is open it is the wall clock, which mid-session cannot be wrong: it
    /// started when you started and now is now, and this is the number you read
    /// standing at the wall.
    ///
    /// Once the session is called it settles to `climbingSpan` — the first go to the
    /// end of the last. A wall clock past that point is only as good as your memory of
    /// pressing End, and a session left open overnight reads fourteen hours, which is
    /// not a number that is slightly wrong but one that is worse than none. The span
    /// cannot do that, because attempts stop whether you remember anything or not.
    ///
    /// The step down on End is the point rather than a glitch: you were at the gym for
    /// two hours forty, and you climbed for two hours five.
    func duration(asOf now: Date = Date()) -> TimeInterval {
        if endedAt != nil, let span = climbingSpan { return span }
        let mark = endedAt ?? pausedAt ?? now
        return max(0, mark.timeIntervalSince(startedAt ?? createdAt) - pausedSeconds)
    }

    /// From the start of the first go to the end of the last, off the attempts' own
    /// timestamps — the same distrust of wall time that keeps the review page's average
    /// rest off `restSeconds`.
    ///
    /// `createdAt` is where a recording begins, so the last one's video is added back
    /// on: the session did not finish the instant that go started.
    ///
    /// Nil for a session with fewer than two goes, which has no span to measure — one
    /// go would come out as the length of its own video, and none at all as zero. Those
    /// fall back to the wall clock, where a session that short is not going to be far
    /// out anyway.
    var climbingSpan: TimeInterval? {
        let ordered = attemptList
            .filter { $0.deletedAt == nil }
            .sorted { $0.createdAt < $1.createdAt }
        guard let first = ordered.first, let last = ordered.last, ordered.count > 1 else { return nil }
        return max(0, last.createdAt.timeIntervalSince(first.createdAt) + last.videoDuration)
    }

    /// Whether the clock is moving. False both for a session paused mid-afternoon and
    /// for one that has been called — the number on the page is standing still either
    /// way, which is the thing the review page is asking about.
    var isRunning: Bool { endedAt == nil && pausedAt == nil }

    /// Whether the clock is stopped but the session is still open. An ended session is
    /// not paused — it is finished, and reopening it is `reopen(at:)` rather than this.
    var isPaused: Bool { pausedAt != nil && endedAt == nil }

    /// Stops the clock where it stands. Does nothing to a session already paused or
    /// already ended.
    ///
    /// `startedAt` is deliberately left alone for a session that never had one: its
    /// duration is measured from `createdAt`, and stamping a start here would take a
    /// session that has been running all afternoon down to zero.
    func pause(at date: Date = Date()) {
        guard endedAt == nil, pausedAt == nil else { return }
        pausedAt = date
    }

    /// Picks the clock back up. The stretch that was paused is banked into
    /// `pausedSeconds` rather than being credited to the session, which is what keeps
    /// the number on screen from moving on the press.
    func resume(at date: Date = Date()) {
        guard let mark = pausedAt else { return }
        pausedSeconds += max(0, date.timeIntervalSince(mark))
        pausedAt = nil
    }

    /// Calls the session. A pause still open is banked first, so the number the page
    /// freezes at is the number it was already showing rather than one that counts the
    /// break as climbing.
    func end(at date: Date = Date()) {
        resume(at: date)
        endedAt = date
    }

    /// Un-calls it. A session ended by mistake, or one being carried on after a break
    /// long enough to have been written off — either way the clock picks back up from
    /// the number it froze at.
    ///
    /// This is the case the whole `pausedSeconds` arrangement exists for. Clearing
    /// `endedAt` on its own would have the duration jump to wall time — a session
    /// ended at thirty minutes and picked up the next morning would read twenty hours
    /// — so everything between the number on screen and now is banked exactly as a
    /// pause is, and the clock continues at thirty minutes and one second.
    func reopen(at date: Date = Date()) {
        guard let ended = endedAt else { return }
        // Continue carries on from the number that was on screen, and for an ended
        // session that number was the climbing span rather than the wall clock. So the
        // whole difference is banked, not just the stretch spent ended: without this,
        // pressing Continue jumps the clock up by everything the span left out — the
        // warm-up, the sit-down, the walk to the other side of the gym.
        //
        // For a session with no span it comes to exactly what it always did: bank the
        // time it spent called, and pick up where it froze.
        let shown = climbingSpan
            ?? max(0, ended.timeIntervalSince(startedAt ?? createdAt) - pausedSeconds)
        endedAt = nil
        pausedAt = nil
        pausedSeconds = max(0, date.timeIntervalSince(startedAt ?? createdAt) - shown)
    }

    /// Starts the clock, once. Reopening the check-in to change an answer must not
    /// restart a session that has been running for an hour.
    func startIfNeeded(at date: Date = Date()) {
        guard startedAt == nil else { return }
        startedAt = date
    }

    /// The climbs this session worked, by name.
    ///
    /// A climb *is* a heading and nothing else. Pressing the climb button writes a row,
    /// and the attempts under it are filed there by where they sit rather than by any
    /// link — which is the whole model now that the separate `Climb` record is gone.
    /// Two headings with the same name are the same climb; matching across sessions,
    /// when it comes, is the same comparison run wider.
    ///
    /// Named headings only — a heading pressed and not yet typed into is a climb nobody
    /// has named, and counting it would have the number tick up on a button press. The
    /// same name twice is one climb, whichever page it was written on: coming back to a
    /// problem later in the session is another go at it, not another problem.
    var climbNames: [String] {
        var seen = Set<String>()
        var names: [String] = []
        for tab in NoteTab.allCases {
            for line in documentLines(for: tab) {
                guard line.hasPrefix(NoteDocument.headingMarker) else { continue }
                let name = NoteDocument.headingName(String(line.dropFirst())
                    .replacingOccurrences(of: NoteDocument.attachmentMarker, with: ""))
                guard !name.isEmpty, seen.insert(name.lowercased()).inserted else { continue }
                names.append(name)
            }
        }
        return names
    }

    /// Attempts in the order they were recorded — the order their numbering follows.
    var orderedAttempts: [Attempt] {
        attemptList.sorted { $0.createdAt < $1.createdAt }
    }

    func attempt(with id: UUID) -> Attempt? {
        attemptList.first { $0.id == id }
    }

    /// 1-based position used for the "Attempt 3" label on an inline row.
    func ordinal(of id: UUID) -> Int {
        (orderedAttempts.firstIndex { $0.id == id } ?? 0) + 1
    }

    // MARK: Pages

    /// One page's text as stored.
    func text(for tab: NoteTab) -> String {
        switch tab {
        case .checkIn: checkInText
        case .session: bodyText
        // Counted off the other three rather than written — see `SessionReviewView`.
        case .summary: ""
        case .journal: reviewText
        }
    }

    /// The markers on one page, in the order they appear in its text.
    func attachmentIDs(for tab: NoteTab) -> [UUID] {
        // A block page's rows are the markers, in the order they are drawn.
        if tab.usesBlocks, hasBlocks(on: tab) {
            return blockRows(on: tab).compactMap { $0.kind == .attempt ? $0.attempt?.id : nil }
        }
        return switch tab {
        case .checkIn: checkInIDs
        case .session: attachmentIDs
        case .summary: []
        case .journal: reviewIDs
        }
    }

    // MARK: What the page says

    /// One page as lines, whichever way it is stored.
    ///
    /// The session page is a tree of `NoteBlock`s now; the journal is
    /// still prose, and so is every page of every note written before the tree existed.
    /// Everything that *reads* a note — the climb names, the search index, the line
    /// under the row in the list — was written against the prose and has no interest in
    /// which of the two it is being handed.
    ///
    /// So the tree is rendered back into the prose's own line format rather than each
    /// reader being taught to walk it: one heading marker per climb, one section marker
    /// per section, one attachment marker per go. Four readers keep working, the search
    /// parser keeps parsing, and there is one place to be wrong instead of four.
    ///
    /// This is the read side of a migration whose write side is already done — the
    /// block editor stopped writing prose, and nothing moved the readers over with it,
    /// which is why a session logged today came back with no climbs in the review, no
    /// climb names in search, and "No additional text" under its row in the list.
    func documentLines(for tab: NoteTab) -> [String] {
        guard tab.usesBlocks, hasBlocks(on: tab) else {
            return text(for: tab).components(separatedBy: "\n")
        }
        return blockRows(on: tab).map { block in
            switch block.kind {
            case .climb: NoteDocument.headingMarker + block.text
            case .folder: NoteDocument.sectionMarker + block.text
            // A go is a row rather than a line of writing, and the marker is what every
            // reader counts. Its notes live on the attempt itself and are searched
            // there, so putting them here as well would find the same words twice.
            case .attempt: NoteDocument.attachmentMarker
            case .prose, .focus: block.text
            }
        }
    }

    /// The same page as one string, for anything that wants to scan rather than walk.
    func documentText(for tab: NoteTab) -> String {
        documentLines(for: tab).joined(separator: "\n")
    }

    /// Whether this page has been written as a tree at all. A page with no blocks on it
    /// falls back to its prose, which is what a note from before the tree still has.
    private func hasBlocks(on tab: NoteTab) -> Bool {
        blockList.contains { $0.parent == nil && $0.tab == tab }
    }

    /// One page's blocks, flattened in the order they are drawn — a heading, then
    /// everything filed under it, then the next heading.
    private func blockRows(on tab: NoteTab) -> [NoteBlock] {
        func walk(_ block: NoteBlock) -> [NoteBlock] {
            [block] + block.orderedChildren.flatMap(walk)
        }
        return blockList
            .filter { $0.parent == nil && $0.tab == tab }
            .sorted { $0.order < $1.order }
            .flatMap(walk)
    }

    /// Writes a page back after an edit. The two always land together — a text and its
    /// ids are one thing, and half of an edit would leave the markers out of step.
    func setDocument(text: String, ids: [UUID], for tab: NoteTab) {
        switch tab {
        case .checkIn: checkInText = text; checkInIDs = ids
        case .session: bodyText = text; attachmentIDs = ids
        // Nothing to write: the summary is read, not typed into.
        case .summary: break
        case .journal: reviewText = text; reviewIDs = ids
        }
    }

    // MARK: The warm-up, folded in

    /// The page number the warm-up used to have. Retired, never reissued — a block
    /// still carrying it is a block written before the merge.
    static let legacyWarmUpTab = 1

    /// Folds the warm-up page into the session page. Once per note, and safe to call
    /// on every one of them: a note with nothing left on the warm-up does nothing here.
    ///
    /// Two halves, because a note is stored two ways. The blocks are re-filed — warm-up
    /// first, then what was already on the session page, which is the order they were
    /// climbed in — and the prose of a note old enough not to have blocks yet is
    /// prepended to the main page's, markers and all, so text and ids stay in step.
    ///
    /// There is no flag: the absence of anything on the old page *is* the flag, so this
    /// cannot half-run and cannot run twice.
    func mergeWarmUpIfNeeded() {
        // Before a word of the warm-up is prepended. A note old enough to still carry
        // its name as the first line of its main page must have that line lifted off
        // the page it was written on — otherwise the merge puts the warm-up in front of
        // it and the note ends up named after the first thing it was warmed up on.
        splitTitleIfNeeded()

        let roots = blockList.filter { $0.parent == nil }
        let warmUp = roots.filter { $0.tabRaw == Self.legacyWarmUpTab }
            .sorted { $0.order < $1.order }
        if !warmUp.isEmpty {
            let existing = roots.filter { $0.tabRaw == NoteTab.session.rawValue }
                .sorted { $0.order < $1.order }
            // Renumbered across both runs rather than shifting one of them: the two
            // pages numbered from zero independently, so appending without a renumber
            // would interleave them.
            for (order, block) in (warmUp + existing).enumerated() {
                block.tabRaw = NoteTab.session.rawValue
                block.order = order
            }
        }

        guard !warmUpText.isEmpty else { return }
        bodyText = bodyText.isEmpty ? warmUpText : warmUpText + "\n" + bodyText
        attachmentIDs = warmUpIDs + attachmentIDs
        warmUpText = ""
        warmUpIDs = []
    }

    /// Every marker in the note, whichever page it is on — what decides which attempts
    /// still exist. An attempt is real because some page shows a row for it, and it
    /// does not matter which.
    var allAttachmentIDs: [UUID] {
        NoteTab.allCases.flatMap { attachmentIDs(for: $0) }
    }

    /// Everything written in the note, for the list's search field.
    var searchText: String {
        ([title] + NoteTab.allCases.map { documentText(for: $0) }).joined(separator: "\n")
    }

    /// Lifts the title out of the body, once, for a note written before the tabs.
    ///
    /// The title was the first non-empty line and nothing else marked it, so that line
    /// — and the blank ones above it — come off the front of the main page. Any markers
    /// caught in what is removed go with it, so text and ids stay in step.
    func splitTitleIfNeeded() {
        guard !didSplitTitle else { return }
        didSplitTitle = true

        var lines = bodyText.components(separatedBy: "\n")
        guard let index = lines.firstIndex(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty })
        else { return }

        let head = lines[...index].joined(separator: "\n")
        let lifted = lines[index]
        lines.removeSubrange(...index)
        bodyText = lines.joined(separator: "\n")
        // A heading is a line like any other to the title: the sentinel is dropped and
        // the name kept, so a note whose first line was somehow a section still ends up
        // named rather than titled "\u{FFF9}Warm-up".
        title = lifted
            .replacingOccurrences(of: NoteDocument.headingMarker, with: "")
            .replacingOccurrences(of: NoteDocument.sectionMarker, with: "")
            .replacingOccurrences(of: NoteDocument.attachmentMarker, with: "")
            .trimmingCharacters(in: .whitespaces)

        let taken = head.components(separatedBy: NoteDocument.attachmentMarker).count - 1
        if taken > 0 { attachmentIDs.removeFirst(min(taken, attachmentIDs.count)) }
    }

    // MARK: List row

    private func lines(of tab: NoteTab) -> [Substring] {
        documentText(for: tab)
            .replacingOccurrences(of: NoteDocument.attachmentMarker, with: " ")
            // Heading names read like any other line; only the sentinels go.
            .replacingOccurrences(of: NoteDocument.headingMarker, with: "")
            .replacingOccurrences(of: NoteDocument.sectionMarker, with: "")
            .split(separator: "\n", omittingEmptySubsequences: false)
    }

    /// What the list calls this session. A note from before the tabs that has not been
    /// opened since still has its name as its first line, so that is read as the title
    /// until `splitTitleIfNeeded` lifts it out for good.
    var displayTitle: String {
        let named = title.trimmingCharacters(in: .whitespaces)
        if !named.isEmpty { return named }
        if !didSplitTitle,
           let first = lines(of: .session).first(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }) {
            return String(first).trimmingCharacters(in: .whitespaces)
        }
        return "New Session"
    }

    /// Everything written across the pages, collapsed to one line — nil for a note
    /// that is nothing but its title, so a caller can say what it likes about an empty
    /// one. The pages read in the order they are climbed.
    var bodyPreview: String? {
        var remainder: [String] = []
        var skipTitle = !didSplitTitle
        for tab in NoteTab.allCases {
            for line in lines(of: tab) {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                guard !trimmed.isEmpty else { continue }
                // An unsplit note still carries its name as the first line of its
                // main page; the list already shows that above.
                if skipTitle, tab == .session {
                    skipTitle = false
                    continue
                }
                remainder.append(trimmed)
            }
        }
        let joined = remainder.joined(separator: " ")
        return joined.isEmpty ? nil : joined
    }

    /// The rest of the document, collapsed to one line for the list row.
    var previewText: String {
        if let bodyPreview { return bodyPreview }
        return attemptList.isEmpty ? "No additional text" : "\(attemptList.count) attempt\(attemptList.count == 1 ? "" : "s")"
    }
}

extension ClimbSession {
    /// The check-in's answers, always exactly as long as there are questions: a
    /// session saved before a question was added answers it blank rather than
    /// dropping every answer after it out of alignment.
    var checkIn: [Int] {
        // Read through the migration rather than truncated to length: a session
        // answered while the check-in still asked six questions stored them in an
        // order that no longer matches, and cutting it to the first four would put
        // the old finger answer under Soreness.
        get { CheckIn.migrating(checkInAnswers) }
        set { checkInAnswers = newValue }
    }

    /// Today's readiness, 0-100 — nothing until all four are in.
    var readiness: Int? { CheckIn.readiness(checkIn) }

    /// Records one answer. The card never shuts — it is the whole of its page.
    func answerCheckIn(field: Int, option: Int) {
        guard CheckIn.fields.indices.contains(field) else { return }
        var answers = checkIn
        answers[field] = option
        checkIn = answers
    }
}
