import SwiftUI
import UIKit

/// Everything the row needs to draw, snapshotted off the model so the view never
/// reaches back into SwiftData while it is laying out.
struct AttemptSnapshot {
    var ordinal: Int
    var duration: TimeInterval
    var notes: String
    var thumbnail: UIImage?
    var effort: Effort?
}

/// One go: the card at the head of an attempt's box, with the clips written on it
/// hanging off the same ground below.
///
/// This was a `UIView` full of Auto Layout, bridged in through a representable, and
/// before that an `NSTextAttachment` rendered by TextKit. Both existed for the same
/// reason — there were two pages drawing a go, a prose one and a structured one, and
/// the row had to be literally the same object in each so they could not disagree.
/// There is one page now.
///
/// The measurements are the ones the UIKit row laid out to, written down rather than
/// re-derived: the block of text and the square of video are the same height, the row
/// stands at `rowHeight` whatever is in it, and nothing here scales with Dynamic Type
/// because nothing here ever did.
struct AttemptRowView: View {
    let snapshot: AttemptSnapshot
    /// Whether anything is written under this row, and whether it is closed. Open, the
    /// row drops the count — the clips written out below it are the count, said
    /// properly. The card itself belongs to `AttemptBlockView`, which draws one box
    /// around the row and its clips together.
    let hasNotes: Bool
    let notesFolded: Bool
    /// The video half: open the clip.
    let onTap: () -> Void
    /// The name half: fold the clips written underneath away.
    let onToggleFold: () -> Void
    /// From the menu a press and hold puts up. The row goes out of the note; the
    /// attempt behind it is only detached, so undo hands it back.
    ///
    /// Nil where the row is being shown rather than kept — search draws real goes to
    /// say what it found, and a delete on a copy of a row is a delete nobody meant.
    var onDelete: (() -> Void)?

    // MARK: Metrics

    /// How tall a row stands, whatever is in it.
    static let rowHeight: CGFloat = 64

    /// A dark dark grey — a step off the page, nowhere near a light card. The clips
    /// written under the row are drawn on the same fill, so the row and its clips read
    /// as one box.
    static let cardFill = Color(white: 0.06)
    static let cardRadius: CGFloat = 14
    /// The card runs the width of the text column, edge to edge: its left edge is the
    /// left edge of the dot on the climb heading above it, and its right edge is where
    /// that heading's own chevron stops. Everything inside steps in by this to clear
    /// those edges.
    static let cardPadding: CGFloat = 12

    static let thumbnailInset: CGFloat = cardPadding
    /// The gap between the name and the rating under it.
    static let lineGap: CGFloat = 6
    /// The gap between the name and the video at the other end of the row.
    static let labelGap: CGFloat = 14
    /// Where the row's name starts: a step inside the card, the same step the clips
    /// written under it take, so a clip's text and the attempt's name read down one
    /// line.
    static let textColumn: CGFloat = cardPadding
    /// Where the marks on the clip lines below start. Its left edge, not its middle:
    /// the mark stands flush with the "A" of the name above it.
    static let glyphLeading: CGFloat = textColumn

    /// The name, and the height of exactly one line of it — it, not the video beside
    /// it, is what sets the height the two share.
    private static let titleFont = UIFont.systemFont(ofSize: 16, weight: .semibold)
    private static let titleHeight = ceil(titleFont.lineHeight)

    /// The square the video is drawn in: squared off the two lines beside it, so its
    /// top edge is the name's and its bottom edge the rating's — the block of text and
    /// the block of picture are the same object seen twice. A constant rather than a
    /// measurement, because both lines are set in fixed type and this only ever
    /// resolved to one number.
    static let thumbnailSide = titleHeight + lineGap + EffortPill.height

    /// The gap between the rating, the length and the count.
    private static let detailGap: CGFloat = 8

    /// How the card itself opens and shuts — the same spring the rows below it move
    /// down on, so the page settles together.
    static let foldMotion: Animation = .spring(response: 0.22, dampingFraction: 0.85)

    /// How long the count waits before coming back: only as long as the card takes to
    /// pull its first clip line up past the row, which is the moment the two stop
    /// overlapping. Nowhere near the spring's full settle — waiting that out is what
    /// made the number read as arriving late.
    static let foldDuration: TimeInterval = 0.06

