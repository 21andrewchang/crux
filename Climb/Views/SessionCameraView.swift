import CoreText
import AVFoundation
import AVKit
import PostHog
import SwiftData
import SwiftUI

/// The session is the camera, laid out like the system Camera in video mode: a 9:16
/// window under the status bar, the lens stops and shutter over its foot, and a black
/// strip below with the session's takes at the leading edge.
struct SessionCameraView: View {
    @Environment(\.modelContext) private var modelContext
    let session: ClimbSession
    /// Started by the session flow during the check-in, so it is usually live already.
    @ObservedObject var capture: CaptureController
    /// Owned by Home, so a rest keeps counting while another tab is up.
    let rest: RestTimer
    @Environment(TabChrome.self) private var chrome: TabChrome?
    /// The first-run tutorial: its record step ends with the first take.
    @AppStorage(Tutorial.key) private var tutorialStep = 0

    /// The take waiting on its rating. The menu is up whenever this is set.
    @State private var rating: Attempt?
    @State private var isSaving = false
    @State private var showingTakes = false
    /// When the last take stopped — the rest clock counts up from here.
    @State private var lastStoppedAt: Date?

    private var recording: Bool { capture.status == .recording }

    var body: some View {
        // 9:16, as the takes are recorded, as big as fits above the tab bar.
        viewfinder
            .aspectRatio(9 / 16, contentMode: .fit)
            .clipShape(.rect(cornerRadius: 12))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Color.black.ignoresSafeArea())
        // The tab bar steps aside mid-take and while anything is up over the camera.
        .onChange(of: busy, initial: true) { _, busy in chrome?.cameraBusy = busy }
        .onChange(of: recording) { was, now in
            if was, !now, tutorialStep == 1 { tutorialStep = 2 }
        }
        .overlay {
            EffortMenu(
                isPresented: rating != nil,
                selection: rating?.effort,
                onPick: { rate($0) },
                onDismiss: { rating = nil; autoRest() },
                // One ground for both cards: effort hands straight to rest, and
                // the page stays dark between them.
                holdsGround: rest.screen != .none,
                // In the tutorial the swipe hint's dim lands as the rest card goes;
                // fading this out under it doubled the dark for a beat, a blink.
                // Step 3 too: the step turns over in the same update the card goes.
                fadesOut: !(2...3).contains(tutorialStep)
            )
        }
        .overlay {
            RestMenu(timer: rest, drawsGround: false,
                     closesInstantly: (2...3).contains(tutorialStep))
        }
        // The volume buttons (and Camera Control) take a shot while the camera runs,
        // and stop changing the volume while they do.
        .onCameraCaptureEvent { event in
            if event.phase == .ended { hardwareShutter() }
        }
        // The rest card leaves the feed running behind it, as the effort card does:
        // it is a card over a dimmed camera now, not a screen over a hidden one.
        // The attempts still cover the camera completely, and its feed would be
        // competing with their videos for the same decoders and memory.
        .onChange(of: showingTakes) { _, showing in
            guard capture.status == .ready else { return }
            capture.setRunning(!showing)
        }
        .fullScreenCover(isPresented: $showingTakes) {
            SessionTakesView(session: session) { showingTakes = false }
        }
        .task {
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-openRest") {
                rest.screen = .picking
                return  // no camera, so no permission prompt over the screenshot
            }
            #endif
            capture.onFinish = { url, stoppedAt in
                lastStoppedAt = stoppedAt
                rest.restartIfChosen()
                save(url)
            }
            // Carrying on a session: the rest runs from the end of its last take.
            if lastStoppedAt == nil, let last = lastTake {
                lastStoppedAt = last.createdAt.addingTimeInterval(last.videoDuration)
            }
            await capture.prepare()
        }
        // The screen stays on for as long as the camera is up. This holds in Low Power
        // Mode too, which only shortens auto-lock and does not override it.
        .onAppear {
            UIApplication.shared.isIdleTimerDisabled = true
            #if DEBUG
            print("[Camera] screen appeared \(Date().timeIntervalSince1970)")
            #endif
        }
        .onDisappear {
            chrome?.cameraBusy = false
            // The card goes with the camera; the countdown carries on behind it.
            rest.screen = .none
            UIApplication.shared.isIdleTimerDisabled = false
            capture.teardown()
        }
    }

    // MARK: Viewfinder

    private var viewfinder: some View {
        ZStack {
            Color.black
            switch capture.status {
            case .ready, .recording:
                CameraPreview(capture: capture)
            case .simulated(let reason):
                Text(reason)
                    .font(.system(size: 14))
                    .foregroundStyle(Color.dim)
            case .denied:
                Text("Camera access is off.\nTurn it on in Settings → Crux.")
                    .multilineTextAlignment(.center)
                    .font(.system(size: 15))
                    .foregroundStyle(Color.paper)
            case .configuring:
                EmptyView()
            }

            VStack(spacing: 0) {
                if recording { recordingClock.padding(.top, 16) }
                Spacer()
                controls.padding(.bottom, 14)
            }
        }
    }

    /// The elapsed time, in the red pill Camera uses while it rolls.
    private var recordingClock: some View {
        Text(capture.elapsed.clockString)
            .font(.system(size: 17, weight: .semibold).monospacedDigit())
            .foregroundStyle(.white)
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            .glassEffect(.regular.tint(.red.opacity(0.7)), in: .capsule)
    }

    private var zoomStops: some View {
        HStack(spacing: 2) {
            ForEach(capture.zoomOptions, id: \.self) { stop in
                let selected = stop == capture.zoom
                Button { capture.setZoom(stop) } label: {
                    Text(zoomLabel(stop, selected: selected))
                        .font(.system(size: selected ? 15 : 13, weight: .semibold).monospacedDigit())
                        .foregroundStyle(selected ? Color.yellow : .white)
                        .frame(width: 40, height: 40)
                        .contentShape(.circle)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 4)
        .glassEffect(.regular.interactive(), in: .capsule)
        .sensoryFeedback(.selection, trigger: capture.zoom)
        .animation(.snappy(duration: 0.2), value: capture.zoom)
    }

    private func zoomLabel(_ value: CGFloat, selected: Bool) -> String {
        let whole = value == value.rounded()
        var text = whole ? String(Int(value)) : String(format: "%.1f", value)
        if text.hasPrefix("0") { text.removeFirst() }
        return selected ? text + "×" : text
    }

    private var shutter: some View {
        let inner: CGFloat = recording ? 32 : 64
        return Button(action: pressShutter) {
            ZStack {
                Color.clear
                    .frame(width: 76, height: 76)
                    .glassEffect(.regular.tint(.white.opacity(0.25)), in: .circle)
                if isSaving {
                    ProgressView().tint(.white)
                } else {
                    RoundedRectangle(cornerRadius: recording ? 8 : inner / 2, style: .continuous)
                        .fill(Color(red: 1, green: 0.23, blue: 0.19))
                        .frame(width: inner, height: inner)
                }
            }
            .shadow(color: .black.opacity(0.25), radius: 8, y: 2)
        }
        .buttonStyle(ShutterButtonStyle())
        .disabled(isSaving || capture.status == .configuring || capture.status == .denied)
        .animation(.bouncy(duration: 0.28), value: capture.status)
        // Where it is, for the tutorial's spotlight.
        .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .global) }) { frame in
            chrome?.shutterFrame = frame
        }
        .onDisappear { chrome?.shutterFrame = .zero }
    }

    // MARK: Controls

    private var busy: Bool {
        recording || isSaving || rating != nil || rest.screen != .none
    }

    /// The shutter alone, centred on the viewfinder's foot. The rest timer lives in
    /// the tab bar beside the camera tab, so the viewfinder carries one control.
    private var controls: some View {
        ZStack {
            if rest.isRunning && !recording && !isSaving {
                restBubble.transition(.scale(scale: 0.8).combined(with: .opacity))
            } else {
                shutter.transition(.scale(scale: 0.8).combined(with: .opacity))
            }
        }
        .animation(.bouncy(duration: 0.28), value: rest.isRunning)
    }

    /// The shutter while a rest counts down: a glass bubble with the time left, yellow
    /// once it runs over. Recording is blocked for the rest: tapping it opens the rest
    /// card, where Cancel ends the rest and brings the shutter back.
    private var restBubble: some View {
        Button {
            rest.screen = .running
        } label: {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let left = rest.remaining(at: context.date)
                Text(RestTimer.label(left))
                    .font(.system(size: 28, weight: .semibold).monospacedDigit())
                    .foregroundStyle(left < 0 ? Color.yellow : .white)
                    .contentTransition(.numericText(countsDown: true))
                    .animation(.snappy, value: Int(left))
                    .padding(.horizontal, 26)
                    .frame(minWidth: 76, minHeight: 76)
                    .glassEffect(.regular.interactive(), in: .capsule)
            }
            .shadow(color: .black.opacity(0.25), radius: 8, y: 2)
        }
        .buttonStyle(ShutterButtonStyle())
        .disabled(capture.status == .configuring || capture.status == .denied)
        .accessibilityLabel("Rest running. Show timer")
    }

    private var goCount: Int { session.liveAttempts.count }

    private var lastTake: Attempt? {
        session.liveAttempts.max(by: { $0.createdAt < $1.createdAt })
    }


    /// The rest before this go, written onto the go before it — what the old note did.
    private func logRest() {
        guard let since = lastStoppedAt, let last = lastTake else { return }
        last.restSeconds = max(0, Date().timeIntervalSince(since))
    }

    // MARK: Saving

    /// Saved the moment the file lands; the rating is asked after, over the camera.
    private func save(_ url: URL) {
        let id = UUID()
        Task {
            let result = await VideoStore.ingest(recordingAt: url, attemptID: id)
            await MainActor.run {
                let attempt = Attempt(id: id)
                attempt.videoFilename = result.video
                attempt.thumbnailFilename = result.thumbnail
                attempt.videoDuration = result.duration
                // The card first, the store after: a save redraws every tab behind
                // it, and doing that while the card was springing in is what made it
                // catch. A pick before then stores it on the spot (see `rate`).
                isSaving = false
                rating = attempt
                Task {
                    try? await Task.sleep(for: .milliseconds(450))
                    store(attempt)
                }
                // A copy to the camera roll too, when the options menu says so.
                if UserDefaults.standard.bool(forKey: PhotoLibraryExport.saveAllKey) {
                    let video = VideoStore.directory.appendingPathComponent(result.video)
                    Task { await PhotoLibraryExport.save(videoAt: video) }
                }
                PostHogSDK.shared.capture("attempt_recorded", properties: [
                    "attempt_count": session.attemptList.count + (attempt.modelContext == nil ? 1 : 0),
                    "duration_seconds": Int(result.duration),
                ])
            }
        }
    }

    /// Into the session and the store, once.
    private func store(_ attempt: Attempt) {
        guard attempt.modelContext == nil else { return }
        // Appended only: the inverse sets `attempt.session`.
        session.attemptList.append(attempt)
        modelContext.insert(attempt)
        session.updatedAt = Date()
        try? modelContext.save()
    }

    private func rate(_ effort: Effort?) {
        guard let attempt = rating else { return }
        store(attempt)
        attempt.effortRaw = effort?.rawValue ?? Effort.unrated
        try? modelContext.save()
        rating = nil
        autoRest()
    }

    /// What the shutter does: stop a take that is rolling, start one that isn't.
    private func pressShutter() {
        if recording {
            isSaving = true
            capture.stopRecording()
        } else {
            logRest()
            rest.stopForTake()
            capture.startRecording()
        }
    }

    /// A press of the side buttons — volume up or down, or Camera Control — is the
    /// shutter, as in Camera. The same rules as the on-screen one: nothing while a
    /// card is up or a take is saving, and during a rest it opens the rest instead of
    /// recording, as the bubble does.
    private func hardwareShutter() {
        guard !isSaving, rating == nil, rest.screen == .none,
              capture.status == .ready || capture.status == .recording else { return }
        if rest.isRunning && !recording {
            rest.screen = .running
        } else {
            pressShutter()
        }
    }

    /// The rest once the take is rated, after every recording. With a length set this
    /// session, stopping the take already restarted it and the shutter's bubble shows
    /// it — no card. Without one, the picker asks.
    private func autoRest() {
        guard rest.screen == .none, !rest.isRunning else { return }
        rest.screen = .picking
    }

}

