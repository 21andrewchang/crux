import SwiftUI
import UIKit

/// The rest between goes, as a countdown. Four states:
///
/// - **off** — no countdown; the camera's pill is a bare timer glyph.
/// - **picking** — full screen, choosing a length.
/// - **running, full screen** — the big countdown.
/// - **running, in camera** — the countdown lives in the camera's pill.
///
/// Off/running is `endsAt`; which screen is up is `screen`.
@Observable
final class RestTimer {
    enum Screen { case none, picking, running }

    static let presets: [TimeInterval] = [60, 90, 120, 180, 240, 300]

    private(set) var duration: TimeInterval?
    private(set) var endsAt: Date?
    var screen: Screen = .none

    private var alarm: Task<Void, Never>?

    var isRunning: Bool { endsAt != nil }

    /// Seconds left; negative once it has run over.
    func remaining(at date: Date) -> TimeInterval {
        guard let endsAt else { return 0 }
        return endsAt.timeIntervalSince(date)
    }

    func start(_ length: TimeInterval) {
        duration = length
        endsAt = Date().addingTimeInterval(length)
        // Straight back to the camera: the shutter's bubble shows the countdown.
        screen = .none
        armAlarm()
    }

    /// Restarts the last length chosen, without opening anything — what stopping a
    /// take does once a length has been picked this session.
    func restartIfChosen() {
        guard let duration else { return }
        endsAt = Date().addingTimeInterval(duration)
        armAlarm()
    }

    /// Clears the countdown and forgets the length.
    func cancel() {
        alarm?.cancel()
        endsAt = nil
        duration = nil
        screen = .none
    }

    /// Stops the countdown but keeps the length, so the next take restarts it.
    func stopForTake() {
        alarm?.cancel()
        endsAt = nil
        if screen == .running { screen = .none }
    }

    private func armAlarm() {
        alarm?.cancel()
        guard let endsAt else { return }
        alarm = Task { @MainActor in
            try? await Task.sleep(for: .seconds(max(0, endsAt.timeIntervalSinceNow)))
            guard !Task.isCancelled else { return }
            let buzz = UINotificationFeedbackGenerator()
            buzz.notificationOccurred(.success)
            try? await Task.sleep(for: .milliseconds(350))
            buzz.notificationOccurred(.success)
        }
    }

    /// "2:00" counting down, "+0:12" once over.
    static func label(_ remaining: TimeInterval) -> String {
        if remaining >= 0 { return ceil(remaining).clockString }
        return "+" + (-remaining).rounded(.down).clockString
    }
}

/// The rest screens as a card over the dimmed camera — the effort selector's shape
/// and movement: the ground goes dark on its own beat, the card grows in over it. No
/// close button: the card's own buttons, or a tap outside, take it away.
struct RestMenu: View {
    let timer: RestTimer
    /// Off where the ground is already drawn underneath (the effort card's, held
    /// down): only the tap outside the card is left here.
    var drawsGround = true
    /// Gone at once rather than shrinking away: in the tutorial the next hint takes
    /// the screen as it goes, and a card fading under it read as one slid beneath.
    var closesInstantly = false

    var body: some View {
        let up = timer.screen != .none
        ZStack {
            Color.black.opacity(up ? (drawsGround ? 0.72 : 0.001) : 0)
                .ignoresSafeArea()
                .contentShape(.rect)
                // Outside the card: put it away. A running rest keeps running.
                .onTapGesture { timer.screen = .none }
                .animation(.easeInOut(duration: 0.1), value: up)
            ZStack {
                switch timer.screen {
                case .none: EmptyView()
                case .picking: card { RestPickerCard(timer: timer) }
                case .running: card { RestRunningCard(timer: timer) }
                }
            }
            .animation(.bouncy(duration: 0.2), value: timer.screen)
        }
        .ignoresSafeArea()
        .allowsHitTesting(up)
        // The screen stays on through the rest. Not switched back off here: the rest
        // sits over the camera, which keeps the screen on itself and turns that off
        // when it goes.
        .onChange(of: up) { _, up in if up { UIApplication.shared.isIdleTimerDisabled = true } }
    }

