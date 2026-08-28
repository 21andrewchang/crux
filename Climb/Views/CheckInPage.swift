import SwiftUI

/// The check-in tab: the readiness card, and nothing else.
///
/// This is the page that kept `NoteEditor` alive. The card is a `UIView`, and for a
/// long time the only way it reached the screen was as an `NSTextAttachment` parked on
/// an invisible line inside a text view — which meant three and a half thousand lines
/// of rich-text machinery existed to position one card on a page nobody could type in.
/// It is hosted directly now.
///
/// Nothing here scrolls and nothing here is editable, which is `NoteTab`'s own reading
/// of this page: it is one card of a known size, sitting in the middle of what the
/// header leaves it. Tapping it puts the questions back up.
struct CheckInPage: View {
    @Bindable var session: ClimbSession
    /// Where the head of the note comes to rest, so the card starts under it rather
    /// than behind it — the same line every other page starts its content on.
    var topInset: CGFloat
    /// The card was tapped: put `CheckInFlow` back over the screen.
    var onOpen: () -> Void

    var body: some View {
        // Read off the model rather than held, so answering the questions again moves
        // the card without anything having to be told to refresh. That is the whole of
        // what `refreshCheckIn()` used to do by hand, through the text storage.
        CheckInCard(answers: session.checkIn, onOpen: onOpen)
            .padding(.horizontal, 16)
            // Centred in the strip that is actually readable — between the foot of the
            // pills and the top of the bar — rather than in the page. The page runs the
            // whole height of the screen and the bar covers the last of it, so centring
            // in the page put the card visibly low, sitting toward the toolbar with the
            // gap under the pills left open above it.
            //
            // The insets go outside the frame on purpose: they take their room off what
            // is proposed to it, so the card centres in what is left rather than being
            // centred and then pushed down by the same amount.
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            .padding(.top, topInset)
            .padding(.bottom, SessionBlockView.parkedBarClearance)
            .contentShape(.rect)
    }
}

/// `CheckInCardView` on its own, without a text view around it.
///
/// The card sizes itself with Auto Layout in the user's own text size, so its height is
/// measured rather than assumed — the same reasoning the attachment used, which is why
/// the view is reused as it stands rather than rebuilt in SwiftUI. A second drawing of
/// the same reading is a second thing to keep in step with `CheckInFlow`.
private struct CheckInCard: UIViewRepresentable {
    let answers: [Int]
    let onOpen: () -> Void

    func makeUIView(context: Context) -> CheckInCardView {
        let card = CheckInCardView()
        card.setContentHuggingPriority(.required, for: .vertical)
        card.setContentCompressionResistancePriority(.required, for: .vertical)
        card.onOpen = onOpen
        card.configure(answers: answers)
        return card
    }

    func updateUIView(_ card: CheckInCardView, context: Context) {
        // The closure is replaced every pass: it captures the view that made it, and
        // that view is new on every body.
        card.onOpen = onOpen
        card.configure(answers: answers)
    }

    /// The height the card actually lays out at, handed to SwiftUI rather than guessed.
    /// Without this the card is given whatever the parent proposes and its rows are
    /// squeezed at the larger text sizes.
    func sizeThatFits(_ proposal: ProposedViewSize,
                      uiView card: CheckInCardView,
                      context: Context) -> CGSize? {
        let width = proposal.width ?? UIView.layoutFittingCompressedSize.width
        let fitted = card.systemLayoutSizeFitting(
            CGSize(width: width, height: UIView.layoutFittingCompressedSize.height),
            withHorizontalFittingPriority: .required,
            verticalFittingPriority: .fittingSizeLevel)
        return CGSize(width: width, height: ceil(fitted.height))
    }
}
