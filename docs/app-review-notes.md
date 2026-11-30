# App Review Notes — Nou 1.0

Paste below the line into **App Review Information → Notes**, and send the same text as
the reply to the rejection with the recording attached.

---

1. Attached. Camera and mic prompts aren't in it because the test device already granted them. They fire on a fresh install, on the camera page. No login, no purchase, and nothing shared between users, so none of those flows exist.
2. iPhone 16 Pro, iOS 26.6 (minimum iOS 26). Does not support iPad.
3. A training log for bouldering: log each attempt on a climb with a short video, rate the effort, pin notes to a moment in that video, and search past sessions. Fully free in this version — no accounts, no ads, nothing gated; we plan to add paid features later. For people who climb at bouldering gyms and want to log their training to improve.
4. No credentials needed. Open the app → complete onboarding → start a session → add a climb → record an attempt → rate the effort → tap the attempt to play it back and pin a note → end the session.
5. Apple CloudKit (the user's own private iCloud database) and APNs silent pushes to drive that sync. A small first-party server (Cloudflare Workers) receives anonymous counts — install, check-in finished, tutorial finished, video recorded — against a random on-device ID, and serves remote settings. No advertising identifier, no cross-app tracking, no ATT prompt. No third-party analytics, auth, payments backend, or AI. Videos stay on the device.
6. None. Identical everywhere, English only.
7. Neither.

Privacy policy: https://21andrewchang.github.io/crux/privacy/
