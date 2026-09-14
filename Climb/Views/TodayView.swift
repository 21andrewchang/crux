import PostHog
import SwiftData
import SwiftUI
import UIKit

/// What the app opens on: today, and the block it is landing in.
///
/// The list was the front door for as long as there was only one thing to show, and it
/// stopped being the right one the moment the page started carrying readings as well as
/// records. Two different questions were sharing a screen: *what have I done* and *what
/// should I do now*. The list answers the first one well and is the wrong shape for the
/// second, because the answer to the second is never a list.
///
/// So this is the second question's page, and it is read top to bottom as a narrowing:
/// the last three months, then the week, then today. The frame closes in as you go
/// down, which puts the one thing you can still do something about at the bottom —
/// nearest the thumb, and last, so everything above it has already said what today is
/// landing in. The record is the block itself: press it and the months turn into the
/// list they are a picture of, which is the only navigation on the page that needed
/// inventing.
struct TodayView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \ClimbSession.createdAt, order: .reverse) private var sessions: [ClimbSession]

    /// The global bottom bar's state, hosted here: this is what holds the navigation
    /// stack, so the timer capsule floats over every page inside it and never
    /// re-enters or resets across a push.
    @State private var barModel = BottomBarModel()
    /// Whether the profile is up — the quiz's answers drawn as one shape, read rather
    /// than walked into. Held outside the stack so the card can cover the bars.
    @State private var showingProfile = false
    /// Whether the list is up. Pushed rather than switched: the block is a picture of
    /// the record and pressing it goes to the record, which is a place you come back
    /// from.
    @State private var showingSessions = false
    /// Which session's questions are up, and what finishing them means.
    @State private var checkIn: CheckInTarget?
    /// How many weeks back the week block is showing. Nought is the week you are in,
    /// and it is the horizontal scroll's own position — see `week`. Optional because
    /// that is the shape `scrollPosition(id:)` binds to: nil is the scroll saying it
    /// is between pages or has not settled, not a week.
    @State private var weeksAgo: Int? = 0
    /// The session being pushed to, and whether it lands with the keyboard up.
    ///
    /// The flag travels with the session rather than sitting beside it in its own
    /// piece of state. Two `@State` values set in the same breath and read by a
    /// destination closure is a thing that works until the day it does not, and what it
    /// costs when it goes wrong is the keyboard flying up over a session you opened to
    /// look at. Carried on the item, the destination cannot be built with one of them
    /// and not the other.
    @State private var opening: Opening?

    private struct Opening: Identifiable, Hashable {
        let session: ClimbSession
        /// True for a session just made — there is nothing in it yet, so the first
        /// thing you do is name it — and false for one picked back up, which you are
        /// opening to read as much as to add to.
        let editing: Bool
        var id: UUID { session.id }

        static func == (lhs: Opening, rhs: Opening) -> Bool { lhs.id == rhs.id && lhs.editing == rhs.editing }
        func hash(into hasher: inout Hasher) {
            hasher.combine(id)
            hasher.combine(editing)
        }
    }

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
    @State private var tokens: [SearchResult.Kind] = []

    /// Which session's questions are up, and what finishing them means. Starting a
    /// session ends on the note; amending today's reading ends where it began.
    private struct CheckInTarget: Identifiable {
        let session: ClimbSession
        let isNew: Bool
        var id: UUID { session.id }
    }

    /// Weeks run Monday to Sunday whatever the locale says: the week is the training
    /// block, and it starts on Monday. The same calendar the bars are built on.
    private var calendar: Calendar {
        var calendar = Calendar.current
        calendar.firstWeekday = 2
        return calendar
    }

    /// Today's session, if there is one — the most recent note written today, which is
    /// the query's order kept. It is what the readiness card reads and what tapping it
    /// amends; with none, the card is an invitation and tapping it starts one.
    private var todaySession: ClimbSession? {
        sessions.first { calendar.isDateInToday($0.createdAt) }
    }

    /// How far back there is anything to page to. The block stops at the week the first
    /// session was written in: past that is a run of empty weeks that never happened,
    /// and a chart that will scroll into them for ever is a chart that has lost its
    /// edges.
    private var oldestWeek: Int {
        guard let first = sessions.last?.createdAt,
              let thisStart = calendar.dateInterval(of: .weekOfYear, for: Date())?.start,
              let firstStart = calendar.dateInterval(of: .weekOfYear, for: first)?.start,
              let weeks = calendar.dateComponents([.weekOfYear], from: firstStart, to: thisStart).weekOfYear
        else { return 0 }
        return max(0, weeks)
    }

    /// What the week on show is called.
    private func weekName(_ offset: Int) -> String {
        switch offset {
        case 0: "This Week"
        case 1: "1 Week Ago"
        default: "\(offset) Weeks Ago"
        }
    }

    private var cadence: Cadence? {
        Cadence.measure(sessions, calendar: calendar)
    }

    private var scope: SearchResult.Kind? { tokens.first }

    private var isSearching: Bool {
        !searchText.trimmingCharacters(in: .whitespaces).isEmpty
    }

    private var terms: SearchTerms { SearchTerms(searchText) }

    /// What was typed, answered with the things themselves — the climbs, the clips and
    /// the lines that match, not the sessions they happen to be written in.
    private var results: [SearchResult] {
        SessionSearch.results(for: searchText, in: sessions, only: scope)
    }

    /// Whether the search page is what is on screen — the field has the keyboard, or
    /// something has been typed into it, or a suggestion is being walked through.
    private var isSearchPageUp: Bool {
        if trustsPresented { return searchPresented }
        return searchFocused || isSearching || !tokens.isEmpty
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
                    if isSearchPageUp {
                        // Nothing typed and nothing picked: the page offers the three
                        // things there are to walk through rather than an empty list.
                        if !isSearching, tokens.isEmpty {
                            SearchSuggestionsView(tokens: $tokens)
                        } else {
                            let results = results
                            if results.isEmpty {
                                ContentUnavailableView.search(text: searchText)
                            } else {
                                SearchResultsView(terms: terms, results: results)
                            }
                        }
                    } else {
                        page
                    }
                }
            }
            // Empty and inline. There is no page title at all now: the months run
            // where one would have gone, and the two headings below them — This Week
            // and Today — are the page saying what it is, in the order it is read.
            .navigationTitle("")
            .navigationBarTitleDisplayMode(.inline)
            // And with nothing left in it, the bar itself goes. An empty inline bar is
            // still 44 points of nothing at the top of a page whose whole claim is that
            // it fits on one screen — so the months start at the safe area. Search is in
            // the bottom bar and does not need it.
            .toolbarVisibility(.hidden, for: .navigationBar)
            .searchable(text: $searchText, tokens: $tokens, prompt: Text("Search")) { kind in
                Label(kind.title, systemImage: kind.symbol)
            }
            // The token takes the colour of the thing it stands for. The field draws a
            // token as its tint at full strength on a wash of the same colour, which is
            // exactly the pair we want and is why this is a tint rather than anything
            // set on the label — the label is ours to build, the chip behind it is not.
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
            .toolbar {
                // Hidden while the day itself becomes the session: one session per day,
                // made by this page, so there is nothing up here to press.
                //
                // ToolbarItem(placement: .topBarLeading) {
                //     Button {
                //         showingProfile = true
                //     } label: {
                //         Label("Profile", systemImage: "person.crop.circle")
                //     }
                // }
                // ToolbarItem(placement: .topBarTrailing) {
                //     Button(action: start) {
                //         Label("New Session", systemImage: "square.and.pencil")
                //     }
                // }
                // The search field and nothing else, edge to edge. The slot that used
                // to sit beside it was holding a place for the rest capsule, and rest
                // is not something this page does — it went with the capsule.
                DefaultToolbarItem(kind: .search, placement: .bottomBar)
            }
            .navigationDestination(isPresented: $showingSessions) {
                SessionListView()
            }
            .navigationDestination(item: $opening) { opening in
                SessionDetailView(session: opening.session, startsEditing: opening.editing)
            }
            // Over everything, and before the note exists on screen: a session begins
            // with the check-in or it does not begin. A cover rather than a sheet —
            // there is nothing behind it worth seeing.
            .fullScreenCover(item: $checkIn) { target in
                CheckInFlow(
                    answers: target.session.checkIn,
                    ending: target.isNew ? .startingSession : .revising,
                    onFinish: { answers in
                        target.session.checkIn = answers
                        target.session.updatedAt = Date()
                        try? modelContext.save()
                        finish(target)
                    },
                    onSkip: { finish(target) })
            }
            // The one place the first run is genuinely over: the app is up and the
            // wall is behind them.
            .onAppear { OnboardingAnalytics.completed() }
            // Straight off the paywall into a session. Paying is somebody saying they
            // want to use this, and the honest answer to that is the check-in.
            .task { startFirstSessionIfNeeded() }
        }
        .bottomBarHost(barModel)
        // The page goes soft under the profile card rather than only dark. Ramped
        // rather than switched, and applied to the whole stack so the card can be up
        // over any page in it.
        .blur(radius: showingProfile ? 18 : 0)
        .animation(.easeOut(duration: 0.28), value: showingProfile)
        .overlay {
            ProfileCard(isPresented: showingProfile) { showingProfile = false }
        }
    }

    /// One screen, and it does not move.
    ///
    /// A dashboard that scrolls is a dashboard with something below the fold, which is
    /// a thing you have to remember to go and look at — and the whole claim of this
    /// page is that it is everything about today at once. So it fits or it is cut.
    private var page: some View {
        VStack(alignment: .leading, spacing: 0) {
            block
            week
            readiness
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Color.black)
    }

    /// The months, and the door to the list.
    ///
    /// It runs across the top because it is not part of today — it is what today is
    /// being added to, and a block you read *before* the day's number is a block that
    /// frames it. Below the readings it was a footnote to them; above, it is the
    /// context they are made in.
    ///
    /// One line over the squares carries both things that need saying about them: what
    /// their colour means on the left, and where pressing them goes on the right. It is
    /// the same line the week's key sits on over its bars, which makes the two charts
    /// read the same way — key above, chart below — and it does the job the caption
    /// underneath used to do without adding a row.
    ///
    /// No rule under it any more. The seam was there to stop the band running into the
    /// readings below; the space does that on its own, and a hairline across a page
    /// this quiet is the loudest thing on it.
    ///
    /// A tap gesture rather than a button around it. The months page sideways, so the
    /// band already owns a drag; a `Button` wrapping a scroll view never sees the touch
    /// at all, while a tap alongside the pan is two different recognisers and both
    /// work — swipe for the quarter before this one, press for the list.
    @ViewBuilder
    private var block: some View {
        if let cadence {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline) {
                    LegendKey(Readiness.high, "Readiness")
                    Spacer(minLength: 12)
                    HStack(spacing: 3) {
                        Text(sessions.count == 1 ? "1 session" : "\(sessions.count) sessions")
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10, weight: .semibold))
                    }
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Color.dim)
                }
                CadenceCalendar(cadence: cadence)
            }
            .padding(.horizontal, Self.pageMargin)
            .padding(.top, 8)
            // The gaps between the squares take the tap along with the squares.
            .contentShape(.rect)
            .onTapGesture { showingSessions = true }
        }
    }

    /// What you turned up with, said in three lines.
    ///
    /// Not the check-in card. That card is a page's worth of screen — a ninety-six
    /// point number with the five answers underneath — and it earns it on the check-in
    /// tab, where it is the only thing there is. Dropped into a dashboard it stopped
    /// being a reading and became the whole page, with the week squeezed above it.
    ///
    /// So this is the same reading at the size the page can afford, and built to the
    /// same shape as the week above it: a figure, then one line under it saying what
    /// the figure means. The two blocks read as two answers to the same question at two
    /// frames, which is what they are. This one keeps a heading because it is the only
    /// block whose number needs naming — a bolt of readiness is not self-evident the
    /// way "128 attempts" is — and the date rides opposite it.
    ///
    /// The score is drawn in `CheckIn.Band`'s own tint, which it shares with the button
    /// under it; the week's total, being a record rather than something to act on, is
    /// left in paper.
    ///
    /// Nothing here is pressable. It was — a tap put the five questions back up — and
    /// that is the right behaviour on the check-in tab, where the card is a filled-in
    /// form and a tap on a form means edit it. Here it is a reading on a dashboard, and
    /// a dashboard whose figures open forms is a dashboard you cannot rest a thumb on.
    /// The questions belong to a session, and the way into one is the button below.
    private var readiness: some View {
        let answers = CheckIn.migrating(todaySession?.checkIn ?? [])
        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text("Today")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(Color.paper)
                Spacer(minLength: 12)
                Text(Date().formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()))
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Color.dim)
            }
            .padding(.horizontal, Self.pageMargin)
            .padding(.bottom, 8)
            card {
                reading(verdict: CheckIn.verdict(for: answers), score: CheckIn.readiness(answers))
            }
            .padding(.horizontal, Self.pageMargin)
            // The whole card is the link, not just the words in its corner. Everything
            // on it — the score, the verdict, the sentence under it — is about the
            // session you are about to be in, so the card is the thing you press and
            // the corner only says what pressing it does. The two metric cards above
            // are not touchable, which is what keeps this one legible as an action.
            .contentShape(.rect)
            .onTapGesture(perform: start)
        }
        .padding(.top, 26)
    }

    /// What a heading's figures sit on.
    ///
    /// An indent was the other way to say the same thing — set the contents in and the
    /// heading is the only line at the page's own margin — and it read as a paragraph
    /// with a hanging title rather than as two blocks. A card says it outright: this is
    /// a panel, that word above it is its name.
    ///
    /// `Color.panel`, which is the fill the session list's own card is drawn in — so
    /// the two pages are made of the same object. The calendar's empty-day grey was
    /// tried here and is too bright for something this size: at fourteen points square
    /// it is a day you did not check in, and at the size of a block it is a slab.
    /// It sits on the page's own margin, so its two edges land exactly under the first
    /// and last columns of squares in the calendar above — the page has one left edge
    /// and one right edge and everything on it answers to them.
    ///
    /// The heading stays out of it, on the page's own margin with the calendar's key
    /// and the months' name. Which does leave the figures inside sitting a card's
    /// padding in from the word above them — and that is what a heading over a panel
    /// looks like. The alternative was taking the heading inside, and a card that
    /// carries its own title is a widget: a thing on the page rather than a part of it.
    private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 0, content: content)
            .frame(maxWidth: .infinity, alignment: .leading)
            // One number on the sides and four more top and bottom. It only comes out
            // even because the
            // contents give back the empty space their own type carries — see
            // `capTrim` and `descentTrim`, and the trims applied at the top and bottom
            // of each card. Guessing four different constants to make it *look* even
            // was the version before this, and it was wrong again the moment a line
                // inside changed size.
            .padding(.horizontal, Self.cardPadding)
            .padding(.top, Self.cardPaddingTop)
            .padding(.bottom, Self.cardPaddingVertical)
            .background(Color.panel, in: .rect(cornerRadius: 24, style: .continuous))
    }

    @ViewBuilder
    private func reading(verdict: CheckIn.Verdict?, score: Int?) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            // The figure alone, with no unit written beside it. The week's total needs
            // "Attempts" because a bare 56 could be anything; this one cannot — it is
            // under a heading that says Today, it is drawn in a colour no other number
            // on the page is allowed, and the two lines below it say what it came to
            // and what to do about it.
            //
            // And only when there is one. An unanswered card used to draw a dash here,
            // at the figure's own forty points, and it was the whole of what made this
            // card look badly padded: the trim above the number is measured to the top
            // of a digit, and an em dash sits half a cap-height lower — so the card
            // opened with forty points of nothing over a stroke two points tall.
            //
            // A dash is also the wrong thing to say. It reads as a score of nothing,
            // where the truth is that no score was taken, and the two lines underneath
            // already say so in words.
            //
            // The way in sits opposite it, on the card's top line. It was a green
            // capsule under the card and it is a link on it now: the capsule was a
            // button on a page of readings, which made starting a session look like the
            // page's conclusion rather than the thing the card is about. Top right is
            // where the metric cards put their own second thing, so the three cards
            // read the same way across.
            HStack(alignment: .top) {
                if let score {
                    Text("\(score)")
                        .font(.system(size: 40, weight: .bold))
                        .foregroundStyle(verdict?.band.tint ?? Color.paper)
                        .padding(.top, -TodayView.figureTrim)
                }
                Spacer(minLength: 12)
                Button(action: start) {
                    HStack(spacing: 2) {
                        // Only on the way back in. A play mark in front of "Start" is
                        // the same thing said twice — starting is what a link called
                        // Start does — where in front of "Continue" it is the one piece
                        // of information the word is missing: there is a session
                        // already, and it is sitting there waiting to be picked up.
                        if todaySession != nil {
                            Image(systemName: "play.fill")
                                .font(.system(size: 11, weight: .semibold))
                                .padding(.trailing, 3)
                        }
                        // The word the capsule used to spell out in full. On a link this
                        // size "Start Session" would be the longest line on the card;
                        // the card is called Today and there is one thing to start, so
                        // the noun is already said.
                        Text(todaySession == nil ? "Start" : "Continue")
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10, weight: .semibold))
                    }
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Readiness.high)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                // Its own cap-top on the card's top line, level with the figure's.
                .padding(.top, -TodayView.capTrim(size: 13, weight: .semibold))
            }
            // The verdict on its own line rather than tucked in beside the number. It
            // is not a label on the score — it is the score's conclusion, the two or
            // three words the whole reading exists to produce — and beside a 40-point
            // figure it read as a caption on it. Under it, with the sentence that
            // follows from it directly below, the block says the number, then what it
            // means, then what to do.
            Text(verdict?.headline ?? "Check in")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.paper)
                .padding(.top, score == nil ? 12 : 4)
            Text(verdict?.advice ?? "Five questions, ten seconds — what this session should be.")
                .font(.subheadline)
                .foregroundStyle(Color.dim)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 2)
        }
    }

    /// The week the day is landing in: what it has come to, and the shape of it.
    ///
    /// The heading is back, and on a line of its own rather than sharing one. It came
    /// off on the argument that every part of the block already says week; what that
    /// missed is that the block now sits between two others that are not weeks — half a
    /// year of months above it and one day below it — and the frame each one covers is
    /// the whole point of the page. Without the word, the run reads as three unlabelled
    /// numbers. With it, it reads as three frames closing in.
    ///
    /// Set exactly as `Today` is, because they are the same kind of thing: the two
    /// readings the page is made of, named the same way so the eye takes them as a pair.
    ///
    /// The key rides the heading line, opposite the week's name — the same line the
    /// months' key and their session count sit on above. Over the bars it was a third
    /// row of furniture in a block that is four rows deep; up here it costs nothing,
    /// and every band on the page now opens with a label on the left and something
    /// small on the right.
    private var week: some View {
        // The same paged scroll the months above it use, and for the same reason: the
        // week moves under the finger and lands on a week, never between two. The
        // gesture it replaces read the drag only on the end — a flick that decided
        // which way and then animated a swap — so nothing on screen answered the hand
        // until it let go. Two blocks on one page cannot take a swipe differently.
        ScrollView(.horizontal) {
            LazyHStack(spacing: 0) {
                // Oldest at the left, the week you are in at the right, so dragging
                // right pulls the weeks behind into view — the direction the strip of
                // seven days already implies.
                ForEach(Array((0...oldestWeek).reversed()), id: \.self) { offset in
                    weekPage(offset)
                        .containerRelativeFrame(.horizontal)
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging)
        .scrollPosition(id: $weeksAgo)
        .scrollIndicators(.hidden)
        // The click the old flick had. It fires on the week landing rather than on the
        // touch, which is the moment the numbers actually change.
        .onChange(of: weeksAgo) { _, _ in Haptics.selection() }
        .padding(.top, 22)
    }

    /// One week: its name, and the two cards that read it.
    ///
    /// Everything on the page is derived from the offset rather than from a piece of
    /// state, so a page is the same picture wherever the scroll happens to be — the
    /// week either side of the one you are looking at is already drawn correctly as it
    /// comes in, which is the whole difference between this and a block that swaps its
    /// contents when a gesture ends.
    private func weekPage(_ offset: Int) -> some View {
        let shown = calendar.date(byAdding: .weekOfYear, value: -offset, to: Date()) ?? Date()
        let days = WeekBars.days(of: sessions, calendar: calendar, week: shown)
        let peak = max(days.map(\.attempts).max() ?? 0, 1)
        let volume = WeekVolume.measure(sessions, calendar: calendar, weeksAgo: offset)
        let effort = WeekEffort.measure(sessions, calendar: calendar, weeksAgo: offset)
        return VStack(alignment: .leading, spacing: 10) {
            Text(weekName(offset))
                .font(.subheadline.weight(.bold))
                .foregroundStyle(Color.paper)
                .padding(.horizontal, Self.pageMargin)
                .padding(.bottom, -2)

            metric(title: "Total Volume",
                   mark: "square.stack.3d.up.fill",
                   caption: volume.caption,
                   symbol: volume.symbol,
                   captionColour: volume.tint,
                   value: "\(volume.attempts)",
                   unit: "Attempts",
                   days: days,
                   colour: Color.paper) { day in
                day.attempts > 0 ? Double(day.attempts) / Double(peak) : nil
            }

            metric(title: "Avg Effort",
                   mark: "chart.bar.fill",
                   caption: effort.caption,
                   symbol: effort.symbol,
                   // Spelled out here, where it is the card's whole figure. "Med" is
                   // the pill on a single go, where the word shares a row with a climb
                   // name and a clock and has to be short; a number this size can
                   // afford its own name.
                   value: effort.average.map(Self.spelled) ?? "—",
                   // A week with nothing rated draws a dash, and a dash at forty points
                   // in full paper is a white bar. Dimmed, it reads as the absence it is.
                   valueColour: effort.average == nil ? Color.paper.opacity(0.25) : Color.paper,
                   // No unit. The title already says what the figure is, and "Medium
                   // Average" is the label read twice.
                   unit: nil,
                   days: days,
                   colour: Exertion.hard) { day in
                day.effort.map { Double($0.rawValue + 1) / Double(Effort.allCases.count) }
            }
        }
    }

    /// One figure, Apple Health's way round: what it is on the top line with how it
    /// compares opposite, then the number itself with the week's shape on the same
    /// baseline to the right of it.
    ///
    /// Two cards rather than one chart with two series in it. Attempts and effort were
    /// drawn as a pair of bars per day, which needed a key to say which was which, and
    /// a key is a row of furniture explaining a picture that failed to explain itself.
    /// Split, each card names its own series in the one place a name is free — the line
    /// above the number — and the bars beside it need nothing said about them at all.
    private func metric(title: String,
                        mark: String? = nil,
                        caption: String,
                        symbol: String?,
                        captionColour: Color = .dim,
                        value: String,
                        valueColour: Color = Color.paper,
                        unit: String?,
                        days: [WeekBars.Day],
                        colour: Color,
                        fraction: @escaping (WeekBars.Day) -> Double?) -> some View {
        card {
            // Spacing nought, and the gap after the mark set by hand. A default-spaced
            // stack puts eight points between a glyph and the word it belongs to, which
            // is the gap between two things rather than the gap inside one — the mark
            // is part of the name, not an item beside it.
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                if let mark {
                    // Effort takes three bars rather than the four `cellularbars`
                    // draws: four are the effort scale exactly, one bar per step, which
                    // is right on the suggestions card where the glyph is the only
                    // thing naming the kind — beside a word that already says Avg
                    // Effort it is a second drawing of the ramp, and at this size four
                    // bars are a picket fence.
                    //
                    // Volume takes a stack, which is what a week's goes are: the same
                    // act, piled up. `video.fill` was the obvious borrow and is wrong —
                    // it is the mark a *go* wears because a go can be filmed, and a
                    // week's count of them is not a video.
                    Image(systemName: mark)
                        .font(.system(size: Self.metricTitle - 3, weight: .semibold))
                        .foregroundStyle(Color.dim)
                        .padding(.trailing, 4)
                        // Baseline-aligned, then nudged. A glyph sat on the text
                        // baseline hangs below the word beside it — the drawing fills
                        // its box where the letters leave descender room — so it reads
                        // as dropped. An offset rather than a guide or a padding: it
                        // moves the mark alone and leaves the row's height, the title's
                        // cap trim and the card's top measurement exactly as they were.
                        .offset(y: -2)
                }
                Text(title)
                    .font(.system(size: Self.metricTitle, weight: .semibold))
                    // Dimmed, not papered. It grew to seventeen points so it would stop
                    // reading as a caption, and at that size in full paper it started
                    // outweighing the figure under it — which is the one thing on the
                    // card you are meant to read first. Size gives it its rank; colour
                    // puts it back behind the number.
                    .foregroundStyle(Color.dim)
                    // The card's own top trim is measured to this line's capitals.
                    .padding(.top, -Self.capTrim(size: Self.metricTitle, weight: .semibold))
                Spacer(minLength: 12)
                HStack(spacing: 3) {
                    if let symbol {
                        Image(systemName: symbol)
                            .imageScale(.small)
                    }
                    Text(caption)
                }
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(captionColour)
            }
            // Room under the name. At six points it read as a caption stuck to the
            // top of the number; the card is a title and a figure, and a title needs
            // to be off the thing it names.
            .padding(.bottom, 32)

            HStack(alignment: .bottom, spacing: 12) {
                // Four points, not six. The unit is the figure's own second half —
                // "56 Attempts" is one reading — and at six it had drifted far enough
                // to read as a separate label parked beside the number.
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(value)
                        .font(.system(size: Self.metricFigure, weight: .semibold))
                        .foregroundStyle(valueColour)
                    if let unit {
                        // A point up and a weight over the card's other small type.
                        // The captions on the top line are asides; this one is part of
                        // the sentence the figure is making, and matching them had it
                        // trailing off the end of the number.
                        Text(unit)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(Color.dim)
                    }
                }
                // Cut to the figure's baseline, so the bars stand on the same line the
                // digits do and the card's bottom padding is measured from it rather
                // than from a descender space nothing is using.
                .padding(.bottom, -Self.descentTrim(size: Self.metricFigure, weight: .semibold))
                Spacer(minLength: 8)
                WeekStrip(days: days, fraction: fraction, color: colour)
            }
        }
        .padding(.horizontal, Self.pageMargin)
    }

    /// The page's own side margin, and the reason it is 28 rather than the 20 it was.
    ///
    /// The search field at the foot of the page is the system's, and the system lays it
    /// out at its own 28 — there is no knob for that. So the choice was a page that
    /// lines up with the one piece of chrome it cannot move, or a page that does not.
    /// Everything on it moved out to meet the field.
    private static let pageMargin: CGFloat = 28

    private static let cardPadding: CGFloat = 16

    /// A little more top and bottom than the sides.
    ///
    /// Not because the sides are wrong: a card is wider than it is tall and the eye
    /// reads the long edges as the tighter pair, so matched numbers come out looking
    /// pinched at the ends. Four points is enough to settle it and small enough that
    /// nothing on the card has to move.
    private static let cardPaddingVertical: CGFloat = 20

    /// Less at the top than at the bottom, now the first line is a seventeen-point
    /// name and not a caption. Its cap trim takes the empty band off the box, but the
    /// band a big line carries is bigger than the one a small line carried, so an
    /// even twenty read long above the title while the figure below still needed it.
    private static let cardPaddingTop: CGFloat = 16

    /// The empty band a line of type carries above its own capitals.
    ///
    /// A layout box is not a picture of the letters in it: at forty points the box runs
    /// about ten points above the tops of the digits, and there is nothing to see in
    /// them. Padding measured to the box is therefore not the padding anybody reads —
    /// a card with sixteen on every side comes out visibly heavy at the top, which is
    /// exactly what it looked like. Taking the band back off the first line means the
    /// one constant on the card is the one you see.
    private static func capTrim(size: CGFloat, weight: UIFont.Weight) -> CGFloat {
        let font = UIFont.systemFont(ofSize: size, weight: weight)
        return font.ascender - font.capHeight
    }

    /// The same thing under the last line: the room left for descenders.
    ///
    /// Only for a line that has none. The advice under the readiness score was trimmed
    /// this way too and it was plainly wrong on screen — "Train as planned" has a p in
    /// it, so the descender room is not empty and taking it back cut into the letters,
    /// which read as the bottom of the card being tighter than its other three sides.
    /// The weekday initials under the bars are M T W T F S S and never will be.
    private static func descentTrim(size: CGFloat, weight: UIFont.Weight = .regular) -> CGFloat {
        -UIFont.systemFont(ofSize: size, weight: weight).descender
    }

    /// Both cards open on the same forty-point figure.
    private static var figureTrim: CGFloat { capTrim(size: 40, weight: .bold) }

    /// The week cards' figures: well under the readiness score's forty, and a weight
    /// under its bold.
    ///
    /// They are not the same kind of number and should not be the same size. Readiness
    /// is the one reading on the page you act on today; volume and effort are the week
    /// behind it, which is context. It also lets "Medium" — a word where the others are
    /// two digits — sit on its line without running at the width of the card.
    private static let metricFigure: CGFloat = 28

    /// The name over a week card's figure.
    ///
    /// Near the figure's own size rather than a third of it. At twelve points it was a
    /// caption — a label filed above the number — and these two are not a number with a
    /// label on it: "Total Volume" and "56 Attempts" are one sentence broken over two
    /// lines, and the first half was being whispered.
    private static let metricTitle: CGFloat = 17

    /// The name over a week card's figure.
    ///
    /// Near the figure's own size rather than a third of it. At twelve points it was a
    /// caption — a label filed above the number — and these two are not a number with a
    /// label on it: "Total Volume" and "56 Attempts" are one sentence broken over two
    /// lines, and the first half was being whispered.

    /// The effort's name in full. `Effort.label` is the pill's word and abbreviates the
    /// middle rung; nothing else on the ramp is short of a full name, so this is the
    /// one substitution.
    private static func spelled(_ effort: Effort) -> String {
        effort == .medium ? "Medium" : effort.label
    }

    /// Into today's session — the one that exists, or the one this makes.
    ///
    /// One session a day, for now. A day is the unit everything on this page is counted
    /// in — the calendar's squares, the week's bars, the readiness reading — and a
    /// second note on the same date is a day with two readinesses and two halves of its
    /// own volume, which every one of those has to then decide what to do with. It is
    /// also what actually happens: you go to the gym, you climb, you come home. So
    /// pressing start on a day already begun continues it rather than forking it, and
    /// the button says so.
    private func start() {
        guard let session = todaySession else {
            createSession()
            return
        }
        opening = Opening(session: session, editing: false)
    }

    /// Compose, and the check-in it opens on.
    private func createSession() {
        let session = ClimbSession()
        modelContext.insert(session)
        try? modelContext.save()
        // PostHog: track new session creation
        PostHogSDK.shared.capture("session_created", properties: [
            "total_sessions": sessions.count + 1,
        ])
        checkIn = CheckInTarget(session: session, isNew: true)
    }

    /// Out of the questions. A new session opens the note behind them — the check-in is
    /// the door into it, so leaving it is the session starting, answered or not.
    /// Amending today's reading has nowhere to send you: it closes and that is all.
    ///
    /// The cover and the push are not swapped in one turn: dismissing a cover and
    /// pushing a destination in the same frame drops the push.
    private func finish(_ target: CheckInTarget) {
        guard target.isNew else {
            checkIn = nil
            return
        }
        target.session.startIfNeeded()
        try? modelContext.save()
        checkIn = nil
        DispatchQueue.main.async { opening = Opening(session: target.session, editing: true) }
    }

    /// The one session nobody asks for. Onboarding sets the flag as it hands over off
    /// the first-run wall, and this is the only place that reads it — so it fires once,
    /// on the launch that just came through the flow, and never again.
    private func startFirstSessionIfNeeded() {
        let onboarding = Onboarding.shared
        guard onboarding.startsFirstSession else { return }
        onboarding.startsFirstSession = false
        createSession()
    }
}

