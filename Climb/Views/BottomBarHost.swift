import SwiftUI

extension View {
    /// The global timer: its duration panel, and the capsule itself — Rest, or the
    /// running countdown — floating above every page of the stack below, simply always
    /// there. Each page's leading items stay ordinary system bottom-bar chrome (that's
    /// what buys the native search-field → pill morph on push); only the timer lives up
    /// here. The capsule steps aside while the keyboard clone is riding. Sheets and
    /// alerts still present above it.
    ///
    /// Applied by whatever is holding a navigation stack — the notes list normally, the
    /// tutorial note on its own during onboarding — so the bar never re-enters or resets
    /// across pushes within it.
    func bottomBarHost(_ barModel: BottomBarModel) -> some View {
        self
            .overlay {
                if barModel.restsHere {
                    TimerBubble(
                        stopwatch: barModel.stopwatch,
                        bottomInset: barModel.timerBottomInset
                    )
                }
            }
            .overlay {
                if barModel.restsHere, barModel.parkedVisible, !barModel.isSearchFieldActive {
                    ZStack(alignment: .bottomTrailing) {
                        Color.clear
                        TimerCapsule(stopwatch: barModel.stopwatch, isLocked: barModel.isRestLocked)
                            .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) {
                                barModel.capsuleWidth = $0
                            }
                            // Pinned to the slot the system actually allocated for the
                            // placeholder item; bottom is the bar's own 28.
                            .padding(.trailing, barModel.capsuleTrailingInset)
                            .padding(.bottom, 28)
                    }
                    .ignoresSafeArea()
                }
            }
            .environment(barModel)
    }
}

/// Relays the system's own "a search is going on" flag out of the searched content.
///
/// A search is not the keyboard. The field stays expanded, holding its query and its
/// clear button, after the keyboard has been slid away — and it ends only when Cancel
/// is pressed. Hanging the search page off the focus instead made sliding the keyboard
/// down close the page while the field it belonged to stayed open, which left the bar
/// saying one thing and the screen another.
///
/// Zero-sized and deaf to touches: it draws nothing and exists to read one value in a
/// place where that value is published.
struct SearchSessionReader: View {
    let onChange: (Bool) -> Void

    @Environment(\.isSearching) private var isSearching

    var body: some View {
        Color.clear
            .frame(width: 0, height: 0)
            .allowsHitTesting(false)
            .onChange(of: isSearching, initial: true) { _, presented in onChange(presented) }
    }
}
