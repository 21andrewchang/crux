import PostHog
import SwiftData
import SwiftUI

/// The app's four places, one bar along the bottom of every one of them.
enum AppTab: CaseIterable {
    case sessions, videos, bookmarks, camera

    var title: String {
        switch self {
        case .sessions: "Sessions"
        case .videos: "Videos"
        case .bookmarks: "Bookmarks"
        case .camera: "Camera"
        }
    }

    var symbol: String {
        switch self {
        case .sessions: "rectangle.stack"
        case .videos: "square.grid.2x2"
        case .bookmarks: "bookmark"
        case .camera: "camera"
        }
    }
}

/// What can push the bar out of the way. A full-screen video takes the bar's space as
/// well (`covers`); the camera mid-take only hides it, so the viewfinder does not jump.
@Observable final class TabChrome {
    var covers = 0
    var cameraBusy = false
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
    func body(content: Content) -> some View {
        content
            .onAppear { chrome?.covers += 1 }
            .onDisappear { chrome?.covers = max(0, (chrome?.covers ?? 1) - 1) }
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
            if visited.contains(.videos) {
                NavigationStack { AllVideosView(sessions: sessions) }.shown(tab == .videos)
            }
            if visited.contains(.bookmarks) {
                NavigationStack { BookmarksView(sessions: sessions) }.shown(tab == .bookmarks)
            }
            if tab == .camera {
                CameraTab(sessions: sessions)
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
            }
        }
        .fullScreenCover(isPresented: $checkingIn) {
            CheckInFlow(
                answers: [],
                ending: .startingSession,
                onFinish: { answers in
                    recordCheckIn(answers)
                    checkingIn = false
                },
                // Backed out: nothing is filed, so it asks again on the next open.
                onSkip: { checkingIn = false })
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
            if ProcessInfo.processInfo.arguments.contains("-openVideos") { tab = .videos }
            if ProcessInfo.processInfo.arguments.contains("-openBookmarks") { tab = .bookmarks }
        }
        #endif
    }

    private var tabBar: some View {
        HStack(spacing: 0) {
            ForEach(AppTab.allCases, id: \.self) { item in
                Button { tab = item } label: {
                    Image(systemName: tab == item ? item.symbol + ".fill" : item.symbol)
                        .font(.system(size: 21, weight: .semibold))
                        .foregroundStyle(tab == item ? Color.white : Color.dim)
                        // Swapped outright: no symbol cross-fade, no colour fade.
                        .contentTransition(.identity)
                        .transaction { $0.animation = nil }
                        .frame(width: 56, height: 50)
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
        .padding(.bottom, -2)
        .frame(maxWidth: .infinity)
        // A fade to black behind the bar that also takes the touch, so a tap that
        // misses a button lands here and not on whatever is under it.
        .background {
            LinearGradient(colors: [.black.opacity(0), .black.opacity(0.85), .black],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea(edges: .bottom)
        }
        .contentShape(.rect)
        .onTapGesture { }
        .sensoryFeedback(.selection, trigger: tab)
    }

    private func askIfDue() {
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("-openCamera") || arguments.contains("-openSessionPage")
            || arguments.contains("-openVideos") || arguments.contains("-openBookmarks") { return }
        #endif
        guard DailyCheckIn.isDue, !checkingIn else { return }
        checkingIn = true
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
    let sessions: [ClimbSession]
    /// DEBUG `-openSessionPage`: pushes the newest checked-in session, for screenshots.
    @State private var debugOpen: ClimbSession?

    var body: some View {
        NavigationStack {
            List {
                LoadDashboard(sessions: sessions)
                    // Tight underneath: the sessions follow straight on from it.
                    .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 18, trailing: 16))
                    .listRowBackground(Color.black)
                    .listRowSeparator(.hidden)
                ForEach(sessions) { session in
                    NavigationLink(value: session) { SessionRow(session: session) }
                        .listRowBackground(Color.black)
                        .listRowSeparator(.hidden)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(Color.black)
            // The same title as Videos and Bookmarks, in the same place, but plain
            // black behind it: no scroll-edge softening on this page.
            .safeAreaBar(edge: .top) {
                LibraryTitle(title: "Sessions", count: sessions.count, noun: "Session")
            }
            .scrollEdgeEffectHidden(true, for: .top)
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: ClimbSession.self) { session in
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
}

/// The camera, recording into today's session. A session is a day: the first take of
/// the day starts it, and the day ending is what ends it — there is no End button.
struct CameraTab: View {
    @Environment(\.modelContext) private var modelContext
    let sessions: [ClimbSession]

    @State private var session: ClimbSession?
    /// Made on this visit to the tab, so it can go again if nothing was recorded.
    @State private var madeHere = false
    @StateObject private var capture = CaptureController()
    @State private var plan: LoadEngine.Plan?

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let session {
                SessionCameraView(session: session, capture: capture, plan: plan)
            }
        }
        .onAppear(perform: openToday)
        .task {
            await capture.prewarm()
            guard let session else { return }
            let history = await loadHistory(excluding: session)
            plan = LoadEngine.plan(history: history, today: session.loadRecovery,
                                   now: session.startedAt ?? session.createdAt)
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

    /// Read on a context of its own, off the main thread: it touches every attempt
    /// ever recorded.
    private func loadHistory(excluding session: ClimbSession) async -> [LoadEngine.Session] {
        let container = modelContext.container
        let id = session.persistentModelID
        let start = session.startedAt ?? Date()
        return await Task.detached(priority: .userInitiated) {
            let context = ModelContext(container)
            let all = (try? context.fetch(FetchDescriptor<ClimbSession>())) ?? []
            return all
                .filter { $0.persistentModelID != id && $0.didTrain
                    && ($0.startedAt ?? $0.createdAt) < start }
                .map(\.loadInput)
        }.value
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
                                .foregroundStyle(verdict.band.tint)
                            Text("\(score)")
                        }
                    }
                }
                .font(.system(size: 13, weight: .medium).monospacedDigit())
                .foregroundStyle(Color.paper.opacity(0.8))
            }
        }
        .padding(.vertical, 4)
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
