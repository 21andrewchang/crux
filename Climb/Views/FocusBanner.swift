import SwiftUI

/// The focus set for this go, across the top of the attempt page.
///
/// The same card the note draws a focus in, except that here the words take the accent
/// too rather than sitting in `paper`.
///
/// On the note a focus is one card among many and the mark is enough to pick it out.
/// Over a camera preview it is the only thing on the screen the app is saying, and it
/// has a moving image behind it — so the whole line carries the colour. This is the one
/// moment it exists for: you are looking at the camera and you have not pulled on yet,
/// and the thing you decided last go is in front of you instead of two screens away.
///
/// It carries a material behind the tint rather than sitting on the fill alone: on the
/// note it has a black page under it, and here it has a live camera preview, where a
/// 10% wash over a bright wall is nothing at all.
struct FocusBanner: View {
    let text: String

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "target")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Color.focusYellow)
                .frame(height: NoteDocument.quoteFont.lineHeight)
            Text(text)
                .font(Font(NoteDocument.quoteFont))
                .foregroundStyle(Color.focusYellow)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, AttemptRowView.cardPadding)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        // `raise`, the card step — not a material and not pure black.
        //
        // A material takes its brightness from whatever the lens is pointing at, so
        // over a bright wall the card went pale exactly when the words most needed to
        // hold. Pure black fixed that and went too far the other way: against a camera
        // preview it read as a hole cut in the picture rather than as something laid
        // over it. One step up off the ground is the same value every other card in the
        // app sits at.
        .background {
            RoundedRectangle(cornerRadius: AttemptRowView.cardRadius, style: .continuous)
                .fill(Color.raise)
        }
        // Inset from the screen the way a card on the note is: run edge to edge it
        // stopped being a card and became a strip of chrome, which is what the bars at
        // either end of this screen already are.
        .padding(.horizontal, 16)
    }
}
