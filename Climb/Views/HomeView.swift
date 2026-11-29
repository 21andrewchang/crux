import PostHog
import SwiftData
import SwiftUI

/// The app's four places, one bar along the bottom of every one of them.
enum AppTab: CaseIterable {
    case sessions, bookmarks, videos, camera

    var title: String {
        switch self {
        case .sessions: "Sessions"
        case .bookmarks: "Bookmarks"
        case .videos: "Library"
        case .camera: "Camera"
        }
    }

    /// The icon while selected: the filled one where there is one. The calendar has
    /// none, so it stays outlined and the white alone says it is the selected tab.
    var selectedSymbol: String {
        switch self {
        case .sessions: symbol
        default: symbol + ".fill"
        }
    }

    /// The icon's point size. The bookmark is a tall glyph that fills its whole box,
    /// so at the others' size it reads a size up; it is drawn a step smaller to match
    /// them by eye.
    var symbolSize: CGFloat {
        switch self {
        case .bookmarks: 20
        default: 23
        }
    }

    var symbol: String {
        switch self {
        case .sessions: "calendar"
        case .bookmarks: "bookmark"
        case .videos: "square.grid.2x2"
        case .camera: "camera"
        }
    }
}

/// What can push the bar out of the way. A full-screen video takes the bar's space as
/// well (`covers`); the camera mid-take only hides it, so the viewfinder does not jump.
@Observable final class TabChrome {
    var covers = 0
    var cameraBusy = false
    /// The options card, up over every tab and the bar.
    var showingOptions = false
}

extension View {
    /// A kept-alive tab: drawn and touchable only while it is the one selected.
    fileprivate func shown(_ visible: Bool) -> some View {
        opacity(visible ? 1 : 0)
            .allowsHitTesting(visible)
            .accessibilityHidden(!visible)
    }

    /// For a screen that wants the whole display: the bar goes while it is up.
    func coversTabBar() -> some View { modifier(CoversTabBar()) }
}

private struct CoversTabBar: ViewModifier {
    @Environment(TabChrome.self) private var chrome: TabChrome?
    /// The bar's slide out, timed to sit inside the push it rides with.
    static let slide = Animation.smooth(duration: 0.35)
    /// Back in quicker: on the way back the bar is what you reach for next.
    static let slideBack = Animation.smooth(duration: 0.18)
    func body(content: Content) -> some View {
        content
            // On UIKit's will-appear / will-disappear rather than SwiftUI's
            // onDisappear, which waits for the pop to finish: the bar should start
            // back the moment the video starts leaving. A back swipe given up on
            // will-appears again, and the bar goes back down.
            .background {
                AppearanceHook(
                    willAppear: {
                        withAnimation(Self.slide) { chrome?.covers += 1 }
                    },
                    willDisappear: {
                        withAnimation(Self.slideBack) {
                            chrome?.covers = max(0, (chrome?.covers ?? 1) - 1)
                        }
                    })
                .frame(width: 0, height: 0)
                .allowsHitTesting(false)
            }
    }
}

/// A zero-sized child controller, there to hear its parent's appearance calls as they
/// begin. Balanced: each will-disappear follows a will-appear it answers.
private struct AppearanceHook: UIViewControllerRepresentable {
    let willAppear: () -> Void
    let willDisappear: () -> Void

    func makeUIViewController(context: Context) -> Controller { Controller() }
    func updateUIViewController(_ controller: Controller, context: Context) {
        controller.willAppear = willAppear
        controller.willDisappear = willDisappear
    }

    final class Controller: UIViewController {
        var willAppear: () -> Void = {}
        var willDisappear: () -> Void = {}
        private var showing = false

        override func viewWillAppear(_ animated: Bool) {
            super.viewWillAppear(animated)
            guard !showing else { return }
            showing = true
            willAppear()
        }

        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            guard showing else { return }
            // A back swipe still under the finger has not decided anything yet: wait
            // for the finger to let go, and act only if it let go to leave. A back
            // button, or a swipe flicked through, goes now.
            if let coordinator = transitionCoordinator, coordinator.isInteractive {
                coordinator.notifyWhenInteractionChanges { [weak self] context in
                    guard let self, !context.isCancelled, self.showing else { return }
                    self.showing = false
                    self.willDisappear()
                }
            } else {
                showing = false
                willDisappear()
            }
        }
    }
}

