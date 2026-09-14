import Foundation
import SwiftData

/// One go on a climb: the video, how long you rested afterwards, and what you noticed.
@Model
final class Attempt {
    var id: UUID = UUID()
    var createdAt: Date = Date()

    /// Filenames are relative to `VideoStore.directory` so the record survives the
    /// container path changing between installs.
    var videoFilename: String?
    var thumbnailFilename: String?

    var videoDuration: TimeInterval = 0
    var restSeconds: TimeInterval = 0
    var notes: String = ""

    /// How hard it felt, as `Effort.rawValue` — `Effort.unrated` until it is answered
    /// on the attempt page. Stored as the raw number so an attempt written before the
    /// question existed reads as unrated rather than failing to load.
    var effortRaw: Int = Effort.unrated

    var session: ClimbSession?

    /// The row in the note that stands for this go — the other half of
    /// `NoteBlock.attempt`, which CloudKit requires and which is also the only way back
    /// from a go to where it sits in the document.
    ///
    /// This is what replaced the old `Attempt.climb`. A climb is a heading and the
    /// attempts under it are filed by position, so the climb is not a second thing to
    /// store and keep in step — it is read from the row's parent, which cannot drift
    /// because it *is* the arrangement on the page.
    var block: NoteBlock?

    /// The focus this go was taken under — the card on the page that said what you
    /// were trying. Nil for a go taken with nothing standing, which is most of them.
    ///
    /// A pointer rather than only the words, so the card can count its goes and so
    /// fixing a typo in it reaches everything taken under it. The inverse is
    /// `NoteBlock.goes`, which is where the relationship is declared and where the
    /// delete rule lives: `.nullify`. A focus deleted must never take a recording
    /// with it.
    var focusBlock: NoteBlock?

    /// The focus as it read at the moment the go was recorded.
    ///
    /// The same words the card holds, written a second time on purpose. The pointer
    /// is the truth while the card exists; this is what is left when it does not.
    /// Deleting a focus is deleting a line of the note, not the record of what a go
    /// was for — so the words stay here, on the attempt, where they cannot be undone
    /// by tidying the page.
    var focusText: String = ""

    /// The climb this go was on, by name, or nothing for a go recorded outside any
    /// heading. Read through the row rather than held on the attempt.
    var climbName: String? {
        let owner = block?.parent
        guard owner?.kind == .climb else { return nil }
        let name = owner?.text.trimmingCharacters(in: .whitespacesAndNewlines)
        return (name?.isEmpty ?? true) ? nil : name
    }

    /// Stamped when the row was deleted from its note. The record and its video stay —
    /// a recording is the one thing here you cannot make again — but nothing links to
    /// it any more, so it counts towards nothing and shows up nowhere.
    var deletedAt: Date?


    init(id: UUID = UUID(), createdAt: Date = Date()) {
        self.id = id
        self.createdAt = createdAt
    }

    var videoURL: URL? {
        videoFilename.map { VideoStore.directory.appendingPathComponent($0) }
    }

    /// The rating, as the four words it is asked in. Setting it to nothing clears it,
    /// which is how a mis-tap is taken back.
    var effort: Effort? {
        get { Effort.stored(effortRaw) }
        set { effortRaw = newValue?.rawValue ?? Effort.unrated }
    }

    var thumbnailURL: URL? {
        thumbnailFilename.map { VideoStore.directory.appendingPathComponent($0) }
    }
}

extension TimeInterval {
    /// `0:07` / `1:24` — the clock format used on rows, the timer, and the player.
    var clockString: String {
        let total = Int(rounded())
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

extension TimeInterval {
    /// `4:22` under the hour, `1:04:22` past it — how a session's clock reads.
    ///
    /// An hour of leading zero on a number that spends most of its life under sixty
    /// minutes is an hour of noise, so the hour only appears once there is one. Shared
    /// between the review page, where the clock is the size of the screen, and the
    /// Today page, where the same session's time sits beside the button back into it:
    /// two drawings of one number that disagreed about its shape would read as two
    /// different numbers.
    var longClockString: String {
        let total = max(0, Int(rounded()))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let seconds = total % 60
        return hours > 0
            ? String(format: "%d:%02d:%02d", hours, minutes, seconds)
            : String(format: "%d:%02d", minutes, seconds)
    }
}

extension TimeInterval {
    /// `1h 52m` / `47m` — how long a session ran, read off a list row rather than a
    /// timer. No seconds at any length: a row is scanned, and the seconds are noise
    /// at the one place where the number is not moving.
    var spanString: String {
        let minutes = max(0, Int(self) / 60)
        if minutes < 60 { return "\(minutes)m" }
        return "\(minutes / 60)h \(minutes % 60)m"
    }
}
