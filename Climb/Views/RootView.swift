import SwiftUI
import SwiftData
import UIKit

/// What the app opens on. First run walks the slideshow, the quiz and the profile;
/// the Today page is on the far side of them.
struct RootView: View {
    @Environment(\.modelContext) private var modelContext
    @State private var onboarding = Onboarding.shared
    @State private var store = Store.shared
    @State private var pulse = Pulse.shared
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        // v3: straight to the app, which opens on the day's check-in and then the
        // tutorial. The old onboarding (slideshow, quiz, profile) is bypassed, not
        // deleted — `phases` still holds it. The paywall and a forced update answer to
        // the server's switches (`Pulse`), so either can go up without a release.
        Group {
            if pulse.mustUpdate {
                UpdateRequiredView()
            } else if pulse.paywallApplies && !store.isPro {
                PaywallView(onPurchase: {})
            } else {
                HomeView()
            }
        }
        .task { await pulse.refresh() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await pulse.refresh() } }
        }
        // The warm-up page is gone: it is a folder on the session page now. Swept
        // across every note at launch rather than only as one is opened, because the
        // list reads notes it has not opened — the row's preview, the climb names, and
        // everything search indexes — and a note still holding its climbs on a page
        // nothing draws reads as a note with nothing in it.
        //
        // Idempotent and quiet: a note with nothing left on the old page is untouched,
        // so this is a no-op on every launch after the first.
        .task {
            var merged = 0
            let sessions = (try? modelContext.fetch(FetchDescriptor<ClimbSession>())) ?? []
            for session in sessions {
                let before = session.warmUpText
                let onOldPage = session.blockList.contains {
                    $0.parent == nil && $0.tabRaw == ClimbSession.legacyWarmUpTab
                }
                guard !before.isEmpty || onOldPage else { continue }
                session.mergeWarmUpIfNeeded()
                merged += 1
            }
            if merged > 0 { try? modelContext.save() }
        }
        // What the App Store says is owned, asked for once at launch and then listened
        // for. Both halves matter: without the refresh a subscriber is locked out of
        // their own sessions until they buy again, and without the listener a lapsed
        // subscription keeps working until the app is next relaunched.
        .task {
            Store.shared.watchForChanges()
            await Store.shared.refresh()
        }
        // Launched with `-resetOnboarding`, the first run starts over at the first
        // question. It moves where you are in the flow and nothing else: no note, no
        // attempt and no video is touched by it, so walking onboarding again is never a
        // thing that can cost you anything.
        .task {
            guard ProcessInfo.processInfo.arguments.contains("-resetOnboarding") else { return }
            // A fresh anonymous identity along with the fresh flow. Analytics counts
            // people, not runs: walking onboarding ten times as one person is one
            // person who reached the end, and a funnel built on that reads 1 however
            // many passes went into it. Starting a new identity makes a test pass look
            // like what it is standing in for — somebody arriving for the first time.
            onboarding.reset()
        }
        // And launched with `-replayOnboarding`, the first run starts over with every
        // answer still in place: the same walk, drawn from the real numbers, on a phone
        // that has already done it. Nothing is cleared and nothing is counted twice —
        // this is for watching the flow, not for testing it.
        .task {
            guard ProcessInfo.processInfo.arguments.contains("-replayOnboarding") else { return }
            onboarding.replay()
        }
        // And with `-showProfile`, straight to the last screen of it. The flow in front
        // of the profile is a couple of minutes to walk and the pledge at the end is the
        // part worth watching fifty times; this opens on the part worth watching.
        .task {
            guard ProcessInfo.processInfo.arguments.contains("-showProfile") else { return }
            onboarding.showProfile()
        }
    }

    /// The first-run flow proper, once the slideshow is behind them.
    @ViewBuilder
    private var phases: some View {
        switch onboarding.phase {
        case .quiz:
            QuizView(onFinish: onboarding.finishQuiz)
        case .loading:
            LoadingView(onFinish: onboarding.finishLoading)
        case .profile:
            // What the quiz was for, before anything is asked for in return: the
            // answers drawn as one shape. It comes before the wall on purpose —
            // this is the screen that makes the wall worth answering.
            ProfileView(onFinish: onboarding.finishProfile)
        case .paywall:
            // A screen of its own rather than a cover over anything: there is
            // nothing behind it at this point in the flow, and nothing behind it
            // is the point — it is the only way on.
            PaywallView(onPurchase: finishPaywall)
        case .done:
            // The wall is the door to the app, not a screen at the end of
            // onboarding: a subscription that lapses, is refunded, or was never
            // bought puts it straight back up. Nothing is deleted by it — what was
            // written is still there on the other side of paying again.
            if store.isPro || !Onboarding.showsPaywall {
                // v3: the tabs, opening on the day's check-in and then the tutorial.
                HomeView()
            } else {
                PaywallView(onPurchase: {})
            }
        }
    }

    /// Out of the paywall into the walkthrough, or — while onboarding is what is being
    /// worked on — back to the top of the flow for another pass. The practice note
    /// carries over from the last pass rather than being wiped for the next one; a
    /// debug loop is not a good enough reason for the app to throw a note away.
    private func finishPaywall() {
        guard Onboarding.loopsForDevelopment else {
            onboarding.finishPaywall()
            return
        }
        onboarding.reset()
    }
}


/// Shown when the server says this build is too old to keep running.
private struct UpdateRequiredView: View {
    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "arrow.down.app.fill")
                .font(.system(size: 56))
            Text("Update Crux")
                .font(.system(size: 28, weight: .bold))
            Text("This version is out of date. Update in the App Store to keep going — everything you've recorded is still here.")
                .font(.system(size: 16))
                .foregroundStyle(Color(white: 0.6))
                .multilineTextAlignment(.center)
        }
        .foregroundStyle(.white)
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black)
    }
}