/// One week's goes, against the week it is read next to.
///
/// Attempts are filed by the day of the *session*, the way every other reading in the
/// app files them: an evening that runs past midnight is one session on one day, and a
/// count that split it would move goes into a week they were not climbed in.
struct WeekVolume {
    let attempts: Int
    let previous: Int
    /// What an ordinary week comes to: the mean of the weeks immediately behind the
    /// one on show. Nil until there are enough of them for a mean to mean anything.
    let baseline: Double?
    /// What the change is measured against, for the line under the figure to name.
    let against: String
    /// Whether there was anything to compare with at all. A first week has no change,
    /// and inventing one — "up 40" against a week you were not using the app — is the
    /// chart making something up.
    let hasPrevious: Bool

    var change: Int { attempts - previous }

    /// How many weeks behind the one on show an ordinary week is read off.
    ///
    /// Four. A week is the thing being judged, so it cannot also be the ruler, and
    /// four weeks is a mesocycle — the shortest run that is a training block rather
    /// than a mood. It is also the window every acute-against-chronic reading in the
    /// sport uses. Half a year would be a ruler made mostly of training you have
    /// already moved on from.
    static let baselineWeeks = 4

    /// The fewest of those weeks that have to have existed before there is a baseline
    /// at all. A mean of one week is that week.
    static let baselineMinimum = 3