/// Every take in a session, as Photos lays out a library: square tiles, newest last,
/// the length in the corner. Tap one for the attempt page.
struct SessionTakesView: View {
    @Environment(\.modelContext) private var modelContext
    let session: ClimbSession
    /// Set when the grid is its own cover (off the camera); nil when it is pushed.
    var onClose: (() -> Void)? = nil

    @State private var open: Attempt?
    /// The attempt a firm press asked to delete, waiting on the confirmation.
    @State private var pendingDelete: Attempt?
    @State private var isConfirmingDelete = false
    @Environment(\.dismiss) private var dismiss
    @State private var stopwatch = StopwatchModel()

    private var takes: [Attempt] {
        session.liveAttempts.sorted { $0.createdAt < $1.createdAt }
    }

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 2), count: 3)

    var body: some View {
        Group {
            if let onClose {
                NavigationStack {
                    grid.toolbar {
                        ToolbarItem(placement: .topBarLeading) {
                            Button(action: onClose) { Image(systemName: "xmark") }
                        }
                    }
                }
            } else {
                grid
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            Menu {
                                Button(role: .destructive) {
                                    isConfirmingDelete = true
                                } label: {
                                    Label {
                                        Text("Delete Session")
                                    } icon: {
                                        Image(systemName: "trash")
                                            .foregroundStyle(.red)
                                    }
                                }
                                .tint(.red)
                            } label: {
                                Image(systemName: "ellipsis")
                            }
                        }
                    }
                    .alert("Delete this session?", isPresented: $isConfirmingDelete) {
                        Button("Cancel", role: .cancel) {}
                        Button("Delete", role: .destructive, action: deleteSession)
                    } message: {
                        Text("Its videos are removed from Crux. The copies in your camera roll stay.")
                    }
            }
        }
        // A native sheet, as the old note used: swiping down to close comes from the
        // system, and the player already holds it off while scrubbing or typing.
    }

    private var grid: some View {
        ScrollView {
            RecoveryBreakdown(answers: session.checkIn)
            // The section's name, as the recovery score's is: how many there are.
            if !takes.isEmpty {
                Text(takes.count == 1 ? "1 Attempt" : "\(takes.count) Attempts")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Color.dim)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 4)
            }
            LazyVGrid(columns: columns, spacing: 2) {
                ForEach(takes) { take in
                    Button { open = take } label: { tile(take) }
                        .buttonStyle(.plain)
                        // A firm press (or a long one) offers Delete, as Photos does.
                        .contextMenu {
                            Button("Save to Photos", systemImage: "square.and.arrow.down") {
                                if let url = take.videoURL { Task { await PhotoLibraryExport.save(videoAt: url) } }
                            }
                            Button("Delete", systemImage: "trash", role: .destructive) { pendingDelete = take }
                        }
                }
            }
            // In from the edges, level with the recovery score above it.
            .padding(.horizontal, 16)
            // Clear of the tab bar at the bottom, the same as Videos.
            .padding(.bottom, 58)
        }
        .background(Color.black)
        .alert("Delete this attempt?", isPresented: Binding(
            get: { pendingDelete != nil },
            set: { if !$0 { pendingDelete = nil } }
        )) {
            Button("Cancel", role: .cancel) { pendingDelete = nil }
            Button("Delete", role: .destructive) {
                if let take = pendingDelete { remove(take) }
                pendingDelete = nil
            }
        } message: {
            Text("The video and every clip on it leave the note.")
        }
        // Pushed, like a session off the list: the system back swipe takes it away.
        .navigationDestination(item: $open) { take in
            AttemptFeedView(
                takes: takes,
                start: take,
                stopwatch: stopwatch,
                onRemove: remove,
                onDone: { open = nil }
            )
            // The system bar stays — hiding it is what took the back swipe with it —
            // but clear, floating over the video.
            .toolbarBackground(.hidden, for: .navigationBar)
            .navigationBarTitleDisplayMode(.inline)
        }
        .navigationTitle(onClose == nil
                         ? session.createdAt.formatted(.dateTime.weekday(.wide).month().day())
                         : (takes.count == 1 ? "1 Attempt" : "\(takes.count) Attempts"))
        .navigationBarTitleDisplayMode(.inline)
    }

    private func tile(_ take: Attempt) -> some View { AttemptTile(take: take) }

    /// The session, its takes and their files in the app — the same as the old list's
    /// swipe-to-delete. The camera roll keeps its own copy of every take.
    private func deleteSession() {
        // Back out first: a page still drawing a deleted model reads freed storage.
        let session = session, context = modelContext
        dismiss()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            session.attemptList.forEach(VideoStore.delete)
            context.delete(session)
            try? context.save()
        }
    }

    /// Soft delete: the row goes, the file stays until the store sweeps it.
    private func remove(_ take: Attempt) {
        take.deletedAt = Date()
        try? modelContext.save()
        if takes.isEmpty { open = nil }
    }
}