    private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        content()
            .padding(.top, 18)
            .padding(.bottom, 18)
            .padding(.horizontal, 18)
            .frame(maxWidth: 360)
            .background {
                RoundedRectangle(cornerRadius: 28, style: .continuous)
                    .fill(Color(white: 0.11))
                    .overlay {
                        RoundedRectangle(cornerRadius: 28, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.09), lineWidth: 0.5)
                    }
                    .shadow(color: .black.opacity(0.5), radius: 30, y: 12)
            }
            .padding(.horizontal, 28)
            .transition(.asymmetric(insertion: .scale(scale: 0.9).combined(with: .opacity),
                                    removal: closesInstantly ? .identity
                                                             : .scale(scale: 0.9).combined(with: .opacity)))
    }
}

/// The card's title, set as the effort card's is.
private func restTitle(_ text: String) -> some View {
    Text(text)
        .font(.system(size: 18, weight: .bold))
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.leading, 4)
}

/// One of the card's two buttons, sharing the width.
private func restButton(_ title: String, fill: Color, text: Color,
                        action: @escaping () -> Void) -> some View {
    Button(action: action) {
        Text(title)
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(text)
            .frame(maxWidth: .infinity)
            .frame(height: 50)
            .background(fill, in: .capsule)
            .contentShape(.capsule)
    }
    .buttonStyle(ShutterButtonStyle())
}

/// Choosing how long to rest — the system wheel, as the Clock app's timer asks, with
/// Cancel and Start under it. Whole minutes only.
struct RestPickerCard: View {
    let timer: RestTimer

    static let minutes = Array(1...30)
    private static let scale: CGFloat = 1.3
    /// The Clock app's Start green.
    private static let green = Color(red: 0.19, green: 0.82, blue: 0.35)
    /// Each side of the band's split: number right-aligned, unit left-aligned.
    private static let half: CGFloat = 50
    private static let unitGap: CGFloat = 8

    @State private var selected: Int

    init(timer: RestTimer) {
        self.timer = timer
        let start = Int(((timer.duration ?? 120) / 60).rounded())
        _selected = State(initialValue: min(30, max(1, start)))
    }

    var body: some View {
        VStack(spacing: 8) {
            restTitle("Rest")
            Picker("Rest", selection: $selected) {
                ForEach(Self.minutes, id: \.self) { minute in
                    // The number on the left half; the right half is left empty for
                    // the fixed "min" laid over the band.
                    HStack(spacing: Self.unitGap) {
                        Text("\(minute)")
                            .font(.system(size: 24).monospacedDigit())
                            .frame(width: Self.half, alignment: .trailing)
                        Color.clear.frame(width: Self.half, height: 1)
                    }
                    .tag(minute)
                }
            }
            .pickerStyle(.wheel)
            .frame(width: 180, height: 180)
            // "min" stays put in the band while the numbers turn past it, as Clock does.
            .overlay {
                HStack(spacing: Self.unitGap) {
                    Color.clear.frame(width: Self.half, height: 1)
                    Text("min")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(Color.paper)
                        .frame(width: Self.half, alignment: .leading)
                }
                .allowsHitTesting(false)
            }
            // The wheel's rows are a fixed height and clip a bigger font, so the whole
            // control is scaled instead — rows, band and touch area together.
            .scaleEffect(Self.scale)
            // scaleEffect doesn't take layout room; reserve what it grows into.
            .padding(.vertical, 180 * (Self.scale - 1) / 2)
            HStack(spacing: 12) {
                restButton("Cancel", fill: Color.white.opacity(0.14), text: Color.paper) {
                    timer.screen = .none
                }
                restButton("Start", fill: Self.green.opacity(0.22), text: Self.green) {
                    timer.start(TimeInterval(selected * 60))
                }
            }
            .padding(.top, 8)
        }
    }
}

/// The countdown. Cancel stops it; a tap outside goes back to the camera with it still
/// running. The display is left at its own brightness.
struct RestRunningCard: View {
    let timer: RestTimer

    var body: some View {
        VStack(spacing: 8) {
            restTitle("Rest")
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let left = timer.remaining(at: context.date)
                Text(RestTimer.label(left))
                    .font(.system(size: 72, weight: .light).monospacedDigit())
                    .foregroundStyle(left < 0 ? Color.yellow : Color.paper)
                    .contentTransition(.numericText(countsDown: true))
                    .animation(.snappy, value: Int(left))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
            }
            HStack(spacing: 12) {
                restButton("Cancel", fill: Color.white.opacity(0.14), text: Color.paper) {
                    timer.cancel()
                }
                restButton("Hide", fill: Color.white.opacity(0.14), text: Color.paper) {
                    timer.screen = .none
                }
            }
            .padding(.top, 8)
        }
    }
}
