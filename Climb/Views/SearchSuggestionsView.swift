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
    /// The kind being browsed, written here when a row is tapped.
    @Binding var scope: SearchResult.Kind?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                // The page's own heading rather than a navigation title: this page
                // arrives under the list's bar and leaves again, and a title that
                // animated in and out of the bar with it would be the same slide the
                // whole change is here to stop.
                Text("Suggested")
                    .font(.largeTitle.weight(.bold))
                    .foregroundStyle(Color.paper)
                    .padding(.bottom, 14)

                card
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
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
                Button { scope = kind } label: { row(kind) }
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

    /// One colour each, and this is the one card in the app where four of them side by
    /// side is right: nothing else is on the screen, they are not competing to be looked
    /// at, and the colour is doing the only job colour ever does here — telling the
    /// kinds apart at a glance so a row is read as a shape rather than as a word.
    ///
    /// Tape's red and blue rather than the analytical pair. These are labels for kinds
    /// of thing, not verdicts, and `Readiness.low` means *back off* — spending it on
    /// the word "Sessions" would be the accent's mistake made in red.
    ///
    /// The bubble and the target are both `focusYellow`, and that is not a slip. They
    /// are the two marks Crux makes on your own writing — a clip you cut, a focus you
    /// set — and they are the accent everywhere else in the app. Drawing either one in
    /// a tape colour here would make it a different mark from the one on the page. The
    /// glyphs are what tell them apart, which is what glyphs are for.
    private func tint(_ kind: SearchResult.Kind) -> Color {
        switch kind {
        case .session: Color(ClimbTint.Swatch.red.color)
        case .climb: Color(ClimbTint.Swatch.blue.color)
        case .clip, .focus: .focusYellow
        }
    }

    private func row(_ kind: SearchResult.Kind) -> some View {
        HStack(spacing: 0) {
            Image(systemName: kind.symbol)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(tint(kind))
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
