import SwiftUI

/// The block, drawn: twenty-six columns in one run, seven days to a column.
///
/// One band because the window is now half a year rather than a whole one — see
/// `Cadence.weeks` for why it is that and not something else. Twenty-six columns across
/// a phone gives a day about ten points to stand in, against four for a full year laid
/// out the same way, and that difference is the whole reason the frame moved: a square
/// you have to go looking for is not a chart.
///
/// Folding it into bands was the other way to buy that size, and it is worse. A second
/// band asks the eye to go back to the left and carry on, which is a thing to work out
/// rather than a shape to take in — and the point of one run is that the rhythm reads
/// as a rhythm, straight across, with the gaps in the right places.
///
/// A `Canvas` rather than three hundred and sixty-four rectangles: the grid sits in a
/// list that redraws on every session written, and SwiftUI does not need to hold a view
/// identity for a square this size.
///
/// Sized by its aspect rather than by a cell size in points. The page is a different
/// width on a Mini than on a Max and a fixed cell either overflows the narrow one or
/// leaves the wide one short — so the ratio is the constant and the squares come out of
/// whatever width the row hands it.
struct CadenceGrid: View {
    let cadence: Cadence

    /// The space between squares, as a fraction of one. Under a third and the grid
    /// reads as a solid block with lines scratched in it; over a half and the squares
    /// stop being a run of days and become dots.
    private static let gap: CGFloat = 0.30
    private static let bands = 1
    private static let weeksPerBand = Cadence.weeks / bands
    private static let rows = 7

    /// The air between bands, in cells, for if there is ever more than one again.
    /// Wider than the gap between squares by enough that the break is obvious — a band
    /// break the same size as a day break reads as one grid with a row missing out of
    /// the middle of it.
    private static let fold: CGFloat = 1.7

    /// Everything measured in cells, so the aspect and the cell size come out of the
    /// same arithmetic.
    private static let across = CGFloat(weeksPerBand) + CGFloat(weeksPerBand - 1) * gap
    private static let bandDown = CGFloat(rows) + CGFloat(rows - 1) * gap
    private static let down = CGFloat(bands) * bandDown + CGFloat(bands - 1) * fold

    var body: some View {
        Canvas { context, size in
            let cell = size.width / Self.across
            let step = cell * (1 + Self.gap)
            let radius = cell * 0.28
            let band = (Self.bandDown + Self.fold) * cell
            let perBand = Self.weeksPerBand * Self.rows

            for (index, state) in cadence.states.enumerated() {
                // In preview everything but the ramp is cleared away, so the only
                // thing on screen is the five fills side by side with nothing to read
                // them against.
                var state = state
                if Self.previewsPalette {
                    guard let swatch = Self.preview(at: index) else { continue }
                    state = swatch
                }
                let rect = CGRect(x: CGFloat((index % perBand) / Self.rows) * step,
                                  y: CGFloat(index / perBand) * band
                                     + CGFloat(index % Self.rows) * step,
                                  width: cell, height: cell)

                context.fill(Path(roundedRect: rect, cornerRadius: radius),
                             with: .color(Self.fill(for: state)))

                // Today gets a ring rather than a fill, so it reads as where you are
                // standing in the block without claiming to be a day that was climbed.
                // Set just outside the square: any further out and it crosses into the
                // days either side, which at this size is a ring round three of them.
                guard !Self.previewsPalette, index == cadence.todayIndex else { continue }
                let ring = rect.insetBy(dx: -cell * Self.gap * 0.42,
                                        dy: -cell * Self.gap * 0.42)
                context.stroke(Path(roundedRect: ring, cornerRadius: radius * 1.4),
                               with: .color(Self.ringInk(cadence)),
                               lineWidth: max(1, cell * 0.11))
            }
        }
        .aspectRatio(Self.across / Self.down, contentMode: .fit)
        .accessibilityLabel("Training year")
        .accessibilityValue(cadence.summary)
    }