/// The session's attempts as a vertical feed: one full-screen video a page, swiped
/// through up and down. The controls stay put over it and follow whichever attempt is
/// in view — only the videos move.
struct AttemptFeedView: View {
    /// One page: an attempt, and — for a bookmark — the moment it opens on. The same
    /// attempt can be several pages, one per bookmark on it.
    struct Item: Identifiable {
        let take: Attempt
        var startAt: TimeInterval? = nil
        let id: String
        /// Read once when the feed is made, so a page far from view draws its poster
        /// without touching the store.
        var thumbnail: String?
    }

    let items: [Item]
    /// Where each page sits, so finding the one in view is a lookup rather than a
    /// walk down a few hundred pages — once per page, on every scroll.
    private let indexByID: [String: Int]
    private var takes: [Attempt] { items.map(\.take) }
    let stopwatch: StopwatchModel
    var onRemove: (Attempt) -> Void
    var onDone: () -> Void

    @State private var current: String?
    @State private var players = FeedPlayers()
    @State private var isZooming = false
    /// A finger held on a side edge: the video runs at double speed.
    @State private var isFast = false
    @State private var isConfirmingDelete = false
    /// The effort card for the attempt in view, opened from the bar's effort button.
    @State private var isPickingEffort = false
    /// The note the last page's bar was showing, handed to the next page so its bar
    /// starts from that size and changes by the difference.
    @State private var lastNote: (stamp: TimeInterval, words: String)?
    /// Bumped by a double tap on the video; the attempt in view drops a bookmark.
    @State private var bookmarkRequest = 0
    @State private var exportFailed = false
    @State private var exportCount = 0
    @State private var showSaved = false

