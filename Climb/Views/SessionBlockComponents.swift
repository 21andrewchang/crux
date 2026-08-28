import SwiftUI
import UIKit

/// The note's own components, on the structured page.
///
/// The rows, headings and chevrons a session is drawn out of, each used by the page
/// and by a climb's own sheet — one component per thing, so the two can never draw a
/// go differently.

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

/// What a card looks like once it is off the page and in your finger.
///
/// A small capsule rather than the row itself. A drag preview is snapshotted out of
/// the layout, and the two cards that move — a go and a focus — are both built out of
/// UIKit views that do not survive that trip intact; the go's is a whole
/// `AttemptRowView` with a thumbnail in it. What you need to see while your finger is
/// down is *which thing you picked up*, and one line says that at a size you can see
/// the page around.
struct DragLiftView: View {
    let text: String
    let icon: String
    let tint: Color

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .semibold))
            Text(text)
                .font(.system(size: 15, weight: .medium))
                .lineLimit(1)
        }
        .foregroundStyle(tint)
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        // Grey too, for the same reason: what is in your finger already has a colour of
        // its own — the climb's tape, the focus's mark — and a coloured ground under it
        // is a second one competing with the thing it is carrying.
        .background(
            Capsule()
                .fill(Color.raise)
                .overlay(Capsule().stroke(Color.hairline, lineWidth: 1))
        )
    }
}

/// The climb's dot, and the way it takes its colour.
///
/// The dot is the one mark on the page that carries a wall colour, and it is worked
/// out from the name as the name is typed — `ClimbTint` reads the first colour word it
/// finds and everything else is grey. So the moment you finish typing "blue" the dot
/// stops being nothing in particular and becomes the tape you climbed on, which is the
/// app quietly saying *I understood you*. Cutting from grey to blue between two
/// keystrokes threw that away: the frame it happened on is the frame your eye was on
/// the letters, so the confirmation arrived and was never seen.
///
/// So it pops. The dot jumps to half again its size and springs back past its own
/// resting size before it settles, and the colour crossfades under the jump — fast
/// enough to be over before the dot is back, slow enough not to be a cut.
///
/// The whole thing is under three tenths of a second. It is answering a keystroke, and the reply
/// to a keystroke has to land inside the gap before the next one — a beat longer and
/// you are typing over the top of it, which is how a confirmation turns into a thing
/// flapping beside the words.
///
/// The size is what carries it and the fade is what makes it clean. A pop with a hard
/// colour change in it flickers, because the swap lands on one frame in the middle of a
/// movement; a fade with no pop is a ten point dot changing hue in the corner of your
/// eye, which is what this was trying to fix. Neither one alone is anything.
///
/// It has been other things. A ring widening out of it read as a notification, which is
/// far too much to say about the app understanding a word. Liquid rising through it
/// behind a travelling waterline was the right idea at four times the size — at ten
/// points across, the surface is a point and a half of wave nobody can see, and all
/// that arrives is the dot being briefly half empty.
struct ClimbDotView: View {
    let name: String
    var side: CGFloat = ClimbDot.side

    private var swatch: ClimbTint.Swatch { ClimbTint.swatch(for: name) }
    private var tint: Color { Color(swatch.color) }

    /// The colour underneath, held only for the length of the crossfade.
    @State private var under: ClimbTint.Swatch?
    /// How far the new colour has come up over the old one.
    @State private var fade: CGFloat = 1

    var body: some View {
        ZStack {
            Circle()
                .fill(Color((under ?? swatch).color))
            Circle()
                .fill(tint)
                .opacity(fade)
        }
        .frame(width: side, height: side)
        // Out and back, rather than a spring run from an impulse. A spring can only be
        // told where to end up, so the jump out has to be a cut on the first frame; two
        // keyframes give the dot the same springiness on the way out as on the way home.
        .keyframeAnimator(initialValue: 1.0, trigger: swatch) { dot, scale in
            dot.scaleEffect(scale)
        } keyframes: { _ in
            SpringKeyframe(1.55, duration: 0.09, spring: .snappy)
            // Its own spring rather than `.bouncy`, which is half a second long by
            // definition — the dip and the recovery were happening at the pace of a
            // sheet being presented. Same bounce, run in under a quarter of the time:
            // it goes under its own size on the way back and comes up again fast enough
            // to read as one snap. Landing dead on 1 is a dot that grew and stopped;
            // the dip is the whole difference between a pop and a zoom.
            SpringKeyframe(1.0, duration: 0.2, spring: Spring(duration: 0.19, bounce: 0.45))
        }
        .onChange(of: swatch) { previous, _ in pop(over: previous) }
    }