    /// What counts as a jump: half again as much as usual.
    ///
    /// The number the sport has settled on for acute against chronic is about 1.5, and
    /// the honest account of where it comes from is that injury rates start climbing
    /// past it — not that anything happens exactly at it. So it is a line drawn where
    /// the ground begins to slope, and the flag it raises says *look*, not *stop*.
    static let spikeRatio = 1.5

    /// And the fewest extra goes a jump can be made of. Four goes to ten is two and a
    /// half times your usual week and it is also six goes: a ratio taken on small
    /// numbers is noise wearing a decimal point.
    static let spikeFloor = 10

    /// This week as a multiple of an ordinary one.
    var multiple: Double? {
        guard let baseline, baseline >= 1 else { return nil }
        return Double(attempts) / baseline
    }

    /// Whether the week is far enough over your usual to be worth a word.
    ///
    /// Upward only, and that is the whole of the rule. A quiet week is not a fault —
    /// it is a deload, or a week you had a job — and a page that flagged one would be
    /// a page nagging you to train, which is the opposite of what this reading is for.
    ///
    /// The week you are standing in is half-finished and is not scaled up to guess
    /// where it will end: a partial week can only ever come in *under* its own total,
    /// so the flag is late rather than wrong, and a Wednesday that has already passed
    /// a month of Sundays is a real Wednesday to know about.
    var isSpike: Bool {
        guard let baseline, let multiple else { return false }
        return multiple >= Self.spikeRatio && Double(attempts) - baseline >= Double(Self.spikeFloor)
    }