    init(takes: [Attempt], start: Attempt, stopwatch: StopwatchModel,
         onRemove: @escaping (Attempt) -> Void, onDone: @escaping () -> Void) {
        self.init(items: takes.map {
                      Item(take: $0, id: $0.id.uuidString, thumbnail: $0.thumbnailFilename)
                  },
                  start: start.id.uuidString, stopwatch: stopwatch,
                  onRemove: onRemove, onDone: onDone)
    }

    init(items: [Item], start: String, stopwatch: StopwatchModel,
         onRemove: @escaping (Attempt) -> Void, onDone: @escaping () -> Void) {
        self.items = items
        var indexByID: [String: Int] = [:]
        for (index, item) in items.enumerated() { indexByID[item.id] = index }
        self.indexByID = indexByID
        self.stopwatch = stopwatch
        self.onRemove = onRemove
        self.onDone = onDone
        _current = State(initialValue: start)
    }

    private var currentIndex: Int? {
        current.flatMap { indexByID[$0] }
    }

    var body: some View {
        feed.coversTabBar()
            #if DEBUG
            .onAppear { FeedTrace.mark("feed appeared at \(currentIndex.map(String.init) ?? "nil")") }
            .task {
                // `-stressFeed`: page from here to the top, one video every 250 ms.
                guard StressProbe.on("-stressFeed"), let from = currentIndex else { return }
                StressProbe.mark("feed-start")
                for index in stride(from: from, through: 0, by: -1) {
                    try? await Task.sleep(for: .milliseconds(250))
                    guard !Task.isCancelled else { return }
                    current = items[index].id
                    if index % 25 == 0 { StressProbe.mark("feed-\(index)") }
                }
                try? await Task.sleep(for: .seconds(3))
                StressProbe.mark("feed-done")
            }
            #endif
    }