    /// One channel, and one question: how you felt that day.
    ///
    /// Whether you trained is deliberately not on here. It was, twice — as opacity and
    /// then as size — and both times it fought the thing the chart is actually for.
    /// Opacity turned every red rest day brown, because thinning a red toward the
    /// background lifts its green and blue relative to its red until what is left is
    /// mud rather than a warning; and it landed hardest exactly where it mattered most,
    /// since a red day is usually a day you did *not* train. Size fixed the colour and
    /// broke the grid instead: a run of squares at two sizes is a chart with a stutter
    /// in it, and the small ones read as damage rather than as information.
    ///
    /// So the block says one thing. Every day you checked in is its colour, at full
    /// value, whatever happened afterwards. Every day you did not is the ground. Half a
    /// year of that is a legible run of how you have been, which no other screen in the
    /// app can show — and it is more than enough for one strip of squares to carry.
    static func fill(for state: Cadence.Day) -> Color {
        state.band.map(colour) ?? ground
    }

    /// The readiness ramp: three greens and a red, worst to best.
    ///
    /// Four hues was the old scheme — white for an ordinary day, grey for a tired one,
    /// green at the top and red at the bottom — and four unrelated colours cannot be put
    /// in an order. You had to be told grey was worse than white and then remember it.
    /// One hue at three values needs telling nothing — darker is less — and the fourth
    /// rung changes hue rather than going darker still, so the day the app says stop is
    /// the one square that is not a shade of the others.
    ///
    /// Dark mode is what fixes the direction of the greens. On black, more colour is
    /// more light, so the good day is the bright one and the ordinary day sinks toward
    /// the page — which is also the honest picture: a week you were wrecked should look
    /// like a week with less in it.
    ///
    /// Only the last rung is red, and that scarcity is the whole of what makes it
    /// work. Red here means one thing — *don't load it* — and every other day on the
    /// block is a green at some strength, which is the honest shape of a training year:
    /// you turn up, and how much you had that day varies. A volume day is a day you
    /// turned up, so it stays green, the dimmest one.
    ///
    /// It briefly ran two reds, with the volume day taking the first of them, on the
    /// argument that easing off is the app changing your plan and that is worth a hue.
    /// It is worth a hue on the card, where you are being told what to do in the next
    /// hour. It is not worth one here, where a third of a normal year would come out
    /// red and the one square that should stop you scanning stops being findable.
    ///
    /// The red is `Readiness.low` given up value, hue exactly kept — the app's one red,
    /// not a new colour — and it sits at the darkest green's own brightness rather than
    /// below it. That is the point of putting it there: the two bottom squares are the
    /// same weight of mark and differ only in hue, so the eye reads one thing about them
    /// and not two. A red darker than the green would say *and also less*, which is not
    /// true — a rest day is a day you turned up and answered honestly.
    ///
    /// Four steps, and now genuinely four: `CheckIn.Band` used to have five and this had
    /// to fold `good` and `easy` together to get here. The two screens draw the same
    /// four rungs off the same enum, so a square in March and the number that produced
    /// it can no longer disagree.
    ///
    /// What the fold cost while it lasted is worth recording, because it is the reason
    /// the greens read as one colour for so long: four greens across this span sat 18
    /// points of L* apart. Three sit 28 apart, out of exactly the same range — both ends
    /// are where they always were, the brightest is the send green this shipped with and
    /// the darkest is the green that used to be the rest day — and the separation came
    /// entirely from spending the last rung on a hue instead of a shade. Widening upward toward white-green was the other fix, tried for an
    /// afternoon: brighter is not more legible, it lifts the whole block toward the
    /// paper and a good week starts to glare, when the thing being fixed was telling two
    /// dark squares apart at the other end of the scale entirely.
    ///
    private static let send = Readiness.high                                 // #57D464  L* 76
    private static let training = Readiness.fading                               // #12852C  L* 48
    /// The bottom two are this chart's alone, and have to be: a square can be this dark
    /// and still read as a mark, and a number this dark reads as nothing at all. The
    /// card's own bottom rungs climb where these two sink, for that reason and nothing
    /// else — same hues, same order, different floor.
    private static let volume = Color(red: 0.008, green: 0.227, blue: 0.086)  // #023A16  L* 20
    private static let rest = Color(red: 0.365, green: 0.099, blue: 0.083)   // #5D1915  L* 20
    /// A day you did not check in on, which is most of the block. The paper the squares
    /// are printed on rather than a mark made on it.
    ///
    /// Brought up from a tenth: at that strength the empty days barely separated from
    /// pure black, and a calendar whose shape you cannot see is not a calendar — the
    /// ragged start of a month only says anything if the squares that are there read as
    /// squares.
    ///
    /// Then brought back down, because the ramp's floor moved. The rule is that ground
    /// stays clearly under the darkest square a day with a check-in on it can be, or a
    /// day you skipped reads as a day you logged badly — the one confusion this chart
    /// cannot afford. At a fifth it broke that against the old near-black `rest`: the
    /// two came out at the same brightness and separated on hue alone, which is not
    /// enough on a square this size. Thirteen percent sits under the floor with room to
    /// spare and is still half again what it was.
    ///
    /// The floor is the bottom two at L* 20, which is where the darkest green always
    /// sat, so the clearance this was measured against has not moved.
    static let ground = Color.paper.opacity(0.13)

