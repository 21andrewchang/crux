import AVKit
import SwiftUI

/// The two ways to take an attempt back. Both screens the player appears on offer
/// both: a recording saves itself the moment it lands, so this page is never a "do you
/// want to keep it" — it is the attempt, already in the note, with an undo either side,
/// and a stored one is the same attempt a while later.
struct AttemptActions {
    /// Throws this take away and opens the camera for another.
    var onRetake: () -> Void
    /// Throws it away.
    var onDelete: () -> Void
    /// A take that has never been anywhere but this page. Deleting it is the end of
    /// the recording; deleting a stored one only takes its row out of the note.
    var isFreshTake = false
}

/// The attempt screen, in both places it appears: opened from an inline row in the
/// note, and straight off the camera (see `AttemptFlowView`). `review` is the only
/// difference between the two.
struct AttemptDetailView: View {
    @Bindable var attempt: Attempt
    let ordinal: Int
    /// The heading the attempt sits under. Falls back to the stored link, which only
    /// notes saved before climbs became plain text carry.
    var climbName: String? = nil
    /// What the go was for, shown under the top bar so the take and the intention are
    /// read together.
    var focus: String = ""
    /// Set when a timestamp in the note was tapped: the player opens parked there.
    var startAt: TimeInterval? = nil
    /// Bumped from outside (a double tap on the feed's video) to drop a bookmark.
    var bookmarkRequest = 0
    var autoplays = false
    var isActive = true
    /// Set by the feed: the page underneath draws the video, this is the HUD over it.
    var sharedPlayer: AVPlayer? = nil
    var showsVideo = true
    /// The top-left button's glyph: ✕ for a sheet, a back chevron when pushed.
    var closeIcon = "xmark"
    /// Pushed in the feed: the system bar carries back and the menu, so the back
    /// swipe is the system's own.
    var usesNavigationBar = false
    /// The app's one rest clock, shown here as it is in the note's bar — a go just
    /// recorded starts it, and the page it opens onto is where you sit out the rest.
    var stopwatch: StopwatchModel
    var actions: AttemptActions? = nil
    var onDone: () -> Void

    @State private var controller = AttemptPlayerController()
    @State private var isPickingEffort = false
    @State private var isConfirmingRetake = false
    @State private var isConfirmingDelete = false

    /// The climb this go was on, as the note's own heading says it. There is no second
    /// place to ask any more — a climb is the row it is filed under.
    private var heading: String? { climbName }
    private var fresh: Bool { actions?.isFreshTake ?? false }

    var body: some View {
        AttemptPlayerView(
            videoURL: attempt.videoURL,
            duration: attempt.videoDuration,
            notes: $attempt.notes,
            startAt: startAt,
            bookmarkRequest: bookmarkRequest,
            autoplays: autoplays,
            isActive: isActive,
            sharedPlayer: sharedPlayer,
            showsVideo: showsVideo,
            controller: controller,
            controlsInBar: usesNavigationBar
        ) {
            controls
        }
        .overlay(alignment: .top) {
            VStack(spacing: 12) {
                if !usesNavigationBar {
                    AttemptTopBar(
                        // v3: no "Attempt N" — just the climb's name when an old go has one.
                        title: heading ?? "",
                        closeIcon: closeIcon,
                        onClose: leave
                    ) {
                        if actions != nil { moreMenu }
                    }
                }
                // What you meant to do, over the take of you doing it. The pair is the
                // whole point: a clip on its own shows what happened, and only the
                // intention beside it says whether that was the thing you were after.
                if !focus.isEmpty {
                    FocusBanner(text: focus)
                }
            }
        }
        .toolbar {
            if usesNavigationBar {
                // Its own piece of glass, apart from the menu. The feed's menu is laid
                // down first, so the gap goes between it and this.
                ToolbarSpacer(.fixed, placement: .topBarTrailing)
                ToolbarItem(placement: .topBarTrailing) {
                    EffortButton(effort: attempt.effort, style: .bar) { isPickingEffort = true }
                }
            }
        }
        // Always mounted, so the ground and the card can arrive on their own beats.
        .overlay {
            EffortMenu(
                isPresented: isPickingEffort,
                selection: attempt.effort,
                onPick: { effort in
                    attempt.effort = effort
                    isPickingEffort = false
                },
                onDismiss: { isPickingEffort = false }
            )
        }
        .alert("Retake this attempt?", isPresented: $isConfirmingRetake) {
            Button("Cancel", role: .cancel) { }
            Button("Retake", role: .destructive) { actions?.onRetake() }
        } message: {
            // Retaking is not "keep the notes, swap the video": the clips are cut
            // out of this take's frames and mean nothing against another one, so they
            // go with it. Worth saying before the camera opens, not after.
            Text(fresh ? "The video and every clip on it will be deleted."
                       : "The video and every clip on it leave the note, and the camera opens for another.")
        }
        .alert("Delete this attempt?", isPresented: $isConfirmingDelete) {
            Button("Cancel", role: .cancel) { }
            Button("Delete", role: .destructive) { actions?.onDelete() }
        } message: {
            // A fresh take was never anywhere but here, so deleting it is the end of
            // it. A stored one is a row in a note, and that note's undo still applies.
            Text(fresh ? "The video and every clip on it will be deleted."
                       : "The video and every clip on it leave the note.")
        }
    }

    /// The ways to take an attempt back, folded into the corner the way every other
    /// screen's destructive actions are — an ellipsis, and the choices under it. Out
    /// here as a pair of capsules they were the loudest thing on a page whose point is
    /// the video.
    private var moreMenu: some View {
        Menu {
            menuItems
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 17, weight: .bold))
                .frame(width: 48, height: 48)
                .glassEffect(.regular, in: .circle)
                .contentShape(.circle)
        }
        .foregroundStyle(.white)
    }

    @ViewBuilder
    private var menuItems: some View {
        Button("Save to Photos", systemImage: "square.and.arrow.down") {
            guard let url = attempt.videoURL else { return }
            Task { await PhotoLibraryExport.save(videoAt: url) }
        }
        Button("Delete", systemImage: "trash", role: .destructive) {
            isConfirmingDelete = true
        }
    }

    /// Effort at the leading edge. v3 keeps rest on the camera, not here.
    /// In the feed it goes up into the top bar as its own item, and the rail keeps the
    /// bookmark alone.
    @ViewBuilder private var controls: some View {
        if usesNavigationBar {
            EmptyView()
        } else {
            GlassEffectContainer(spacing: 12) {
                HStack(spacing: 12) {
                    EffortButton(effort: attempt.effort) {
                        isPickingEffort = true
                    }

                    Spacer(minLength: 0)
                }
            }
        }
    }

    /// Every way out funnels through here, so a half-written note is never dropped.
    private func leave() {
        controller.commitDraft()
        onDone()
    }
}
