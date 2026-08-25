import SwiftUI
import UIKit

/// The note's own components, on the structured page.
///
/// The attempt row is the real `AttemptRowView`, wrapped — not a copy of it. Every
/// other measurement here is read off the same constant the TextKit version draws
/// from, so the two pages cannot drift apart: change `dotSide` and both move.

/// One go, drawn by exactly the view the old page draws it with.
struct AttemptRowRepresentable: UIViewRepresentable {
    let snapshot: AttemptSnapshot
    /// Whether anything is written under this row, and whether it is closed — the
    /// row's own expanded state, which squares its bottom corners off against its
    /// notes or rounds them when it stands alone.
    let hasNotes: Bool
    let notesFolded: Bool
    let onTap: () -> Void
    let onToggleFold: () -> Void
    let onDelete: () -> Void

    func makeUIView(context: Context) -> AttemptRowView {
        let row = AttemptRowView()
        row.setContentHuggingPriority(.defaultLow, for: .horizontal)
        // The row has no recognizer of its own: on the old page the text view took the
        // touch and handed the point down. Off that page nothing was calling it, which
        // is why tapping a row did nothing at all. `handleTap` still decides what the
        // point means, so the two halves of the card behave the same in both places.
        let tap = UITapGestureRecognizer(target: context.coordinator,
                                         action: #selector(Coordinator.tapped(_:)))
        row.addGestureRecognizer(tap)
        return row
    }

    func updateUIView(_ row: AttemptRowView, context: Context) {
        row.configure(with: snapshot)
        row.showNotes(hasNotes, folded: notesFolded)
        row.onTap = onTap
        row.onToggleFold = onToggleFold
        row.onDelete = onDelete
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator: NSObject {
        @objc func tapped(_ gesture: UITapGestureRecognizer) {
            guard let row = gesture.view as? AttemptRowView else { return }
            row.handleTap(at: gesture.location(in: row))
        }
    }

    /// The row's own height, the same one the attachment reports to TextKit.
    static var height: CGFloat { AttemptAttachment.rowHeight }
}

/// The fold chevron — the fragments' own image, not a SwiftUI symbol sized to look
/// like it. `.font(.system(size:))` and a `UIImage.SymbolConfiguration` at the same
/// point size do not render the same glyph, which is why the two pages disagreed.
///
/// A climb's is 12pt at the trailing edge; a section's is 17pt a step past the name.
/// Both are centred on the name's capitals rather than on its line box, so the mark
/// sits with the words instead of floating under them.
struct HeadingChevronView: View {
    let icon: UIImage
    let side: CGFloat
    /// The font the name beside it is set in — what the vertical centring is measured
    /// against.
    let font: UIFont
    let isFolded: Bool

    var body: some View {
        // Templated and tinted here rather than taken as drawn. The fragments' icon
        // bakes `.tertiaryLabel` in with `withTintColor`, which resolves against
        // `UITraitCollection.current` — inside a SwiftUI body that is the light
        // appearance, so the glyph came out dark grey on a black page and read as
        // missing. The geometry is still the fragment's; only the colour is ours.
        Image(uiImage: icon.withRenderingMode(.alwaysTemplate))
            .foregroundStyle(Color.dim)
            .rotationEffect(.degrees(isFolded ? -90 : 0))
            .frame(width: side, height: side)
            .alignmentGuide(.firstTextBaseline) { _ in side / 2 + font.capHeight / 2 }
            .animation(.easeInOut(duration: HeadingChevron.spinDuration), value: isFolded)
    }
}

/// "3 attempts", right-aligned against the chevron — the same words, font and colour
/// the fragment writes, "0 attempts" included.
struct HeadingCountView: View {
    let count: Int

    var body: some View {
        Text(count == 1 ? "1 attempt" : "\(count) attempts")
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(Color.dim)
    }
}

/// A climb heading: the dot on the page's own left edge, the name a step past it in
/// the climb's colour, then the count and the chevron at the trailing edge.
///
/// The whole row folds on a tap, and everything else it can do is a press and hold
/// away: record a go, rename it, delete it. One gesture for the thing you do constantly
/// and a menu for the three you do occasionally, rather than a row of small targets
/// that each have to be aimed at.
struct ClimbHeadingView: View {
    @Bindable var block: NoteBlock
    let attempts: Int
    let isFolded: Bool
    /// Which heading holds the keyboard — a climb's name is edited in place now, the
    /// same way a section's always was.
    @Binding var focus: UUID?
    let onRecord: () -> Void
    let onToggleFold: () -> Void
    let onDelete: () -> Void

    private var name: String { block.text }

    /// Whether this row is the one being renamed. A climb's name is a label most of
    /// the time and a field only while you are changing it — which is what lets a tap
    /// on it mean "fold", the thing you do to a climb far more often than you rename
    /// one.
    private var isEditing: Bool { focus == block.id }

    /// The dot: the climb's own tape, at full strength. The only mark on the page that
    /// carries a wall colour.
    private var dotTint: Color { Color(ClimbTint.color(for: name)) }

    /// The words: `paper`, like every other name in the app. A heading used to be *set*
    /// in the tape colour, which painted a thing the name already says — "Blue V4"
    /// reads blue without help — and spent a hue doing it.
    private var ink: Color { Color.paper.opacity(NoteDocument.headerTintAlpha) }

    var body: some View {
        // Centred on the line, not on the name's baseline: `HeadingChevron.rect` and
        // `HeadingCount.rect` both place themselves at the line's own midY. Only a
        // *section's* chevron is cap-height centred, and the dot's own cap-height
        // centring lands within a fraction of the line's centre at this size, so one
        // alignment does the whole row.
        HStack(alignment: .center, spacing: 0) {
            Circle()
                .fill(dotTint)
                .frame(width: ClimbHeaderLayoutFragment.dotSide,
                       height: ClimbHeaderLayoutFragment.dotSide)
                .padding(.leading, ClimbHeaderLayoutFragment.dotLead)
                .padding(.trailing, ClimbHeaderLayoutFragment.dotGutter
                         - ClimbHeaderLayoutFragment.dotSide
                         - ClimbHeaderLayoutFragment.dotLead)

            if isEditing {
                SizedHeadingField(text: $block.text,
                                  placeholder: NoteDocument.climbExample,
                                  font: NoteDocument.headerFont,
                                  ink: ink,
                                  focus: $focus,
                                  id: block.id,
                                  onCommit: commit)
            } else {
                Text(name.isEmpty ? NoteDocument.climbExample : name)
                    .font(Font(NoteDocument.headerFont))
                    .foregroundStyle(name.isEmpty ? ink.opacity(0.4) : ink)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            HeadingCountView(count: attempts)
                .padding(.trailing, 8)

            HeadingChevronView(icon: HeadingChevron.icon(),
                               side: HeadingChevron.side,
                               font: NoteDocument.headerFont,
                               isFolded: isFolded)
        }
        // After the padding, not before it: `contentShape` takes the view as it stands
        // at that point in the chain, so shaping first and padding after leaves the gap
        // above and below the row dead to the touch — a miss just past the name does
        // nothing, which reads as the row being fussy about where you hit it.
        //
        // Everything on this row — dot, name, count, chevron — describes the same
        // thing, so the whole of it does the same thing.
        .contentShape(Rectangle())
        .onTapGesture { if !isEditing { onToggleFold() } }
        // And press and hold anywhere on it for the rest. Recording used to have a plus
        // of its own out here; a dedicated button on every row is a lot of standing
        // furniture for something you do to one climb at a time, and it read as the
        // row's main purpose when folding is.
        .contextMenu {
            // The bottom bar's own glyph — the same action reached two ways should not
            // be two different marks.
            Button("Attempt", systemImage: "video.fill", action: onRecord)
            Button("Edit name", systemImage: "pencil") { focus = block.id }
            Button("Delete", systemImage: "trash", role: .destructive, action: onDelete)
        }
    }

    /// Names read as names whatever they were typed as, the same raise a section gets.
    private func commit() {
        block.text = NoteDocument.capitalizedName(block.text)
    }
}

/// A section heading: 21 bold at the margin, with its own chevron and the room above
/// it that says the list before it has ended.
struct SectionHeadingView: View {
    @Bindable var block: NoteBlock
    let isFolded: Bool
    /// The colour of each climb filed under this section, in the order they were
    /// climbed. Drawn as dots beside the name while the section is shut — see
    /// `climbDots`.
    let climbTints: [Color]
    /// Which heading holds the keyboard, so a section just added opens ready to name.
    @Binding var focus: UUID?
    let onToggleFold: () -> Void

    /// The climb heading's own dot, at its own size. These stand for those rows, so
    /// they are the same mark rather than a smaller echo of it — a shut section reads
    /// as the climbs under it having stacked up onto one line.
    private static let dotSide = ClimbHeaderLayoutFragment.dotSide
    private static let dotGap: CGFloat = 6

    /// Past this the strip stops being readable and starts being a bar. A section with
    /// more climbs than this in it just shows the first few.
    private static let dotLimit = 12

    /// How long after the fold each dot waits its turn. Small enough that a section of
    /// eight is done in under a third of a second — the stagger should read as the
    /// dots arriving in order, not as a queue you are waiting on.
    private static let dotStagger = 0.045

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: SectionChevron.gap) {
            // A field, not a line of the note. It is the section's name and nothing
            // else can be typed into it, which is the whole difference between this
            // and a caret dropped into a document. Committed on the way out as well as
            // on Return: a tap elsewhere is just as much "done naming it".
            SizedHeadingField(text: $block.text,
                              placeholder: NoteDocument.newSectionPlaceholder,
                              font: NoteDocument.sectionFont,
                              // A step off the title's `UIColor.label`, which is pure
                              // white. The note has one title and many sections, and
                              // two things at full strength on the same page both claim
                              // to be the top of it — the step is what says the section
                              // answers to the title rather than rivalling it.
                              //
                              // White at an opacity rather than `paper` at one. `paper`
                              // is already a reduction, so dimming it is two of them
                              // multiplied and the number written here stops meaning
                              // anything you can read off the line. One reduction, one
                              // number: this is 92% of the title.
                              ink: Color.paper,
                              focus: $focus,
                              id: block.id,
                              onCommit: commit)

            // The dots and the chevron travel together in their own row, at zero
            // spacing: the outer stack's gap is the one step after the name, and if
            // the strip were a sibling out here it would take a second gap of its own
            // even while it is empty — which would move the chevron on an unfolded
            // section, where nothing has happened.
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                climbDots

                HeadingChevronView(icon: SectionChevron.icon(),
                                   side: SectionChevron.side,
                                   font: NoteDocument.sectionFont,
                                   isFolded: isFolded)
            }

            // A Spacer, never a `Color.clear`: a colour is greedy in both directions,
            // so in a baseline-aligned row it stretches the line and takes the
            // chevron's alignment with it. The whole row already folds on tap.
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: onToggleFold)
    }