    static func colour(_ band: CheckIn.Band) -> Color {
        switch band {
        case .send: send
        case .training: training
        case .volume: volume
        case .rest: rest
        }
    }

    // MARK: - Seeing the range

    /// Lays the whole palette out along the top row so it can be looked at.
    ///
    /// Half a year of real days is mostly one colour — which is the point of the
    /// palette and also why you cannot judge it from your own block. One line to turn
    /// off once it has been seen.
    static let previewsPalette = false

    /// The four fills, spread in equal runs across the top row — worst to best — and
    /// then a day nothing happened on, so the near black is there to judge them
    /// against. Every other row is left blank, so there is nothing on screen but the
    /// thing being looked at.
    private static let ramp: [Cadence.Day] = [.trained(.rest), .trained(.volume),
                                              .trained(.training), .trained(.send),
                                              .missed(nil)]

    private static func preview(at index: Int) -> Cadence.Day? {
        guard index % rows == 0 else { return nil }
        let column = index / rows
        return ramp[min(ramp.count - 1, column * ramp.count / weeksPerBand)]
    }

    /// Colour only when there is something to do about it. On a rest day the ring is
    /// the same grey as everything else — the page is not asking for anything.
    static func ringInk(_ cadence: Cadence) -> Color {
        cadence.isDue ? .focusYellow : Color.paper.opacity(0.45)
    }
}


/// The block as months rather than as one unbroken run.
///
/// Same window and very nearly the same square, arranged the way a year is actually
/// read. A contribution graph is a run of weeks with nothing in it to say where you are
/// — you count columns back from the right to work out when March was. A month has a
/// name and a shape, and the shape is the point: August starts on a Saturday this year
/// and September on a Tuesday, so the two blocks are ragged in different places and the
/// eye lands on the right one without counting anything.
///
/// Three months across rather than one. One month spread over the width of the page puts
/// a day at forty points, which is a button rather than a square, and the block stops
/// reading as a record and starts reading as something to press. Three keeps a day near
/// the size it was in the run — small enough that the shape of the month is the thing you
/// see first.
///
/// Sunday first, because that is how a wall calendar is read and this is a calendar. The
/// list underneath still groups its weeks Monday to Sunday, which is the training week
/// and a different thing.
struct CadenceCalendar: View {
    let cadence: Cadence

    /// How many months are on screen, most recent last.
    private static let months = 3
    /// Space between squares as a fraction of one, matching the run's.
    private static let gap: CGFloat = 0.30
    /// Every month is drawn six rows deep whatever it needs, so three blocks side by
    /// side sit on one baseline instead of stepping up and down with the calendar.
    private static let rows = 6
    private static let across = 7 + 6 * gap
    private static let down = CGFloat(rows) + CGFloat(rows - 1) * gap
    /// The air between two months on a page.
    private static let between: CGFloat = 14
    /// The month's name above its squares, and the gap under it — measured off the
    /// type rather than guessed, since the band's whole height is derived from this.
    private static let label: CGFloat = 13
    private static let labelGap: CGFloat = 6

    /// How wide the band came out, so it can say how tall it is.
    @State private var width: CGFloat = 0

    /// The height the squares actually need at this width.
    ///
    /// Said out loud because a `ScrollView` is greedy: offered a column with room to
    /// spare it takes all of it and centres its content, which on a page that does not
    /// scroll reads as a chart marooned in the middle of a field of black. In a list
    /// row that never showed, because the row sized itself to what was in it. So the
    /// band measures its own width and hands back exactly the height three months of
    /// squares come to — no slack above or below.
    ///
    /// The fallback is what a phone-width page comes out at, so the first frame is
    /// already the right size rather than a jump on the second.
    private var height: CGFloat {
        guard width > 0 else { return 110 }
        let month = (width - Self.between * CGFloat(Self.months - 1)) / CGFloat(Self.months)
        return month * Self.down / Self.across + Self.labelGap + Self.label
    }

