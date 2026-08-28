import SwiftUI

/// The search page with nothing typed in it yet.
///
/// A page, not a state of the list. Search used to swap the list's rows for results
/// underneath the same navigation title on the same ground, which read as the list
/// jumping rather than as somewhere else arriving — you could not tell whether the
/// page had changed or simply moved. Notes solves it by leaving: the notes go, and a
/// page headed "Suggested" takes their place. So does this.
///
/// What it offers are the four things there are, widest first: the sessions, the
/// problems in them, the clips written on the goes, and what you told yourself to try
/// next.
struct SearchSuggestionsView: View {
    /// What the field is filtered by. A tapped row goes in here and the field draws it
    /// as a token — which is what makes the choice undoable with the key your thumb is
    /// already on, and visible in the one place that says what is being searched.
    @Binding var tokens: [SearchResult.Kind]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                // The page's own heading rather than a navigation title: this page
                // arrives under the list's bar and leaves again, and a title that
                // animated in and out of the bar with it would be the same slide the
                // whole change is here to stop.
                //
                // And set as "Climbs" is, not as a large title. It names a run of rows
                // the same way every heading in search does, and the moment you type,
                // this heading is replaced by one of those — at a different size it
                // would read as the page changing rather than as the list under one
                // heading being swapped for the lists under others.
                SearchSectionHeader("Suggested")

                card
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 140)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Color.ink)
    }

    /// One card, hairlines between the rows and none above the first or below the last
    /// — the divider is a join, not an edge, and the card's own edge is the edge.
    private var card: some View {
        VStack(spacing: 0) {
            ForEach(Array(SearchResult.Kind.browsable.enumerated()), id: \.element) { index, kind in
                // Set, never appended: these are the kinds of thing there are, and
                // "climbs and focuses" is not a narrower question than either.
                Button { tokens = [kind] } label: { row(kind) }
                    .buttonStyle(.plain)
                if index < SearchResult.Kind.browsable.count - 1 {
                    Rectangle()
                        .fill(Color.hairline)
                        .frame(height: 1)
                        // Starts under the words, not under the mark: the marks read as
                        // a column, and a line drawn through it cuts the column up.
                        .padding(.leading, Self.glyphColumn)
                }
            }
        }
        .background(Color.raise, in: .rect(cornerRadius: 16, style: .continuous))
    }

    /// Where the words start, and so where a divider does.
    private static let glyphColumn: CGFloat = 56

    private func row(_ kind: SearchResult.Kind) -> some View {
        HStack(spacing: 0) {
            Image(systemName: kind.symbol)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(kind.tint)
                .frame(width: Self.glyphColumn)

            Text(kind.title)
                .font(.body)
                .foregroundStyle(Color.paper)

            Spacer(minLength: 8)
        }
        .frame(height: 52)
        .contentShape(.rect)
    }
}