/// v3's front door: the four tabs, and the day's check-in over them on the first open
/// of a new day.
struct HomeView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \ClimbSession.createdAt, order: .reverse) private var sessions: [ClimbSession]
    @State private var tab: AppTab = .sessions
    @State private var chrome = TabChrome()
    @State private var visited: Set<AppTab> = []
    /// The rest between attempts, held here rather than by the camera: the camera is
    /// torn down on leaving its tab, and a rest has to keep counting through that.
    @State private var rest = RestTimer()
    /// Today's check-in, up the first time the app is opened on a new day.
    @State private var checkingIn = false
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            // Kept alive once visited and only shown or hidden after that, so going
            // back to a tab is instant rather than a rebuild. The camera is the
            // exception: it is built fresh each time and torn down on leaving, so the
            // capture session is never running behind another tab.
            if visited.contains(.sessions) {
                SessionsList(sessions: sessions).shown(tab == .sessions)
            }
            if visited.contains(.bookmarks) {
                NavigationStack { BookmarksView(sessions: sessions, isActive: tab == .bookmarks) }
                    .shown(tab == .bookmarks)
            }
            if visited.contains(.videos) {
                VideosTab(sessions: sessions, isActive: tab == .videos).shown(tab == .videos)
            }
            if tab == .camera {
                CameraTab(sessions: sessions, rest: rest)
            }
        }
        .onChange(of: tab, initial: true) { _, now in visited.insert(now) }
        .environment(chrome)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if chrome.covers == 0 {
                tabBar
                    .opacity(chrome.cameraBusy ? 0 : 1)
                    .allowsHitTesting(!chrome.cameraBusy)
                    .animation(.easeInOut(duration: 0.2), value: chrome.cameraBusy)
                    // Slides down off the screen as a video opens, and back up as it
                    // closes. Past the bar's own height, which stops short of the home
                    // indicator strip and would leave the capsule's top showing.
                    .transition(.offset(y: 140))
            }
        }
        // Over the bar too, as the effort selector is over the camera.
        .overlay {
            OptionsMenu(isPresented: chrome.showingOptions) { chrome.showingOptions = false }
        }
        .fullScreenCover(isPresented: $checkingIn) {
            CheckInFlow(
                answers: [],
                ending: .startingSession,
                onFinish: { answers in
                    recordCheckIn(answers)
                    checkingIn = false
                },
                // The day's check-in is the way in: it cannot be backed out of.
                onSkip: {},
                canSkip: false)
            .interactiveDismissDisabled()
            .background(Color.black.ignoresSafeArea())
        }
        // Right away on launch, and again on coming back to the app on a later day.
        .onAppear(perform: askIfDue)
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { askIfDue() }
        }
        #if DEBUG
        .task {
            if ProcessInfo.processInfo.arguments.contains("-openCamera") { tab = .camera }
            // `-cameraThenVideo`: the camera, then Library a few seconds later — the
            // path that left replays unable to play.
            if ProcessInfo.processInfo.arguments.contains("-cameraThenVideo") {
                tab = .camera
                try? await Task.sleep(for: .seconds(4))
                tab = .videos
            }
            if ProcessInfo.processInfo.arguments.contains("-openVideos") { tab = .videos }
            if ProcessInfo.processInfo.arguments.contains("-openBookmarks") { tab = .bookmarks }
            if ProcessInfo.processInfo.arguments.contains("-seedDemo") {
                DemoSeed.populateIfEmpty(modelContext)
            }
        }
        #endif
    }

    private var tabBar: some View {
        HStack(spacing: 0) {
            ForEach(AppTab.allCases, id: \.self) { item in
                Button { tab = item } label: {
                    Image(systemName: tab == item ? item.selectedSymbol : item.symbol)
                        .font(.system(size: item.symbolSize, weight: .semibold))
                        .foregroundStyle(tab == item ? Color.white : Color.dim)
                        // Swapped outright: no symbol cross-fade, no colour fade.
                        .contentTransition(.identity)
                        .transaction { $0.animation = nil }
                        .frame(width: 60, height: 53)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(item.title)
            }
        }
        .padding(.horizontal, 6)
        // Plain glass: interactive glass bounces the whole bar on every tap.
        .glassEffect(.regular, in: .capsule)
        .padding(.top, 20)
        .padding(.bottom, -8)
        .frame(maxWidth: .infinity)
        // No fade behind the bar, but its strip still takes the touch, so a tap that
        // misses a button lands here and not on whatever is under it.
        .contentShape(.rect)
        .onTapGesture { }
        .sensoryFeedback(.selection, trigger: tab)
    }

    #if DEBUG
    private static var didResetCheckIn = false
    #endif

    private func askIfDue() {
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("-openCamera") || arguments.contains("-openSessionPage")
            || arguments.contains("-openVideos") || arguments.contains("-openBookmarks")
            || arguments.contains("-seedDemo") { return }
        // Once per launch, so finishing the check-in sticks for the rest of the run.
        if arguments.contains("-resetCheckIn"), !Self.didResetCheckIn {
            Self.didResetCheckIn = true
            DailyCheckIn.reset()
        }
        #endif
        guard DailyCheckIn.isDue, !checkingIn else { return }
        // Up at once, not slid up over the app: it is the way in, not a sheet on top.
        var instant = Transaction()
        instant.disablesAnimations = true
        withTransaction(instant) { checkingIn = true }
    }

    /// Files today's answers, and hands them to today's session if there already is one.
    private func recordCheckIn(_ answers: [Int]) {
        DailyCheckIn.record(answers)
        for session in sessions where DailyCheckIn.isToday(session.createdAt)
            && session.readiness == nil {
            session.checkIn = answers
        }
        try? modelContext.save()
    }
}