    private func pop(over previous: ClimbTint.Swatch) {
        under = previous
        fade = 0
        withAnimation(.easeOut(duration: 0.12)) {
            fade = 1
        } completion: {
            // Covered now — but the old colour is a rim of antialiasing under the new
            // one until it goes.
            under = nil
        }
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
    /// Whether a focus is being held over this row right now — the row it would join
    /// if the finger came up here.
    var isDropTarget: Bool = false
    let onRecord: () -> Void
    let onToggleFold: () -> Void
    let onDelete: () -> Void

    private var name: String { block.text }

    /// Whether this row is the one being renamed. A climb's name is a label most of
    /// the time and a field only while you are changing it — which is what lets a tap
    /// on it mean "fold", the thing you do to a climb far more often than you rename
    /// one.
    private var isEditing: Bool { focus == block.id }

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
            ClimbDotView(name: name)
                .padding(.leading, ClimbDot.lead)
                .padding(.trailing, ClimbDot.gutter
                         - ClimbDot.side
                         - ClimbDot.lead)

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
        // A grey ground under the name, not a coloured one. The page keeps its one
        // colour for the thing you are about to act on, and a row lighting up under a
        // finger is the page answering a gesture already in progress — it needs to be
        // unmistakable, not loud.
        //
        // Behind the row rather than around it, and taller than the line, so the name
        // stays put: a target that pushes the page about is a target you have to chase.
        .background {
            RoundedRectangle(cornerRadius: AttemptRowView.cardRadius, style: .continuous)
                .fill(Color.white.opacity(isDropTarget ? 0.10 : 0))
                .padding(.vertical, -6)
                .padding(.horizontal, -8)
        }
        .animation(.easeOut(duration: 0.12), value: isDropTarget)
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
    /// Whether a climb is being held over this row right now — the folder it would be
    /// filed into if the finger came up here. The same light a climb shows a go, for
    /// the same reason: the row is the target, so the row is what answers.
    var isDropTarget: Bool = false
    let onToggleFold: () -> Void
    /// Takes the folder off the page and leaves its climbs where it stood. Never a
    /// delete: a folder is a grouping, not a thing with recordings of its own, so the
    /// most you can want is for the grouping to stop — and nothing is lost doing it,
    /// so nothing has to be confirmed. Reached the two ways a climb's menu is: press
    /// and hold, or backspace on an empty name.
    let onUngroup: () -> Void

    /// The climb heading's own dot, at its own size. These stand for those rows, so
    /// they are the same mark rather than a smaller echo of it — a shut section reads
    /// as the climbs under it having stacked up onto one line.
    private static let dotSide = ClimbDot.side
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
                              onCommit: commit,
                              // Backspace on a name already emptied: the folder was a
                              // mistake, and takes itself back — the same answer a
                              // draft gives, rather than sitting there as "New Folder".
                              // Its climbs, if any, stay on the page.
                              onDeleteWhenEmpty: onUngroup)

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
        .background {
            RoundedRectangle(cornerRadius: AttemptRowView.cardRadius, style: .continuous)
                .fill(Color.white.opacity(isDropTarget ? 0.10 : 0))
                .padding(.vertical, -6)
                .padding(.horizontal, -8)
        }
        .animation(.easeOut(duration: 0.12), value: isDropTarget)
        .contentShape(Rectangle())
        .onTapGesture(perform: onToggleFold)
        // Press and hold for the rest, the same menu a climb has. The name is a live
        // field, so a hold on the letters themselves is the keyboard's; the row past
        // them — dots, chevron, the empty run to the edge — is where the menu is.
        .contextMenu {
            Button("Ungroup", systemImage: "folder.badge.minus", action: onUngroup)
        }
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

/// A clip written on an attempt: the mark, what was said, and the moment it was said
/// at. No ground of its own — it is drawn inside the block's card, which is the one
/// box the row and its clips share.
struct ClipLineView: View {
    let text: String
    let clock: String?
    let isLast: Bool
    let onTap: () -> Void
    /// The words to pick out of this line, when it is being shown as something that
    /// was searched for. Nil on the note's own page, where nothing is being looked
    /// for and the line is simply the line.
    var highlight: SearchTerms?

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
                .frame(width: NoteMark.iconSize.width, alignment: .leading)
                .padding(.leading, AttemptRowView.glyphLeading + NoteMark.iconLead)
                .padding(.trailing, NoteDocument.bookmarkGutter
                         - NoteMark.iconLead
                         - NoteMark.iconSize.width)

