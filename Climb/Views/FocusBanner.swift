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
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "target")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Color.focusYellow)
                .frame(height: NoteDocument.quoteFont.lineHeight)
            Text(text)
                .font(Font(NoteDocument.quoteFont))
                .foregroundStyle(Color.focusYellow)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
        // Hugging its words, not filling the screen. Stretched edge to edge with a
        // rounded outline it read as an empty text field waiting to be typed into —
        // and its edges landed near, but not on, the top bar's, which is worse than
        // either lining up or plainly not. Sized to content it is the same kind of
        // thing as the title pill above it: a piece of chrome that says something.
        .fixedSize(horizontal: false, vertical: true)
        // Liquid Glass, the same material every other control on this screen is made
        // of — the top bar, the effort button, the timer capsule. A hand-built stack of
        // material-plus-dark-fill was an imitation of it that could not track the
        // background the way the real thing does.
        .glassEffect(.regular, in: .capsule)
        // Room to wrap to a second line before it runs into the edges, and no further.
        .frame(maxWidth: 320)
        .padding(.horizontal, 16)
    }
}
