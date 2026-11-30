import SwiftData
import SwiftUI

/// The app's four places, one bar along the bottom of every one of them.
enum AppTab: CaseIterable {
    // The bar's order, left to right, and the pager's.
    case sessions, camera, videos

    var title: String {
        switch self {
        case .sessions: "Sessions"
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

    /// The icon's point size.
    var symbolSize: CGFloat { 23 }

    var symbol: String {
        switch self {
        case .sessions: "calendar"
        case .videos: "square.grid.2x2"
        case .camera: "camera"
        }
    }
}

/// The tab the bar shows as selected. Its own observed object, read by the bar alone:
/// it moves the moment a swipe is decided, with the click, and redraws only the bar,
/// while the app's own tab waits for the page to come to rest.
@Observable final class TabHighlight {
    var tab: AppTab = .sessions
}

/// The bar of four tab icons.
private struct TabBarView: View {
    let highlight: TabHighlight
    let select: (AppTab) -> Void

    var body: some View {
        HStack(spacing: 0) {
            ForEach(AppTab.allCases, id: \.self) { item in
                let on = highlight.tab == item
                Button { select(item) } label: {
                    Image(systemName: on ? item.selectedSymbol : item.symbol)
                        .font(.system(size: item.symbolSize, weight: .semibold))
                        .foregroundStyle(on ? Color.white : Color.dim)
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
    }
}

/// A plain box, not observed: the pager writes into it on every page it passes.
/// It also gives the tab change its click, Instagram's way: a flick clicks the moment
/// the finger lets go, since the page is already decided; a slow drag clicks only as
/// the page snaps in.
final class PagerLanding {
    var landing: AppTab?
    /// A finger has been on the pager since it last came to rest.
    var dragged = false
    /// The page the last click was for: the tab at rest, or where the last release
    /// sent the pager. A release clicks only when it sends the pager somewhere new, so
    /// three quick flicks click three times, before the first has even landed.
    var decided: AppTab?
    private let feedback = UISelectionFeedbackGenerator()
    /// What the bar shows: moved with each click.
    let highlight = TabHighlight()

    func click() { feedback.selectionChanged() }

    /// The pager's offset, last seen.
    var offset: CGFloat { lastX }

    private var lastX: CGFloat = 0
    private var lastTime: TimeInterval = 0
    /// Points a second, from the last two offsets.
    private var speed: CGFloat = 0

    func track(_ x: CGFloat) {
        let now = ProcessInfo.processInfo.systemUptime
        let dt = now - lastTime
        if dt > 0, dt < 0.1 { speed = (x - lastX) / dt } else { speed = 0 }
        lastX = x
        lastTime = now
    }

    /// The finger has let go: work out the page the pager will settle on, as paging
    /// does (a flick goes on in its direction, anything slower to the nearest page),
    /// and click now if that is a different page.
    func released(pageWidth: CGFloat, from current: AppTab, order all: [AppTab]) {
        guard pageWidth > 0 else { return }
        let at = lastX / pageWidth
        var index = Int(at.rounded())
        if abs(speed) > 300 { index = Int(speed > 0 ? at.rounded(.up) : at.rounded(.down)) }
        index = min(max(index, 0), all.count - 1)
        let target = all[index]
        if target != (decided ?? current) {
            click()
            decided = target
            highlight.tab = target
        }
    }

    /// At rest on `tab`. Clicks only if the release guessed wrong, which should be rare.
    func settled(on tab: AppTab) {
        if tab != decided { click() }
        decided = tab
        if highlight.tab != tab { highlight.tab = tab }
    }
}

/// What can push the bar out of the way. A full-screen video takes the bar's space as
/// well (`covers`); the camera mid-take only hides it, so the viewfinder does not jump.
@Observable final class TabChrome {
    var covers = 0
    var cameraBusy = false
    /// The options card, up over every tab and the bar.
    var showingOptions = false
    /// Where the camera's shutter is on screen, for the tutorial's spotlight on it;
    /// zero while the camera isn't up.
    var shutterFrame: CGRect = .zero
    /// What a tutorial step is about, left undimmed: the video to tap, the note being
    /// written. Zero when nothing is.
    var spotlight: CGRect = .zero
    /// The tutorial's dim split at `Tutorial.bandTop`, the player drawing the part
    /// below (see AttemptPlayerView).
    var tutorialBand = false
    /// The paywall up for a look, from the options card.
    var showingPaywall = false
    /// The tutorial's note step: words are in the note, so the next thing is saving
    /// it, with the checkmark, which sits here.
    var noteTyped = false
    /// Today's recovery was tapped: the check-in again, over everything.
    var retakingCheckIn = false
    /// Today's check-in answers, kept here so Today redraws the moment they are filed,
    /// session or no session yet.
    var todayAnswers: [Int] = DailyCheckIn.today
    /// Tabs with a page pushed over their first screen. Swiping between tabs works
    /// only from a tab's first screen, so it never fights a back swipe or a page's own
    /// horizontal drags.
    var offRoot: Set<AppTab> = []
}

extension View {
    /// For a screen that wants the whole display: the bar goes while it is up.
    func coversTabBar() -> some View { modifier(CoversTabBar()) }

    /// Marks a tab's first screen, so the tabs know when a page is pushed over it.
    func tabRoot(_ tab: AppTab) -> some View { modifier(TabRoot(tab: tab)) }
}

private struct TabRoot: ViewModifier {
    @Environment(TabChrome.self) private var chrome: TabChrome?
    let tab: AppTab
    func body(content: Content) -> some View {
        content.background {
            AppearanceHook(
                willAppear: { chrome?.offRoot.remove(tab) },
                willDisappear: { chrome?.offRoot.insert(tab) })
            .frame(width: 0, height: 0)
            .allowsHitTesting(false)
        }
    }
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
    @Query(sort: \ClimbSession.createdAt, order: .reverse) private var stored: [ClimbSession]
    /// The options menu's "Show empty demo": when it was switched on, or 0 when off.
    @AppStorage(EmptyDemo.key) private var demoSince: Double = 0
    /// How far into the first-run tutorial: 0 waits on the swipe to the camera.
    @AppStorage(Tutorial.key) private var tutorialStep = 0
    /// The check-in has been finished since the tutorial (re)started: the first hint
    /// waits on it, so it never shows before or under the quiz.
    @AppStorage(Tutorial.quizDoneKey) private var tutorialQuizDone = false
    /// The shared tutorial dim, down or not; follows `tutorialDimmed`, but holds over
    /// the gap between two steps.
    @State private var dimShown = false
    /// Every session, or in the empty demo only those made since it was switched on —
    /// so the app reads as brand new, and nothing stored is touched or lost.
    /// Sessions deleted but not yet gone from the query are left out: reading one
    /// (the camera drops a session it made and recorded nothing in) crashes.
    private var sessions: [ClimbSession] {
        let live = stored.filter { !$0.isDeleted && $0.modelContext != nil }
        guard demoSince > 0 else { return live }
        return live.filter { $0.createdAt.timeIntervalSince1970 >= demoSince }
    }
    @State private var tab: AppTab = .sessions
    @State private var chrome = TabChrome()
    @State private var visited: Set<AppTab> = []
    /// The black between two pages mid-swipe, and the pages' corners: the screen's
    /// own, near enough, so a page reads as a whole screen sliding past.
    private static let pageGap: CGFloat = 12
    private static let pageCorner: CGFloat = 54

    /// Where a swipe is heading, kept out of view state so a drag redraws nothing.
    @State private var pager = PagerLanding()
    /// The rest between attempts, held here rather than by the camera: the camera is
    /// torn down on leaving its tab, and a rest has to keep counting through that.
    @State private var rest = RestTimer()
    /// Today's check-in, up the first time the app is opened on a new day.
    @State private var checkingIn = false
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        // The four tabs side by side on one sideways pager, as Instagram's are: a swipe
        // drags the next tab in under the finger, and the bar follows where it lands.
        // Each page is the whole screen with the screen's own rounded corners, and a
        // strip of black between it and the next, seen only mid-swipe.
        GeometryReader { outer in
            let insets = outer.safeAreaInsets
            let full = CGSize(width: outer.size.width + insets.leading + insets.trailing,
                              height: outer.size.height + insets.top + insets.bottom)
            ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                HStack(spacing: 0) {
                    ForEach(window, id: \.self) { item in
                        page(item)
                            // The page is laid out edge to edge so its corners can be
                            // the screen's; the bars and the tab bar are handed back
                            // to it as safe area, so nothing inside moves.
                            .safeAreaPadding(insets)
                            .frame(width: full.width, height: full.height)
                            .clipShape(.rect(cornerRadius: Self.pageCorner, style: .continuous))
                            .padding(.trailing, Self.pageGap)
                            // The pager's own lock is only sideways: lists inside scroll.
                            .scrollDisabled(false)
                            .id(item)
                    }
                }
                .scrollTargetLayout()
                #if DEBUG
                // `-pagerPeek`: held part way between two tabs, for a screenshot.
                .offset(x: ProcessInfo.processInfo.arguments.contains("-pagerPeek") ? -full.width * 0.45 : 0)
                #endif
            }
            // A page plus its gap is one swipe: the pager is the gap wider than the
            // screen, the extra hanging off the right edge.
            .frame(width: full.width + Self.pageGap, height: full.height, alignment: .leading)
            .scrollTargetBehavior(.paging)
            // The finger's speed, sampled into the box: nothing redraws for it.
            .onScrollGeometryChange(for: CGFloat.self, of: { $0.contentOffset.x }) { _, x in
                pager.track(x)
            }
            .scrollIndicators(.hidden)
            // The tab changes only once the page has come to rest: changing it mid-drag
            // redrew the whole app under the finger, the hitch halfway through a swipe.
            .scrollDisabled(!canSwipe)
            .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
            .onScrollPhaseChange { old, phase in
                if phase == .interacting { pager.dragged = true }
                if old == .interacting, phase == .decelerating {
                    pager.released(pageWidth: full.width + Self.pageGap, from: tab, order: window)
                }
                // Only a swipe moves the tab: the pager re-centring itself is not one.
                guard phase == .idle, pager.dragged else { return }
                pager.dragged = false
                // Where it actually came to rest, read off the offset rather than
                // trusted from the position, which can lag a quick back-and-forth.
                let all = window
                let index = Int((pager.offset / (full.width + Self.pageGap)).rounded())
                let landed = all[min(max(index, 0), all.count - 1)]
                pager.landing = landed
                pager.settled(on: landed)
                if landed != tab { tab = landed }
            }
            // The current tab is always the second page: put there on opening, and
            // again whenever the tab changes (a swipe landing, or a tap on the bar),
            // as the pages re-order round it.
            .onAppear { proxy.scrollTo(tab, anchor: .leading) }
            .onChange(of: tab) { _, now in
                var instant = Transaction()
                instant.disablesAnimations = true
                withTransaction(instant) { proxy.scrollTo(now, anchor: .leading) }
            }
            }
            .ignoresSafeArea()
        }
        .background(Color.black.ignoresSafeArea())
        // Every tab but the camera built shortly after launch, so a swipe never lands
        // on a tab still being made.
        .task {
            try? await Task.sleep(for: .milliseconds(600))
            visited.formUnion([.sessions, .videos])
        }
        .onChange(of: tab, initial: true) { _, now in
            // Taps and launch arguments set the tab directly: the bar follows.
            if pager.highlight.tab != now { pager.highlight.tab = now }
            // The tab and its neighbours, so the one a swipe drags in is already drawn.
            let all = AppTab.allCases, i = all.firstIndex(of: now)!
            for j in -1...1 { visited.insert(all[(i + j + all.count) % all.count]) }
        }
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
        // The first-run tutorial's first step, over everything, the bar included.
        // It doesn't take touches: the swipe it asks for goes straight to the pager.
        // The fade is the overlay's alone: animating at this level re-ran the pager's
        // re-ordering as an animation too, and the camera slid away and back in.
        .overlay {
            TutorialDim(hole: tutorialHole.rect, corner: tutorialHole.corner,
                        fadesHole: tutorialHole.fades,
                        bandTop: chrome.tutorialBand && libraryHint != nil ? Tutorial.bandTop : nil)
                .opacity(dimShown ? 1 : 0)
        }
        .onChange(of: tutorialDimmed, initial: true) { _, dimmed in
            if dimmed {
                guard !dimShown else { return }
                // Straight in after the rest card, taking over from its ground.
                if tutorialStep == 3 {
                    var quiet = Transaction()
                    quiet.disablesAnimations = true
                    withTransaction(quiet) { dimShown = true }
                } else {
                    withAnimation(.easeInOut(duration: 0.3)) { dimShown = true }
                }
            } else if chrome.cameraBusy {
                // A take starting: out of the way at once.
                var quiet = Transaction()
                quiet.disablesAnimations = true
                withTransaction(quiet) { dimShown = false }
            } else {
                // Held a moment first: between two steps there can be an update
                // with neither up, and the dim should ride straight over it.
                Task {
                    try? await Task.sleep(for: .milliseconds(150))
                    guard !tutorialDimmed else { return }
                    withAnimation(.easeOut(duration: 0.2)) { dimShown = false }
                }
            }
        }
        .overlay {
            ZStack {
                // Every hint hands to the next the same way, so the tutorial reads as
                // one string: out quickly, then the next fading in once it has gone
                // (`Tutorial.hint`). Two exceptions, below.
                if showsSwipeHint {
                    SwipeHint().transition(Tutorial.hint)
                }
                if showsRecordHint {
                    RecordHint(shutter: chrome.shutterFrame).transition(Tutorial.hint)
                }
                if let step = libraryHint {
                    libraryHintView(step)
                        .id(step)
                        // "Select Video" goes the instant the video is tapped, so the
                        // video opens clear rather than through a fading dim.
                        .transition(step == 4 ? .asymmetric(insertion: Tutorial.hintIn, removal: .identity)
                                              : Tutorial.hint)
                }
                if showsCompletion {
                    TutorialComplete {
                        // Once: a tap and the timer can both get here.
                        guard tutorialStep != Tutorial.done else { return }
                        tutorialStep = Tutorial.done
                        Pulse.shared.finishedTutorial()
                    }
                        .transition(Tutorial.hint)
                }
            }
            .animation(.easeInOut(duration: 0.3), value: showsSwipeHint)
            .animation(.easeInOut(duration: 0.3), value: showsRecordHint)
            .animation(.easeInOut(duration: 0.3), value: libraryHint)
            .animation(.easeInOut(duration: 0.3), value: showsCompletion)
        }
        .onChange(of: tab) { _, now in
            if now == .camera, tutorialStep == 0, hasNoVideos { tutorialStep = 1 }
            if now == .videos, tutorialStep == 3 { tutorialStep = 4 }
        }
        // The first take rated and its rest card closed (started, or turned down): on
        // to the Library.
        .onChange(of: rest.screen) { _, screen in
            if screen == .none, tutorialStep == 2 { tutorialStep = 3 }
        }
        // Over the bar too, as the effort selector is over the camera.
        .overlay {
            OptionsMenu(isPresented: chrome.showingOptions) { chrome.showingOptions = false }
                // Out here it's past the `.environment` the pages get, so handed its own.
                .environment(chrome)
        }
        // On a view of its own: two covers on one view, and only one of them shows.
        .background {
            Color.clear.fullScreenCover(isPresented: Binding(get: { chrome.showingPaywall },
                                                             set: { chrome.showingPaywall = $0 })) {
            PaywallView(onPurchase: { chrome.showingPaywall = false })
                // A preview, so it can be closed; the real one has no way past it.
                .overlay(alignment: .topTrailing) {
                    Button { chrome.showingPaywall = false } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 44, height: 44)
                            .glassEffect(.regular, in: .circle)
                    }
                    .buttonStyle(.plain)
                    .padding(.trailing, 16)
                }
            }
        }
        .fullScreenCover(isPresented: $checkingIn) {
            // Taken again from Today, it starts from today's answers and can be left
            // without changing anything; the day's first is the way in, and can't.
            let retaking = chrome.retakingCheckIn
            CheckInFlow(
                answers: retaking ? chrome.todayAnswers : [],
                ending: .startingSession,
                onFinish: { answers in
                    recordCheckIn(answers, replacing: retaking)
                    checkingIn = false
                    chrome.retakingCheckIn = false
                },
                onSkip: {
                    checkingIn = false
                    chrome.retakingCheckIn = false
                },
                canSkip: retaking)
            .interactiveDismissDisabled(!retaking)
            .background(Color.black.ignoresSafeArea())
        }
        // Right away on launch, and again on coming back to the app on a later day.
        .onAppear(perform: askIfDue)
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                // A new day clears yesterday's answers off Today.
                chrome.todayAnswers = DailyCheckIn.today
                askIfDue()
            }
        }
        // The empty demo starts where a new install does: the options card goes and
        // the check-in comes up, whether or not today's is already done.
        .onChange(of: chrome.retakingCheckIn) { _, retaking in
            if retaking { checkingIn = true }
        }
        .onChange(of: demoSince) { _, since in
            guard since > 0 else { return }
            // The demo is a new install: the tutorial runs again, after the check-in.
            tutorialStep = 0
            tutorialQuizDone = false
            chrome.showingOptions = false
            Task {
                try? await Task.sleep(for: .milliseconds(250))
                checkingIn = true
            }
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
            if ProcessInfo.processInfo.arguments.contains("-openBookmarks") { tab = .videos }
            if ProcessInfo.processInfo.arguments.contains("-seedDemo") {
                DemoSeed.populateIfEmpty(modelContext)
            }
        }
        #endif
    }

    /// The pager's pages: every tab, in the bar's order, but starting one before the
    /// current tab and wrapping round, so there is always a page either side and the
    /// swipe goes round in a circle. The pages are the same views moved, not rebuilt
    /// (they keep their ids), and the pager holds the current tab in place as they
    /// move, so the re-ordering on landing doesn't show.
    private var window: [AppTab] {
        let all = AppTab.allCases
        let i = all.firstIndex(of: tab)!
        return (-1..<(all.count - 1)).map { all[(i + $0 + all.count) % all.count] }
    }

    /// A brand-new app — nothing recorded — with the check-in done and Sessions in
    /// front: the moment to show where the camera is.
    /// Twice: first on Sessions, for the camera; then on the camera once the first
    /// take is rated and its rest started, for the Library.
    private var showsSwipeHint: Bool {
        guard !checkingIn, chrome.covers == 0, !chrome.showingOptions else { return false }
        switch tutorialStep {
        case 0:
            return hasNoVideos && tab == .sessions && tutorialQuizDone
        case 3:
            return tab == .camera && !chrome.cameraBusy
        default:
            return false
        }
    }

    /// The tutorial's second step: on the camera, before the first take, the shutter
    /// spotlit. Gone the moment recording starts (the camera is busy then).
    private var showsRecordHint: Bool {
        tutorialStep == 1 && tab == .camera && !chrome.cameraBusy
            && chrome.shutterFrame != .zero && !checkingIn
    }

    /// The tutorial's Library steps, 4 to 7: tap the video; in it, double-tap for a
    /// bookmark; write the note; swipe back. Nil when none is due.
    private var libraryHint: Int? {
        guard tab == .videos, !checkingIn, !chrome.showingOptions else { return nil }
        switch tutorialStep {
        case 4: return chrome.covers == 0 ? 4 : nil
        // Step 5 from the moment it's set, not once the video has finished covering
        // the Library: waiting left a beat with no dim, the screen going bright and
        // dark again. The video's square just fills in.
        case 5: return 5
        case 6, 7: return chrome.covers > 0 ? tutorialStep : nil
        default: return nil
        }
    }

    /// A new user: nothing recorded yet. Not "no sessions" — the check-in makes
    /// today's, empty, and the tutorial then never started.
    private var hasNoVideos: Bool {
        !sessions.contains { !$0.liveAttempts.isEmpty }
    }

    /// Any hint up: the shared dim is down.
    private var tutorialDimmed: Bool {
        showsSwipeHint || showsRecordHint || libraryHint != nil || showsCompletion
    }

    /// What the dim leaves lit: the newest video to tap, lit up out of the dark. (The
    /// video steps split the dim instead: see `Tutorial.bandTop`.)
    private var tutorialHole: (rect: CGRect, corner: CGFloat, fades: Bool) {
        switch libraryHint {
        case 4: (chrome.spotlight, 0, true)
        default: (.zero, 0, false)
        }
    }

    /// The tutorial's end: back in the Library from the video, everything done.
    private var showsCompletion: Bool {
        tutorialStep == 8 && tab == .videos && chrome.covers == 0 && !checkingIn
    }

    @ViewBuilder private func libraryHintView(_ step: Int) -> some View {
        switch step {
        case 4: TapHint(text: "Select Video", spotlight: chrome.spotlight)
        case 5: TapHint(text: "Double Tap to Bookmark", double: true)
        // Everything dimmed but the note panel. The hole is filled with the same dim
        // a layer under the panel (by the player), so the glass sits on an even dim.
        case 6:
            // "Write a Note" hands to "Tap Anywhere" as every step does: out, then in.
            ZStack {
                if chrome.noteTyped {
                    TapHint(text: "Tap Anywhere", spotlight: chrome.spotlight)
                        .transition(Tutorial.hint)
                } else {
                    TapHint(text: "Write a Note", symbol: "pencil.and.scribble",
                            drawsOn: true, spotlight: chrome.spotlight)
                        .transition(Tutorial.hint)
                }
            }
            .animation(.easeInOut(duration: 0.3), value: chrome.noteTyped)
        default: SwipeHint(text: "Swipe Right", toRight: true)
        }
    }

    /// Only from a tab's first screen, with nothing up over it.
    private var canSwipe: Bool {
        chrome.covers == 0 && !chrome.cameraBusy && !chrome.showingOptions
            && !chrome.offRoot.contains(tab) && !checkingIn
    }

    /// One tab's page. Kept alive once built, so going back to it is instant rather
    /// than a rebuild. The camera is the exception: it is built once the pager comes
    /// to rest on it and torn down once it rests elsewhere, so the capture session
    /// never runs behind another tab; black stands in while swiping towards it.
    @ViewBuilder private func page(_ item: AppTab) -> some View {
        ZStack {
            Color.black
            switch item {
            case .sessions:
                if visited.contains(.sessions) { SessionsList(sessions: sessions) }
            case .videos:
                if visited.contains(.videos) { VideosTab(sessions: sessions, isActive: tab == .videos) }
            case .camera:
                if tab == .camera { CameraTab(sessions: sessions, rest: rest) }
            }
        }
        .accessibilityHidden(tab != item)
    }

    private var tabBar: some View {
        TabBarView(highlight: pager.highlight) { item in
            if tab != item { pager.click() }
            pager.decided = item
            pager.landing = item
            pager.highlight.tab = item
            tab = item
        }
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

    /// Files today's answers, and hands them to today's session: only if it has none
    /// yet, unless this is the check-in taken again, which replaces them.
    private func recordCheckIn(_ answers: [Int], replacing: Bool = false) {
        DailyCheckIn.record(answers)
        chrome.todayAnswers = answers
        tutorialQuizDone = true
        Pulse.shared.finishedQuiz()
        for session in sessions where DailyCheckIn.isToday(session.createdAt)
            && (replacing || session.readiness == nil) {
            session.checkIn = answers
        }
        try? modelContext.save()
    }
}