/// Every session, newest first, under the load dashboard.
struct SessionsList: View {
    @Environment(\.modelContext) private var modelContext
    let sessions: [ClimbSession]
    /// The attempt of today's opened from its grid, in the attempt feed.
    @State private var openTake: Attempt?
    /// The attempt a firm press asked to delete, waiting on the confirmation.
    @State private var pendingDelete: Attempt?
    /// Today's session, opened by tapping its section.
    @State private var openSession: ClimbSession?
    @State private var stopwatch = StopwatchModel()

    /// Today's session when there is one: it comes out of the list into its own
    /// section, with its attempts laid out under it.
    private var today: ClimbSession? {
        sessions.first { Calendar.current.isDateInToday($0.startedAt ?? $0.createdAt) }
    }

    private var todayTakes: [Attempt] {
        today?.liveAttempts.sorted { $0.createdAt < $1.createdAt } ?? []
    }

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 2), count: 3)
    /// DEBUG `-openSessionPage`: pushes the newest checked-in session, for screenshots.
    @State private var debugOpen: ClimbSession?

    var body: some View {
        NavigationStack {
            List {
                // The same title as Videos and Bookmarks, in the same place, but a row
                // of the list: it scrolls away with the sessions rather than staying.
                LibraryTitle(title: "Sessions", count: nil, noun: "Session") {
                    OptionsButton()
                }
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.black)
                    .listRowSeparator(.hidden)
                // The month card, then Today. DEBUG `-todayFirst` swaps them, for
                // comparing the two orders side by side.
                if Self.todayFirst {
                    todaySection
                    monthCard
                } else {
                    monthCard
                    todaySection
                }
                ForEach(sessions.filter { $0 !== today }) { session in
                    NavigationLink(value: session) { SessionRow(session: session) }
                        // The page margin, stated: the card above lines up to it.
                        .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                        .listRowBackground(Color.black)
                        .listRowSeparator(.hidden)
                }
                // The same clearance under the last row as Library and Bookmarks, so
                // the list ends above the tab bar rather than under it.
                Color.clear
                    .frame(height: 58)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.black)
                    .listRowSeparator(.hidden)
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(Color.black)
            // Plain black under the status bar: no scroll-edge softening here.
            .scrollEdgeEffectHidden(true, for: .top)
            .toolbar(.hidden, for: .navigationBar)
            .alert("Delete this attempt?", isPresented: Binding(
                get: { pendingDelete != nil },
                set: { if !$0 { pendingDelete = nil } }
            )) {
                Button("Cancel", role: .cancel) { pendingDelete = nil }
                Button("Delete", role: .destructive) {
                    if let take = pendingDelete { removeToday(take) }
                    pendingDelete = nil
                }
            } message: {
                Text("The video and every clip on it leave the note.")
            }
            .navigationDestination(for: ClimbSession.self) { session in
                SessionTakesView(session: session)
            }
            .navigationDestination(item: $openTake) { take in
                AttemptFeedView(
                    takes: todayTakes,
                    start: take,
                    stopwatch: stopwatch,
                    onRemove: removeToday,
                    onDone: { openTake = nil }
                )
                .toolbarBackground(.hidden, for: .navigationBar)
                .navigationBarTitleDisplayMode(.inline)
            }
            .navigationDestination(item: $openSession) { session in
                SessionTakesView(session: session)
            }
            .navigationDestination(item: $debugOpen) { session in
                SessionTakesView(session: session)
            }
            .overlay {
                if sessions.isEmpty {
                    Text("No sessions yet")
                        .font(.system(size: 15))
                        .foregroundStyle(Color.dim)
                }
            }
        }
        #if DEBUG
        .task {
            if ProcessInfo.processInfo.arguments.contains("-openSessionPage") {
                debugOpen = sessions.first { $0.readiness != nil }
            }
        }
        #endif
    }

    private static var todayFirst: Bool {
        #if DEBUG
        ProcessInfo.processInfo.arguments.contains("-todayFirst")
        #else
        false
        #endif
    }

    @ViewBuilder private var monthCard: some View {
            LoadDashboard(sessions: sessions)
                // Straight on the black page, no card: its edges on the page margin
                // like Today's grid and the rows.
                // Room underneath, so it reads as its own block before Today.
                .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 44, trailing: 16))
                .listRowBackground(Color.black)
                .listRowSeparator(.hidden)
    }

    @ViewBuilder private var todaySection: some View {
            if let today {
                // Today: its name with its tags on the right, and the day's
                // attempts under it, the grid the session page draws. One row,
                // no chevron: a tap anywhere but on a video opens the session.
                let takes = todayTakes
                VStack(alignment: .leading, spacing: 12) {
                    // Built like a session row — the name, its tags under it —
                    // one step bigger.
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Today")
                            .font(.system(size: 22, weight: .semibold))
                            .foregroundStyle(Color.paper)
                        SessionTags(session: today)
                    }
                    // The rows' chevron, centred on the heading block: it fills the
                    // empty corner and says the section opens, as theirs do.
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .overlay(alignment: .trailing) {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(Color(.tertiaryLabel))
                    }
                    if !takes.isEmpty {
                        // Two rows at most, so a long day never buries the list: the latest five,
                        // and a sixth tile saying how many more, which opens the day.
                        let capped = takes.count > 6
                        let shown = capped ? Array(takes.suffix(5)) : takes
                        LazyVGrid(columns: columns, spacing: 2) {
                            ForEach(shown) { take in
                                Button { openTake = take } label: { AttemptTile(take: take) }
                                    .buttonStyle(.plain)
                                    // A firm press (or a long one) offers Delete, as Photos does.
                                    .contextMenu {
                                        Button("Save to Photos", systemImage: "square.and.arrow.down") {
                                            if let url = take.videoURL { Task { await PhotoLibraryExport.save(videoAt: url) } }
                                        }
                                        Button("Delete", systemImage: "trash", role: .destructive) { pendingDelete = take }
                                    }
                            }
                            if capped, let next = takes.dropLast(5).last {
                                Button { openSession = today } label: {
                                    PosterTile(take: next)
                                        .overlay { Color.black.opacity(0.6) }
                                        .overlay {
                                            Text("+\(takes.count - 5)")
                                                .font(.system(size: 26, weight: .semibold).monospacedDigit())
                                                .foregroundStyle(.white)
                                        }
                                        .clipShape(.rect(cornerRadius: 6, style: .continuous))
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("\(takes.count - 5) more attempts")
                            }
                        }
                    }
                }
                .contentShape(.rect)
                .onTapGesture { openSession = today }
                // Room above, so it reads as a section under the page's title
                // rather than a second title.
                .listRowInsets(EdgeInsets(top: 12, leading: 16, bottom: 24, trailing: 16))
                .listRowBackground(Color.black)
                .listRowSeparator(.hidden)
            }
    }

    private func removeToday(_ take: Attempt) {
        take.deletedAt = Date()
        try? modelContext.save()
        if todayTakes.isEmpty { openTake = nil }
    }
}