    /// What a shut section says instead of its climbs: one dot each, in their colours,
    /// in the order they were climbed. The section still reads as a single line, and
    /// the line now carries roughly what is under it — six dots is six problems, and
    /// four of them being blue is something you can see without opening anything.
    ///
    /// The dots are always in the tree and take their width from the fold rather than
    /// appearing with it. A view that is only *present* while folded has nothing to
    /// animate from, so it would pop; widening from zero is what lets the chevron slide
    /// out of the way rather than jump.
    ///
    /// Each one is delayed by its own index on the way in, so they arrive left to
    /// right. On the way out they all go at once: closing should feel like one motion,
    /// and a staggered exit reads as the row taking its time to obey you.
    private var climbDots: some View {
        ForEach(Array(climbTints.prefix(Self.dotLimit).enumerated()), id: \.offset) { index, tint in
            Circle()
                .fill(tint)
                .frame(width: isFolded ? Self.dotSide : 0, height: Self.dotSide)
                .padding(.trailing, isFolded ? Self.dotGap : 0)
                .scaleEffect(isFolded ? 1 : 0.3)
                .opacity(isFolded ? 1 : 0)
                .alignmentGuide(.firstTextBaseline) { _ in
                    Self.dotSide / 2 + NoteDocument.sectionFont.capHeight / 2
                }
                .animation(.spring(response: 0.3, dampingFraction: 0.7)
                    .delay(isFolded ? Double(index) * Self.dotStagger : 0),
                           value: isFolded)
        }
    }