    private var feed: some View {
        ZStack {
            ScrollViewReader { proxy in
                // Worked out once per pass, not once per page.
                let near = neighbourhood
                ScrollView(.vertical) {
                    LazyVStack(spacing: 0) {
                        ForEach(items) { item in
                            page(item, near: near, proxy: proxy)
                        }
                    }
                    .scrollTargetLayout()
                }
                .scrollTargetBehavior(.paging)
                // A pinch never pages the feed.
                .scrollDisabled(isZooming || isFast)
                .scrollPosition(id: $current)
                .scrollIndicators(.hidden)
                .scrollEdgeEffectHidden(true, for: .all)
                .ignoresSafeArea()
                // If the view is ever resized mid-way, land squarely back on the page.
                .onGeometryChange(for: CGSize.self) { $0.size } action: { _ in
                    guard let current else { return }
                    proxy.scrollTo(current, anchor: .top)
                }
            }

            if let index = currentIndex {
                let item = items[index]
                let take = item.take
                AttemptDetailView(
                    attempt: take,
                    ordinal: index + 1,
                    startAt: item.startAt,
                    bookmarkRequest: bookmarkRequest,
                    autoplays: true,
                    sharedPlayer: players.player(for: item),
                    showsVideo: false,
                    usesNavigationBar: true,
                    carriedNote: lastNote,
                    onShownNote: { lastNote = $0 },
                    stopwatch: stopwatch,
                    actions: AttemptActions(
                        onRetake: { remove(take, at: index) },
                        onDelete: { remove(take, at: index) }
                    ),
                    onDone: onDone
                )
                // A fresh HUD per attempt, so its clock and notes are that attempt's.
                .id(item.id)

                // Two fingers on the video clear everything off it.
                .opacity(isZooming ? 0 : 1)
                .allowsHitTesting(!isZooming)
            }

            // While an edge is held: what the video is doing, just under the bar.
            HStack(spacing: 4) {
                Text("2×")
                Image(systemName: "forward.fill").font(.system(size: 11))
            }
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(Color.paper)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(.ultraThinMaterial, in: .capsule)
            .environment(\.colorScheme, .dark)
            .frame(maxHeight: .infinity, alignment: .top)
            .padding(.top, 8)
            .opacity(isFast ? 1 : 0)
            .animation(.easeOut(duration: 0.12), value: isFast)
            .allowsHitTesting(false)
        }
        .background(Color.black)
        // Faded, not hidden: hiding the bar slides it away and shifts the layout.
        .navigationBarBackButtonHidden(isZooming)
        // Up here rather than on the per-attempt controls, which are rebuilt every
        // page: built once, the button stays put instead of morphing into itself.
        .toolbar {
            if !isZooming {
            // The effort of the attempt in view, then the menu — both the feed's own,
            // so they sit in this order and don't rebuild as the pages go by.
            if let index = currentIndex {
                ToolbarItem(placement: .topBarTrailing) {
                    EffortButton(effort: items[index].take.effort, style: .bar) {
                        NotificationCenter.default.post(name: .closeAttemptNote, object: nil)
                        isPickingEffort = true
                    }
                }
                // Its own piece of glass, apart from the menu.
                ToolbarSpacer(.fixed, placement: .topBarTrailing)
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("Save to Photos", systemImage: "square.and.arrow.down") {
                        guard let index = currentIndex else { return }
                        exportToPhotos(takes[index])
                    }
                    Button("Delete", systemImage: "trash", role: .destructive) {
                        isConfirmingDelete = true
                    }
                } label: {
                    Image(systemName: "ellipsis")
                }
                // Opening the menu closes an open note, in the same tap.
                .simultaneousGesture(TapGesture().onEnded {
                    NotificationCenter.default.post(name: .closeAttemptNote, object: nil)
                })
            }
            }
        }
        // Always mounted, so the ground and the card arrive on their own beats.
        .overlay {
            EffortMenu(
                isPresented: isPickingEffort,
                selection: currentIndex.flatMap { items[$0].take.effort },
                onPick: { effort in
                    if let index = currentIndex { items[index].take.effort = effort }
                    isPickingEffort = false
                },
                onDismiss: { isPickingEffort = false }
            )
        }
        .alert("Delete this attempt?", isPresented: $isConfirmingDelete) {
            Button("Cancel", role: .cancel) { }
            Button("Delete", role: .destructive, action: removeCurrent)
        } message: {
            Text("The video and every clip on it leave the note.")
        }
        .alert("Couldn't save to Photos", isPresented: $exportFailed) {
            Button("OK", role: .cancel) { }
        } message: {
            Text("Crux needs permission to add to Photos. You can allow it in Settings.")
        }
        .sensoryFeedback(.success, trigger: exportCount)
        // A double tap on the video drops a bookmark: felt, as well as seen.
        .sensoryFeedback(.impact(weight: .medium), trigger: bookmarkRequest)
        .overlay(alignment: .top) {
            if showSaved {
                Text("Saved to Photos")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Color.paper)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(.ultraThinMaterial, in: .capsule)
                    .environment(\.colorScheme, .dark)
                    .padding(.top, 8)
                    .transition(.opacity)
                    .allowsHitTesting(false)
            }
        }
        .animation(.easeOut(duration: 0.2), value: showSaved)
        // Only the attempt in view plays.
        .onChange(of: current) { _, now in
            #if DEBUG
            FeedTrace.mark("current -> \(now.flatMap { indexByID[$0] }.map(String.init) ?? "nil")")
            #endif
            players.pauseAll(except: now)
            players.release(except: neighbourhood)
        }
        .onDisappear { players.release(except: []) }
    }

    /// One video. Sized off the scroll view itself, not the safe area: the keyboard and
    /// the sheet's own drag both move the insets, and a page sized off them stops
    /// matching the paging.
    @ViewBuilder
    private func page(_ item: Item, near: Set<String>, proxy: ScrollViewProxy) -> some View {
        // Only the page in view and its neighbours get a player. Opened on the last of
        // a few hundred videos, the lazy stack lays out every page above it on the way
        // down, and a player made for each one was a few hundred players at once —
        // enough to stall the media server and leave the screen black.
        //
        // And the rest are cheap: a poster fetched off the main thread, not read and
        // decoded in place. Opened on the 500th video, the stack lays out the pages
        // above it, and a disk read for each of those held the feed shut for seconds.
        if near.contains(item.id) {
            livePage(item, proxy: proxy)
        } else {
            FeedPoster(thumbnail: item.thumbnail)
                .containerRelativeFrame([.horizontal, .vertical])
                .clipped()
        }
    }

    private func livePage(_ item: Item, proxy: ScrollViewProxy) -> some View {
        let player: AVPlayer = players.player(for: item)
        let lifted: Bool = isZooming && item.id == current
        return FeedPage(player: player, isZooming: $isZooming, isFast: $isFast,
                        onDoubleTap: { if item.id == current { bookmarkRequest += 1 } },
                        onSettled: {
                            // Land squarely on the page, in case the scroll had
                            // started to move before the second finger landed.
                            proxy.scrollTo(item.id, anchor: .top)
                        })
            .containerRelativeFrame([.horizontal, .vertical])
            // A zoomed page draws over its neighbours.
            .zIndex(lifted ? 1 : 0)
    }

    /// The page in view and the one either side, which are the only ones kept loaded.
    private var neighbourhood: Set<String> {
        guard let index = currentIndex else { return [] }
        return Set(items[max(0, index - 1)...min(items.count - 1, index + 1)].map(\.id))
    }

    /// Copies the attempt's video into the camera roll, on request — the only way a
    /// video gets there now.
    private func exportToPhotos(_ take: Attempt) {
        guard let url = take.videoURL else { exportFailed = true; return }
        Task {
            let ok = await PhotoLibraryExport.save(videoAt: url)
            await MainActor.run {
                guard ok else { exportFailed = true; return }
                exportCount += 1
                showSaved = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { showSaved = false }
            }
        }
    }

    private func removeCurrent() {
        guard let index = currentIndex else { return }
        remove(takes[index], at: index)
    }

    /// Takes the attempt out and lands on the one that slides into its place.
    private func remove(_ take: Attempt, at index: Int) {
        let rest = items.filter { $0.take != take }
        if !rest.isEmpty {
            current = rest[min(index, rest.count - 1)].id
        }
        onRemove(take)
    }
}