    /// Sunday first. Fixed rather than taken from the locale: the columns are the shape
    /// of the thing, and a block that started on Monday for some readers would not be
    /// the same picture.
    private var calendar: Calendar {
        var calendar = Calendar.current
        calendar.firstWeekday = 1
        return calendar
    }

    /// Every page, oldest first, each one three months wide and the last ending on the
    /// month you are in.
    ///
    /// Counted back from this month rather than snapped to calendar quarters. A quarter
    /// would put you on Jul–Sep in August, which is two thirds of a page spent on days
    /// that have not happened; counting back keeps today at the right-hand edge, next to
    /// the list of what you did.
    ///
    /// It runs back to the month of the first session and no further — the chart has
    /// never drawn a year you were not climbing in, and paging into one would be the
    /// same lie with a gesture attached.
    private var pages: [[Date]] {
        let calendar = calendar
        guard let thisMonth = calendar.dateInterval(of: .month, for: Date())?.start,
              let firstMonth = calendar.dateInterval(of: .month, for: cadence.start)?.start,
              let span = calendar.dateComponents([.month], from: firstMonth, to: thisMonth).month
        else { return [] }

        let count = max(1, Int(ceil(Double(span + 1) / Double(Self.months))))
        return (0..<count).reversed().map { page in
            (0..<Self.months).reversed().compactMap {
                calendar.date(byAdding: .month, value: -($0 + page * Self.months), to: thisMonth)
            }
        }
    }

    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 0) {
                ForEach(pages.indices, id: \.self) { index in
                    quarter(pages[index])
                        .containerRelativeFrame(.horizontal)
                }
            }
            .scrollTargetLayout()
        }
        .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { width = $0 }
        .frame(height: height)
        // Paged rather than free: three months is the unit the thing is drawn in, and a
        // chart left halfway between two of them is a chart with a month cut down the
        // middle of it.
        .scrollTargetBehavior(.paging)
        // Opens on the most recent page, which is the one the list underneath is about.
        .defaultScrollAnchor(.trailing)
        .scrollIndicators(.hidden)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Training months")
        .accessibilityValue(cadence.summary)
    }

    /// One page: three months side by side.
    private func quarter(_ months: [Date]) -> some View {
        HStack(alignment: .top, spacing: Self.between) {
            ForEach(months, id: \.self) { month in
                VStack(alignment: .leading, spacing: Self.labelGap) {
                    Text(month.formatted(.dateTime.month(.abbreviated)))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Color.dim)
                    grid(of: month)
                }
            }
        }
    }

    /// One month: seven columns of weekday, as many rows as the month runs to, with the
    /// first landing under the weekday it actually falls on.
    ///
    /// No ring on today. It was drawn just outside the square, which is the only place
    /// it fits at this size — and outside the square on the first column, the last
    /// column or the bottom row is outside the canvas, so the marker came out clipped
    /// on exactly the days it was most likely to fall on. Today is the right-hand end
    /// of the last month either way, and the list underneath is today's.
    private func grid(of month: Date) -> some View {
        let calendar = calendar
        let leading = calendar.component(.weekday, from: month) - calendar.firstWeekday
        let offset = (leading + 7) % 7
        let count = calendar.range(of: .day, in: .month, for: month)?.count ?? 30

        return Canvas { context, size in
            let cell = size.width / Self.across
            let step = cell * (1 + Self.gap)
            let radius = cell * 0.28

            for index in 0..<count {
                guard let date = calendar.date(byAdding: .day, value: index, to: month) else { continue }
                let slot = offset + index
                let rect = CGRect(x: CGFloat(slot % 7) * step,
                                  y: CGFloat(slot / 7) * step,
                                  width: cell, height: cell)

                // A day outside the window the cadence covers is drawn as ground rather
                // than left out: the month is a month, and a hole in it would read as a
                // day that went wrong instead of one there is no reading for.
                let state = cadence.day(on: date, calendar: calendar)
                context.fill(Path(roundedRect: rect, cornerRadius: radius),
                             with: .color(state.map(CadenceGrid.fill(for:)) ?? CadenceGrid.ground))
            }
        }
        .aspectRatio(Self.across / Self.down, contentMode: .fit)
    }
}

