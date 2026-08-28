import SwiftUI
import UIKit

/// What the search field turns the list into.
///
/// Not a shorter list of sessions — the things themselves. A climb, then a clip, each
/// said where it was written and each opening at exactly that place: a climb opens the
/// page it is named on, a clip opens its attempt parked at the moment it marks.
/// Sessions come last, because the field is far more often used to find something
/// inside a note than to find a note.
///
/// And drawn the way the note draws them. A climb here is the dot, the name and the
/// goes under it — the same components the page is built from, on the same black, at
/// the same measurements — so finding a problem and reading it are the same picture.
/// The results used to be four `.insetGrouped` cards of two-line rows, which is a
/// second, worse rendering of a note the app already knows how to draw.
struct SearchResultsView: View {
    let terms: SearchTerms
    let results: [SearchResult]
    /// The kind being browsed, when the page was reached by tapping a suggestion
    /// rather than by typing. Drawn as one row at the top that puts it back.
    @Binding var scope: SearchResult.Kind?

    /// Where a tap is sending us. Held here rather than hung off a `NavigationLink`
    /// per row: a go's card has its own gestures — the two halves of it — and a link
    /// wrapped round one swallows them, so every tap on this page opens the note the
    /// same way, by naming the place it wants.
    @State private var going: Destination?

    /// Hashed on its id alone — what it carries is a session and a place inside it,
    /// neither of which is worth teaching to hash, and the id already names the row
    /// that was tapped.
    private struct Destination: Hashable {
        let id: String
        let session: ClimbSession
        let opening: SessionOpening

        static func == (a: Destination, b: Destination) -> Bool { a.id == b.id }
        func hash(into hasher: inout Hasher) { hasher.combine(id) }
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                if let scope { scopeBar(scope) }
                ForEach(SearchResult.Kind.allCases, id: \.self) { kind in
                    let rows = results.filter { $0.kind == kind }
                    if !rows.isEmpty {
                        header(kind.title)
                        ForEach(rows) { result in
                            group(result)
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            // Clear of the floating bottom bar and the search field under it.
            .padding(.bottom, 140)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Color.ink)
        .navigationDestination(item: $going) { destination in
            SessionDetailView(session: destination.session, opening: destination.opening)
        }
    }

    /// What is being looked through, and the way out of it. Only up when a suggestion
    /// put it there — a query typed into the open field is looking through everything
    /// and has nothing to say here.
    private func scopeBar(_ kind: SearchResult.Kind) -> some View {
        Button { scope = nil } label: {
            HStack(spacing: 7) {
                Image(systemName: kind.symbol)
                    .font(.system(size: 12, weight: .semibold))
                Text(kind.title)
                    .font(.subheadline.weight(.medium))
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(Color.dim)
            }
            .foregroundStyle(Color.paper)
            .padding(.leading, 12)
            .padding(.trailing, 10)
            .frame(height: 32)
            .background(Color.raise, in: .capsule)
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .padding(.top, 8)
    }

    private func header(_ title: String) -> some View {
        Text(title)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Color.dim)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 28)
            .padding(.bottom, 4)
    }

    @ViewBuilder
    private func group(_ result: SearchResult) -> some View {
        switch result.kind {
        case .climb: climbGroup(result)
        case .clip: clipGroup(result)
        case .focus: focusGroup(result)
        case .session: sessionRow(result)
        }
    }

    // MARK: A climb

    /// A climb as the note has it: the tape dot, the name, and the goes stacked under
    /// it. No card behind any of it and no second copy of the facts the rows already
    /// carry — the goes *are* the attempt count, so the trailing edge of the name says
    /// the one thing the note itself never has to, which is which session this is.
    ///
    /// The gaps are the page's own numbers rather than numbers chosen to look like
    /// them, so a climb read here and the same climb read in the note are the same
    /// object at the same size.
    private func climbGroup(_ result: SearchResult) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                going = Destination(id: result.id, session: result.session,
                                    opening: SessionOpening(tab: result.tab,
                                                            reveal: result.climbName.map(NoteReveal.climb)))
            } label: {
                heading(result, marksName: true)
            }
            .buttonStyle(.plain)

