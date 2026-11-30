import SwiftData
import SwiftUI

/// Every attempt's video across every session in one grid, oldest at the top and the
/// newest at the bottom, opening scrolled to the bottom — the camera roll's order.
/// A video with bookmarks shows as its bookmarks alone, in the order of their clocks;
/// one without shows as itself. Tapping a tile opens the feed there, in the same order: a bookmark's
/// page opens on its moment, as the old Bookmarks tab's did.
struct AllVideosView: View {
    @Environment(\.modelContext) private var modelContext
    let sessions: [ClimbSession]
    /// Whether the Library tab is the one showing. The tab stays alive behind the
    /// others, so this, not `onAppear`, is what says it is time to look again.
    var isActive = true

    /// One tile's worth of plain values, read off the store once per load. Scrolling
    /// then never touches SwiftData: no fetch, no fault, no note parsed per frame —
    /// which, with 500 attempts, is what made the grid stutter.
    struct Item: Identifiable {
        let id: String
        let take: Attempt
        let thumbnail: String?
        /// Set for a bookmark's tile: the note line and the moment it marks.
        var mark: BookmarksView.Bookmark? = nil
    }

    /// Set by any save while away; read without redrawing anything.
    @State private var stale = StaleFlag()
    @State private var items: [Item] = []
    /// The tile tapped, by id: the feed opens on it.
    @State private var opened: String?
    /// The first-run tutorial: opening a video is one step, coming back out the last.
    @AppStorage(Tutorial.key) private var tutorialStep = 0
    @Environment(TabChrome.self) private var chrome: TabChrome?
    /// The newest attempt's own tile, not one of its bookmarks.
    private var newestVideoID: String? { items.last { $0.mark == nil }?.id }
    /// The attempt a firm press asked to delete, waiting on the confirmation.
    @State private var pendingDelete: Attempt?
    @State private var stopwatch = StopwatchModel()
    /// Only on first opening: coming back from a video keeps where you were.
    @State private var settled = false

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 2), count: 2)
    private static let end = "end"

    var body: some View {
        // No `scrollPosition` binding: it writes back as the grid moves, and every
        // write ran this whole body again mid-scroll. A reader scrolls once and
        // stays out of the way.
        ScrollViewReader { proxy in
            ScrollView {
                LazyVGrid(columns: columns, spacing: 2) {
                    ForEach(items) { item in
                        Button { opened = item.id } label: { tile(item) }
                            .buttonStyle(.plain)
                            // A firm press (or a long one) offers Delete, as Photos does.
                            // On a bookmark it saves the clip, not the whole attempt.
                            .contextMenu {
                                if let mark = item.mark {
                                    Button("Save to Photos", systemImage: "square.and.arrow.down") {
                                        BookmarksView.saveClip(mark)
                                    }
                                } else {
                                    Button("Save to Photos", systemImage: "square.and.arrow.down") {
                                        if let url = item.take.videoURL { Task { await PhotoLibraryExport.save(videoAt: url) } }
                                    }
                                    Button("Delete", systemImage: "trash", role: .destructive) { pendingDelete = item.take }
                                }
                            }
                            .id(item.id)
                            // The tutorial's "Tap Your Video" leaves the newest video lit.
                            .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .global) }) { frame in
                                if tutorialStep == 4, item.id == newestVideoID { chrome?.spotlight = frame }
                            }
                    }
                }
                // Clear of the tab bar: scrolling to the bottom edge does not count the
                // bar's inset, so the last row would otherwise sit under it.
                // An empty strip with an id, so the first scroll lands at the true end,
                // clearance and all, not on the last row's lower edge.
                Color.clear
                    .frame(height: 58)
                    .id(Self.end)
            }
            .defaultScrollAnchor(.bottom)
            // But a grid shorter than the screen sits at the top, first video first,
            // rather than sinking to the bottom with the anchor.
            .defaultScrollAnchor(.top, for: .alignment)
            .onChange(of: items.last?.id) { _, last in
                // A lazy grid only guesses the height of rows it has not drawn, so the
                // anchor alone stops short of the end. Once, go to the true bottom.
                guard !settled, let last else { return }
                settled = true
                #if DEBUG
                if ProcessInfo.processInfo.arguments.contains("-openLastVideo") {
                    FeedTrace.mark("open tapped")
                    opened = items.last?.id
                }
                #endif
                Task {
                    proxy.scrollTo(Self.end, anchor: .bottom)
                    try? await Task.sleep(for: .milliseconds(50))
                    proxy.scrollTo(Self.end, anchor: .bottom)
                    #if DEBUG
                    await stress(proxy)
                    #endif
                }
            }
        }
        .onChange(of: opened) { _, now in
            if now != nil, tutorialStep == 4 { tutorialStep = 5; chrome?.spotlight = .zero }
            if now == nil, tutorialStep == 7 { tutorialStep = 8 }
            // Backed out before bookmarking: back to picking the video.
            if now == nil, (5...6).contains(tutorialStep) { tutorialStep = 4 }
        }
        .onAppear(perform: reload)
        // Rebuilt on coming back only if something was saved meanwhile: rebuilding
        // every time cost a beat on landing, and flicking through the tabs caught on it.
        .onReceive(NotificationCenter.default.publisher(for: ModelContext.didSave)) { _ in
            stale.value = true
        }
        .onChange(of: isActive) { _, active in
            if active, stale.value { reload() }
        }
        .background(Color.black)
        .overlay {
            if items.isEmpty {
                Text("No videos yet")
                    .font(.system(size: 15))
                    .foregroundStyle(Color.dim)
            }
        }
        // The title floats over the grid, which scrolls under it, as in Photos.
        .safeAreaBar(edge: .top) {
            LibraryTitle(title: "Library", count: videoCount, noun: "Video")
        }
        .toolbar(.hidden, for: .navigationBar)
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
        .navigationDestination(item: $opened) { id in
            AttemptFeedView(
                items: items.map {
                    AttemptFeedView.Item(take: $0.take, startAt: $0.mark?.start, id: $0.id,
                                         thumbnail: $0.thumbnail)
                },
                start: id,
                stopwatch: stopwatch,
                onRemove: remove,
                onDone: { opened = nil }
            )
            .toolbarBackground(.hidden, for: .navigationBar)
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    #if DEBUG
    /// `-stressGrid` scrolls the whole grid up and back down a row at a time;
    /// `-stressOpenClose` opens the feed on a spread of videos and backs out of each.
    private func stress(_ proxy: ScrollViewProxy) async {
        if StressProbe.on("-stressGrid") {
            StressProbe.mark("grid-start")
            let rows = stride(from: items.count - 1, through: 0, by: -3).map { items[$0].id }
            for pass in [rows, rows.reversed()] {
                for (n, id) in pass.enumerated() {
                    try? await Task.sleep(for: .milliseconds(40))
                    proxy.scrollTo(id, anchor: .center)
                    if n % 40 == 0 { StressProbe.mark("grid-\(n)") }
                }
            }
            try? await Task.sleep(for: .seconds(3))
            StressProbe.mark("grid-done")
        }
        if StressProbe.on("-stressOpenClose") {
            StressProbe.mark("oc-start")
            for n in 0..<60 {
                opened = items[(n * 37) % items.count].id
                try? await Task.sleep(for: .milliseconds(1500))
                opened = nil
                try? await Task.sleep(for: .milliseconds(700))
                if n % 10 == 9 { StressProbe.mark("oc-\(n + 1)") }
            }
            try? await Task.sleep(for: .seconds(3))
            StressProbe.mark("oc-done")
        }
    }
    #endif

    @State private var videoCount = 0

    /// Every live attempt, oldest first, each followed by its bookmarks, with what
    /// their tiles need.
    private func reload() {
        stale.value = false
        let takes = sessions.flatMap(\.liveAttempts).sorted { $0.createdAt < $1.createdAt }
        var list: [Item] = []
        list.reserveCapacity(takes.count)
        for take in takes {
            let poster = take.thumbnailFilename
            let marks = BookmarksView.bookmarks(in: take, ordinal: 0).sorted(by: { $0.start < $1.start })
            // A video with bookmarks is shown as its bookmarks alone: they are the parts
            // worth coming back to, and the whole take is one tap into any of them.
            if marks.isEmpty {
                list.append(Item(id: take.id.uuidString, take: take, thumbnail: poster))
            }
            for mark in marks {
                // The frame the bookmark starts on, not the take's first.
                let markPoster = VideoStore.bookmarkThumbnailName(attemptID: take.id, start: mark.start)
                list.append(Item(id: mark.id, take: take, thumbnail: markPoster, mark: mark))
            }
        }
        items = list
        videoCount = takes.count
    }

    private func remove(_ take: Attempt) {
        take.deletedAt = Date()
        try? modelContext.save()
        reload()
        if items.isEmpty { opened = nil }
    }

    /// A video's poster, or a bookmark's: the same poster marked as a bookmark in the
    /// corner, with its note along the bottom.
    @ViewBuilder private func tile(_ item: Item) -> some View {
        if let mark = item.mark {
            BookmarksView.tile(thumbnail: item.thumbnail, text: mark.text,
                               source: (item.take.videoURL, mark.start))
        } else {
            PosterTile(thumbnail: item.thumbnail)
        }
    }
}