    /// How long the count takes to get out of the way — and so the pause before the
    /// card moves at all, which is why it is as short as it can be and still be a
    /// sequence rather than a stutter.
    ///
    /// The two are run one after the other, never together: the count and the clips
    /// are the same fact said at two sizes, and for as long as both were on screen the
    /// row was saying it twice. Opening, the number drops first and the card follows
    /// it; shutting, the card closes and only then does the number come back.
    static let countDuration: TimeInterval = 0.07

    // MARK: State

    /// How many clips were cut out of this go.
    private var clipCount: Int { NoteTimestamp.clips(in: snapshot.notes).count }

    /// Whether the count is out: it is, unless the clips it counts are written out
    /// below, where a number saying how many of them there are is the same thing said
    /// twice.
    private var showsCount: Bool { !(hasNotes && !notesFolded) }

    var body: some View {
        HStack(spacing: Self.labelGap) {
            VStack(alignment: .leading, spacing: Self.lineGap) {
                // The name carries the row — it is what you read to find the attempt
                // you want; everything under it is a detail you check once.
                Text("Attempt \(snapshot.ordinal)")
                    .font(Font(Self.titleFont))
                    .foregroundStyle(Color(uiColor: .label))
                    .frame(height: Self.titleHeight)

                HStack(spacing: Self.detailGap) {
                    EffortPill(effort: snapshot.effort)
                    length
                    // Nothing written on this go, nothing said about it. The mark is
                    // the accent and it means *you wrote something on this one* — drawn
                    // beside a zero it says the opposite in the loudest colour the app
                    // has, and a climb with nine goes under it said it nine times.
                    //
                    // Out of the layout rather than hidden in place: the count only
                    // holds its slot open so that dropping into the clips below does
                    // not move the row, and a go with no clips has nothing to drop.
                    if clipCount > 0 { count }
                }
                .frame(height: EffortPill.height)
            }
            .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 0)

            thumbnail
                .frame(width: Self.thumbnailSide, height: Self.thumbnailSide)
        }
        .padding(.horizontal, Self.cardPadding)
        .frame(height: Self.rowHeight)
        .background(Self.cardFill)
        // The floor the count drops through. Nothing else reaches the edge, and the
        // clips below are drawn on the same fill, so there is no seam to see it at —
        // only a number that sinks out of the line.
        .clipped()
        // The card as the menu lifts it: the row alone, rounded on all four corners
        // whatever the box below it is doing. With the clips open the box runs on past
        // the row, but the piece that lifts is the row, and one cut square at the
        // bottom reads as torn.
        .contentShape(.contextMenuPreview,
                      RoundedRectangle(cornerRadius: Self.cardRadius, style: .continuous))
        .overlay { touchHalves }
        .contextMenu {
            // One item, and the one thing a row can't otherwise be told to do from the
            // note itself: get rid of it. Everything else the row does is a tap on one
            // half of it.
            if let onDelete {
                Button("Delete Attempt", systemImage: "trash", role: .destructive, action: onDelete)
            }
        }
        .animation(showsCount
                   ? .easeOut(duration: Self.countDuration).delay(Self.foldDuration)
                   : .easeIn(duration: Self.countDuration),
                   value: showsCount)
    }

    // MARK: Pieces

    /// How long the take ran, behind the mark that says the number after it is a
    /// running time and not a count — the only thing the word "video" was there to do.
    private var length: some View {
        glyphed("play.fill", pointSize: 10, tint: Color(uiColor: .secondaryLabel),
                text: snapshot.duration.clockString)
    }

    /// How many clips were cut out of the take: the number alone, behind the mark they
    /// all wear. The mark is the accent at full strength — it means *you wrote
    /// something on this go*, which is the one thing on the row worth coming back for,
    /// and a grey one said the opposite.
    ///
    /// It leaves downward, into the clips it was standing in for, and is cut off at
    /// the row's own floor.
    ///
    /// It used to slide left, behind the length beside it — except a label has no
    /// ground, so it crossed straight over the running time and read as still being
    /// there while it faded. Going down it passes behind a real edge, so no fade is
    /// needed: doing both is what made it read as neither.
    ///
    /// Offset rather than removed, so the row is measured with the count in it either
    /// way and nothing beside it moves as it goes.
    private var count: some View {
        glyphed("bubble.left.fill", pointSize: 11, tint: .focusYellow,
                text: "\(NoteTimestamp.clips(in: snapshot.notes).count)")
            .offset(y: showsCount ? 0 : Self.countDrop)
    }

    /// Far enough to be all the way under the row's bottom edge: the rest of its own
    /// line, plus the air the card keeps below it.
    private static let countDrop = EffortPill.height + (rowHeight - thumbnailSide) / 2

    /// A mark and a number on one line: the glyph set in its own size, the digits in
    /// theirs, joined in one run so the baseline is the text system's to work out.
    private func glyphed(_ symbol: String, pointSize: CGFloat,
                         tint: Color, text: String) -> some View {
        let mark = Text(Image(systemName: symbol))
            .font(.system(size: pointSize, weight: .semibold))
            .foregroundStyle(tint)
        return Text("\(mark) \(text)")
            .font(.system(size: 13))
            .foregroundStyle(Color(uiColor: .secondaryLabel))
            .lineLimit(1)
            .fixedSize()
    }

    private var thumbnail: some View {
        RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(Color.white.opacity(0.1))
            .overlay {
                if let image = snapshot.thumbnail {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay {
                            Image(systemName: "play.fill")
                                .font(.system(size: 15, weight: .bold))
                                .foregroundStyle(.white)
                                .shadow(color: .black.opacity(0.35), radius: 3)
                        }
                }
            }
            .clipped()
    }

    /// The row is cut in two down its length, with no glyph to say so: the video and
    /// the end of the card it sits in open the clip, and the name, the length and the
    /// room beside them close the clips underneath. Split on the video's near edge and
    /// judged on x alone, so the whole height of each side answers the same way.
    ///
    /// Nothing written under the row means nothing to fold, and a dead half of a card
    /// is worse than a wide target: the whole thing opens the clip instead.
    private var touchHalves: some View {
        HStack(spacing: 0) {
            Color.clear
                .contentShape(.rect)
                .onTapGesture { hasNotes ? onToggleFold() : onTap() }
            Color.clear
                .frame(width: Self.thumbnailSide + Self.thumbnailInset + Self.labelGap / 2)
                .contentShape(.rect)
                .onTapGesture(perform: onTap)
        }
    }
}

