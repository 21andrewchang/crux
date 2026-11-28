import SwiftUI
import UIKit

/// The rest between goes, as a countdown. Four states:
///
/// - **off** — no countdown; the camera's pill is a bare timer glyph.
/// - **picking** — full screen, choosing a length.
/// - **running, full screen** — the big countdown, display turned down.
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
        screen = .running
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

/// The camera's centre pill: a timer glyph when off, the countdown when running.
struct RestTimerPill: View {
    let timer: RestTimer

    var body: some View {
        Button {
            timer.screen = timer.isRunning ? .running : .picking
        } label: {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                HStack(spacing: 7) {
                    Image(systemName: "timer")
                        .font(.system(size: 17, weight: .semibold))
                    if timer.isRunning {
                        let left = timer.remaining(at: context.date)
                        Text(RestTimer.label(left))
                            .font(.system(size: 16, weight: .semibold).monospacedDigit())
                            .contentTransition(.numericText(countsDown: true))
                    } else {
                        Text("Rest")
                            .font(.system(size: 16, weight: .semibold))
                    }
                }
                .foregroundStyle(timer.isRunning ? Color.yellow : .white)
                .padding(.horizontal, 20)
                .frame(minWidth: 47, minHeight: 47)
                .glassEffect(.regular.interactive(), in: .capsule)
            }
        }
        .buttonStyle(.plain)
        .animation(.snappy(duration: 0.25), value: timer.isRunning)
    }
}

/// Full screen, choosing how long to rest — the system wheel, as the Clock app's timer
/// asks, with its round Cancel and Start under it. Whole minutes only.
struct RestPickerView: View {
    let timer: RestTimer

    static let minutes = Array(1...30)
    private static let scale: CGFloat = 1.7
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
        // The wheel dead centre; the buttons along the bottom.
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
            .frame(width: 180, height: 216)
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
            .padding(.vertical, 216 * (Self.scale - 1) / 2)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black.ignoresSafeArea())
        .overlay(alignment: .bottom) {
            HStack {
                roundButton("Cancel", fill: Color.white.opacity(0.14), text: Color.paper) {
                    timer.screen = .none
                }
                Spacer()
                roundButton("Start", fill: Self.green.opacity(0.22), text: Self.green) {
                    timer.start(TimeInterval(selected * 60))
                }
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 40)
        }
    }

    /// The Clock app's buttons: a filled disc inside a ring of the same colour.
    private func roundButton(_ title: String, fill: Color, text: Color,
                             action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(text)
                .frame(width: 84, height: 84)
                .background(fill, in: .circle)
        }
        .buttonStyle(ShutterButtonStyle())
    }
}

/// Full screen, counting down on black with the display turned down. Tap anywhere to
/// go back to the camera with the countdown still running.
struct RestRunningView: View {
    let timer: RestTimer

    @State private var brightness: CGFloat = UIScreen.main.brightness

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let left = timer.remaining(at: context.date)
            Text(RestTimer.label(left))
                .font(.system(size: 112, weight: .light).monospacedDigit())
                .foregroundStyle(left < 0 ? Color.yellow : Color.paper)
                .contentTransition(.numericText(countsDown: true))
                .animation(.snappy, value: Int(left))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Color.black)
        .ignoresSafeArea()
        .contentShape(.rect)
        .onTapGesture { timer.screen = .none }
        .overlay(alignment: .bottom) {
            Button { timer.cancel() } label: {
                Text("Cancel")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Color.paper)
                    .padding(.horizontal, 28)
                    .frame(height: 47)
                    .glassEffect(.regular.interactive(), in: .capsule)
            }
            .buttonStyle(.plain)
            .padding(.bottom, 24)
        }
        .onAppear {
            brightness = UIScreen.main.brightness
            UIScreen.main.brightness = min(brightness, 0.15)
            UIApplication.shared.isIdleTimerDisabled = true
        }
        .onDisappear {
            UIScreen.main.brightness = brightness
            // Not switched back off here: the rest screens sit over the camera, which
            // keeps the screen on itself and turns that off when it goes.
        }
    }
}
