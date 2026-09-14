import SwiftData
import SwiftUI
import UIKit

/// The notes list: one row per session, newest first.
///
/// The record, and only the record. It was the app's front door until `TodayView` took
/// that over, and losing the job of being the first screen is what let it go back to
/// being one thing: everything on it now is something that already happened. The week
/// you are in, the search field and the profile all belong to the page in front of this
/// one, and what is left is a list — which is what you came here for.
///
/// It is reached by pressing the block of squares on the Today page, and that is the
/// only way in: the block is a picture of this list, so pressing it to open the list is
/// the same gesture as looking closer.
struct SessionListView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \ClimbSession.createdAt, order: .reverse) private var sessions: [ClimbSession]

    var body: some View {
        Group {
            if sessions.isEmpty {
                emptyState
            } else {
                list
            }
        }
        // Empty and inline: the page draws its own title as the first row of the list
        // so that readiness can sit on that line — see `list`.
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
    }

    /// Notes' list: rows sit in one rounded card on a plain black page, no separators.
    private var list: some View {
        List {
            // The page's own title row, drawn rather than left to the navigation bar.
            //
            // The bar's large title has no accessory slot — nothing can be put on that
            // line beside it — and readiness has to sit there: every row on the page
            // carries a readiness figure, so the key belongs to the page rather than
            // to any one part of it.
            Section {
                HStack(alignment: .firstTextBaseline) {
                    Text("Sessions")
                        .font(.largeTitle.weight(.bold))
                        .foregroundStyle(Color.paper)
                    Spacer(minLength: 12)
                    LegendKey(Readiness.high, "Readiness")
                }
                // Level with the card under it, so the page has one left edge all the
                // way down.
                .listRowInsets(EdgeInsets(top: 4, leading: 20, bottom: 2, trailing: 20))
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            }
            // One run, newest first. The list used to break at the top of the week and
            // draw the live one in a card of its own with the bars above it; that
            // reading moved to the Today page, and what is left has no reason to be cut
            // in two — a session from Monday and a session from last Monday are the
            // same kind of thing, which is a session that has already happened.
            card(sessions: sessions)
        }
        // Plain rather than `.insetGrouped`: the card is drawn per row now (see
        // `cardFill`), and a grouped list would only put its own back underneath.
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Color.black)
    }

    /// The card of session rows.
    ///
    /// No heading over it any more. It had one while there were two cards and the
    /// reader needed telling which was which; with one run there is nothing to tell
    /// apart, and a label saying "History" over the only list on a page called Sessions
    /// is a word doing no work.
    private func card(sessions rows: [ClimbSession]) -> some View {
        Section {
            // A little air off the title, taking the place the heading used to hold.
            Color.clear
                .frame(height: 10)
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            ForEach(Array(rows.enumerated()), id: \.element.id) { index, session in
                NavigationLink {
                    SessionDetailView(session: session)
                } label: {
                    row(for: session)
                }
                .listRowSeparator(.hidden)
                // The block's own air, top and bottom, rather than each row's.
                //
                // A row carries 4 points of its own either side, which put the first
                // title 4 points under the card's top edge while every line of text sat
                // 20 points in from its sides. The card read as clipped — the padding
                // was there horizontally and missing vertically. Twelve more on the ends
                // of the run takes both ends to 16, a little short of the sides on
                // purpose: matched exactly, the card looked padded rather than closed.
                // Nothing lands between two rows, so the rhythm down the middle of the
                // card is untouched.
                .listRowInsets(EdgeInsets(top: index == 0 ? 12 : 0,
                                          leading: 40,
                                          bottom: index == rows.count - 1 ? 12 : 0,
                                          trailing: 40))
                .listRowBackground(cardFill(at: index, of: rows.count))
            }
            .onDelete { delete($0, from: rows) }
        }
    }

    /// The card, drawn by the page rather than by the list.
    ///
    /// `.insetGrouped` builds a section's card out of more than one rectangle, and two
    /// of them do not always meet: a one-pixel crack opens between a pair of rows and
    /// the black page shows through it as a hairline across the middle of the list.
    /// Nothing a row can be told closes it — `listRowSeparator`, `listSectionSeparator`,
    /// a row background of its own, even one padded out past its own bounds, and none of
    /// it works because the gap falls *between* two rows and a row's background is
    /// clipped to the row. Snapping the grid above to whole pixels and pinning the rows
    /// to a whole-point height did not close it either; only taking the card off the
    /// list did.
    ///
    /// So the card is ours now: one rectangle per row, the ends of the run rounded, each
    /// drawn edge to edge in its own row. The fill, the radius and the inset are the ones
    /// `.insetGrouped` was already using, so the page looks exactly as it did.
    private func cardFill(at index: Int, of count: Int) -> some View {
        UnevenRoundedRectangle(
            topLeadingRadius: index == 0 ? Self.cardRadius : 0,
            bottomLeadingRadius: index == count - 1 ? Self.cardRadius : 0,
            bottomTrailingRadius: index == count - 1 ? Self.cardRadius : 0,
            topTrailingRadius: index == 0 ? Self.cardRadius : 0,
            style: .continuous
        )
        .fill(Color(uiColor: .secondarySystemGroupedBackground))
        .padding(.horizontal, 20)
    }

    private static let cardRadius: CGFloat = 16

    /// Title and date on one line, what the session came to under it.
    private func row(for session: ClimbSession) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(session.displayTitle)
                    .font(.headline)
                    .lineLimit(1)
                Text(session.createdAt.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()))
                    .font(.subheadline)
                    .foregroundStyle(.quaternary)
            }
            summary(of: session)
        }
        .padding(.vertical, 4)
    }

    /// What happened, rather than what was typed.
    ///
    /// The line under a title used to be the note's own first line, which is how a row
    /// ended up saying "Blue", or "No additional text" — the app admitting it had
    /// nothing while holding a clock, fourteen goes and an effort on every one of
    /// them. A session that ran answers in figures instead: the two numbers you would
    /// give if somebody asked how it went.
    ///
    /// Every attempt, filmed or not. `video.fill` is the mark an attempt already wears
    /// everywhere else — the record button in the session's toolbar, and the card an
    /// attempt turns into when you pick it up — so the row borrows it rather than
    /// inventing a second glyph for the same thing.
    ///
    /// Readiness leads, as a bolt — charge, which is the whole of what the check-in
    /// measures. It is the only figure here that is not a record of the session, and
    /// that is exactly why it goes first: it is what you turned up with, and the clock
    /// and the goes are what you did with it. The row reads in the order the day
    /// happened. It is also the one that survives a rest day, where there is no clock
    /// and no go but there was still a morning you took stock of — so leading with it
    /// keeps those rows from starting with a gap.
    ///
    /// Grey, like the two figures beside it. It was tried in the band's own colour and
    /// the list came out wrong: a page of rows each carrying a hue is a page with no
    /// hierarchy in it, and the colour a readiness score deserves it already gets on
    /// the check-in card, where it is a thing you are about to act on rather than a
    /// number in a record.
    ///
    /// A note with no figures at all falls back to its own first line — and to nothing
    /// if it has not got one. An empty row is quieter than a row saying it is empty.
    @ViewBuilder
    private func summary(of session: ClimbSession) -> some View {
        let goes = session.liveAttempts.count
        let readiness = session.readiness
        if session.didTrain || readiness != nil {
            HStack(spacing: 12) {
                if let readiness { stat("bolt.fill", "\(readiness)") }
                if session.didTrain {
                    stat("clock", session.duration().spanString)
                    if goes > 0 { stat("video.fill", "\(goes)") }
                }
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)
        } else if let text = session.bodyPreview {
            Text(text)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }

    /// One figure with its mark in front of it. The glyph carries the noun, so the
    /// number is left to be a number.
    private func stat(_ symbol: String, _ value: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: symbol)
                .imageScale(.small)
            Text(value)
        }
    }

    /// What the page says with nothing on it — which is only ever what is left after
    /// the last session is deleted, since this page cannot be reached at all until
    /// there is a block of squares on the Today page to press. So it states the fact
    /// and offers nothing: compose lives one page back, where every other way of
    /// starting a session already is.
    private var emptyState: some View {
        ContentUnavailableView {
            Label {
                Text("No Sessions")
                    .font(.system(size: 28, weight: .bold))
                    .foregroundStyle(Color.paper)
            } icon: {
                Image(systemName: "square.and.pencil")
                    .foregroundStyle(Color.paper.opacity(0.3))
            }
        }
        .background(Color.black)
        // Up off the centre line. Dead centre puts the words in the middle of the
        // glass, which is where a thumb rests rather than where the eye lands first.
        .offset(y: -56)
    }

    /// Indexes are into the card's own rows.
    private func delete(_ offsets: IndexSet, from rows: [ClimbSession]) {
        for index in offsets {
            let session = rows[index]
            session.attemptList.forEach(VideoStore.delete)
            modelContext.delete(session)
        }
        try? modelContext.save()
    }
}
