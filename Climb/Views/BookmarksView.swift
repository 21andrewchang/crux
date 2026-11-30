import SwiftData
import SwiftUI

/// Every bookmark across every session in one grid, its own tab beside Library, oldest at the top and newest at
/// the bottom, opening scrolled to the bottom — the same as Videos.
///
/// A bookmark is a note line on an attempt that opens with a clock ("0:12 fell here",
/// or "0:12-0:15" for a stretch). Tapping one opens the whole attempt, parked and
/// playing from that moment.
struct BookmarksView: View {
    @Environment(\.modelContext) private var modelContext
    let sessions: [ClimbSession]
    /// Whether the Bookmarks tab is the one showing — when to look again.
    var isActive = true

    /// Read off the store once per load, as Library's tiles are: scrolling never
    /// fetches, faults or parses a note.
    /// Set by any save while away; read without redrawing anything.
    @State private var stale = StaleFlag()
    @State private var loaded: [Bookmark] = []
    @State private var opened: Bookmark?
    @State private var stopwatch = StopwatchModel()
    /// Only on first opening: coming back from a video keeps where you were.
    @State private var settled = false

    struct Bookmark: Identifiable, Hashable {
        let attempt: Attempt
        let ordinal: Int
        let start: TimeInterval
        /// Where the clip ends, for a note that marks out a stretch; nil for a moment.
        var end: TimeInterval? = nil
        let text: String
        var thumbnail: String? = nil
        var id: String { "\(attempt.id)-\(start)" }
    }

    /// Oldest attempt first, and through one attempt in the order of its clock.
    private var marks: [Bookmark] {
        var all: [Bookmark] = []
        for session in sessions {
            let takes = session.liveAttempts.sorted { $0.createdAt < $1.createdAt }
            for (index, take) in takes.enumerated() {
                all += Self.bookmarks(in: take, ordinal: index + 1)
            }
        }
        return all.sorted(by: Self.earlier)
    }

    private static func earlier(_ a: Bookmark, _ b: Bookmark) -> Bool {
        if a.attempt.createdAt != b.attempt.createdAt {
            return a.attempt.createdAt < b.attempt.createdAt
        }
        return a.start < b.start
    }

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 2), count: 3)
    private static let end = "end"

    var body: some View {
        let marks = loaded
        // No `scrollPosition` binding, as on Library: its write-backs ran this body
        // again mid-scroll.
        ScrollViewReader { proxy in
            ScrollView {
                LazyVGrid(columns: columns, spacing: 2) {
                    ForEach(marks) { mark in
                        Button { opened = mark } label: { tile(mark) }
                            .buttonStyle(.plain)
                            // A firm press offers the clip itself, not the whole attempt.
                            .contextMenu {
                                Button("Save to Photos", systemImage: "square.and.arrow.down") {
                                    Self.saveClip(mark)
                                }
                            }
                            .id(mark.id)
                    }
                }
                // Clear of the tab bar, the same as Videos.
                // An empty strip with an id, so the first scroll lands at the true end,
                // clearance and all, not on the last row's lower edge.
                Color.clear
                    .frame(height: 58)
                    .id(Self.end)
            }
            .defaultScrollAnchor(.bottom)
            .onChange(of: marks.last?.id) { _, last in
                // A lazy grid only guesses the height of rows it has not drawn, so the
                // anchor alone stops short of the end. Once, go to the true bottom.
                guard !settled, let last else { return }
                settled = true
                Task {
                    proxy.scrollTo(Self.end, anchor: .bottom)
                    try? await Task.sleep(for: .milliseconds(50))
                    proxy.scrollTo(Self.end, anchor: .bottom)
                }
            }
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
            if marks.isEmpty {
                Text("No bookmarks yet")
                    .font(.system(size: 15))
                    .foregroundStyle(Color.dim)
            }
        }
        // The title floats over the grid, which scrolls under it, as in Photos.
        .safeAreaBar(edge: .top) {
            LibraryTitle(title: "Bookmarks", count: marks.count, noun: "Bookmark")
        }
        .toolbar(.hidden, for: .navigationBar)
        // The standard attempt feed, one page per bookmark: back swipe to leave,
        // swipe up for the next bookmark, two fingers to zoom.
        .navigationDestination(item: $opened) { mark in
            AttemptFeedView(
                items: marks.map {
                    AttemptFeedView.Item(take: $0.attempt, startAt: $0.start, id: $0.id,
                                         thumbnail: $0.thumbnail)
                },
                start: mark.id,
                stopwatch: stopwatch,
                onRemove: remove,
                onDone: { opened = nil }
            )
            .toolbarBackground(.hidden, for: .navigationBar)
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private func remove(_ take: Attempt) {
        take.deletedAt = Date()
        try? modelContext.save()
        reload()
        if loaded.isEmpty { opened = nil }
    }

    /// The bookmark's stretch of video, saved to Photos on its own. A note that marks
    /// a single moment saves a few seconds around it.
    static func saveClip(_ mark: Bookmark) {
        guard let url = mark.attempt.videoURL else { return }
        let duration = mark.attempt.videoDuration
        let from: TimeInterval, to: TimeInterval
        if let end = mark.end, end > mark.start {
            (from, to) = (mark.start, end)
        } else {
            (from, to) = (max(0, mark.start - 2), mark.start + 3)
        }
        let upper = duration > 0 ? min(to, duration) : to
        Task { await PhotoLibraryExport.saveClip(videoAt: url, from: from, to: upper) }
    }

    private func reload() {
        stale.value = false
        loaded = marks.map { mark in
            var mark = mark
            mark.thumbnail = mark.attempt.thumbnailFilename
            return mark
        }
    }

    private func tile(_ mark: Bookmark) -> some View {
        Self.tile(thumbnail: mark.thumbnail, text: mark.text)
    }

    /// A bookmark's tile: the attempt's poster, the bookmark in the corner and the
    /// note's words along the bottom. Library draws these inline after each video.
    static func tile(thumbnail: String?, text: String,
                     source: (video: URL?, start: TimeInterval)? = nil) -> some View {
        PosterTile(thumbnail: thumbnail, source: source)
            // Marked as a bookmark in the corner; the clock is left out, since the
            // feed opens playing from it anyway.
            .overlay(alignment: .topLeading) {
                Image(systemName: "bookmark.fill")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(Color.bookmark)
                    .shadow(color: .black.opacity(0.6), radius: 3)
                    .padding(8)
            }
            .overlay(alignment: .bottomLeading) {
                if !text.isEmpty {
                    Text(text)
                        .font(.system(size: 16, weight: .semibold))
                        .lineLimit(2)
                        .foregroundStyle(.white)
                        .padding(8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(LinearGradient(colors: [.clear, .black.opacity(0.7)],
                                                   startPoint: .top, endPoint: .bottom))
                }
            }
    }

    /// The attempt's bookmarks: each note line that opens with a clock, with the
    /// words that follow it.
    static func bookmarks(in attempt: Attempt, ordinal: Int) -> [Bookmark] {
        attempt.notes.split(separator: "\n", omittingEmptySubsequences: true).compactMap { line in
            let text = String(line)
            let ns = text as NSString
            guard let match = NoteTimestamp.regex.firstMatch(
                in: text, range: NSRange(location: 0, length: ns.length)) else { return nil }
            let token = ns.substring(with: match.range)
            let rest = ns.substring(from: match.range.upperBound)
                .trimmingCharacters(in: .whitespaces)
            return Bookmark(attempt: attempt, ordinal: ordinal,
                            start: NoteTimestamp.seconds(from: token),
                            end: NoteTimestamp.end(from: token), text: rest)
        }
    }
}
