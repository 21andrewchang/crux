import PostHog
import SwiftData
import SwiftUI

/// v3's front door: one button. Everything else gets built back on top of this.
struct HomeView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \ClimbSession.createdAt, order: .reverse) private var sessions: [ClimbSession]

    /// The session the cover is running, nil when it is down.
    @State private var active: ClimbSession?
    /// DEBUG `-openSessionPage`: pushes the newest checked-in session, for screenshots.
    @State private var debugOpen: ClimbSession?
    @State private var showingBookmarks = false
    @State private var showingVideos = false
    /// Today's check-in, up the first time the app is opened on a new day.
    @State private var checkingIn = false
    @Environment(\.scenePhase) private var scenePhase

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
            .navigationTitle("Sessions")
            .navigationDestination(for: ClimbSession.self) { session in
                SessionTakesView(session: session)
            }
            .navigationDestination(item: $debugOpen) { session in
                SessionTakesView(session: session)
            }
            .navigationDestination(isPresented: $showingBookmarks) {
                BookmarksView(sessions: sessions)
            }
            .navigationDestination(isPresented: $showingVideos) {
                AllVideosView(sessions: sessions)
            }
            .overlay {
                if sessions.isEmpty {
                    Text("No sessions yet")
                        .font(.system(size: 15))
                        .foregroundStyle(Color.dim)
                }
            }
            .safeAreaInset(edge: .bottom) {
                // One bar, three doors: every video, what you marked, a new session.
                HStack(spacing: 0) {
                    barButton("square.grid.2x2", label: "Videos") { showingVideos = true }
                    barButton("bookmark", label: "Bookmarks") { showingBookmarks = true }
                    barButton("camera", label: "New session", action: start)
                }
                .padding(.horizontal, 8)
                .frame(height: 54)
                .glassEffect(.regular.interactive(), in: .capsule)
                .padding(.top, 28)
                .padding(.bottom, 8)
                .frame(maxWidth: .infinity)
                // A fade to black behind the button that also takes the touch, so a
                // tap that misses the button lands here and not on the session under it.
                .background {
                    LinearGradient(colors: [.black.opacity(0), .black.opacity(0.85), .black],
                                   startPoint: .top, endPoint: .bottom)
                        .ignoresSafeArea(edges: .bottom)
                }
                .contentShape(.rect)
                .onTapGesture { }
            }
        }
        .fullScreenCover(item: $active) { session in
            SessionFlowView(session: session) { active = nil }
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
        // `-openCamera`: straight into a session's camera, for simulator screenshots.
        .task {
            let arguments = ProcessInfo.processInfo.arguments
            if arguments.contains("-openSessionPage") {
                debugOpen = sessions.first { $0.readiness != nil }
                return
            }
            guard arguments.contains("-openCamera") else { return }
            start()
        }
        #endif
    }

    /// One icon in the bar. The camera is always a new session — picking an old one
    /// back up is done from that session.
    private func barButton(_ symbol: String, label: String,
                           action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 64, height: 54)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private func askIfDue() {
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("-openCamera") || arguments.contains("-openSessionPage") { return }
        #endif
        guard DailyCheckIn.isDue, active == nil, !checkingIn else { return }
        checkingIn = true
    }

    /// Files today's answers, and hands them to any session already started today
    /// that went in without them.
    private func recordCheckIn(_ answers: [Int]) {
        DailyCheckIn.record(answers)
        for session in sessions where DailyCheckIn.isToday(session.createdAt)
            && session.readiness == nil {
            session.checkIn = answers
        }
        try? modelContext.save()
    }

    private func start() {
        let session = ClimbSession()
        // Today's check-in rides along, so the session reads the same as it always has.
        session.checkIn = DailyCheckIn.today
        session.startIfNeeded()
        modelContext.insert(session)
        try? modelContext.save()
        PostHogSDK.shared.capture("session_created", properties: ["total_sessions": sessions.count + 1])
        active = session
    }
}

/// The camera, straight away. The check-in is asked once a day from Home, not here.
struct SessionFlowView: View {
    @Environment(\.modelContext) private var modelContext
    let session: ClimbSession
    var onClose: () -> Void

    @StateObject private var capture = CaptureController()
    @State private var history: [LoadEngine.Session] = []
    @State private var plan: LoadEngine.Plan?

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            SessionCameraView(session: session, capture: capture, plan: plan, onEnd: close)
        }
        .task {
            await capture.prewarm()
            history = await loadHistory()
            plan = makePlan()
        }
    }

    /// Camera opened and closed without recording: nothing worth keeping on the list.
    private func close() {
        let session = session, context = modelContext
        let empty = session.liveAttempts.isEmpty
        onClose()
        guard empty else { return }
        // Deleted once the cover is gone, so nothing is still drawing it.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            context.delete(session)
            try? context.save()
        }
    }

    /// Read on a context of its own, off the main thread: it touches every attempt
    /// ever recorded, and on the main thread that was a hitch in the check-in.
    private func loadHistory() async -> [LoadEngine.Session] {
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

    /// Pure arithmetic over the history already gathered, so it is quick on Continue.
    private func makePlan() -> LoadEngine.Plan {
        LoadEngine.plan(history: history, today: session.loadRecovery,
                        now: session.startedAt ?? session.createdAt)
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
