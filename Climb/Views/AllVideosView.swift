import SwiftData
import SwiftUI

/// Every attempt's video across every session in one grid, oldest at the top and the
/// newest at the bottom, opening scrolled to the bottom — the camera roll's order.
/// Tapping one opens the attempt feed there, with every video after it a swipe away.
struct AllVideosView: View {
    @Environment(\.modelContext) private var modelContext
    let sessions: [ClimbSession]

    @State private var opened: Attempt?
    @State private var stopwatch = StopwatchModel()
    @State private var position = ScrollPosition(edge: .bottom)
    /// Only on first opening: coming back from a video keeps where you were.
    @State private var settled = false

    private var takes: [Attempt] {
        sessions.flatMap(\.liveAttempts).sorted { $0.createdAt < $1.createdAt }
    }

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 2), count: 3)

    var body: some View {
        let takes = takes
        ScrollView {
            LazyVGrid(columns: columns, spacing: 2) {
                ForEach(takes) { take in
                    Button { opened = take } label: { tile(take) }
                        .buttonStyle(.plain)
                }
            }
            // Clear of the tab bar: scrolling to the bottom edge does not count the
            // bar's inset, so the last row would otherwise sit under it.
            .padding(.bottom, 58)
        }
        .defaultScrollAnchor(.bottom)
        .scrollPosition($position)
        // A lazy grid only guesses the height of rows it has not drawn, so the anchor
        // alone stops short of the end. Once it has laid out, go to the true bottom.
        .task {
            guard !settled else { return }
            settled = true
            position.scrollTo(edge: .bottom)
            try? await Task.sleep(for: .milliseconds(50))
            position.scrollTo(edge: .bottom)
        }
        .background(Color.black)
        .overlay {
            if takes.isEmpty {
                Text("No videos yet")
                    .font(.system(size: 15))
                    .foregroundStyle(Color.dim)
            }
        }
        // The title floats over the grid, which scrolls under it, as in Photos.
        .safeAreaBar(edge: .top) {
            LibraryTitle(title: "Videos", count: takes.count, noun: "Video")
        }
        .toolbar(.hidden, for: .navigationBar)
        .navigationDestination(item: $opened) { take in
            AttemptFeedView(
                takes: takes,
                start: take,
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
        if takes.isEmpty { opened = nil }
    }

    private func tile(_ take: Attempt) -> some View {
        Color.white.opacity(0.06)
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                if let image = VideoStore.thumbnail(for: take) {
                    Image(uiImage: image).resizable().scaledToFill()
                }
            }
            .clipped()
    }
}

/// The Photos library's title: big, bold and pinned top-left over the grid, with the
/// count under it. Hosted in `safeAreaBar(edge: .top)`, so the scroll view draws the
/// system's own soft scroll-edge effect behind it — the same dim-and-soften as Photos,
/// rather than a hand-rolled blur. An exception to the no-fade rule, Andrew's call.
struct LibraryTitle: View {
    let title: String
    let count: Int
    let noun: String

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title)
                .font(.system(size: 34, weight: .bold))
            if count > 0 {
                Text("\(count.formatted()) \(count == 1 ? noun : noun + "s")")
                    .font(.system(size: 17, weight: .semibold).monospacedDigit())
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 16)
        .padding(.top, 4)
        .padding(.bottom, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