                Text(highlight?.marked(text) ?? AttributedString(text))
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
            .padding(.bottom, isLast ? NoteMark.cardBottomPadding : 0)
            .frame(maxWidth: .infinity, alignment: .leading)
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
    /// Nil where the go is being shown rather than kept — see `AttemptRowView`.
    var onDelete: (() -> Void)?
    let onSeek: (TimeInterval) -> Void
    /// The words to pick out of the clips written on this go. Set only by search,
    /// which draws a whole attempt to answer a query and marks the line that answered
    /// it — the clip is read in the run of the go it came out of, which is the only
    /// place it means anything.
    var highlight: SearchTerms?

    /// How tall the clips stand at their own size — what the reveal opens to.
    @State private var clipsHeight: CGFloat = 0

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
            AttemptRowView(
                snapshot: snapshot,
                hasNotes: !clips.isEmpty,
                notesFolded: isFolded,
                onTap: onTap,
                onToggleFold: onToggleFold,
                onDelete: onDelete
            )
            // Over the clips, so the edge that uncovers them is the row's own.
            .zIndex(1)

            // The clips stay where they are; the card's own bottom edge travels down
            // and uncovers them, top line first.
            //
            // They used to slide out from under the row, which meant the first line
            // arrived cut off through the middle of its own letters — you read the
            // bottom halves of the words before the tops caught up. Uncovering shows
            // whole lines from the first frame.
            //
            // Always laid out, never conditional: the height is measured off the
            // clips at their own size and then animated to, which is the only way the
            // reveal has anywhere to travel to. Folded they are a zero-height strip
            // with nothing to hit and nothing to read out.
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(clips.enumerated()), id: \.offset) { index, clip in
                    ClipLineView(text: clip.text,
                                 clock: clip.clock,
                                 isLast: index == clips.count - 1,
                                 onTap: {
                                     if let seconds = clip.seconds { onSeek(seconds) } else { onTap() }
                                 },
                                 highlight: highlight)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { clipsHeight = $0 }
            // Natural height until it has been measured, so a block that opens already
            // unfolded — a fresh page, a scroll back — draws at full height on its
            // first pass rather than flashing shut.
            .frame(height: isFolded ? 0 : (clipsHeight > 0 ? clipsHeight : nil),
                   alignment: .top)
            .allowsHitTesting(!isFolded)
            .accessibilityHidden(isFolded)
        }
        // One card around the row and everything written on it, clipped to itself, so
        // the box grows downward and the clips are drawn out of it rather than onto it.
        .background(AttemptRowView.cardFill)
        .clipShape(.rect(cornerRadius: AttemptRowView.cardRadius, style: .continuous))
        // Opening waits for the count to drop out of the row first; shutting goes at
        // once, and the count comes back on the far side of it.
        .animation(isFolded
                   ? AttemptRowView.foldMotion
                   : AttemptRowView.foldMotion.delay(AttemptRowView.countDuration),
                   value: isFolded)
        .padding(.top, topGap)
    }

    /// The same snapshot the old page hands its rows.
    private var snapshot: AttemptSnapshot {
        AttemptSnapshot(ordinal: ordinal,
                        duration: attempt.videoDuration,
                        notes: attempt.notes,
                        thumbnail: VideoStore.thumbnail(for: attempt),
                        effort: attempt.effort)
    }
}

