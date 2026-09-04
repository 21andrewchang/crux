import PostHog
import SwiftData
import SwiftUI
import UIKit

/// The notes list: one row per session, newest first.
struct SessionListView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \ClimbSession.createdAt, order: .reverse) private var sessions: [ClimbSession]
    @State private var newSession: ClimbSession?
    /// The session made but not yet opened: the check-in is over it, and it opens when
    /// the check-in is done with — answered or backed out of.
    @State private var checkingIn: ClimbSession?
    @State private var searchText = ""
    /// Whether the field itself has the keyboard. The search page is up whenever it
    /// does — before a word is typed — because that is the whole point of it being a
    /// page: tapping the field takes you somewhere, and somewhere arrives at once.
    @FocusState private var searchFocused: Bool
    /// The system's own "the search field is presented" flag, relayed out of the
    /// content by `SearchSessionReader`. This — not the focus — is what a search
    /// *session* is: the field stays expanded with its clear button after the keyboard
    /// is slid away, and the page has to stay with it. It ends when Cancel is pressed,
    /// which is the only signal that says so.
    @State private var searchPresented = false
    /// Whether that flag has ever been seen to be true. `\.isSearching` does not reach
    /// every host, and a page that hid itself on a value that is permanently false
    /// would never open at all — so it is only allowed to close the page once it has
    /// been observed working.
    @State private var trustsPresented = false
    /// The kind a tapped suggestion is walking through, carried in the search field
    /// itself as a token: it says what is being looked through in the one place that
    /// should say it, and backspace takes it off — select on the first press, gone on
    /// the second, which is the field's own behaviour and not something we implement.
    ///
    /// A list because that is the shape the field takes, never more than one long.
    @State private var tokens: [SearchResult.Kind] = []

    private var scope: SearchResult.Kind? { tokens.first }
    /// The global bottom bar's state; the bar itself floats over the whole
    /// navigation stack below, so it never re-enters or resets across pushes.
    @State private var barModel = BottomBarModel()
    /// Whether the profile is up — the quiz's answers drawn as one shape, read rather
    /// than walked into.
    @State private var showingProfile = false
    /// Whether the list itself is what is on screen. The card and the button that opens
    /// it belong to this page, and the overlay carrying them sits outside the
    /// navigation stack so it can cover the bars — which also means nothing takes it
    /// away on a push unless this does.
    @State private var isAtRoot = true

    /// The user's own sessions. The seeded walkthrough is not one of them — it belongs
    /// to onboarding, which opens it on its own and is the only place it is ever read —
    /// so the list never carries it.
    private var ownSessions: [ClimbSession] {
        sessions
    }

    private var isSearching: Bool {
        !searchText.trimmingCharacters(in: .whitespaces).isEmpty
    }

    private var terms: SearchTerms { SearchTerms(searchText) }

    /// What was typed, answered with the things themselves — the climbs, the clips and
    /// the lines that match, not the sessions they happen to be written in. A session
    /// is one of the four kinds of answer rather than the only one, because "blue v2"
    /// and "hip movement" are questions about a problem and about a clip, and handing
    /// back the note either was written in leaves the finding still to do.
    private var results: [SearchResult] {
        SessionSearch.results(for: searchText, in: ownSessions, only: scope)
    }

    /// Whether the search page is what is on screen — the field has the keyboard, or
    /// something has been typed into it, or a suggestion is being walked through.
    private var isSearchPageUp: Bool {
        if trustsPresented { return searchPresented }
        return searchFocused || isSearching || !tokens.isEmpty
    }

    /// Weeks run Monday to Sunday whatever the locale says, because that is how the
    /// list is read here: the week is the training block, and it starts on Monday.
    private var calendar: Calendar {
        var calendar = Calendar.current
        calendar.firstWeekday = 2
        return calendar
    }

    /// The two lists the page is. Not one card per week: a week you are not in is
    /// history, and forty of them stacked up is a filing cabinet rather than a list.
    /// What is live gets its own card; everything before it goes in one.
    private var weekStart: Date? {
        calendar.dateInterval(of: .weekOfYear, for: Date())?.start
    }

    /// This week's sessions, newest first — the query's order, kept.
    private var thisWeek: [ClimbSession] {
        guard let weekStart else { return ownSessions }
        return ownSessions.filter { $0.createdAt >= weekStart }
    }

    /// Everything before this week, in one run, newest first.
    private var history: [ClimbSession] {
        guard let weekStart else { return [] }
        return ownSessions.filter { $0.createdAt < weekStart }
    }

    var body: some View {
        NavigationStack {
            // The reader is a real child of the searched content rather than a
            // background hung off it: `\.isSearching` is published to the content, and
            // a background attached to the same view is not reliably that.
            ZStack {
                SearchSessionReader { presented in
                    searchPresented = presented
                    if presented { trustsPresented = true }
                }
                Group {
                // The goal card is pinned whatever else the list has in it, so an empty
                // list is still a list — with the emptiness said inside it, under the
                // card, rather than in place of the whole page. A search that finds
                // nothing is the one thing that replaces it: the card is not a result.
                if isSearchPageUp {
                    // Nothing typed and nothing picked: the page offers the three
                    // things there are to walk through rather than an empty list.
                    if !isSearching, tokens.isEmpty {
                        SearchSuggestionsView(tokens: $tokens)
                    } else {
                        let results = results
                        if results.isEmpty {
                            noResultsState
                        } else {
                            SearchResultsView(terms: terms, results: results)
                        }
                    }
                } else if ownSessions.isEmpty {
                    emptyState
                } else {
                    list
                }
                }
            }
            .onAppear { isAtRoot = true }
            .onDisappear { isAtRoot = false }
            // Straight off the paywall into a session. Paying is somebody saying they
            // want to use this, and the honest answer to that is the check-in, not a
            // list with one button on it: the first thing the app does with the money
            // is start the thing it was bought for.
            .task { startFirstSessionIfNeeded() }
            // Empty and inline: the page draws its own title as the first row of the
            // list so that readiness can sit on that line — see `list`.
            .navigationTitle("")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $searchText, tokens: $tokens, prompt: Text("Search")) { kind in
                Label(kind.title, systemImage: kind.symbol)
            }
            // The token takes the colour of the thing it stands for. The field draws a
            // token as its tint at full strength on a wash of the same colour, which is
            // exactly the pair we want and is why this is a tint rather than anything
            // set on the label — the label is ours to build, the chip behind it is not.
            //
            // It carries the caret and the Cancel button with it, and that is the good
            // part: while you are walking through the climbs, the field is the climbs'
            // colour. Nil with nothing picked, which puts the field back to standard.
            .tint(scope?.tint)
            // The system's own `\.isSearching` never reached us — it is published to
            // the searchable content, and a background hung off the same view is not
            // reliably that. The focus binding is the field itself and is never wrong.
            .searchFocused($searchFocused)
            .onChange(of: isSearchPageUp, initial: true) { _, up in
                // The timer capsule floats over this page from outside the stack, and
                // the active field runs under it — it stands down while the field is up.
                barModel.searchFieldFocused = up
                if !up { tokens = [] }
                if !up { searchPresented = false }
            }
            // PostHog: track when a search query is submitted
            .onChange(of: isSearching) { _, nowSearching in
                if nowSearching {
                    PostHogSDK.shared.capture("session_searched")
                }
            }
            .onDisappear {
                barModel.searchFieldFocused = false
                searchPresented = false
                tokens = []
            }
            .toolbar {
                // The profile opposite compose: the two things this page offers that
                // are not a session — read where you are, or start one.
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        showingProfile = true
                    } label: {
                        Label("Profile", systemImage: "person.crop.circle")
                    }
                }
                // Compose lives top-right — the same corner the ellipsis holds
                // inside a session — leaving the bottom bar to the search field
                // and the (globally rendered) timer capsule.
                ToolbarItem(placement: .topBarTrailing) {
                    Button(action: createSession) {
                        Label("New Session", systemImage: "square.and.pencil")
                    }
                }
                DefaultToolbarItem(kind: .search, placement: .bottomBar)
                // Invisible stand-in holding the timer capsule's slot open, so
                // the search field doesn't stretch under the capsule floating
                // above in the global overlay; it also takes the capsule's taps
                // here, since the bar band swallows touches aimed at overlays.
                // No spacer before it: the system's default item gap is the
                // same one it puts before the search field's cancel button.
                ToolbarItem(placement: .bottomBar) {
                    Button {
                        barModel.stopwatch.toggleMenu()
                    } label: {
                        // The system pads item labels ~14 per side inside the
                        // slot, so the label under-sizes by 28 to make the SLOT
                        // come out at the capsule's width — otherwise the
                        // search field runs shorter than it does against its
                        // own cancel button. The hit area is grown back out to
                        // cover the full slot.
                        // The extra 16 shortens the search field a touch
                        // beyond the slot-width match.
                        Color.clear
                            .frame(width: max(20, barModel.capsuleWidth - 28 + 16), height: 48)
                            .contentShape(Rectangle().inset(by: -14))
                    }
                    .buttonStyle(.plain)
                }
                .sharedBackgroundVisibility(.hidden)
            }
            .navigationDestination(item: $newSession) { session in
                SessionDetailView(session: session, startsEditing: true)
            }
            // Over everything, and before the note exists on screen: a session begins
            // with the check-in or it does not begin. A cover rather than a sheet —
            // there is nothing behind it worth seeing, and it is not something to put
            // half down.
            .fullScreenCover(item: $checkingIn) { session in
                CheckInFlow(
                    answers: session.checkIn,
                    ending: .startingSession,
                    onFinish: { answers in
                        session.checkIn = answers
                        session.updatedAt = Date()
                        try? modelContext.save()
                        open(session)
                    },
                    onSkip: { open(session) })
            }
        }
        .bottomBarHost(barModel)
        // The page goes soft under the card rather than only dark. Ramped rather than
        // switched: the blur comes up with the card and goes with it, so the list reads
        // as falling out of focus behind something arriving in front of it instead of
        // being replaced by a blurred copy of itself.
        .blur(radius: showingProfile ? 18 : 0)
        .animation(.easeOut(duration: 0.28), value: showingProfile)
        // Over the whole page, bars included: the card is a thing held up in front of
        // the list, not a panel inside it.
        .overlay {
            if isAtRoot {
                ProfileCard(isPresented: showingProfile) { showingProfile = false }
            }
        }
    }

    /// Notes' list: rows sit in rounded cards on a grouped background, no separators —
    /// this week in one card, everything before it in another.
    /// `.insetGrouped` already supplies Notes' exact fills — `systemGroupedBackground`
    /// behind, `secondarySystemGroupedBackground` for the card.
    private var list: some View {
        List {
            // The page's own title row, drawn rather than left to the navigation bar.
            //
            // The bar's large title has no accessory slot — nothing can be put on that
            // line beside it — and readiness has to sit there: it is the one key that
            // covers the whole page rather than the graph, since every row in both
            // cards carries a readiness figure and only the live week has bars. A key
            // in the week heading would have claimed a scope it does not have.
            //
            // So the system title goes inline and empty and this takes its place. The
            // cost is the back button on a pushed session, which reads "Back" now
            // instead of "Sessions"; the gain is a title line that can hold something.
            if !isSearching {
                Section {
                    HStack(alignment: .firstTextBaseline) {
                        Text("Sessions")
                            .font(.largeTitle.weight(.bold))
                            .foregroundStyle(Color.paper)
                        Spacer(minLength: 12)
                        LegendKey(Readiness.high, "Readiness")
                    }
                    // Level with the calendar and the week headings under it, so the
                    // page has one left edge all the way down.
                    .listRowInsets(EdgeInsets(top: 4, leading: 20, bottom: 2, trailing: 20))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                }
            }
            // Above the weeks and outside them, with no card under it and nothing said
            // about it. It is the year, and a panel drawn round it would make it a
            // widget on the page rather than the top of the page.
            //
            // A header rather than a row, and that is the whole trick. `.insetGrouped`
            // draws its rounded card behind every row it has, and clearing the row's
            // background does not take it away — what you get is the card still there
            // with its ends curving in over the first and last weeks of the year. A
            // section header is drawn straight onto the grouped background with no card
            // of its own, so the grid lands on the page instead of in a box, and still
            // scrolls away with the list the way a row would.
            if !isSearching, let cadence {
                Section {
                    CadenceCalendar(cadence: cadence)
                        // Level with the card edge, so the first week starts in line
                        // with the week headings and the navigation title.
                        .listRowInsets(EdgeInsets(top: 6, leading: 20, bottom: 6, trailing: 20))
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }
            }
            // The week you are in, then everything else. A card with nothing in it is
            // not drawn: an empty "This Week" is a reproach, and the list is a record
            // rather than a chart of what is missing.
            if !thisWeek.isEmpty {
                card("This Week", sessions: thisWeek, graph: true)
            }
            if !history.isEmpty {
                card("History", sessions: history)
            }
        }
        // Plain rather than `.insetGrouped`: the card is drawn per row now (see
        // `cardFill`), and a grouped list would only put its own back underneath.
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Color.black)
    }

    /// One titled card of session rows.
    ///
    /// The live week takes a graph between its heading and its card — on the page
    /// rather than inside the block, like the calendar at the top of the list. Both are
    /// readings taken *of* the sessions, and a chart sharing a card with them reads as
    /// the first row of the list, which is the one thing it is not. History does not get
    /// one: a graph of forty weeks folded together is not a week, and the whole argument
    /// of the chart is that a week is the frame.
    private func card(_ title: String, sessions rows: [ClimbSession], graph: Bool = false) -> some View {
        Section {
            weekHeading(title, legend: graph)
            if graph {
                WeekBars(days: WeekBars.days(of: rows, calendar: calendar))
                    // Six points inside the heading and the card edge below it, which
                    // are the same line. Flush with them read as tight — a bar is a
                    // shape rather than a line of text, and it wants a little air where
                    // a letter does not. Level with the row text inside the card (40)
                    // was the other extreme: that inset belongs to the card, and out
                    // here it only looked like padding the card left behind.
                    .listRowInsets(EdgeInsets(top: 4, leading: 26, bottom: 18, trailing: 26))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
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

    /// The week's name. A row rather than a section header, because a plain list pins
    /// its headers to the top as you scroll — and these are labels on a run of
    /// sessions, not signposts worth holding on screen.
    /// The live week carries the graph's key on the end of this line — see
    /// `WeekBars.Legend` for why it lives here rather than over the bars.
    private func weekHeading(_ title: String, legend: Bool = false) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.primary)
            if legend {
                Spacer(minLength: 12)
                WeekBars.Legend()
            }
        }
            .listRowInsets(EdgeInsets(top: 16, leading: 20, bottom: 8, trailing: 20))
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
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

    /// The year read off the sessions. Recomputed with the query rather than cached —
    /// it is three hundred and sixty-four lookups in a dictionary, and a cache would
    /// only have to be told when a session was written.
    private var cadence: Cadence? {
        Cadence.measure(ownSessions, calendar: calendar)
    }

    /// What the page says with nothing on it. The first session opens itself now — off
    /// the wall, straight into the check-in — so this is no longer the front door it was
    /// written as: it is what is left after the last session is deleted.
    /// Which makes it a prompt rather than a landing, and it is set as one.
    private var emptyState: some View {
        Button(action: createSession) {
            ContentUnavailableView {
                Label {
                    // Big, because there is nothing else here. The line was sized down
                    // to a caption when it sat above a white capsule that was the only
                    // thing worth pressing — with the capsule gone it is the thing being
                    // pressed, and a title is what a page with one thing on it says.
                    Text("Start Your First Session")
                        .font(.system(size: 28, weight: .bold))
                        .foregroundStyle(Color.paper)
                } icon: {
                    // Still faint. The mark says what the screen is; the words say what
                    // to do about it.
                    Image(systemName: "square.and.pencil")
                        .foregroundStyle(Color.paper.opacity(0.3))
                }
            } description: {
                // The whole block is the button, so the instruction is the affordance:
                // dimmed rather than lightened, because it is the footnote under the
                // title and not a second thing to decide between.
                Text("Tap to continue")
                    .font(.system(size: 17, weight: .regular))
                    .foregroundStyle(Color.paper.opacity(0.35))
            }
            // Nothing is drawn between the words and the touch, so the gaps between
            // them have to take the tap along with the glyphs.
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        // Up off the centre line. Dead centre puts the words in the middle of the
        // glass, which is where a thumb rests rather than where the eye lands first.
        .offset(y: -56)
    }

    private var noResultsState: some View {
        ContentUnavailableView.search(text: searchText)
    }

    /// The one session nobody asks for. Onboarding sets the flag as it hands over off
    /// the first-run wall, and this is the only place that reads it — so it fires once,
    /// on the launch that just came through the flow, and never again. Whether the list
    /// is empty is not asked here: the flag already means first run, and a debug pass
    /// through the flow with last week's sessions still on file should behave like the
    /// real thing rather than quietly skip the part being tested.
    private func startFirstSessionIfNeeded() {
        let onboarding = Onboarding.shared
        guard onboarding.startsFirstSession else { return }
        onboarding.startsFirstSession = false
        createSession()
    }

    /// Compose.
    private func createSession() {
        let session = ClimbSession()
        modelContext.insert(session)
        try? modelContext.save()
        // PostHog: track new session creation
        PostHogSDK.shared.capture("session_created", properties: [
            "total_sessions": ownSessions.count + 1,
        ])
        checkingIn = session
    }

    /// Fires once when a search query is first entered, so we know search is being used.
    private var searchQueryForTracking: String { searchText.trimmingCharacters(in: .whitespaces) }

    /// Puts the check-in away and opens the note behind it. The two are not swapped in
    /// one turn: dismissing a cover and pushing a destination in the same frame drops
    /// the push, so the note is opened once the cover has actually gone.
    private func open(_ session: ClimbSession) {
        // The check-in is the door into the session, so leaving it is the session
        // starting — whether the five questions were answered or walked past.
        session.startIfNeeded()
        try? modelContext.save()
        checkingIn = nil
        DispatchQueue.main.async { newSession = session }
    }

    /// Indexes are into the rows of one week's card, not the whole list.
    private func delete(_ offsets: IndexSet, from rows: [ClimbSession]) {
        for index in offsets {
            let session = rows[index]
            session.attemptList.forEach(VideoStore.delete)
            modelContext.delete(session)
        }
        try? modelContext.save()
    }
}