/// A page away from view: its poster, filled to the page, loaded off the main thread.
private struct FeedPoster: View {
    let thumbnail: String?
    @State private var image: UIImage?

    init(thumbnail: String?) {
        self.thumbnail = thumbnail
        _image = State(initialValue: VideoStore.cachedThumbnail(named: thumbnail))
    }

    var body: some View {
        Color.black
            .overlay {
                if let image { Image(uiImage: image).resizable().scaledToFill() }
            }
            .task(id: thumbnail) {
                guard image == nil else { return }
                image = await VideoStore.loadThumbnail(named: thumbnail)
            }
    }
}

/// One video in the feed. Two fingers down lifts it out — the controls go, the feed
/// stops scrolling, and the video becomes a rounded card that follows the fingers,
/// scaling and panning with them. Letting go springs it back.
private struct FeedPage: View {
    let player: AVPlayer
    @Binding var isZooming: Bool
    @Binding var isFast: Bool
    var onDoubleTap: () -> Void = {}
    var onSettled: () -> Void

    /// Whether it was playing before the hold, so letting go puts it back as it was.
    @State private var wasPlaying = false

    @State private var scale: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var anchor: UnitPoint = .center

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            // The frame never changes size — resizing it re-crops the video, which is
            // the jump in and out. Only the corners round off.
            PlayerSurface(player: player)
                .frame(width: size.width, height: size.height)
                .clipShape(.rect(cornerRadius: isZooming ? 22 : 0))
                .scaleEffect(scale, anchor: anchor)
                .offset(offset)
                .frame(width: size.width, height: size.height)
                .overlay {
                    TwoFingerTracker(
                        onBegin: { centroid in
                            anchor = UnitPoint(x: centroid.x / size.width,
                                               y: centroid.y / size.height)
                            withAnimation(.snappy(duration: 0.2)) { isZooming = true }
                        },
                        onChange: { pinch, pan in
                            scale = max(0.85, pinch)
                            offset = pan
                        },
                        onEnd: {
                            withAnimation(.spring(response: 0.38, dampingFraction: 0.82)) {
                                scale = 1
                                offset = .zero
                            } completion: {
                                withAnimation(.snappy(duration: 0.2)) { isZooming = false }
                                onSettled()
                            }
                        },
                        onHoldBegin: {
                            wasPlaying = player.rate != 0
                            player.rate = 2
                            isFast = true
                        },
                        onHoldEnd: {
                            player.rate = wasPlaying ? 1 : 0
                            isFast = false
                        },
                        onDoubleTap: onDoubleTap
                    )
                }
        }
    }
}

/// Watches for two fingers at once, from the moment the second one lands — no
/// threshold to cross first, so the feed never gets a head start on the pinch. One
/// finger alone is ignored and goes on to the scroll view as usual.
private struct TwoFingerTracker: UIViewRepresentable {
    var onBegin: (CGPoint) -> Void
    var onChange: (CGFloat, CGSize) -> Void
    var onEnd: () -> Void
    var onHoldBegin: () -> Void
    var onHoldEnd: () -> Void
    var onDoubleTap: () -> Void = {}

    func makeUIView(context: Context) -> TrackerView {
        let view = TrackerView()
        update(view)
        return view
    }

    func updateUIView(_ view: TrackerView, context: Context) { update(view) }

    private func update(_ view: TrackerView) {
        view.handlers = (onBegin, onChange, onEnd)
        view.holdHandlers = (onHoldBegin, onHoldEnd)
        view.doubleTapHandler = onDoubleTap
    }

    final class TrackerView: UIView, UIGestureRecognizerDelegate {
        var handlers: ((CGPoint) -> Void, (CGFloat, CGSize) -> Void, () -> Void)?
        var holdHandlers: (() -> Void, () -> Void)?
        var doubleTapHandler: (() -> Void)?

        /// Two quick taps anywhere on the video drop a bookmark there.
        private lazy var doubleTap: UITapGestureRecognizer = {
            let tap = UITapGestureRecognizer(target: self, action: #selector(doubleTapped))
            tap.numberOfTapsRequired = 2
            tap.cancelsTouchesInView = false
            tap.delaysTouchesEnded = false
            tap.delegate = self
            return tap
        }()

        @objc private func doubleTapped() { doubleTapHandler?() }

        // MARK: Hold an edge for double speed

        /// How much of each side counts as the edge.
        private static let edgeShare: CGFloat = 0.25

        /// A gesture recognizer rather than raw touches: iOS holds back touches near
        /// the screen's very edge from views while it checks for its own edge swipes,
        /// but recognizers still see them at once.
        private lazy var hold: UILongPressGestureRecognizer = {
            let press = UILongPressGestureRecognizer(target: self, action: #selector(held(_:)))
            // Long enough that a still finger is a hold, not the start of a scroll.
            press.minimumPressDuration = 0.25
            press.allowableMovement = 10
            press.cancelsTouchesInView = false
            press.delaysTouchesBegan = false
            press.delegate = self
            return press
        }()
        private var isHolding = false
        private let haptic = UIImpactFeedbackGenerator(style: .heavy)

        @objc private func held(_ press: UILongPressGestureRecognizer) {
            switch press.state {
            case .began:
                isHolding = true
                haptic.impactOccurred(intensity: 1)
                holdHandlers?.0()
            case .ended, .cancelled, .failed:
                endHold()
            default:
                break
            }
        }

        private func endHold() {
            guard isHolding else { return }
            isHolding = false
            holdHandlers?.1()
        }

        /// Only a finger that lands on a side edge, and never while pinching.
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldReceive touch: UITouch) -> Bool {
            guard !active else { return false }
            if gestureRecognizer === doubleTap { return true }
            let x = touch.location(in: self).x
            let edge = bounds.width * Self.edgeShare
            guard x < edge || x > bounds.width - edge else { return false }
            haptic.prepare()
            return true
        }

        /// Alongside the feed's scroll and the back swipe, so neither blocks the other.
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            true
        }