/// A section heading with nothing behind it: the row you type the name into before
/// there is anything on the page. Committing writes the block; leaving writes nothing.
struct DraftHeadingView: View {
    @Binding var name: String
    /// Which heading this will become. A climb draft carries the dot and the climb's
    /// font so the row you are typing into is the row you will end up with — a draft
    /// that looks like something else is a draft you have to imagine the result of.
    var kind: NoteBlock.Kind = .folder
    @Binding var focus: UUID?
    let id: UUID
    let onCommit: (String) -> Void
    /// Backspace with nothing typed: the row was a mistake, and takes itself back.
    let onCancel: () -> Void

    private var isClimb: Bool { kind == .climb }

    /// The words: `paper`, like every other name in the app. A heading used to be *set*
    /// in the tape colour, which painted a thing the name already says — "Blue V4"
    /// reads blue without help — and spent a hue doing it.
    private var ink: Color { Color.paper.opacity(NoteDocument.headerTintAlpha) }

    var body: some View {
        HStack(alignment: isClimb ? .center : .firstTextBaseline,
               spacing: isClimb ? 0 : SectionChevron.gap) {
            if isClimb {
                ClimbDotView(name: name)
                    .padding(.leading, ClimbDot.lead)
                    .padding(.trailing, ClimbDot.gutter
                             - ClimbDot.side
                             - ClimbDot.lead)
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
                              onCommit: { onCommit(raised) },
                              onDeleteWhenEmpty: onCancel)
            Spacer(minLength: 0)
        }
        // No vertical padding, like every other row on the page: the gap at a join
        // belongs to the boundary and is dealt out by `SessionBlockView.gap`, so the
        // draft sits exactly where the row it becomes will sit.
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
    var onDeleteWhenEmpty: (() -> Void)?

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
                           onCommit: onCommit,
                           onDeleteWhenEmpty: onDeleteWhenEmpty)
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
/// The chrome a focus wears: the mark, the words beside it, the yellow ground.
///
/// Shared by the card on the page and the one being typed before there is a block
/// behind it — a draft has to look exactly like the thing it is about to become, and
/// two copies of a card is two cards that drift apart.
struct FocusCard<Content: View>: View {
    @ViewBuilder var content: Content

    /// The card's ground. Low enough to read as tint rather than as a filled button —
    /// at anything stronger the words stopped being the loudest thing on their own card.
    static var fillAlpha: Double { 0.10 }

    static var placeholder: String { "What you're working on" }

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

            content

            Spacer(minLength: 8)
        }
        .padding(AttemptRowView.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: AttemptRowView.cardRadius, style: .continuous)
                .fill(Color.focusYellow.opacity(Self.fillAlpha))
        )
        .contentShape(Rectangle())
    }
}

/// A focus as it is being written, with nothing behind it on the store yet.
///
/// The block is not made until there are words to put in it — the rule the draft
/// heading has always followed, arrived at here the long way round. A focus used to be
/// inserted the moment the button was pressed and deleted again if you left it empty,
/// and the usual way to leave one is to scroll: the keyboard goes down with the drag,
/// the card commits nothing, and a store write plus its save landed on whatever frame
/// the scroll happened to be on. Nothing to delete is faster than any amount of care
/// about when to delete it.
struct DraftFocusView: View {
    @Binding var text: String
    @Binding var focus: UUID?
    let id: UUID
    /// Called with the words when there are some. Never called empty.
    let onCommit: (String) -> Void
    /// Backspace on an empty card: the row was a mistake, and takes itself back.
    let onCancel: () -> Void

    var body: some View {
        FocusCard {
            AccessoryTextField(text: $text,
                               placeholder: FocusCard<EmptyView>.placeholder,
                               font: NoteDocument.quoteFont,
                               ink: Color.paper,
                               focus: $focus,
                               id: id,
                               isFocused: focus == id,
                               onCommit: { onCommit(text.trimmingCharacters(in: .whitespacesAndNewlines)) },
                               onDeleteWhenEmpty: onCancel)
                .frame(height: NoteDocument.quoteFont.lineHeight)
        }
    }
}

