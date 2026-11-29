import SwiftData
import SwiftUI

/// Every attempt's video across every session in one grid, oldest at the top and the
/// newest at the bottom, opening scrolled to the bottom — the camera roll's order.
/// Tapping one opens the attempt feed there, with every video after it a swipe away.
struct AllVideosView: View {
    @Environment(\.modelContext) private var modelContext
    let sessions: [ClimbSession]
    @Binding var bookmarks: Bool
    /// Whether the Library tab is the one showing. The tab stays alive behind the
    /// others, so this, not `onAppear`, is what says it is time to look again.
    var isActive = true

    /// One tile's worth of plain values, read off the store once per load. Scrolling
    /// then never touches SwiftData: no fetch, no fault, no note parsed per frame —
    /// which, with 500 attempts, is what made the grid stutter.
    struct Item: Identifiable {
        let id: UUID
        let take: Attempt
        let thumbnail: String?
        let bookmarks: Int
    }

    @State private var items: [Item] = []
    @State private var opened: Attempt?
    @State private var stopwatch = StopwatchModel()
    /// Only on first opening: coming back from a video keeps where you were.
    @State private var settled = false

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 2), count: 3)

    var body: some View {
        // No `scrollPosition` binding: it writes back as the grid moves, and every
        // write ran this whole body again mid-scroll. A reader scrolls once and
        // stays out of the way.
        ScrollViewReader { proxy in
            ScrollView {
                LazyVGrid(columns: columns, spacing: 2) {
                    ForEach(items) { item in
                        Button { opened = item.take } label: { tile(item) }
                            .buttonStyle(.plain)
                            .id(item.id)
                    }
                }
                // Clear of the tab bar: scrolling to the bottom edge does not count the
                // bar's inset, so the last row would otherwise sit under it.
                .padding(.bottom, 58)
            }
            .defaultScrollAnchor(.bottom)
            .onChange(of: items.last?.id) { _, last in
                // A lazy grid only guesses the height of rows it has not drawn, so the
                // anchor alone stops short of the end. Once, go to the true bottom.
                guard !settled, let last else { return }
                settled = true
                #if DEBUG
                if ProcessInfo.processInfo.arguments.contains("-openLastVideo") {
                    FeedTrace.mark("open tapped")
                    opened = items.last?.take
                }
                #endif
                Task {
                    proxy.scrollTo(last, anchor: .bottom)
                    try? await Task.sleep(for: .milliseconds(50))
                    proxy.scrollTo(last, anchor: .bottom)
                }
            }
        }
        .onAppear(perform: reload)
        .onChange(of: isActive) { _, active in if active { reload() } }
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
            LibraryTitle(title: "Library", count: items.count, noun: "Video") {
                BookmarksToggle(on: $bookmarks)
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .navigationDestination(item: $opened) { take in
            AttemptFeedView(
                takes: items.map(\.take),
                start: take,
                stopwatch: stopwatch,
                onRemove: remove,
                onDone: { opened = nil }
            )
            .toolbarBackground(.hidden, for: .navigationBar)
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    /// Every live attempt, oldest first, with what its tile needs.
    private func reload() {
        items = sessions.flatMap(\.liveAttempts)
            .sorted { $0.createdAt < $1.createdAt }
            .map { take in
                Item(id: take.id, take: take, thumbnail: take.thumbnailFilename,
                     bookmarks: BookmarksView.bookmarks(in: take, ordinal: 0).count)
            }
    }

    private func remove(_ take: Attempt) {
        take.deletedAt = Date()
        try? modelContext.save()
        reload()
        if items.isEmpty { opened = nil }
    }

    /// The poster, with the attempt's bookmark count in the corner when it has any —
    /// marked the same way as the Bookmarks grid's tiles.
    private func tile(_ item: Item) -> some View {
        PosterTile(thumbnail: item.thumbnail)
            .overlay(alignment: .bottomTrailing) {
                if item.bookmarks > 0 {
                    HStack(spacing: 3) {
                        Image(systemName: "bookmark.fill")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(Color.bookmark)
                        Text("\(item.bookmarks)")
                            .font(.system(size: 12, weight: .semibold).monospacedDigit())
                            .foregroundStyle(.white)
                    }
                    .shadow(color: .black.opacity(0.6), radius: 2)
                    .padding(6)
                }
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

/// Videos' one switch: swaps the grid of every video for the grid of bookmarks and
/// back. Filled while bookmarks are showing.
struct BookmarksToggle: View {
    @Binding var on: Bool

    var body: some View {
        Button { on.toggle() } label: {
            Image(systemName: on ? "bookmark.fill" : "bookmark")
                .font(.system(size: 17, weight: .semibold))
                .contentTransition(.identity)
                .frame(width: 44, height: 44)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .circle)
        .sensoryFeedback(.selection, trigger: on)
        .accessibilityLabel(on ? "Show all videos" : "Show bookmarks")
    }
}

/// The Videos tab: every video, or with the bookmark button on, every bookmark. Both
/// grids stay alive once seen, so flipping back keeps each one's scroll position.
struct VideosTab: View {
    let sessions: [ClimbSession]
    var isActive = true
    @State private var bookmarks = false
    @State private var seenBookmarks = false

    var body: some View {
        ZStack {
            NavigationStack {
                AllVideosView(sessions: sessions, bookmarks: $bookmarks,
                              isActive: isActive && !bookmarks)
            }
                .opacity(bookmarks ? 0 : 1)
                .allowsHitTesting(!bookmarks)
                .accessibilityHidden(bookmarks)
            if seenBookmarks {
                NavigationStack {
                    BookmarksView(sessions: sessions, bookmarks: $bookmarks,
                                  isActive: isActive && bookmarks)
                }
                    .opacity(bookmarks ? 1 : 0)
                    .allowsHitTesting(bookmarks)
                    .accessibilityHidden(!bookmarks)
            }
        }
        .onChange(of: bookmarks, initial: true) { _, now in if now { seenBookmarks = true } }
        #if DEBUG
        .task {
            if ProcessInfo.processInfo.arguments.contains("-openBookmarks") { bookmarks = true }
        }
        #endif
    }
}

/// One square of a library grid. Draws the poster straight away when it is already
/// decoded, and otherwise fetches it off the main thread, so a fast flick through
/// hundreds of videos never waits on the disk mid-frame.
struct PosterTile: View {
    /// The poster's file name — a plain value, so drawing a tile reads nothing from
    /// the store.
    let thumbnail: String?
    @State private var image: UIImage?

    init(thumbnail: String?) {
        self.thumbnail = thumbnail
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
                image = await VideoStore.loadThumbnail(named: thumbnail)
            }
    }
}