/// The Photos library's title: big, bold and pinned top-left over the grid, with the
/// count under it and an optional glass button on the right, level with the title.
/// Hosted in `safeAreaBar(edge: .top)`, so the scroll view draws the system's own soft
/// scroll-edge effect behind it — the same dim-and-soften as Photos.
struct LibraryTitle<Accessory: View>: View {
    let title: String
    /// Left out where the number is noise, as on Sessions.
    let count: Int?
    let noun: String
    @ViewBuilder var accessory: Accessory

    var body: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 0) {
                Text(title)
                    .font(.system(size: 40, weight: .bold))
                if let count, count > 0 {
                    Text("\(count.formatted()) \(count == 1 ? noun : noun + "s")")
                        .font(.system(size: 17, weight: .semibold).monospacedDigit())
                }
            }
            Spacer(minLength: 0)
            // Centred on the title line, as Photos' Select is.
            accessory.frame(height: 48)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 16)
        .padding(.top, 4)
        .padding(.bottom, 8)
    }
}

extension LibraryTitle where Accessory == EmptyView {
    init(title: String, count: Int?, noun: String) {
        self.init(title: title, count: count, noun: noun) { EmptyView() }
    }
}

/// The Library tab: every video, in its own navigation stack.
struct VideosTab: View {
    let sessions: [ClimbSession]
    var isActive = true

