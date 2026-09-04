import Foundation
import Observation
import SwiftUI

/// Which of the bar's four buttons are live yet.
///
/// The app teaches itself by handing over one button at a time, in the order the
/// buttons are actually needed, and says nothing while it does it. There is no
/// walkthrough, no coach mark and no copy: a locked button is dark and deaf, so at the
/// start of a first session exactly one thing on the screen answers a tap, and pressing
/// it is the only move there is. The next one lights the moment the last one has been
/// used for what it is for.
///
/// This is the second attempt at it. The first (`Tutorial.swift`, deleted in d717c51)
/// had the mechanism right and the setting wrong: it ran on a seeded practice note that
/// existed to be taught on, which is a note that explains a note. This one runs on the
/// real session — the first climb taught here is a climb they actually pulled on.
///
/// The order is the order of need, which is not the order the bar is drawn in:
///
///   1. **Climb** — lit from the start. It is the only live button, so it is the
///      instruction. You came to the app standing under a problem.
///   2. **Focus** — as soon as the climb being named has a letter in it. Before the go,
///      not after: `FocusBanner` draws over the camera, so teaching it in this order
///      means the very first recorded go has a focus sitting over it, which is the
///      whole argument the app is making, made rather than described.
///   3. **Attempt** — as soon as the focus has a letter in it. Now film the thing you
///      just decided.
///   4. **Folder** — on the second climb. A folder groups climbs and means nothing at
///      one; the disorder has to exist before the tool that sorts it.
///
/// Unlocks are one-way and belong to the account rather than to a session. Deleting the
/// climb you just named must not take the focus button away again — that is a real note
/// with real work in it, not a script being walked — and someone who climbs one problem
/// their first night should find the folder button waiting on the night they climb two.
/// Once all four are through, this is inert forever and every session gets the full bar.
@Observable
final class TutorialGate {
    /// The four buttons in the bar, named by what they make. Raw strings so the set
    /// written to defaults reads without a lookup table, and so a button added later
    /// leaves the ones already unlocked exactly where they are.
    enum Tool: String, CaseIterable {
        case climb, focus, attempt, folder
    }

    /// Runs the ladder again on every note, ignoring what the account has already been
    /// through. For watching the reveal without wiping a store that holds the only copy
    /// of a year of sessions: make a session, walk it, delete it, make another. Nothing
    /// is persisted while this is on, so it cannot leave the real latch half-open
    /// behind it.
    ///
    /// It asks nothing about the note it opens on. It used to — an empty note started
    /// the ladder over and anything else got the full bar — and that was one condition
    /// too many for a debug switch: a note that reads as non-empty for a reason nobody
    /// predicted (a stray blank block, a page built a moment later) silently handed
    /// over all four buttons, which looks exactly like the reveal being broken. Now the
    /// ladder simply starts at the bottom and `read` climbs it from what is written,
    /// which is the same thing the real one does and has no second answer to be wrong.
#if DEBUG
    // Flip to true to watch the reveal again on a phone that has already finished it.
    static let devMode = false
    #else
    // Release — TestFlight and the App Store — can never carry a development switch,
    // whatever the line above happens to say when a build is cut.
    static let devMode = false
    #endif

    /// Barely a glyph: enough to see the bar has more in it, not enough to reach for.
    ///
    /// One number for both bars, and the reason a locked button is held back with
    /// `allowsHitTesting` rather than `disabled` — disabling dims a second time, by an
    /// amount of the system's choosing that differs between the real bottom bar and the
    /// keyboard clone, which is exactly how the two drifted apart last time. Nothing
    /// dims these but this.
    static let lockedOpacity: Double = 0.055

    private static let unlockedKey = "tutorialUnlockedTools"

    /// What has been handed over. Never shrinks.
    private(set) var unlocked: Set<Tool>

    /// Whether this gate writes anything down. Off in dev mode, where the whole point
    /// is that the next empty note starts over.
    private let persists: Bool

    /// Whether the ladder is behind them. Every button is live and nothing here is
    /// consulted again.
    var isFinished: Bool { unlocked.count == Tool.allCases.count }

    /// Whether the page on screen has anywhere to put what these buttons make.
    ///
    /// All four write a row onto the session page — a climb, a folder, a focus and a go
    /// are all rows there, and nowhere else. Pressed from the journal, the summary or
    /// the check-in they still fired: the camera opened, recorded, and filed the go onto
    /// a page you were not looking at, and a new climb opened a draft row on a page that
    /// does not draw drafts. A recording made and then apparently vanished is the worst
    /// version of that, because it cannot be made again.
    ///
    /// It rides on the gate rather than in an object of its own because this is the one
    /// live thing both bars already watch. The keyboard's bar is hosted once and kept —
    /// rebuilding it would tear the accessory out from under a live keyboard — so
    /// anything it has to answer to mid-edit has to reach it as a reference, and there
    /// is no sense in threading a second one down the same channel.
    var pageTakesRows = true

