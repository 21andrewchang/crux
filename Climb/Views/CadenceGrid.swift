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
                             with: .color(fill(for: state)))

                // Today gets a ring rather than a fill, so it reads as where you are
                // standing in the block without claiming to be a day that was climbed.
                // Set just outside the square: any further out and it crosses into the
                // days either side, which at this size is a ring round three of them.
                guard !Self.previewsPalette, index == cadence.todayIndex else { continue }
                let ring = rect.insetBy(dx: -cell * Self.gap * 0.42,
                                        dy: -cell * Self.gap * 0.42)
                context.stroke(Path(roundedRect: ring, cornerRadius: radius * 1.4),
                               with: .color(ringInk),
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
    private func fill(for state: Cadence.Day) -> Color {
        state.band.map(colour) ?? Self.ground
    }

    /// Four colours, flat. No pairs, no steps: each is itself at full value wherever it
    /// lands.
    ///
    /// Grey below white is the step that does the work — it puts the merely-tired day
    /// under the ordinary one in brightness without spending a hue on it, which leaves
    /// red and green as the only two colours on the block and therefore the only two
    /// things that catch the eye.
    private static let ordinary = Color.paper
    private static let tired = Color(white: 0.45)
    /// A day you did not check in on, which is most of the block. The paper the squares
    /// are printed on rather than a mark made on it.
    static let ground = Color.paper.opacity(0.10)

    private func colour(_ band: CheckIn.Band) -> Color {
        switch band {
        case .send: Readiness.high
        case .rest: Readiness.low
        case .light: Self.tired
        case .good, .easy: Self.ordinary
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
    private static let ramp: [Cadence.Day] = [.trained(.rest), .trained(.light),
                                              .trained(.easy), .trained(.send),
                                              .missed(nil)]

    private static func preview(at index: Int) -> Cadence.Day? {
        guard index % rows == 0 else { return nil }
        let column = index / rows
        return ramp[min(ramp.count - 1, column * ramp.count / weeksPerBand)]
    }

    /// Colour only when there is something to do about it. On a rest day the ring is
    /// the same grey as everything else — the page is not asking for anything.
    private var ringInk: Color {
        cadence.isDue ? .focusYellow : Color.paper.opacity(0.45)
    }
}