            ForEach(result.attempts) { go in
                if let attempt = result.session.attempt(with: go.id), attempt.deletedAt == nil {
                    attemptRow(attempt, ordinal: go.ordinal, in: result)
                        .padding(.top, go.id == result.attempts.first?.id
                                 ? SessionBlockGap.climbToGo
                                 : AttemptBlockView.stackedGap)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        // The end of a group, the same break the page leaves between one problem and
        // the next.
        .padding(.bottom, SessionBlockGap.endOfGroup)
    }

    /// The heading row every result stands under, component for component the one on
    /// the page — `ClimbDotView` at the same lead and gutter, the name in `headerFont`
    /// at the same ink — with the note's attempt count swapped for where this was
    /// climbed. A go filed under no climb carries the session's own name and no dot,
    /// which is what the page would show it as too.
    ///
    /// The name is marked only when the name is what answered. A clip found under Blue
    /// 3 was found by its words, and marking the heading as well would say the climb
    /// was the answer when the line below it is.
    private func heading(_ result: SearchResult, marksName: Bool) -> some View {
        HStack(alignment: .center, spacing: 0) {
            if let climbName = result.climbName {
                ClimbDotView(name: climbName)
                    .padding(.leading, ClimbDot.lead)
                    .padding(.trailing, ClimbDot.gutter - ClimbDot.side - ClimbDot.lead)
            }

            Text(marksName ? terms.marked(result.text) : AttributedString(result.text))
                .font(Font(NoteDocument.headerFont))
                .foregroundStyle(Color.paper.opacity(NoteDocument.headerTintAlpha))
                .lineLimit(1)
                .layoutPriority(1)

            Spacer(minLength: 10)

            // The count's own slot, size and grey — a climb found is being told apart
            // from the other five times you climbed it, and the session is what tells
            // them apart. Truncates before the name does.
            Text(result.context)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Color.dim)
                .lineLimit(1)
                .truncationMode(.tail)
        }
        .contentShape(.rect)
    }

    // MARK: A clip

    /// A clip as the note has it, which means not as a line on its own: the whole go it
    /// was written on, its clips open under it, and the words you typed marked in the
    /// one that answered.
    ///
    /// A clip pulled out by itself is a sentence with its subject removed. "Hip in,
    /// then reach" is worth finding because of what it sat on — the third go, at Limit,
    /// with two clips before it saying what went wrong — and a row carrying the words
    /// and a breadcrumb hands back the sentence and throws away the reason it was
    /// written. So the answer is the attempt, drawn by the page's own component, and
    /// the mark says which line inside it you came for.
    private func clipGroup(_ result: SearchResult) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                going = Destination(id: result.id, session: result.session, opening: result.opening)
            } label: {
                heading(result, marksName: false)
            }
            .buttonStyle(.plain)

            if let go = result.attempts.first,
               let attempt = result.session.attempt(with: go.id), attempt.deletedAt == nil {
                AttemptBlockView(
                    attempt: attempt,
                    ordinal: go.ordinal,
                    // Never folded: the clips are the answer, and an answer you have to
                    // open is not one.
                    isFolded: false,
                    onTap: { open(attempt, in: result, at: nil) },
                    onToggleFold: { open(attempt, in: result, at: nil) },
                    onSeek: { open(attempt, in: result, at: $0) },
                    highlight: terms,
                    topGap: SessionBlockGap.climbToGo)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.bottom, SessionBlockGap.endOfGroup)
    }

    /// The note, opened on the go — and on the moment inside it, when a clip's own
    /// clock was what was tapped.
    private func open(_ attempt: Attempt, in result: SearchResult, at start: TimeInterval?) {
        going = Destination(id: "\(result.id)-\(attempt.id)-\(start ?? -1)",
                            session: result.session,
                            opening: SessionOpening(tab: result.tab,
                                                    reveal: .attempt(attempt.id),
                                                    attemptID: attempt.id,
                                                    start: start))
    }

    /// One go, drawn by the page's own row. Folded and told it has nothing written on
    /// it: the clips under an attempt are their own kind of result, found and shown
    /// under Clips, and unrolling them here would answer the same query twice.
    private func attemptRow(_ attempt: Attempt, ordinal: Int, in result: SearchResult) -> some View {
        AttemptRowView(
            snapshot: AttemptSnapshot(ordinal: ordinal,
                                      duration: attempt.videoDuration,
                                      notes: attempt.notes,
                                      thumbnail: attempt.thumbnailURL.flatMap { UIImage(contentsOfFile: $0.path) },
                                      effort: attempt.effort),
            hasNotes: false,
            notesFolded: true,
            onTap: { open(attempt, in: result, at: nil) },
            onToggleFold: { open(attempt, in: result, at: nil) })
        .clipShape(.rect(cornerRadius: AttemptRowView.cardRadius, style: .continuous))
    }

    // MARK: A focus

    /// A focus under the climb it was written about, drawn as the card it is on the
    /// page: the target mark, the words, on its own tinted ground. The same shape as a
    /// climb's result and a clip's — a name with the thing itself under it.
    private func focusGroup(_ result: SearchResult) -> some View {
        Button {
            going = Destination(id: result.id, session: result.session, opening: result.opening)
        } label: {
            VStack(alignment: .leading, spacing: 0) {
                heading(result, marksName: false)
                focusCard(result.words ?? "")
                    .padding(.top, SessionBlockGap.climbToGo)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .padding(.bottom, SessionBlockGap.endOfGroup)
    }

    private func focusCard(_ words: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "target")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Color.focusYellow)
                .frame(height: NoteDocument.quoteFont.lineHeight)

            Text(terms.marked(words))
                .font(Font(NoteDocument.quoteFont))
                .foregroundStyle(Color.paper)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, AttemptRowView.cardPadding)
        .padding(.vertical, 10)
        .background(Color.focusYellow.opacity(0.10),
                    in: .rect(cornerRadius: AttemptRowView.cardRadius, style: .continuous))
    }

    // MARK: A session, still to be redrawn

    private func sessionRow(_ result: SearchResult) -> some View {
        Button {
            going = Destination(id: result.id, session: result.session, opening: result.opening)
        } label: {
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 7) {
                    Text(terms.marked(result.text))
                        .font(.headline)
                        .foregroundStyle(Color.paper)
                        .lineLimit(1)
                    Spacer(minLength: 6)
                    if let trailing = result.trailing {
                        Text(trailing)
                            .font(.subheadline)
                            .foregroundStyle(Color.dim)
                    }
                }
                Text(result.context)
                    .font(.subheadline)
                    .foregroundStyle(Color.dim)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 8)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

}