        private var down: [UITouch] = []
        private var active = false
        private var startDistance: CGFloat = 1
        private var startCentroid: CGPoint = .zero

        override init(frame: CGRect) {
            super.init(frame: frame)
            isMultipleTouchEnabled = true
            backgroundColor = .clear
            addGestureRecognizer(hold)
            addGestureRecognizer(doubleTap)
        }

        required init?(coder: NSCoder) { fatalError() }

        /// A scroll view holds touches back from its content for a beat while it decides
        /// whether they are a scroll — which is the pause before a pinch starts. The
        /// feed's scroll view hands them over at once instead.
        override func didMoveToWindow() {
            super.didMoveToWindow()
            var view = superview
            while let current = view {
                if let scroll = current as? UIScrollView {
                    scroll.delaysContentTouches = false
                    break
                }
                view = current.superview
            }
        }

        private var scale: CGFloat = 1
        private var pan: CGSize = .zero

        /// The centre of the fingers down, and how far apart the first two are — nil
        /// for the spread when only one is left.
        private func measure() -> (CGPoint, CGFloat?)? {
            guard let first = down.first?.location(in: self) else { return nil }
            guard down.count >= 2 else { return (first, nil) }
            let second = down[1].location(in: self)
            return (CGPoint(x: (first.x + second.x) / 2, y: (first.y + second.y) / 2),
                    max(1, hypot(first.x - second.x, first.y - second.y)))
        }

        /// Takes the current zoom and pan as the new starting point whenever a finger
        /// comes or goes, so nothing jumps when the hand changes.
        private func rebase() {
            guard let (centroid, distance) = measure() else { return }
            startCentroid = CGPoint(x: centroid.x - pan.width, y: centroid.y - pan.height)
            if let distance { startDistance = distance / scale }
        }

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
            down.append(contentsOf: touches)
            // A second finger is a pinch, never a hold.
            if down.count >= 2 {
                hold.isEnabled = false
                hold.isEnabled = true
                endHold()
            }
            if active {
                rebase()
            } else if down.count >= 2 {
                active = true
                scale = 1
                pan = .zero
                rebase()
                handlers?.0(startCentroid)
            }
        }

        override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
            guard active, let (centroid, distance) = measure() else { return }
            // One finger left holds the zoom and just moves it.
            if let distance { scale = distance / startDistance }
            pan = CGSize(width: centroid.x - startCentroid.x, height: centroid.y - startCentroid.y)
            handlers?.1(scale, pan)
        }

        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) { lift(touches) }
        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) { lift(touches) }

        private func lift(_ touches: Set<UITouch>) {
            down.removeAll { touches.contains($0) }
            guard active else { return }
            if down.isEmpty {
                active = false
                handlers?.2()
            } else {
                rebase()
            }
        }
    }
}

/// One player per attempt in the feed, made as its page first comes into view.
///
/// Only the page in view and its neighbours keep a loaded player. Each loaded item
/// holds a hardware video decoder and its buffers, and iOS has only a handful: once
/// a long session's worth had been swiped through, the next video simply never
/// loaded. A released page remembers where it was, so scrolling back still lands
/// there.
final class FeedPlayers {
    private var players: [String: AVPlayer] = [:]
    private var positions: [String: CMTime] = [:]

    func player(for item: AttemptFeedView.Item) -> AVPlayer {
        let id = item.id
        if let player = players[id] { return player }
        let player = AVPlayer()
        player.isMuted = true
        if let url = item.take.videoURL { player.replaceCurrentItem(with: AVPlayerItem(url: url)) }
        if let time = positions.removeValue(forKey: id) ?? item.startAt.map({ CMTime(seconds: $0, preferredTimescale: 600) }) {
            player.seek(to: time, toleranceBefore: .zero, toleranceAfter: .zero)
        }
        players[id] = player
        return player
    }

    /// Lets go of every player outside `keep`, freeing its decoder.
    func release(except keep: Set<String>) {
        for (id, player) in players where !keep.contains(id) {
            player.pause()
            positions[id] = player.currentTime()
            player.replaceCurrentItem(with: nil)
            players[id] = nil
        }
    }

    func pauseAll(except id: String?) {
        for (key, player) in players where key != id { player.pause() }
    }
}

extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}

/// One attempt in a session's grid: the poster, its effort as a tag and its length,
/// slightly rounded. Shared by the session page and Today on Sessions.
struct AttemptTile: View {
    let take: Attempt

    var body: some View {
        PosterTile(take: take)
            .overlay(alignment: .bottomTrailing) {
                Text(take.videoDuration.clockString)
                    .font(.system(size: 13, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.6), radius: 2)
                    .padding(6)
            }
            .overlay(alignment: .bottomLeading) {
                // The effort as a tag, as on the session list — dot and word.
                if let effort = take.effort {
                    HStack(spacing: 4) {
                        Circle().fill(effort.color).frame(width: 6, height: 6)
                        Text(effort.label)
                    }
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(Color.black.opacity(0.5), in: .capsule)
                    .padding(5)
                }
            }
            // Slightly rounded, as the grid sits in from the page edges.
            .clipShape(.rect(cornerRadius: 6, style: .continuous))
            .contentShape(.rect)
    }
}