/// The camera, recording into today's session. A session is a day: the first take of
/// the day starts it, and the day ending is what ends it — there is no End button.
struct CameraTab: View {
    @Environment(\.modelContext) private var modelContext
    let sessions: [ClimbSession]
    let rest: RestTimer

    @State private var session: ClimbSession?
    /// Made on this visit to the tab, so it can go again if nothing was recorded.
    @State private var madeHere = false
    @StateObject private var capture = CaptureController()

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let session {
                SessionCameraView(session: session, capture: capture, rest: rest)
            }
        }
        .onAppear(perform: openToday)
        #if DEBUG
        .onAppear { print("[Camera] tab built \(Date().timeIntervalSince1970)") }
        #endif
        .task {
            await capture.prewarm()
        }
        .onDisappear(perform: dropIfEmpty)
    }

    /// Today's session, carried on if there is one and made if there is not. Any
    /// earlier day still open is closed here: its day is over.
    private func openToday() {
        guard session == nil else { return }
        for old in sessions where !DailyCheckIn.isToday(old.createdAt) && old.endedAt == nil
            && old.startedAt != nil {
            old.end()
        }
        if let today = sessions.first(where: { DailyCheckIn.isToday($0.createdAt) }) {
            today.reopen()
            today.startIfNeeded()
            if today.readiness == nil { today.checkIn = DailyCheckIn.today }
            session = today
        } else {
            let made = ClimbSession()
            made.checkIn = DailyCheckIn.today
            made.startIfNeeded()
            modelContext.insert(made)
            madeHere = true
            session = made
            PostHogSDK.shared.capture("session_created",
                                      properties: ["total_sessions": sessions.count + 1])
        }
        try? modelContext.save()
    }

    /// Left without recording anything: a day with nothing in it is not a session.
    private func dropIfEmpty() {
        guard madeHere, let made = session, made.liveAttempts.isEmpty else { return }
        let context = modelContext
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            context.delete(made)
            try? context.save()
        }
    }

}