    /// Both headings read as names whatever they were typed as — the same raise
    /// `applyStyles` did to the text itself on the old page.
    private func commit() {
        block.text = NoteDocument.capitalizedName(block.text)
    }
}

/// A clip written on an attempt: the bookmark, what was said, and the moment it was
/// said at — on the same card the row above it started, so the two read as one box.
///
/// The old page drew this from `BookmarkLayoutFragment` inside the text's own
/// rendering pass. Every measurement here is that fragment's.
struct ClipLineView: View {
    let text: String
    let clock: String?
    let isLast: Bool
    let onTap: () -> Void

    private static let bubble = Image(systemName: "bubble.left.fill")

    var body: some View {
        Button(action: onTap) {
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                Group {
                    if clock != nil {
                        Self.bubble
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(Color.focusYellow)
                    } else {
                        Color.clear
                    }
                }
                .frame(width: BookmarkLayoutFragment.iconSize.width, alignment: .leading)
                .padding(.leading, AttemptRowView.glyphLeading + BookmarkLayoutFragment.iconLead)
                .padding(.trailing, NoteDocument.bookmarkGutter
                         - BookmarkLayoutFragment.iconLead
                         - BookmarkLayoutFragment.iconSize.width)

                Text(text)
                    .font(Font(NoteDocument.quoteFont))
                    .foregroundStyle(Color.paper)
                    // One line however much was written: a row's clips are a list to
                    // skim, and a wordy one wrapping to four lines buries the rest.
                    .lineLimit(1)
                    .truncationMode(.tail)

                Spacer(minLength: 8)

                if let clock {
                    Text(clock)
                        .font(Font(NoteDocument.quoteFont))
                        .foregroundStyle(Color.dim)
                }
            }
            .padding(.trailing, AttemptRowView.cardPadding)
            .padding(.vertical, 4)
            .padding(.bottom, isLast ? BookmarkLayoutFragment.cardBottomPadding : 0)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                UnevenRoundedRectangle(
                    bottomLeadingRadius: isLast ? AttemptRowView.cardRadius : 0,
                    bottomTrailingRadius: isLast ? AttemptRowView.cardRadius : 0
                )
                .fill(Color(AttemptRowView.cardFill))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// What an attempt's notes read as, line by line: a clip is a line opening with a
/// clock, anything else is a plain note on the same card.
enum ClipLine {
    static func lines(in notes: String) -> [(text: String, seconds: TimeInterval?, clock: String?)] {
        notes.components(separatedBy: "\n").compactMap { line in
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { return nil }
            let range = NSRange(location: 0, length: (trimmed as NSString).length)
            guard let match = NoteTimestamp.regex.firstMatch(in: trimmed, options: [], range: range),
                  match.range.location == 0 else {
                return (trimmed, nil, nil)
            }
            let token = (trimmed as NSString).substring(with: match.range)
            let seconds = NoteTimestamp.seconds(from: token)
            let words = (trimmed as NSString).substring(from: match.range.length)
                .trimmingCharacters(in: .whitespaces)
            return (words, seconds, NoteTimestamp.display(for: seconds))
        }
    }
}

/// An attempt as it reads anywhere it appears: the row, and the clips written on it
/// hanging off the same card. One component, used by the page and by a climb's own
/// sheet, so the two can never draw a go differently.
struct AttemptBlockView: View {
    let attempt: Attempt
    let ordinal: Int
    /// Whether the clips under it are closed.
    let isFolded: Bool
    let onTap: () -> Void
    let onToggleFold: () -> Void
    let onDelete: () -> Void
    let onSeek: (TimeInterval) -> Void
    /// The room above this block. `blockLead` on its own under a heading, which is
    /// what the original leaves there; under another go it also carries that row's
    /// `rowDescent` — the slack the old page got for free from the line break sharing
    /// the row's line, which no longer exists here.
    var topGap: CGFloat = NoteDocument.blockLead

    /// Two goes in a row sit this far apart: the descent hanging under the card above
    /// plus the air over the one below.
    static var stackedGap: CGFloat { NoteDocument.blockLead + NoteDocument.rowDescent }

    var body: some View {
        let clips = ClipLine.lines(in: attempt.notes)
        VStack(alignment: .leading, spacing: 0) {
            AttemptRowRepresentable(
                snapshot: snapshot,
                hasNotes: !clips.isEmpty,
                notesFolded: isFolded,
                onTap: onTap,
                onToggleFold: onToggleFold,
                onDelete: onDelete
            )
            .frame(height: AttemptRowRepresentable.height)

            if !isFolded {
                ForEach(Array(clips.enumerated()), id: \.offset) { index, clip in
                    ClipLineView(text: clip.text,
                                 clock: clip.clock,
                                 isLast: index == clips.count - 1) {
                        if let seconds = clip.seconds { onSeek(seconds) } else { onTap() }
                    }
                }
            }
        }
        .padding(.top, topGap)
    }

    /// The same snapshot the old page hands its rows.
    private var snapshot: AttemptSnapshot {
        AttemptSnapshot(ordinal: ordinal,
                        duration: attempt.videoDuration,
                        rest: attempt.restSeconds,
                        notes: attempt.notes,
                        thumbnail: attempt.thumbnailURL.flatMap { UIImage(contentsOfFile: $0.path) },
                        effort: attempt.effort)
    }
}

/// A section heading with nothing behind it: the row you type the name into before
/// there is anything on the page. Committing writes the block; leaving writes nothing.
struct DraftHeadingView: View {
    @Binding var name: String
    let isFirst: Bool
    /// Which heading this will become. A climb draft carries the dot and the climb's
    /// font so the row you are typing into is the row you will end up with — a draft
    /// that looks like something else is a draft you have to imagine the result of.
    var kind: NoteBlock.Kind = .section
    @Binding var focus: UUID?
    let id: UUID
    let onCommit: (String) -> Void

    private var isClimb: Bool { kind == .climb }

    /// The colour it is already going to be. Typing "Blue" turns the dot blue before
    /// the climb exists, which is the clearest possible confirmation that the name is
    /// doing something.
    /// The dot: the climb's own tape, at full strength. The only mark on the page that
    /// carries a wall colour.
    private var dotTint: Color { Color(ClimbTint.color(for: name)) }

    /// The words: `paper`, like every other name in the app. A heading used to be *set*
    /// in the tape colour, which painted a thing the name already says — "Blue V4"
    /// reads blue without help — and spent a hue doing it.
    private var ink: Color { Color.paper.opacity(NoteDocument.headerTintAlpha) }

    var body: some View {
        HStack(alignment: isClimb ? .center : .firstTextBaseline,
               spacing: isClimb ? 0 : SectionChevron.gap) {
            if isClimb {
                Circle()
                    .fill(dotTint)
                    .frame(width: ClimbHeaderLayoutFragment.dotSide,
                           height: ClimbHeaderLayoutFragment.dotSide)
                    .padding(.leading, ClimbHeaderLayoutFragment.dotLead)
                    .padding(.trailing, ClimbHeaderLayoutFragment.dotGutter
                             - ClimbHeaderLayoutFragment.dotSide
                             - ClimbHeaderLayoutFragment.dotLead)
            }
            // Tapping away is the same answer as backing out: an unnamed draft simply
            // never becomes anything.
            SizedHeadingField(text: $name,
                              placeholder: isClimb ? NoteDocument.climbExample
                                                   : NoteDocument.newSectionPlaceholder,
                              font: isClimb ? NoteDocument.headerFont
                                            : NoteDocument.sectionFont,
                              ink: isClimb ? ink : Color.paper,
                              focus: $focus,
                              id: id,
                              onCommit: { onCommit(raised) })
            Spacer(minLength: 0)
        }
        .padding(.top, isFirst ? NoteDocument.headingSpacing
                               : (isClimb ? NoteDocument.climbHeadingTrail
                                          : NoteDocument.sectionHeadingLead))
        .padding(.bottom, isClimb ? NoteDocument.climbHeadingTrail
                                  : NoteDocument.headingSpacing)
    }

    private var raised: String {
        NoteDocument.capitalizedName(name.trimmingCharacters(in: .whitespacesAndNewlines))
    }
}

/// A heading's name as an editable field exactly as wide as its glyphs.
///
/// A bare `TextField` will not do this: `fixedSize()` leaves it a minimum width, so a
/// short name ("Warmup") left the chevron floating well past where the word ends. The
/// original measures the string — `HeadingPlaceholder.width(of:font:)` — and puts the
/// chevron at `width + gap`, so the width has to come from the text and not from the
/// control. A hidden `Text` carrying the same string in the same font is that measure,
/// and it grows as the name is typed.
struct SizedHeadingField: View {
    @Binding var text: String
    let placeholder: String
    let font: UIFont
    /// What the glyphs are set in. Taken here rather than left to an outer
    /// `.foregroundStyle`, because the `TextField` inside sets its own and wins — a
    /// climb heading handed a tint from the row above it came out plain label white.
    var ink: Color = Color.paper
    @Binding var focus: UUID?
    let id: UUID
    let onCommit: () -> Void

    /// "red v4" as you type it, arriving as "Red V4" — the raise the old page did in
    /// `applyStyles` on every keystroke.
    ///
    /// On the way in rather than on commit, for two reasons. It is what the old editor
    /// did, so a name looks the same while it is being typed as it did before. And a
    /// commit-time raise was not firing at all here: the row swaps the field out of the
    /// tree the moment focus leaves it, so the field's own `onChange(of: focus)` went
    /// with it before it could run.
    ///
    /// `capitalizedName` only raises where the uppercase is the same length, so the
    /// string never changes size under the caret and the caret never jumps.
    private var raised: Binding<String> {
        Binding(get: { text },
                set: { text = NoteDocument.capitalizedName($0) })
    }

    /// The glyphs' own width, measured by the very function the fragment lays the
    /// chevron out against. Not the control's idea of how wide it would like to be:
    /// a `TextField` wants the whole line and `fixedSize()` only takes it down to a
    /// minimum, which is the gap that kept turning up after short names.
    private var width: CGFloat {
        HeadingPlaceholder.width(of: text.isEmpty ? placeholder : text, font: font)
    }

    /// A hair past the last glyph, so the caret standing after it is not clipped.
    private static let caretRoom: CGFloat = 2

    var body: some View {
        // UIKit-backed so it can carry the bar over the keyboard — see
        // `AccessoryTextField`. A SwiftUI `TextField` cannot, which is why this page
        // was the one place in the app with a bare keyboard.
        AccessoryTextField(text: raised,
                           placeholder: placeholder,
                           font: font,
                           ink: ink,
                           focus: $focus,
                           id: id,
                           isFocused: focus == id,
                           onCommit: onCommit)
            .frame(width: width + Self.caretRoom, height: font.lineHeight, alignment: .leading)
    }
}

/// What you are trying on the next go.
///
/// Built on the attempt row's own card so it sits in the column as a peer of the goes
/// around it — same width, same radius, same padding — but tinted, because it is the
/// one thing on the page the app wants you to read before you pull on rather than
/// after you come down.
///
/// The colour is split the way the palette splits everything: the mark carries the
/// accent and the words stay `paper`. A whole line set in yellow is a line you skim
/// past as decoration; a yellow target with plain words after it reads as an
/// instruction. The fill is the same accent at a few percent — enough that the card is
/// a different kind of thing from the attempt above it, not enough to be a highlight.
struct FocusBlockView: View {
    @Bindable var block: NoteBlock
    @Binding var focus: UUID?
    var onDelete: () -> Void

    /// The card's ground. Low enough to read as tint rather than as a filled button —
    /// at anything stronger the words stopped being the loudest thing on their own card.
    private static let fillAlpha: Double = 0.10

    var body: some View {
        // Top-aligned, with the mark centred inside a box the height of the text's own
        // line. Baseline alignment looked right for two pieces of text and is wrong
        // here: a `TextField` on a vertical axis carries its own line box, so its
        // baseline sits lower than a bare glyph's and the two came apart — the mark
        // riding high with air under it, the words pushed down with air over them.
        //
        // Sizing the mark's box to `lineHeight` rather than nudging it by a constant
        // means it stays on the first line when the focus wraps to two.
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "target")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Color.focusYellow)
                .frame(height: NoteDocument.quoteFont.lineHeight)

            // Always a field, never a label that swaps to one. A heading can afford to
            // render as text until it is tapped, because the tap lands on the row and
            // the field arrives with it — here the caret is set the moment the card is
            // made, and focus handed to a view that does not exist yet is simply
            // dropped. So the field is always the thing on screen, and it shows its
            // placeholder rather than being replaced by one.
            AccessoryTextField(text: $block.text,
                               placeholder: "What you're working on",
                               font: NoteDocument.quoteFont,
                               ink: Color.paper,
                               focus: $focus,
                               id: block.id,
                               isFocused: focus == block.id,
                               onCommit: commit)
                .frame(height: NoteDocument.quoteFont.lineHeight)

            Spacer(minLength: 8)
        }
        .padding(AttemptRowView.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: AttemptRowView.cardRadius, style: .continuous)
                .fill(Color.focusYellow.opacity(Self.fillAlpha))
        )
        .contentShape(Rectangle())
        .contextMenu {
            Button("Delete", systemImage: "trash", role: .destructive, action: onDelete)
        }
    }

    /// An empty focus is not a focus. Backing out of one having typed nothing takes the
    /// card with it rather than leaving a blank target on the page.
    private func commit() {
        let written = block.text.trimmingCharacters(in: .whitespacesAndNewlines)
        block.text = written
        if written.isEmpty { onDelete() }
    }
}