extension SearchTerms {
    /// The words that were typed, marked where they landed. `searchMark` rather than
    /// the accent: a query is you talking, and the accent is the app. A band and
    /// nothing else — no weight change — so the line still reads as the line it is with
    /// the query pointed at inside it, and nothing reflows as you type.
    ///
    /// Here rather than in the results view because the note's own components draw
    /// marked text too: a clip found by search is drawn by `ClipLineView`, the same
    /// object that draws it on the page, so the marking has to be something that can be
    /// handed to it.
    func marked(_ text: String) -> AttributedString {
        var attributed = AttributedString(text)
        for range in ranges(in: text) {
            guard let lower = AttributedString.Index(range.lowerBound, within: attributed),
                  let upper = AttributedString.Index(range.upperBound, within: attributed) else { continue }
            attributed[lower..<upper].foregroundColor = .paper
            attributed[lower..<upper].backgroundColor = Color.searchMark
        }
        return attributed
    }
}

/// The page's vertical gaps, borrowed by anything that draws a note's rows outside the
/// note. The table itself lives in `SessionBlockView` and is private to it; these are
/// the two joins search reproduces, named once here rather than as loose numbers.
enum SessionBlockGap {
    /// A climb's name to its first go.
    static let climbToGo: CGFloat = 9
    /// A climb's last go to whatever comes next.
    static let endOfGroup: CGFloat = 25
}

private extension SearchResult {
    /// Where the note this result came from should open — the page, the thing on it,
    /// and for a clip the attempt and moment it marks.
    var opening: SessionOpening {
        SessionOpening(tab: tab, reveal: reveal, attemptID: attemptID, start: start)
    }

    /// The place in the note this result stands for. A session found by its own name
    /// is the one result that is not a place inside a note: it opens as a note does.
    var reveal: NoteReveal? {
        switch kind {
        case .climb: climbName.map(NoteReveal.climb)
        case .clip: attemptID.map(NoteReveal.attempt)
        case .focus: words.map(NoteReveal.line)
        case .session: nil
        }
    }
}