/// One month of squares, with one week of it lit.
///
/// The three-month band it replaces was the page's widest claim and its least useful:
/// half a year of squares says you have been climbing, which you know. A month is the
/// frame a week sits inside, so it can do the one thing the band could not — say
/// *where* the week you are reading falls, by leaving the rest of the month dim.
///
/// Days outside the shown week are drawn at a fraction of their own colour rather than
/// in grey. The month keeps its shape — you can still see the rhythm — and the week
/// steps out of it without anything being added to the picture.
struct CadenceMonth: View {
    let cadence: Cadence
    /// Any day inside the month to draw. The week to light is taken off it too.
    let week: Date

    private static let gap: CGFloat = 0.30
    private static let across = 7 + 6 * gap
    /// Six rows whatever the month needs, so the block is the same height in February
    /// as in a month that runs over.
    private static let rows = 6
    private static let down = CGFloat(rows) + CGFloat(rows - 1) * gap
    /// What a day outside the shown week keeps of its colour.
    private static let aside: CGFloat = 0.22

    /// Sunday first, matching every other calendar picture in the app.
    private var calendar: Calendar {
        var calendar = Calendar.current
        calendar.firstWeekday = 1
        return calendar
    }

    /// The week to light, taken off the grid's own calendar rather than off the
    /// Monday-to-Sunday training week the page counts by.
    ///
    /// They are not the same seven days, and the drawing has to win. A Monday week laid
    /// over a Sunday grid straddles two rows — six days lit at the end of one and one at
    /// the start of the next — which does not read as a week at all, it reads as a bug.
    /// What the highlight is for is saying *where in the month you are*, and in a picture
    /// made of rows the answer to that is a row.
    private var lit: DateInterval? {
        calendar.dateInterval(of: .weekOfYear, for: week)
    }

    /// The first of the month to draw.
    private var month: Date { Self.month(of: week) }

    /// Which month a week belongs to, when it falls across two of them.
    ///
    /// The week's own date is not the answer. Reading the week of the 31st would draw
    /// August and light two squares in its bottom corner, with the other five days of
    /// that week in a month the picture does not show — which looks exactly like the
    /// highlight being broken. Taken from the middle of the row instead, a week lands in
    /// the month most of it is in, so the run that is lit is the longest one there can be.
    static func month(of week: Date) -> Date {
        var grid = Calendar.current
        grid.firstWeekday = 1
        let row = grid.dateInterval(of: .weekOfYear, for: week)
        let middle = row.map { $0.start.addingTimeInterval($0.duration / 2) } ?? week
        return grid.dateInterval(of: .month, for: middle)?.start ?? middle
    }

    var body: some View {
        let calendar = calendar
        let month = month
        let lit = lit
        let leading = calendar.component(.weekday, from: month) - calendar.firstWeekday
        let offset = (leading + 7) % 7
        let count = calendar.range(of: .day, in: .month, for: month)?.count ?? 30

        return Canvas { context, size in
            let cell = size.width / Self.across
            let step = cell * (1 + Self.gap)
            let radius = cell * 0.28

            for index in 0..<count {
                guard let date = calendar.date(byAdding: .day, value: index, to: month) else { continue }
                let slot = offset + index
                let rect = CGRect(x: CGFloat(slot % 7) * step,
                                  y: CGFloat(slot / 7) * step,
                                  width: cell, height: cell)
                let state = cadence.day(on: date, calendar: calendar)
                let colour = state.map(CadenceGrid.fill(for:)) ?? CadenceGrid.ground
                // Half-open by hand. `DateInterval.contains` takes both ends, and a
                // week's end is the next week's start — so asking it lit eight days,
                // the seventh and then the following Sunday sitting alone on the row
                // below.
                let inWeek = lit.map { date >= $0.start && date < $0.end } ?? false
                context.fill(Path(roundedRect: rect, cornerRadius: radius),
                             with: .color(inWeek ? colour : colour.opacity(Self.aside)))
            }
        }
        .aspectRatio(Self.across / Self.down, contentMode: .fit)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(month.formatted(.dateTime.month(.wide)))
    }
}