    /// Whether a button answers a tap and draws at full strength. Both halves: the
    /// reveal has to have handed it over, and the page has to have room for it.
    func isLit(_ tool: Tool) -> Bool { pageTakesRows && unlocked.contains(tool) }

    /// One gate per note. Starts at the foot of the ladder and is climbed by `read`.
    init() {
        guard !Self.devMode else {
            // Nothing on file is consulted and nothing is written: every note starts
            // over, and what the note already says is what carries it back up.
            persists = false
            unlocked = [.climb]
            return
        }
        persists = true
        let saved = UserDefaults.standard.stringArray(forKey: Self.unlockedKey) ?? []
        // The first button is not earned. Somebody who has never opened the app has an
        // empty set on file, and a bar with nothing live in it is a dead end.
        unlocked = Set(saved.compactMap(Tool.init(rawValue:))).union([.climb])
    }

    /// The row being typed into right now, before there is a block behind it.
    ///
    /// A heading and a focus are both drafts — nothing is written to the store until
    /// there are words in it — so waiting for the block would mean the next button
    /// arrives when you tap away, which is a beat too late to connect it to what you
    /// did. This is what lets it arrive on the first letter, keyboard still up.
    ///
    /// One pair rather than one per kind, because only one draft is ever open: pressing
    /// Focus with a New Climb row up turns that row into a focus card.
    private(set) var draftKind: NoteBlock.Kind?
    private(set) var draftText = ""

    /// The open draft changed — a row opened, a letter typed, or the row walked away
    /// from. Nil kind is no draft at all, which is also what a commit leaves behind:
    /// by then the words are in a block and the note itself carries them.
    func draft(kind: NoteBlock.Kind?, text: String) {
        guard !isFinished else { return }
        guard kind != draftKind || text != draftText else { return }
        draftKind = kind
        draftText = text
    }

    /// What the note says right now, read back on every edit.
    ///
    /// Everything is derived — nothing counts taps — so a button lights because the
    /// thing it was waiting for is in the note, and not because a gesture was seen.
    ///
    /// - Parameters:
    ///   - namedClimbs: climbs on the note that have a name.
    ///   - hasWrittenFocus: whether any focus on the note has words in it.
    func read(namedClimbs: Int, hasWrittenFocus: Bool) {
        guard !isFinished else { return }

        let drafting = draftText.isBlank ? nil : draftKind
        // A climb has a name — committed to the page, or one letter into the row.
        let hasClimb = namedClimbs > 0 || drafting == .climb
        // A focus has words — same, either side of the commit.
        let hasFocus = hasWrittenFocus || drafting == .focus

        var next = unlocked
        if hasClimb { next.insert(.focus) }
        // Written a focus, or simply moved on: the second climb opens the camera too.
        // Without that second door, somebody who presses Focus and swipes the keyboard
        // away without typing can never film anything again, and there is nothing on
        // the screen to tell them why. Any forward motion is enough.
        if hasFocus || namedClimbs >= 2 { next.insert(.attempt) }
        if namedClimbs >= 2 { next.insert(.folder) }

        guard next != unlocked else { return }
        unlocked = next
        // The moment a button arrives is worth a knock — it is the only thing the app
        // ever says about the reveal, so it had better be the heavier tap and not the
        // one a page turn gets.
        Haptics.stepDone()
        guard persists else { return }
        // Unioned with what is already on file rather than written over it. There is one
        // gate per note and a note being pushed while the one behind it is still alive
        // means two of them, each holding the set it read when it was made — so a plain
        // write is the older one handing back a button the newer one had already given
        // away. "Never shrinks" has to be true of the file, not just of the object.
        let stored = UserDefaults.standard.stringArray(forKey: Self.unlockedKey) ?? []
        let whole = Set(stored).union(next.map(\.rawValue))
        UserDefaults.standard.set(whole.sorted(), forKey: Self.unlockedKey)
    }
}

private extension String {
    /// Nothing but whitespace, which is the same as nothing for the purpose of "has
    /// this been named yet".
    var isBlank: Bool {
        trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

extension View {
    /// A bar button the reveal has not handed over yet: dark enough to say there is
    /// more in the bar than is live, and deaf to a tap.
    ///
    /// The keyboard clone only. Its buttons are ordinary SwiftUI in an ordinary stack,
    /// so the modifier reaches the mark; the parked system bar discards an `.opacity` on
    /// a toolbar item along with everything else it re-renders, and takes its fade baked
    /// into the raster instead — `systemBarGlyph(_:opacity:)`, and
    /// `SessionDetailView.lockedFade`. Two routes to one number, because there is no
    /// third: both bars must dim the same buttons by the same amount or a button changes
    /// under a thumb as the keyboard comes up.
    ///
    /// Not `disabled`, which dims a second time by an amount of the system's choosing —
    /// a different amount in a toolbar than in a plain stack, which is how the two bars
    /// drifted apart the last time this was built.
    func tutorialLock(_ isLit: Bool) -> some View {
        self
            .opacity(isLit ? 1 : TutorialGate.lockedOpacity)
            .allowsHitTesting(isLit)
            .animation(.smooth(duration: 0.35), value: isLit)
    }
}