struct FocusBlockView: View {
    @Bindable var block: NoteBlock
    @Binding var focus: UUID?
    /// What the page is holding right now — written when this card is picked up. See
    /// `Liftable`, which is the only thing that touches it.
    @Binding var lifted: UUID?
    var onDelete: () -> Void
    /// Left with nothing written in it — the same end as a delete and deliberately not
    /// the same event. A delete is asked for; this is what walking away means, and the
    /// page holds it until it has stopped moving. See `SessionBlockView.retire`.
    var onAbandon: () -> Void
    /// Takes the focus back out of the climb it is filed under. `nil` when it is
    /// already loose on the page, which is what keeps the item off the menu.
    var onTakeOut: (() -> Void)?

    /// Whether the caret is in this card.
    ///
    /// The card used to be a field always, on the argument that it is made with the
    /// caret already in it and focus handed to a view that does not exist is dropped.
    /// That is true and it costs too much now: a `UITextField` owns every long press
    /// that lands on the words — the loupe, the selection — and a long press is how a
    /// focus is picked up and dropped onto a climb. So it renders as its words and
    /// becomes a field when it is tapped, the way a climb's name does. The caret still
    /// arrives on a focus just added: `openNewFocus` hands it over on the next turn of
    /// the run loop, by which time the card is on screen to take it.
    private var isEditing: Bool { focus == block.id }

    /// The gestures are on the resting card only. Dragging a card you are typing into
    /// is not a thing anyone means, and the field underneath wants its long press back
    /// while it has the caret — that is the loupe and the selection.
    @ViewBuilder
    var body: some View {
        if isEditing {
            cardBody(editing: true)
        } else {
            cardBody(editing: false)
                .onTapGesture { focus = block.id }
                // Drag and menu on the same view, in this order. They share the long
                // press: a finger that stays put opens the menu, a finger that moves
                // lifts the card. UIKit runs the two interactions side by side — it is
                // how every row in Files behaves — and the pairing only works from one
                // view, which is why neither of these is wrapped around the other.
                .modifier(Liftable(id: block.id, lifted: $lifted) {
                    DragLiftView(text: block.text.isEmpty ? Self.placeholder : block.text,
                                 icon: "target",
                                 tint: Color.focusYellow)
                })
                .contextMenu {
                    if let onTakeOut {
                        Button("Take out of climb", systemImage: "arrow.up.left", action: onTakeOut)
                    }
                    Button("Delete", systemImage: "trash", role: .destructive, action: onDelete)
                }
        }
    }

    @ViewBuilder
    private func cardBody(editing: Bool) -> some View {
        FocusCard {
            if editing {
                AccessoryTextField(text: $block.text,
                                   placeholder: Self.placeholder,
                                   font: NoteDocument.quoteFont,
                                   ink: Color.paper,
                                   focus: $focus,
                                   id: block.id,
                                   isFocused: focus == block.id,
                                   onCommit: commit,
                                   // Backspace on an empty focus is the same answer as
                                   // leaving it empty, arrived at deliberately rather
                                   // than by walking away — same result, now.
                                   onDeleteWhenEmpty: onDelete)
                    .frame(height: NoteDocument.quoteFont.lineHeight)
            } else {
                // One line, like the field it swaps with — a `UITextField` cannot wrap,
                // so a card that wraps at rest would change height under the tap.
                Text(block.text.isEmpty ? Self.placeholder : block.text)
                    .font(Font(NoteDocument.quoteFont))
                    .foregroundStyle(block.text.isEmpty ? Color.paper.opacity(0.4) : Color.paper)
                    .lineLimit(1)
                    .frame(height: NoteDocument.quoteFont.lineHeight, alignment: .leading)
            }
        }
    }

    private static let placeholder = FocusCard<EmptyView>.placeholder

    /// An empty focus is not a focus. Backing out of one having typed nothing takes the
    /// card with it rather than leaving a blank target on the page.
    ///
    /// Handed over as an abandonment rather than a delete, because the usual way to
    /// leave one is to scroll away from it: the keyboard goes down with the drag, this
    /// runs, and a store write plus its save used to land on the main thread under a
    /// finger that was still moving — a hitch you could feel for the length of the
    /// scroll. The card is dead either way; the page decides when to write that down.
    private func commit() {
        let written = block.text.trimmingCharacters(in: .whitespacesAndNewlines)
        block.text = written
        if written.isEmpty { onAbandon() }
    }
}