    var body: some View {
        NavigationStack { AllVideosView(sessions: sessions, isActive: isActive).tabRoot(.videos) }
    }
}

/// One square of a library grid. Draws the poster straight away when it is already
/// decoded, and otherwise fetches it off the main thread, so a fast flick through
/// hundreds of videos never waits on the disk mid-frame.
struct PosterTile: View {
    /// The poster's file name — a plain value, so drawing a tile reads nothing from
    /// the store.
    let thumbnail: String?
    /// For a bookmark: the video and moment to render the poster from, the first time,
    /// when its file is not there yet.
    var source: (video: URL?, start: TimeInterval)? = nil
    @State private var image: UIImage?

    init(thumbnail: String?, source: (video: URL?, start: TimeInterval)? = nil) {
        self.thumbnail = thumbnail
        self.source = source
        _image = State(initialValue: VideoStore.cachedThumbnail(named: thumbnail))
    }

    init(take: Attempt) { self.init(thumbnail: take.thumbnailFilename) }

    var body: some View {
        Color.white.opacity(0.06)
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                if let image {
                    Image(uiImage: image).resizable().scaledToFill()
                }
            }
            .clipped()
            .task(id: thumbnail) {
                guard image == nil else { return }
                if let source {
                    image = await VideoStore.loadThumbnail(named: thumbnail,
                                                           renderingFrom: source.video, at: source.start)
                } else {
                    image = await VideoStore.loadThumbnail(named: thumbnail)
                }
            }
    }
}

/// A flag that can change without redrawing the view that holds it.
final class StaleFlag {
    var value = false
}