    var symbol: String? {
        if isSpike { return "exclamationmark.triangle.fill" }
        guard hasPrevious, change != 0 else { return nil }
        return change > 0 ? "arrow.up" : "arrow.down"
    }

    /// Yellow, and this is the accent doing the one job it was kept for: the single
    /// figure in a summary that is off your normal. It costs the page nothing on an
    /// ordinary week, because on an ordinary week it is not there.
    var tint: Color { isSpike ? .focusYellow : .dim }

    var caption: String {
        // The jump takes the line over. Both readings are true of a week like this —
        // it is up on last week and it is up on the month behind it — and the one
        // worth the characters is the one the bars beside it cannot already tell you.
        if isSpike, let multiple {
            return "\(multiple.formatted(.number.precision(.fractionLength(1))))× your usual"
        }
        guard hasPrevious else { return "First week" }
        guard change != 0 else { return "Same as \(against)" }
        return "\(abs(change)) from \(against)"
    }

    /// The week `weeksAgo` back, what it is read against, and what usual looks like
    /// behind it.
    ///
    /// The week you are in is compared with the one before it, which is the ordinary
    /// question: is this week bigger or smaller than the last one. Every week behind
    /// that is compared with the week you are in instead. That is deliberate and it is
    /// not the same reading — paging back is not a walk through history, it is holding
    /// an old week up against the one you are standing in, and "up 28 from this week"
    /// is the sentence you actually want out of that. Anchoring each past week to its
    /// own predecessor would make the page a chain you have to follow, where every
    /// figure means something different depending on where you stopped.
    ///
    /// The baseline does not follow that rule, and cannot: a jump is a thing a week
    /// did on its way in, so it is always measured off the weeks that came before that
    /// week. Paging back to a spike shows the spike it was at the time.
    static func measure(_ sessions: [ClimbSession],
                        calendar: Calendar,
                        weeksAgo: Int = 0,
                        now: Date = Date()) -> WeekVolume {
        guard let thisStart = calendar.dateInterval(of: .weekOfYear, for: now)?.start
        else { return WeekVolume(attempts: 0, previous: 0, baseline: nil, against: "last week", hasPrevious: false) }

        // Every session filed by how far back its own week is — nought for the week
        // you are in, one for the week before it. One index reads all three things
        // this has to answer: the week on show, the week it is held against, and the
        // run behind it that says what usual is.
        //
        // Attempts are filed by the day of the *session*, the way every other reading
        // in the app files them: an evening that runs past midnight is one session on
        // one day, and a count that split it would move goes into a week they were not
        // climbed in.
        var weeks: [Int: Int] = [:]
        var oldest = 0
        for session in sessions {
            let day = calendar.startOfDay(for: session.createdAt)
            guard let start = calendar.dateInterval(of: .weekOfYear, for: day)?.start,
                  let back = calendar.dateComponents([.weekOfYear], from: start, to: thisStart).weekOfYear,
                  back >= 0
            else { continue }
            // A week with a session in it and no goes still lands in the table. The
            // key is "you were here" and the value is what you climbed — a week of one
            // rest-day note is the first without being the second, and it is a week
            // this one can honestly be read against.
            weeks[back, default: 0] += session.liveAttempts.count
            oldest = max(oldest, back)
        }

        let against = weeksAgo == 0 ? 1 : 0

        // The weeks a baseline can be taken from: the four behind the one on show, cut
        // off at the week the first session was written in. Past that they are not
        // zeroes — there was no app yet — where an empty week inside your own history
        // is a real week off and belongs in the mean at nought.
        let window = ((weeksAgo + 1)...(weeksAgo + baselineWeeks)).filter { $0 <= oldest }
        let baseline = window.count >= baselineMinimum
            ? Double(window.reduce(0) { $0 + (weeks[$1] ?? 0) }) / Double(window.count)
            : nil

        return WeekVolume(attempts: weeks[weeksAgo] ?? 0,
                          previous: weeks[against] ?? 0,
                          baseline: baseline,
                          against: weeksAgo == 0 ? "last week" : "this week",
                          hasPrevious: weeksAgo > 0 || weeks[against] != nil)
    }
}