#if DEBUG
/// DEBUG: timestamps for the feed opening, read off the console.
enum FeedTrace {
    nonisolated(unsafe) static var start: Date?
    static func mark(_ what: String) {
        let now = Date()
        if start == nil || what == "open tapped" { start = now }
        print(String(format: "[Feed] +%.0fms %@", now.timeIntervalSince(start!) * 1000, what))
    }
}
#endif


/// The check-in over a session: the score big on the left, the five answers it was
/// made of in three columns on the right. On the session page, and on Today. Left out
/// when the check-in was skipped.
struct RecoveryBreakdown: View {
    /// The check-in's answers: a session's, or today's before there is a session.
    let answers: [Int]
    /// The page margin it sits in; nothing where its row already has one.
    var inset: CGFloat = 16
    /// The "Recovery Score" label over it; left off on Today, whose heading says enough.
    var showsTitle = true
    /// Whether the digits are sized off the answers' measured height. Off inside a
    /// list: there the measuring feeds back into the row's own height (the digits'
    /// width moves the answers, which moves the height, which moves the digits) and
    /// the list crashes in a layout loop. Off, the two rows' usual height stands in.
    var measures = true
    /// The answers' height, measured, so the score's digits can stand exactly as tall.
    @State private var breakdownHeight: CGFloat = 76

    /// The check-in over the attempts: the score big on the left, the five answers it
    /// was made of on the right. Left out when the check-in was skipped.
    var body: some View {
        if let real = CheckIn.readiness(answers), let verdict = CheckIn.verdict(for: answers) {
            let score = Self.forcedScore ?? real
            // Sized so the digits stand exactly as tall as the two rows of answers:
            // the rows are measured, and the point size is whatever puts the cap
            // height there.
            let capRatio = UIFont.systemFont(ofSize: 100, weight: .heavy).capHeight / 100
            // A little under the rows' full height, so the number doesn't crowd them.
            let size = max(40, breakdownHeight / capRatio * 0.85)
            let digits = UIFont.systemFont(ofSize: size, weight: .heavy)
            // The empty band a line keeps above its digits, trimmed off so the title
            // sits as close to them as November does to its calendar.
            let headroom = digits.ascender - digits.capHeight
            // The digits' box carries empty headroom above them; the gap under the title
            // is measured to the ink, not to the box.
            VStack(alignment: .leading, spacing: 12 - headroom) {
            // The section's name, in the dashboard month's size and step.
            if showsTitle {
                Text("Recovery Score")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Color.dim)
            }
            HStack(alignment: .center, spacing: 20) {
                Text("\(score)")
                    .font(.system(size: size, weight: .heavy))
                    .tracking(-2)
                    .foregroundStyle(Readiness.color(for: score, verdict: verdict))
                    // A 100 has to fit beside the breakdown too: it gives up height
                    // before the answers give up their words.
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    // Centred on the digits' own ink — halfway up the capitals — not on
                    // the line box, whose headroom would sit them low. Scaled with the
                    // text if a 100 has had to shrink.
                    .alignmentGuide(VerticalAlignment.center) { d in
                        let scale = d.height / digits.lineHeight
                        return d[.firstTextBaseline] - digits.capHeight * scale / 2
                    }
                    // The digit's own side bearing, so its ink starts on the margin.
                    .padding(.leading, -Self.leftBearing(of: "\(score)", in: digits))
                // The answers in three columns beside the number.
                let shown = CheckIn.fields.indices.filter {
                    CheckIn.fields[$0].options.indices.contains(answers[$0])
                }
                let perColumn = max(1, (shown.count + 2) / 3)
                HStack(alignment: .top, spacing: 6) {
                    ForEach(0..<3, id: \.self) { column in
                        answerColumn(Array(shown.dropFirst(column * perColumn).prefix(perColumn)),
                                     answers: answers)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { height in
                    if measures { breakdownHeight = height }
                }
            }
            // Centred across the page, so a wide 100 and a narrow 72 both sit balanced.
            .frame(maxWidth: .infinity, alignment: .center)
            }
            .padding(.horizontal, inset)
            .padding(.top, inset > 0 ? 8 : 0)
            .padding(.bottom, inset > 0 ? 16 : 0)
        }
    }

    /// DEBUG `-score <n>`: forces the number, to check the widest one fits.
    static var forcedScore: Int? {
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        if let i = arguments.firstIndex(of: "-score") { return Int(arguments[safe: i + 1] ?? "") }
        #endif
        return nil
    }

    /// How far the first glyph's ink sits in from where the text starts.
    static func leftBearing(of text: String, in font: UIFont) -> CGFloat {
        guard let first = text.unicodeScalars.first else { return 0 }
        var character = UniChar(first.value)
        var glyph: CGGlyph = 0
        guard CTFontGetGlyphsForCharacters(font, &character, &glyph, 1) else { return 0 }
        var rect = CGRect.zero
        CTFontGetBoundingRectsForGlyphs(font, .horizontal, &glyph, &rect, 1)
        return max(0, rect.minX)
    }

    private func answerColumn(_ indices: [Int], answers: [Int]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(indices, id: \.self) { index in
                let field = CheckIn.fields[index]
                // The dashboard summary's pattern: mark and value, the name under.
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        Image(systemName: field.icon)
                            .font(.system(size: 12))
                            .foregroundStyle(Color.dim)
                        // "Mid" here: five "Medium"s beside a 100 don't fit.
                        Text(field.options[answers[index]] == "Medium" ? "Mid" : field.options[answers[index]])
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(Color.paper)
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    Text(field.title)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Color.dim)
                        .lineLimit(1)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

}