/// A word in a tinted capsule: the rating, in its own colour on a wash of it.
///
/// Unanswered it still stands there, saying so in grey — the question is part of what
/// a row is, and a row that simply left it out gave no sign there was anything to
/// answer. Held at its own height either way, so an unrated attempt's video is the
/// same square as a rated one's.
struct EffortPill: View {
    let effort: Effort?

    private static let font = UIFont.systemFont(ofSize: 12, weight: .semibold)
    private static let padding = (horizontal: CGFloat(9), vertical: CGFloat(3))

    /// What the tag stands at, text or no text — the row squares its video off this.
    static let height = ceil(font.lineHeight) + padding.vertical * 2

    var body: some View {
        let tint = effort?.color ?? Color(uiColor: .systemGray)
        Text(effort?.label ?? "Effort")
            .font(Font(Self.font))
            // The word is never the colour now, only the capsule behind it. The ramp's
            // low end is a dark purple — see `Exertion` — and dark purple text on black
            // is a word you have to hunt for, which is the same call `EffortButton`
            // already made for the same reason.
            .foregroundStyle(effort == nil ? Color(uiColor: .secondaryLabel) : Color.paper)
            .padding(.horizontal, Self.padding.horizontal)
            .frame(height: Self.height)
            // A capsule, not a rounded box: a continuous curve at half the height
            // reads as a squircle, so the ends are drawn circular.
            // A shade stronger than it was for a rated go, so the dark end of the
            // ramp still reads as a colour rather than as an unfilled capsule.
            .background(tint.opacity(effort == nil ? 0.14 : 0.34), in: .capsule)
            .fixedSize()
    }
}