/// Every session, newest first, under the load dashboard.
struct SessionsList: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(TabChrome.self) private var chrome: TabChrome?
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
            // A plain stack, not a List: a List is a self-sizing collection view, and a
            // row whose height shifted with the width (a narrower iPad window) sent it
            // re-measuring forever until UIKit killed the app. Nothing here needs a
            // List's own features.
            ScrollView {
                LazyVStack(spacing: 0) {
                // The same title as Videos and Bookmarks, in the same place, but a row
                // of the list: it scrolls away with the sessions rather than staying.
                LibraryTitle(title: "Sessions", count: nil, noun: "Session") {
                    OptionsButton()
                }
                // Today, then the month card. DEBUG `-todayFirst` puts the card first, for
                // comparing the two orders side by side.
                if Self.todayFirst {
                    monthCard
                    todaySection
                } else {
                    todaySection
                    monthCard
                }
                // Today joins the list once it has a video in it; before that it is
                // only the section above.
                ForEach(sessions.filter { $0 !== today || !$0.liveAttempts.isEmpty }) { session in
                    NavigationLink(value: session) {
                        // Full width, from the left edge: a stack, unlike the List
                        // before it, centres a row narrower than the page.
                        HStack(spacing: 8) {
                            SessionRow(session: session)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            // The disclosure arrow the List used to add on its own.
                            Image(systemName: "chevron.right")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(Color(uiColor: .tertiaryLabel))
                        }
                        .contentShape(.rect)
                    }
                        .buttonStyle(.plain)
                        // The page margin, stated: the card above lines up to it.
                        .padding(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                }
                // Where the past sessions will be, before there are any: a line in the
                // list's place rather than a label floating over the page.
                if !sessions.contains(where: { $0 !== today || !$0.liveAttempts.isEmpty }) {
                    Text("Past sessions will show up here.")
                        .font(.system(size: 15))
                        .foregroundStyle(Color.dim)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 24)
                        .padding(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
                }
                // The same clearance under the last row as Library and Bookmarks, so
                // the list ends above the tab bar rather than under it.
                Color.clear
                    .frame(height: 58)
            }
            }
            .background(Color.black)
            // Plain black under the status bar: no scroll-edge softening here.
            .scrollEdgeEffectHidden(true, for: .top)
            .toolbar(.hidden, for: .navigationBar)
            .tabRoot(.sessions)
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
        }
        #if DEBUG
        .task {
            if ProcessInfo.processInfo.arguments.contains("-openSessionPage") {
                debugOpen = sessions.first { $0.readiness != nil }
            }
        }
        #endif
    }

    /// The room under This Month. DEBUG `-monthGap N` overrides it, for comparing.
    private static var monthGap: CGFloat {
        #if DEBUG
        if let n = UserDefaults.standard.object(forKey: "monthGap") as? String, let v = Double(n) { return v }
        #endif
        return 18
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
                .padding(EdgeInsets(top: 0, leading: 16, bottom: Self.monthGap, trailing: 16))
    }

    /// Today's answers: the session's own once it has them, else the day's check-in
    /// as filed, which comes before any session does.
    private var todayAnswers: [Int] {
        if let today, today.readiness != nil { return today.checkIn }
        return chrome?.todayAnswers ?? DailyCheckIn.today
    }

    private var todayName: some View {
        Text("Today")
            .font(.system(size: 22, weight: .bold))
            // A section heading: lighter than the grey labels, well under the page
            // title's white. Shared with This Month.
            .foregroundStyle(Color.sectionHeading)
    }

    @ViewBuilder private var todaySection: some View {
            do {
                // Today: its name with its tags on the right, and the day's
                // attempts under it, the grid the session page draws. A tap anywhere
                // but on a video opens the session. Shown before the first attempt
                // too, with empty tiles where the videos will go.
                let takes = todayTakes
                VStack(alignment: .leading, spacing: 12) {
                    // The name on the left, the day's tags on the right where the
                    // chevron was.
                    // The tags drop out rather than overflow when the row is narrow:
                    // a row wider than its list sends the list into a layout loop.
                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .center, spacing: 12) {
                            todayName
                            Spacer(minLength: 0)
                            if let today {
                                SessionTags(session: today, showsEffort: false)
                            } else {
                                // No session yet today: the count still says where the day
                                // is, and the check-in's score once it is taken.
                                HStack(spacing: 6) {
                                    HStack(spacing: 5) {
                                        Image(systemName: "square.stack.3d.up.fill")
                                            .font(.system(size: 11))
                                        Text("0 Attempts")
                                    }
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 4)
                                    .background(Color.white.opacity(0.09), in: .capsule)
                                    if let score = CheckIn.readiness(todayAnswers),
                                       let verdict = CheckIn.verdict(for: todayAnswers) {
                                        HStack(spacing: 5) {
                                            Image(systemName: "bolt.heart.fill")
                                                .font(.system(size: 11))
                                                .foregroundStyle(Readiness.color(for: score, verdict: verdict))
                                            Text("\(score)")
                                        }
                                        .padding(.horizontal, 9)
                                        .padding(.vertical, 4)
                                        .background(Color.white.opacity(0.09), in: .capsule)
                                    }
                                }
                                .font(.system(size: 13, weight: .medium).monospacedDigit())
                                .foregroundStyle(Color.paper.opacity(0.8))
                            }
                        }
                        todayName.frame(maxWidth: .infinity, alignment: .leading)
                    }
                    // Today's check-in in full: the score and the five answers it
                    // was made of, above the day's videos.
                    // Tapped, the check-in again, to change today's answers.
                    do {
                        RecoveryBreakdown(answers: todayAnswers, inset: 0, showsTitle: false, measures: false)
                            // The big score's font carries a tall blank band above its
                            // digits: pulled up so the stats beside it start as far
                            // under "Today" as This Month's stats do under theirs.
                            .padding(.top, -17)
                            .contentShape(.rect)
                            .onTapGesture { chrome?.retakingCheckIn = true }
                    }
                    if takes.isEmpty {
                        // Placeholders: a row of empty tiles, the shape the day's
                        // videos will take.
                        LazyVGrid(columns: columns, spacing: 2) {
                            ForEach(0..<3, id: \.self) { _ in
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(Color.white.opacity(0.06))
                                    .aspectRatio(1, contentMode: .fit)
                            }
                        }
                    } else {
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
                // Room above, so it reads as a section under the page's title
                // rather than a second title.
                .padding(EdgeInsets(top: 12, leading: 16, bottom: 36, trailing: 16))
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
            .frame(width: 48, height: 48)
            .clipShape(.rect(cornerRadius: 9))

            VStack(alignment: .leading, spacing: 3) {
                Text(session.createdAt.formatted(.dateTime.weekday(.wide).month().day()))
                    .font(.system(size: 17, weight: .semibold))
                    // A step down from white, so the dates sit under the title.
                    .foregroundStyle(Color(white: 0.85))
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
    /// Off on Today's heading: the day is still going, so its hardest effort so far isn't a verdict.
    var showsEffort = true

    private var takes: [Attempt] { session.liveAttempts }

    var body: some View {
        // A session deleted under it (the camera drops an empty one) can still be
        // drawn once more before the list catches up; reading it then crashes.
        if session.isDeleted || session.modelContext == nil { EmptyView() } else { tags }
    }

    private var tags: some View {
        // Tags: the count, and the effort with its dot. Lifted off the black by
        // a few percent rather than outlined — the app's one-surface rule.
        HStack(spacing: 6) {
            tag {
                Image(systemName: "square.stack.3d.up.fill")
                    .font(.system(size: 11))
                Text(takes.count == 1 ? "1 Attempt" : "\(takes.count) Attempts")
            }
            if showsEffort, let effort = maxEffort {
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

    /// The hardest effort rated in the session. Unrated attempts are left out.
    private var maxEffort: Effort? {
        takes.compactMap(\.effort).max { $0.rawValue < $1.rawValue }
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

/// The options menu's "Show empty demo": the app as a new install sees it, by hiding
/// every session made before the switch. Sealed off from the real app both ways: the
/// real sessions are only hidden, never touched, and everything the demo makes — its
/// sessions, their videos, its check-in — is thrown away when it is switched off.
enum EmptyDemo {
    static let key = "emptyDemoSince"

    /// Switched on: today's real check-in is put aside, for the demo's own.
    static func begin() {
        DailyCheckIn.stash()
    }

    /// Switched off: every session made since `since` — the demo's, and only those —
    /// goes with its videos, the real check-in comes back, and the tutorial counts as
    /// done, so the real app opens as it was.
    @MainActor static func end(since: Double, context: ModelContext) {
        let cutoff = Date(timeIntervalSince1970: since)
        let made = (try? context.fetch(FetchDescriptor<ClimbSession>(
            predicate: #Predicate { $0.createdAt >= cutoff }))) ?? []
        for session in made {
            session.attemptList.forEach(VideoStore.delete)
            context.delete(session)
        }
        try? context.save()
        DailyCheckIn.unstash()
        UserDefaults.standard.set(Tutorial.done, forKey: Tutorial.key)
    }
}

/// The first-run tutorial: where it has got to, kept across launches.
enum Tutorial {
    /// How every hint arrives: a beat after the last one has gone.
    static let hintIn = AnyTransition.opacity.animation(.easeInOut(duration: 0.3).delay(0.2))
    /// How every hint leaves: quickly, so the next has a clear stage.
    static let hintOut = AnyTransition.opacity.animation(.easeOut(duration: 0.2))
    static let hint = AnyTransition.asymmetric(insertion: hintIn, removal: hintOut)

    /// The video steps, where the dim is split around the player's controls.
    static let bandSteps = 5...6
    /// Where the split is, in screen points: below the top bar's buttons.
    static let bandTop: CGFloat = 130

    static let key = "tutorial.step"
    /// Past the last step: finished, or skipped.
    static let done = 9
    static let quizDoneKey = "tutorial.quizDone"
}

/// The one dim under every tutorial hint. It stays down from one step to the next,
/// so only the words and the hand change between them; a step that lights one thing
/// opens a hole in it.
private struct TutorialDim: View {
    /// What to leave lit, in screen coordinates; zero for nothing.
    let hole: CGRect
    var corner: CGFloat = 0
    /// Lit up out of the dark rather than at once.
    var fadesHole = false
    /// Set: only the strip above this (screen points) is dimmed here; the rest is
    /// dimmed by the player itself, under its controls.
    var bandTop: CGFloat? = nil
    @State private var lit = false

    var body: some View {
        GeometryReader { geometry in
            let origin = geometry.frame(in: .global).origin
            let rect = hole.offsetBy(dx: -origin.x, dy: -origin.y)
            let open = hole != .zero
            ZStack {
                Path { path in
                    if let bandTop {
                        path.addRect(CGRect(x: -100, y: -100, width: geometry.size.width + 200,
                                            height: bandTop - origin.y + 100))
                        return
                    }
                    path.addRect(CGRect(origin: .zero, size: geometry.size).insetBy(dx: -100, dy: -100))
                    if open {
                        path.addRoundedRect(in: rect, cornerSize: CGSize(width: corner, height: corner),
                                            style: .continuous)
                    }
                }
                .fill(Color.black.opacity(0.7), style: FillStyle(eoFill: true))
                // The hole's own dim, lifted to light it up.
                if open {
                    RoundedRectangle(cornerRadius: corner, style: .continuous)
                        .fill(Color.black.opacity(lit ? 0 : 0.7))
                        .frame(width: rect.width, height: rect.height)
                        .position(x: rect.midX, y: rect.midY)
                }
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .onChange(of: hole != .zero, initial: true) { _, open in
            var quiet = Transaction()
            quiet.disablesAnimations = true
            guard open else {
                withTransaction(quiet) { lit = false }
                return
            }
            if fadesHole {
                withTransaction(quiet) { lit = false }
                withAnimation(.easeInOut(duration: 0.35).delay(0.15)) { lit = true }
            } else {
                withTransaction(quiet) { lit = true }
            }
        }
    }
}

/// The tutorial's first step: the page dimmed, a hand sweeping right to left, and
/// "Swipe Left" — the camera is the next page over.
private struct SwipeHint: View {
    var text = "Swipe Left"
    /// Flicks the other way, for the swipe back out of a video.
    var toRight = false

    private struct Sweep {
        var x: CGFloat = 70
        var opacity: Double = 0
    }

    var body: some View {
        ZStack {
            // The dim is the shared one under every hint (`TutorialDim`).
            VStack(spacing: 28) {
                // The hand flicks right to left, fading in and out, on repeat.
                Image(systemName: "hand.point.up.left.fill")
                    .font(.system(size: 72))
                    .foregroundStyle(.white)
                    .keyframeAnimator(initialValue: Sweep(), repeating: true) { content, sweep in
                        content.offset(x: toRight ? -sweep.x : sweep.x).opacity(sweep.opacity)
                    } keyframes: { _ in
                        // A flick: the hand rests, draws back a touch, then snaps
                        // across fast and eases out at the far side.
                        KeyframeTrack(\.x) {
                            LinearKeyframe(70, duration: 0.35)
                            CubicKeyframe(82, duration: 0.15)
                            SpringKeyframe(-70, duration: 0.45, spring: .snappy(duration: 0.35))
                            LinearKeyframe(-70, duration: 0.55)
                        }
                        KeyframeTrack(\.opacity) {
                            LinearKeyframe(1, duration: 0.25)
                            LinearKeyframe(1, duration: 0.75)
                            LinearKeyframe(0, duration: 0.25)
                            LinearKeyframe(0, duration: 0.25)
                        }
                    }
                Text(text)
                    .font(.system(size: 28, weight: .bold))
                    .foregroundStyle(.white)
            }
        }
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text)
    }
}

/// The tutorial's last slide: confetti over the dimmed app and "Tutorial Complete".
/// A tap anywhere, or a few seconds, puts it away.
private struct TutorialComplete: View {
    let onDone: () -> Void
    @State private var drawn = false

    var body: some View {
        ZStack {
            // The dim is the shared one (`TutorialDim`); this only takes the tap.
            Color.clear.ignoresSafeArea()
            Confetti().ignoresSafeArea()
            VStack(spacing: 28) {
                // Drawn on, the circle then the tick, as the screen arrives.
                Image(systemName: "checkmark.circle")
                    .font(.system(size: 72, weight: .semibold))
                    .foregroundStyle(.white)
                    .symbolEffect(.drawOn.byLayer, options: .speed(0.6), isActive: !drawn)
                Text("Tutorial Complete")
                    .font(.system(size: 28, weight: .bold))
                    .foregroundStyle(.white)
            }
        }
        .contentShape(.rect)
        .onTapGesture(perform: onDone)
        .sensoryFeedback(.success, trigger: true)
        .task {
            try? await Task.sleep(for: .milliseconds(200))
            drawn = true
            try? await Task.sleep(for: .seconds(3.8))
            onDone()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Tutorial complete")
        .accessibilityAddTraits(.isButton)
    }
}

/// Confetti falling from the top for as long as it shows: pieces with their own colour, size,
/// drift and spin, drawn in one canvas.
private struct Confetti: View {
    private struct Piece {
        let x: CGFloat, delay: Double, speed: CGFloat, drift: CGFloat
        let spin: Double, size: CGSize, color: Color
    }

    @State private var start = Date()
    private let pieces: [Piece] = (0..<120).map { _ in
        Piece(x: .random(in: 0...1), delay: .random(in: 0...0.8),
              speed: .random(in: 260...520), drift: .random(in: -60...60),
              spin: .random(in: -6...6),
              size: CGSize(width: .random(in: 6...10), height: .random(in: 10...16)),
              color: [.red, .orange, .yellow, .green, .blue, .purple, .pink].randomElement()!)
    }

    var body: some View {
        TimelineView(.animation) { timeline in
            Canvas { context, size in
                let t = timeline.date.timeIntervalSince(start)
                for piece in pieces {
                    let age = t - piece.delay
                    guard age > 0 else { continue }
                    // Falls, and comes round again from the top for as long as it shows.
                    let y = (piece.speed * age).truncatingRemainder(dividingBy: size.height + 40) - 20
                    let x = piece.x * size.width + piece.drift * sin(age * 2)
                    var copy = context
                    copy.translateBy(x: x, y: y)
                    copy.rotate(by: .radians(piece.spin * age))
                    copy.fill(Path(CGRect(origin: CGPoint(x: -piece.size.width / 2, y: -piece.size.height / 2),
                                          size: piece.size)),
                              with: .color(piece.color))
                }
            }
        }
        .allowsHitTesting(false)
    }
}

/// A tutorial step that asks for a tap: the screen dimmed, a hand bouncing as a tap
/// (twice, for a double tap) over the words. With a spotlight, everything but that is
/// dimmed and the words sit clear of it. Touches go straight through to what is under.
struct TapHint: View {
    let text: String
    var double = false
    var symbol = "hand.tap.fill"
    /// Off, the symbol's room is kept, so the words stay where they were.
    var showsSymbol = true
    /// Drawn on in a loop, rather than bounced as a tap.
    var drawsOn = false
    /// Starts rubbed out, so the first thing seen is it being drawn.
    @State private var erased = true
    @State private var pinnedY: CGFloat?
    /// The thing left undimmed, in screen coordinates (zero for none): the words
    /// keep clear of it.
    var spotlight: CGRect = .zero

    var body: some View {
        GeometryReader { geometry in
            let lit = spotlight != .zero
            ZStack {
                // The dim, and the hole in it, are the shared `TutorialDim`'s.
                VStack(spacing: 28) {
                    Group {
                        if double {
                            // Two quick presses back to back, the rhythm of a real
                            // double tap, then a rest.
                            Image(systemName: symbol)
                                .keyframeAnimator(initialValue: 1.0, repeating: true) { view, scale in
                                    view.scaleEffect(scale, anchor: .bottom)
                                } keyframes: { _ in
                                    KeyframeTrack {
                                        // A beat of stillness first, so the hint has
                                        // landed before the hand taps.
                                        LinearKeyframe(1.0, duration: 0.5)
                                        CubicKeyframe(0.82, duration: 0.09)
                                        CubicKeyframe(1.0, duration: 0.09)
                                        CubicKeyframe(0.82, duration: 0.09)
                                        CubicKeyframe(1.0, duration: 0.12)
                                        LinearKeyframe(1.0, duration: 0.5)
                                    }
                                }
                        } else if drawsOn {
                            // Written out, then rubbed out, over and over: one effect
                            // both ways, so neither end snaps back.
                            Image(systemName: symbol)
                                .symbolEffect(.drawOff.byLayer, options: .speed(0.7), isActive: erased)
                                .task {
                                    while !Task.isCancelled {
                                        try? await Task.sleep(for: .milliseconds(300))
                                        erased = false
                                        try? await Task.sleep(for: .seconds(1.6))
                                        erased = true
                                        try? await Task.sleep(for: .seconds(0.9))
                                    }
                                }
                        } else {
                            Image(systemName: symbol)
                                .symbolEffect(.bounce.down.byLayer, options: .repeat(.periodic(delay: 0.5)))
                        }
                    }
                        .font(.system(size: 72))
                        .foregroundStyle(.white)
                        .opacity(showsSymbol ? 1 : 0)
                        // One fixed box, whatever the symbol, so swapping it never
                        // moves the words.
                        .frame(width: 100, height: 90)
                    Text(text)
                        .font(.system(size: 28, weight: .bold))
                        .foregroundStyle(.white)
                }
                // Centred, unless that is where the lit thing is: then in the open
                // half of the screen, above it or below. Pinned: it moves only when
                // the lit thing does, never as the screen around it changes (the
                // keyboard going as it fades out read as it floating up).
                .position(x: geometry.size.width / 2,
                          y: pinnedY ?? hintY(in: geometry.size, lit: lit))
                .onChange(of: spotlight, initial: true) { _, now in
                    if now != .zero || pinnedY == nil {
                        pinnedY = hintY(in: geometry.size, lit: now != .zero)
                    }
                }
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text)
    }

    /// The middle of the screen, unless the lit thing is there: then as near the
    /// middle as clears it, on whichever side has more room.
    private func hintY(in size: CGSize, lit: Bool) -> CGFloat {
        let middle = size.height / 2
        let clearance: CGFloat = 120   // half the hand-and-words block, and a gap
        guard lit, spotlight.minY < middle + clearance, spotlight.maxY > middle - clearance
        else { return middle }
        let above = spotlight.minY
        let below = size.height - spotlight.maxY
        return above > below ? spotlight.minY - clearance : spotlight.maxY + clearance
    }

}

/// The tutorial's second step: everything dimmed but the shutter, and a tapping hand
/// over "Record a Video" in the middle of the screen, where the swipe step's was. Touches outside the
/// shutter are held back, so the one thing to do is the thing asked.
private struct RecordHint: View {
    let shutter: CGRect

    var body: some View {
        GeometryReader { _ in
            let hole = shutter.insetBy(dx: -8, dy: -8)
            ZStack(alignment: .topLeading) {
                // The dim is the shared one; this only holds back touches.
                Color.clear
                    // Takes every touch but those on the shutter, which fall through to it.
                    .contentShape(Path { path in
                        path.addRect(CGRect(x: -2000, y: -2000, width: 6000, height: 6000))
                        path.addEllipse(in: hole)
                    }, eoFill: true)
                    .onTapGesture {}
                // The shutter drawn again over the dim, at full brightness, so it is the
                // one lit thing without a hole cut round it. A picture only: the press
                // goes through to the real one underneath.
                ZStack {
                    Circle()
                        .fill(Color.white.opacity(0.28))
                        .frame(width: shutter.width, height: shutter.height)
                    Circle()
                        .fill(Color(red: 1, green: 0.23, blue: 0.19))
                        .frame(width: 64, height: 64)
                }
                .position(x: shutter.midX, y: shutter.midY)
                .allowsHitTesting(false)

            }
            // The hint itself where the swipe step had it: the middle of the screen,
            // the hand over the words.
            VStack(spacing: 28) {
                // Apple's own symbol animation: a bounce, read as a tap, on repeat.
                Image(systemName: "hand.tap.fill")
                    .font(.system(size: 72))
                    .foregroundStyle(.white)
                    .symbolEffect(.bounce.down.byLayer, options: .repeat(.periodic(delay: 0.5)))
                Text("Record a Video")
                    .font(.system(size: 28, weight: .bold))
                    .foregroundStyle(.white)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .allowsHitTesting(false)
        }
        .ignoresSafeArea()
        .accessibilityLabel("Tap the record button to film five seconds")
    }
}

/// The options, as a card over a dimmed app — the effort selector's shape and
/// movement: the ground goes dark on its own beat, the card grows in over it. A few
/// toggles, no page.
struct OptionsMenu: View {
    let isPresented: Bool
    var onDismiss: () -> Void

    @AppStorage(PhotoLibraryExport.saveAllKey) private var saveAll = false
    @AppStorage(EmptyDemo.key) private var demoSince: Double = 0
    @Environment(\.modelContext) private var modelContext
    @Environment(TabChrome.self) private var chrome: TabChrome?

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
            // Andrew's tools, in builds from the Mac only: never in the App Store's.
            #if DEBUG
            // Hides everything recorded before it was switched on; off brings it all back.
            row("Show empty demo", isOn: Binding(
                get: { demoSince > 0 },
                set: { on in
                    if on {
                        EmptyDemo.begin()
                        demoSince = Date().timeIntervalSince1970
                    } else {
                        let since = demoSince
                        demoSince = 0
                        EmptyDemo.end(since: since, context: modelContext)
                        chrome?.todayAnswers = DailyCheckIn.today
                    }
                }))
            // A look at the paywall, as a new install would meet it once it's on.
            Button {
                chrome?.showingOptions = false
                chrome?.showingPaywall = true
            } label: {
                Text("Show paywall")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 22)
                    .padding(.vertical, 12)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            #endif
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