/// One session in the list: the first take as a thumbnail, the day, and what was done.
struct SessionRow: View {
    let session: ClimbSession

    private var takes: [Attempt] {
        session.liveAttempts.sorted { $0.createdAt < $1.createdAt }
    }

    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                Color.white.opacity(0.06)
                if let first = takes.first, let image = VideoStore.thumbnail(for: first) {
                    Image(uiImage: image).resizable().scaledToFill()
                }
            }
            .frame(width: 56, height: 56)
            .clipShape(.rect(cornerRadius: 10))

            VStack(alignment: .leading, spacing: 3) {
                Text(session.createdAt.formatted(.dateTime.weekday(.wide).month().day()))
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Color.paper)
                SessionTags(session: session)
            }
        }
        .padding(.vertical, 4)
    }
}

/// A session's tags: the count, the effort with its dot, and the recovery score. On
/// each row of the list, and on Today's header.
struct SessionTags: View {
    let session: ClimbSession

    private var takes: [Attempt] { session.liveAttempts }

    var body: some View {
        // Tags: the count, and the effort with its dot. Lifted off the black by
        // a few percent rather than outlined — the app's one-surface rule.
        HStack(spacing: 6) {
            tag {
                Image(systemName: "square.stack.3d.up.fill")
                    .font(.system(size: 11))
                Text(takes.count == 1 ? "1 attempt" : "\(takes.count) attempts")
            }
            if let effort = averageEffort {
                tag {
                    // The dot at the icons' size.
                    Circle().fill(effort.color).frame(width: 11, height: 11)
                    Text(effort.label)
                }
            }
            // Recovery: the number plain, the colour only on the icon, so the
            // effort dot stays the row's one coloured mark.
            if let score = session.readiness,
               let verdict = CheckIn.verdict(for: session.checkIn) {
                tag {
                    Image(systemName: "bolt.heart.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(Readiness.color(for: score, verdict: verdict))
                    Text("\(score)")
                }
            }
        }
        .font(.system(size: 13, weight: .medium).monospacedDigit())
        .foregroundStyle(Color.paper.opacity(0.8))
    }

    private func tag<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        HStack(spacing: 5) { content() }
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(Color.white.opacity(0.09), in: .capsule)
    }