/// The week's average effort, against the week it is read next to.
///
/// The same comparison `WeekVolume` makes and for the same reason: the week you are in
/// is read against the one before it, and every week behind that against the week you
/// are standing in.
///
/// Averaged over rated attempts rather than over days. A week of one hard go and a week
/// of thirty are not the same week, and weighting each day equally would call them the
/// same — the question the number answers is what the average go felt like.
struct WeekEffort {
    let average: Effort?
    let previous: Effort?

    /// No arrow. Volume's line is a bare count — "12 from last week" — and needs a
    /// glyph to say which way; this one says the direction in the words themselves,
    /// and an arrow beside "More than last week" is the same fact drawn twice.
    var symbol: String? { nil }

    /// Which way, not what it was. "Med last week" made you hold two rungs of the
    /// ramp in your head and work out the direction yourself — and the rung it named
    /// was the *other* week's, which is the one number on the card you did not ask
    /// for. The comparison is the whole job of this line.
    var caption: String {
        guard let previous else { return "First week" }
        guard let average else { return "Nothing rated" }
        guard average.rawValue != previous.rawValue else { return "Same as \(against)" }
        return average.rawValue > previous.rawValue ? "More than \(against)" : "Less than \(against)"
    }

    let against: String

    static func measure(_ sessions: [ClimbSession],
                        calendar: Calendar,
                        weeksAgo: Int = 0,
                        now: Date = Date()) -> WeekEffort {
        guard let thisStart = calendar.dateInterval(of: .weekOfYear, for: now)?.start,
              let shownStart = calendar.date(byAdding: .weekOfYear, value: -weeksAgo, to: thisStart),
              let shownEnd = calendar.date(byAdding: .weekOfYear, value: 1, to: shownStart),
              let lastStart = calendar.date(byAdding: .weekOfYear, value: -1, to: shownStart)
        else { return WeekEffort(average: nil, previous: nil, against: "last week") }

        let againstStart = weeksAgo == 0 ? lastStart : thisStart
        guard let againstEnd = calendar.date(byAdding: .weekOfYear, value: 1, to: againstStart) else {
            return WeekEffort(average: nil, previous: nil, against: "last week")
        }

        var shown = (total: 0, rated: 0)
        var other = (total: 0, rated: 0)
        for session in sessions {
            let day = calendar.startOfDay(for: session.createdAt)
            let inShown = day >= shownStart && day < shownEnd
            let inOther = day >= againstStart && day < againstEnd
            guard inShown || inOther else { continue }
            for attempt in session.liveAttempts {
                guard let effort = attempt.effort else { continue }
                if inShown { shown.total += effort.rawValue; shown.rated += 1 }
                if inOther { other.total += effort.rawValue; other.rated += 1 }
            }
        }
        return WeekEffort(average: mean(shown),
                          previous: mean(other),
                          against: weeksAgo == 0 ? "last week" : "this week")
    }

    /// Rounded rather than truncated: two Hards and a Med average to 1.67, and that
    /// week was hard, not medium.
    private static func mean(_ tally: (total: Int, rated: Int)) -> Effort? {
        guard tally.rated > 0 else { return nil }
        return Effort(rawValue: Int((Double(tally.total) / Double(tally.rated)).rounded()))
    }
}
