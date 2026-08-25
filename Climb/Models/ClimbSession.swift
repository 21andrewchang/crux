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
    var warmUpText: String = ""
    var warmUpIDs: [UUID] = []
    var reviewText: String = ""
    var reviewIDs: [UUID] = []

    /// The note as structure rather than as prose — see `NoteBlock`.
    ///
    /// Written alongside `bodyText`, not instead of it. The text pages above stay the
    /// source of truth until the block editor replaces the old one, so a bad parse
    /// costs nothing: delete the blocks and build them again.
    @Relationship(deleteRule: .cascade, inverse: \NoteBlock.session)
    var blocks: [NoteBlock] = []

    /// Whether `NoteBlockMigration` has read this session's pages into blocks. Set
    /// once, so reopening a note doesn't build a second copy of its tree.
    var didBuildBlocks: Bool = false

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
    var attempts: [Attempt] = []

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
    func duration(asOf now: Date = Date()) -> TimeInterval {
        let mark = endedAt ?? pausedAt ?? now
        return max(0, mark.timeIntervalSince(startedAt ?? createdAt) - pausedSeconds)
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
    /// — so the stretch it spent ended is banked exactly as a pause is, and the clock
    /// continues at thirty minutes and one second.
    func reopen(at date: Date = Date()) {
        guard let ended = endedAt else { return }
        pausedSeconds += max(0, date.timeIntervalSince(ended))
        endedAt = nil
        pausedAt = nil
    }

    /// Starts the clock, once. Reopening the check-in to change an answer must not
    /// restart a session that has been running for an hour.
    func startIfNeeded(at date: Date = Date()) {
        guard startedAt == nil else { return }
        startedAt = date
    }

    /// The climbs this session worked, by name.
    ///
    /// Read off the document rather than off `Attempt.climb`, because in a note written
    /// today a climb *is* a heading and nothing else: pressing the climb button writes a
    /// line, and the attempts under it are filed there by where they sit, not by a
    /// relationship. `Attempt.climb` is only ever set for a climb dropped in from the
    /// library, so counting it counted almost nothing.
    ///
    /// Named headings only — a heading pressed and not yet typed into is a climb nobody
    /// has named, and counting it would have the number tick up on a button press. The
    /// same name twice is one climb, whichever page it was written on: coming back to a
    /// problem later in the session is another go at it, not another problem.
    var climbNames: [String] {
        var seen = Set<String>()
        var names: [String] = []
        for tab in NoteTab.allCases {
            for line in text(for: tab).components(separatedBy: "\n") {
                guard line.hasPrefix(NoteDocument.headingMarker) else { continue }
                let name = NoteDocument.headingName(String(line.dropFirst())
                    .replacingOccurrences(of: NoteDocument.attachmentMarker, with: ""))
                guard !name.isEmpty, seen.insert(name.lowercased()).inserted else { continue }
                names.append(name)
            }
        }
        // A note from before headings carried its climbs as a relationship instead.
        for climb in attempts.compactMap(\.climb)
        where seen.insert(climb.name.lowercased()).inserted && !climb.name.isEmpty {
            names.append(climb.name)
        }
        return names
    }

    /// Attempts in the order they were recorded — the order their numbering follows.
    var orderedAttempts: [Attempt] {
        attempts.sorted { $0.createdAt < $1.createdAt }
    }

    func attempt(with id: UUID) -> Attempt? {
        attempts.first { $0.id == id }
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
        case .warmUp: warmUpText
        case .main: bodyText
        case .review: reviewText
        }
    }

    /// The markers on one page, in the order they appear in its text.
    func attachmentIDs(for tab: NoteTab) -> [UUID] {
        switch tab {
        case .checkIn: checkInIDs
        case .warmUp: warmUpIDs
        case .main: attachmentIDs
        case .review: reviewIDs
        }
    }

    /// Writes a page back after an edit. The two always land together — a text and its
    /// ids are one thing, and half of an edit would leave the markers out of step.
    func setDocument(text: String, ids: [UUID], for tab: NoteTab) {
        switch tab {
        case .checkIn: checkInText = text; checkInIDs = ids
        case .warmUp: warmUpText = text; warmUpIDs = ids
        case .main: bodyText = text; attachmentIDs = ids
        case .review: reviewText = text; reviewIDs = ids
        }
    }

    /// Every marker in the note, whichever page it is on — what decides which attempts
    /// still exist. An attempt is real because some page shows a row for it, and it
    /// does not matter which.
    var allAttachmentIDs: [UUID] {
        NoteTab.allCases.flatMap { attachmentIDs(for: $0) }
    }

    /// Everything written in the note, for the list's search field.
    var searchText: String {
        ([title] + NoteTab.allCases.map { text(for: $0) }).joined(separator: "\n")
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
        text(for: tab)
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
           let first = lines(of: .main).first(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }) {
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
                if skipTitle, tab == .main {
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
        return attempts.isEmpty ? "No additional text" : "\(attempts.count) attempt\(attempts.count == 1 ? "" : "s")"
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