    /// The rated attempts' effort, averaged and rounded to the nearest of the four
    /// words. Unrated attempts are left out rather than counted as easy.
    private var averageEffort: Effort? {
        let rated = takes.compactMap(\.effort)
        guard !rated.isEmpty else { return nil }
        let mean = Double(rated.map(\.rawValue).reduce(0, +)) / Double(rated.count)
        return Effort(rawValue: Int(mean.rounded()))
    }
}


/// The gear at the top of Sessions: opens the options card over the whole app.
struct OptionsButton: View {
    @Environment(TabChrome.self) private var chrome: TabChrome?

    var body: some View {
        Button { chrome?.showingOptions = true } label: {
            Image(systemName: "gearshape")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 44, height: 44)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .circle)
        .accessibilityLabel("Options")
    }
}

/// The options, as a card over a dimmed app — the effort selector's shape and
/// movement: the ground goes dark on its own beat, the card grows in over it. A few
/// toggles, no page.
struct OptionsMenu: View {
    let isPresented: Bool
    var onDismiss: () -> Void

    @AppStorage(PhotoLibraryExport.saveAllKey) private var saveAll = false

    var body: some View {
        ZStack {
            Color.black.opacity(isPresented ? 0.72 : 0)
                .ignoresSafeArea()
                .contentShape(.rect)
                .onTapGesture(perform: onDismiss)
                .animation(.easeInOut(duration: 0.1), value: isPresented)
            ZStack {
                if isPresented { card }
            }
            .animation(.bouncy(duration: 0.2), value: isPresented)
        }
        .ignoresSafeArea()
        .allowsHitTesting(isPresented)
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            row("Save all videos to camera roll", isOn: $saveAll)
                // Asked for photo access as it is switched on, here, rather than over
                // the camera at the first recording. Refused, it goes back off.
                .onChange(of: saveAll) { _, on in
                    guard on else { return }
                    Task {
                        if !(await PhotoLibraryExport.requestAddAccess()) { saveAll = false }
                    }
                }
        }
        .padding(.top, 18)
        .padding(.bottom, 10)
        .frame(maxWidth: 360)
        .background {
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .fill(Color(white: 0.11))
                .overlay {
                    RoundedRectangle(cornerRadius: 28, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.09), lineWidth: 0.5)
                }
                .shadow(color: .black.opacity(0.5), radius: 30, y: 12)
        }
        .padding(.horizontal, 28)
        .transition(.scale(scale: 0.9).combined(with: .opacity))
    }

    /// The title alone, as on the effort card: a tap outside the card closes it.
    private var header: some View {
        Text("Options")
            .font(.system(size: 18, weight: .bold))
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, 22)
            .padding(.trailing, 18)
            .frame(minHeight: 34)
            .padding(.bottom, 12)
    }

    private func row(_ title: String, isOn: Binding<Bool>) -> some View {
        Toggle(title, isOn: isOn)
            .font(.system(size: 17, weight: .medium))
            .foregroundStyle(.white)
            .tint(.green)
            .padding(.horizontal, 22)
            .padding(.vertical, 12)
    }
}
