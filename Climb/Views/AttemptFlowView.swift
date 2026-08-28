import AVKit
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// What the flow hands back the moment a recording lands — the attempt is saved
/// there and then, not on a button.
struct CapturedAttempt {
    var videoFilename: String
    var thumbnailFilename: String?
    var duration: TimeInterval
    /// When the recording stopped: what the rest clock — and the rest written onto
    /// the attempt when the page closes — counts from.
    var stoppedAt: Date
}

/// Record → stop (the attempt saves itself, the rest timer starts) → the ordinary
/// attempt page, where it can be annotated, retaken, or deleted.
struct AttemptFlowView: View {
    let attemptID: UUID
    let ordinal: Int
    /// What the go about to be recorded is for — the focus standing when the camera
    /// was opened. The camera screen only: past the shutter the go has its own copy,
    /// and this has already moved on. See the review branch.
    var focus: String = ""
    /// The climb the attempt will belong to; nil when it lands outside any climb.
    var climbName: String? = nil
    /// The app's one rest clock, started here the moment the recording stops and
    /// shown counting down on the page that follows.
    var stopwatch: StopwatchModel
    /// The saved attempt, looked up once the recording has been ingested.
    var attempt: () -> Attempt?
    /// Saves the recording as an attempt. Called straight off the camera.
    var onCapture: (CapturedAttempt) -> Void
    /// Unwinds that save — row, record and video — for both Retake and Delete.
    var onDiscard: () -> Void
    /// Closes the sheet, keeping whatever is saved.
    var onClose: () -> Void

    private enum Phase: Equatable {
        case capture
        case processing
        case review
    }

    @StateObject private var capture = CaptureController()
    @State private var phase: Phase = .capture
    @State private var showingLibrary = false
    /// How far the Photos import has got, nil when nothing is being imported.
    /// It is the honest number: an iCloud download reports through it too.
    @State private var importProgress: Double?
    /// The import in flight, kept so Cancel can actually stop it.
    @State private var importJob: Progress?
    /// Up when the shutter is pressed with a rest still running: recording now is
    /// what cuts the countdown short, so it is the shutter that asks.
    @State private var isConfirmingEarlyAttempt = false

    var body: some View {
        ZStack {
            switch phase {
            case .capture:
                captureScreen
            case .processing:
                Color.black.ignoresSafeArea()
                processingScreen
            case .review:
                // The same page an attempt opens to from the note, over the attempt
                // that was just saved — plus the controls that only a fresh take has.
                // Never nothing: an empty branch here renders as a blank sheet, which
                // is indistinguishable from the app having died on you.
                if attempt() == nil { Color.black.ignoresSafeArea() }
                if let attempt = attempt() {
                    AttemptDetailView(
                        attempt: attempt,
                        ordinal: ordinal,
                        climbName: climbName,
                        // The go's own words, not this view's. Saving the attempt
                        // spends the focus it was taken under, so `focus` — which is
                        // whatever is standing *now* — recomputes to the one before it,
                        // or to nothing: the page showed the right focus while
                        // recording and the wrong one a second later.
                        focus: attempt.focusText,
                        autoplays: true,
                        stopwatch: stopwatch,
                        actions: AttemptActions(
                            onRetake: {
                                onDiscard()
                                phase = .capture
                            },
                            onDelete: {
                                onDiscard()
                                onClose()
                            },
                            isFreshTake: true
                        ),
                        onDone: onClose
                    )
                }
            }
        }
        .animation(.smooth(duration: 0.3), value: phase)
        // Asked here rather than at the camera button in the note: opening the camera
        // costs nothing — rolling on a rest that is still running is the thing worth a
        // second look, and the clock keeps counting behind this until it is answered.
        .alert("Still Resting", isPresented: $isConfirmingEarlyAttempt) {
            Button("Cancel", role: .cancel) {}
            Button("Yes", role: .destructive) { capture.startRecording() }
        } message: {
            Text("Are you sure you want to start an attempt?")
        }
        // Swiping the sheet away is fine wherever nothing is on the line: the idle
        // camera, and the review page, where the attempt is already saved. Only a
        // recording in flight — or the ingest right after it — holds the sheet.
        .interactiveDismissDisabled(phase == .processing || capture.status == .recording)
        .task {
            capture.onFinish = { url, stoppedAt in
                ingest(url: url, stoppedAt: stoppedAt, fromCamera: true)
            }
            await capture.prepare()
        }
        .onDisappear { capture.teardown() }
    }

    // MARK: Capture

    private var captureScreen: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            switch capture.status {
            case .ready, .recording:
                CameraPreview(session: capture.session).ignoresSafeArea()
            case .simulated(let reason):
                simulatorStandIn(reason)
            case .denied:
                permissionMessage
            case .configuring:
                ProgressView().tint(.white)
            }

            VStack(spacing: 0) {
                captureTopBar
                Spacer()
                // The shutter has a row to itself, over the row of everything else the
                // page can do — nothing sits beside the thing the page is for.
                recordButton
                    .padding(.bottom, 26)
                bottomControls
                    .padding(.bottom, 32)
            }
        }
        // Where `bottomControls` leaves the capsule: 28 in from the trailing edge (its
        // own row margin) and 32 above the safe area at the bottom.
        .restPanelHost(stopwatch,
                       bottomInset: screenBottomInset() + 32,
                       trailingInset: 28)
    }

    /// One shape across the top: the way out, the climb, the go, and what the go is
    /// for.
    ///
    /// This was a ✕ disc beside a centred capsule, with the focus in a third bubble
    /// under them — three pieces of glass over a page whose whole job is to show you
    /// the wall. They also could not be made to agree: the disc is a fixed 48 and the
    /// capsule grows a line whenever there is a focus, so one of them was always the
    /// wrong height beside the other. Nothing about them was separate to begin with —
    /// they are one heading — so they are one shape.
    private var captureTopBar: some View {
        VStack(spacing: 7) {
            // Row one: the way out, and the heading centred on the bar.
            HStack(alignment: .center, spacing: 14) {
                Button {
                    capture.teardown()
                    onClose()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 16, weight: .bold))
                        .frame(width: 30, height: 30)
                        // Grown past the glyph so the target is a thumb's worth, now
                        // that there is no disc around it to catch the tap.
                        .contentShape(.rect.inset(by: -9))
                }
                .buttonStyle(.plain)

                Spacer(minLength: 8)

                if capture.status == .recording {
                    Text(capture.elapsed.clockString)
                        .font(.system(size: 17, weight: .semibold).monospacedDigit())
                } else {
                    HStack(spacing: 7) {
                        if let climbName {
                            // The climb's own tape, the same mark it wears at the head
                            // of its line in the note.
                            Circle()
                                .fill(Color(ClimbTint.color(for: climbName)))
                                .frame(width: 9, height: 9)
                        }
                        // The climb is the heading; its number is a footnote on the
                        // same line. At one weight they read as equally important, and
                        // you already know which go you are on — what you want to see
                        // is which problem.
                        Text(climbName ?? "Attempt \(ordinal)")
                            .font(.system(size: 16, weight: .semibold))
                            .lineLimit(1)
                        if climbName != nil {
                            // Same size as the climb beside it. Weight and colour carry
                            // the hierarchy on their own; a point of size on top of them
                            // was too small to read as a decision and just enough to
                            // look like the two lines had come apart.
                            Text("Attempt \(ordinal)")
                                .font(.system(size: 16))
                                .foregroundStyle(Color.dim)
                                .lineLimit(1)
                        }
                    }
                }

                Spacer(minLength: 8)

                // Balances the ✕ so the heading centres on the bar rather than on the
                // room left over beside it — off by half a button is the kind of wrong
                // that reads as sloppy without being obvious.
                Color.clear.frame(width: 30, height: 30)
            }

            // Row two: what the go is for, centred under the heading. It has the full
            // width of the bar to wrap into — it is a sentence, not a label — but it
            // sits on the same axis as the line above rather than hanging off the
            // leading edge under a centred heading.
            if capture.status != .recording, !focus.isEmpty {
                HStack(alignment: .firstTextBaseline, spacing: 7) {
                    Image(systemName: "target")
                        .font(.system(size: 12, weight: .semibold))
                    Text(focus)
                        .font(.system(size: 14, weight: .medium))
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .foregroundStyle(Color.focusYellow)
                .frame(maxWidth: .infinity)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
        .frame(maxWidth: .infinity)
        .glassEffect(.regular.tint(capture.status == .recording ? .red.opacity(0.7) : nil),
                     in: .rect(cornerRadius: 26))
        .foregroundStyle(.white)
        // One margin on three sides. The page runs under the status bar, so the bar
        // leaves its own room — the ✕ disc used to carry that gap inside its 48pt frame,
        // and taking the disc away took the room with it. Equal to the sides, because an
        // inset that is 16 across and something else down reads as a mistake.
        .padding([.horizontal, .top], 16)
    }

    private var bottomControls: some View {
        GlassEffectContainer(spacing: 12) {
            HStack(spacing: 10) {
                HStack(spacing: 4) {
                    // Pulls an attempt in from Photos for climbs someone else filmed,
                    // or that were shot before the app was open. It lands in exactly
                    // the same place a recording does: ingested, saved, and opened on
                    // its own page.
                    Button {
                        showingLibrary = true
                    } label: {
                        barGlyph("photo.on.rectangle")
                            .frame(width: barSlotWidth("photo.on.rectangle"), height: 48)
                            .contentShape(.rect)
                    }
                    // Nothing to import onto mid-take; the shutter owns the screen
                    // while it runs. Dimmed rather than dropped, so the pill keeps
                    // its footprint either way.
                    .opacity(capture.status == .recording ? 0.3 : 1)
                    .allowsHitTesting(capture.status != .recording)

                    // The lens stop as one slot in the pill rather than a strip of
                    // discs over it: where the lens is now, and a tap steps to the
                    // next one, wrapping at the longest. Always in the row — the
                    // stops arrive with the session, and a button appearing a beat
                    // after the bar it belongs to reads as the bar twitching.
                    Button(action: cycleZoom) {
                        Text(zoomLabel(capture.zoom, selected: true))
                            // The rest capsule's own face, so the two read as one
                            // set rather than a small label beside a big clock.
                            .font(restDigitFont)
                            .frame(width: zoomSlotWidth, height: 48)
                            .contentShape(.rect)
                    }
                    .allowsHitTesting(!capture.zoomOptions.isEmpty)
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: .capsule)
                .animation(.smooth(duration: 0.2), value: capture.status)
                .animation(.snappy(duration: 0.2), value: capture.zoom)
                .sensoryFeedback(.selection, trigger: capture.zoom)

                Spacer()

                // Live here too: the rest between goes is picked as often standing at
                // the wall with the camera up as it is from the note. Its panel is
                // hosted by the capture screen itself, over the preview.
                TimerCapsule(stopwatch: stopwatch)
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 28)
        }
        .sheet(isPresented: $showingLibrary) {
            VideoLibraryPicker { provider in
                showingLibrary = false
                importVideo(provider)
            } onCancel: {
                showingLibrary = false
            }
            .ignoresSafeArea()
        }
    }

    /// Wide enough for ".5×" and "10×" alike at the face's size, so stepping through
    /// the stops never resizes the pill.
    private var zoomSlotWidth: CGFloat { 52 }

    /// A rest is on the clock and has not run out — the state the shutter asks about.
    private var isResting: Bool {
        stopwatch.hasStarted && stopwatch.remaining(at: Date()) > 0
    }

    /// What sits over the black between picking a video and the attempt page. A
    /// recording is ingested in a moment and gets the bare spinner; a Photos import
    /// can mean an iCloud download, so it gets the bar it is actually filling and a
    /// way out.
    private var processingScreen: some View {
        VStack(spacing: 18) {
            if let importProgress {
                ProgressView(value: importProgress)
                    .progressViewStyle(.linear)
                    .tint(.white)
                    .frame(width: 200)
                Text("Importing from Photos")
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.7))
                Button("Cancel") {
                    importJob?.cancel()
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white)
                .padding(.top, 4)
            } else {
                ProgressView().controlSize(.large).tint(.white)
            }
        }
        .animation(.smooth(duration: 0.2), value: importProgress == nil)
    }

    /// The Camera app's shutter: a full liquid-glass disc with a red disc on top that
    /// collapses into a rounded square while recording.
    private var recordButton: some View {
        let recording = capture.status == .recording
        let inner: CGFloat = recording ? 32 : 66

        return Button {
            if recording {
                phase = .processing
                capture.stopRecording()
            } else if isResting {
                isConfirmingEarlyAttempt = true
            } else {
                capture.startRecording()
            }
        } label: {
            ZStack {
                Color.clear
                    .frame(width: 76, height: 76)
                    .glassEffect(.regular.tint(.white.opacity(0.25)), in: .circle)
                RoundedRectangle(cornerRadius: recording ? 8 : inner / 2, style: .continuous)
                    .fill(Color(red: 1, green: 0.23, blue: 0.19))
                    .frame(width: inner, height: inner)
            }
            .shadow(color: .black.opacity(0.25), radius: 8, y: 2)
        }
        .buttonStyle(ShutterButtonStyle())
        .disabled(capture.status == .configuring || capture.status == .denied)
        .animation(.bouncy(duration: 0.28), value: capture.status)
    }

    /// Next stop along, back to the widest after the longest.
    private func cycleZoom() {
        let options = capture.zoomOptions
        guard !options.isEmpty else { return }
        let next = options.firstIndex(of: capture.zoom).map { ($0 + 1) % options.count } ?? 0
        capture.setZoom(options[next])
    }

    /// ".5" / "1" / "2" while idle; the selected stop picks up the "×" the way Camera does.
    private func zoomLabel(_ value: CGFloat, selected: Bool) -> String {
        let whole = value == value.rounded()
        var text = whole ? String(Int(value)) : String(format: "%.1f", value)
        if !whole, text.hasPrefix("0") { text.removeFirst() }
        return selected ? text + "×" : text
    }

    private func simulatorStandIn(_ reason: String) -> some View {
        VStack(spacing: 14) {
            Image(systemName: "video.slash")
                .font(.system(size: 44, weight: .light))
            Text(reason)
                .font(.callout)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 260)
        }
        .foregroundStyle(.white.opacity(0.65))
    }

    private var permissionMessage: some View {
        VStack(spacing: 14) {
            Image(systemName: "lock.fill").font(.system(size: 40, weight: .light))
            Text("Camera access is off.\nEnable it in Settings to record attempts.")
                .font(.callout)
                .multilineTextAlignment(.center)
        }
        .foregroundStyle(.white.opacity(0.7))
    }

    /// Pulls the picked video out of Photos and hands it to the same ingest the camera
    /// uses. Cancelling — or a failed load — drops straight back to the camera; there
    /// is nothing half-saved to clean up.
    private func importVideo(_ provider: NSItemProvider) {
        phase = .processing
        importProgress = 0
        Task {
            let url = await copyOutOfLibrary(provider)
            importProgress = nil
            importJob = nil
            guard let url else {
                phase = .capture
                return
            }
            ingest(url: url, stoppedAt: Date(), fromCamera: false)
        }
    }

    /// The file Photos hands back lives only until the completion handler returns, so
    /// it gets moved somewhere we own — a rename, not a second copy of the video.
    @MainActor
    private func copyOutOfLibrary(_ provider: NSItemProvider) async -> URL? {
        var observation: NSKeyValueObservation?
        let url: URL? = await withCheckedContinuation { continuation in
            let job = provider.loadFileRepresentation(forTypeIdentifier: UTType.movie.identifier) { url, _ in
                guard let url else { continuation.resume(returning: nil); return }
                let ext = url.pathExtension.isEmpty ? "mov" : url.pathExtension
                let mine = FileManager.default.temporaryDirectory
                    .appendingPathComponent("picked-\(UUID().uuidString).\(ext)")
                try? FileManager.default.removeItem(at: mine)
                do {
                    try FileManager.default.moveItem(at: url, to: mine)
                } catch {
                    guard (try? FileManager.default.copyItem(at: url, to: mine)) != nil else {
                        continuation.resume(returning: nil); return
                    }
                }
                continuation.resume(returning: mine)
            }
            observation = job.observe(\.fractionCompleted) { job, _ in
                Task { @MainActor in importProgress = job.fractionCompleted }
            }
            importJob = job
        }
        observation?.invalidate()
        return url
    }

    /// Moves the recording into permanent storage, saves it as an attempt, and shows
    /// the attempt's own page over it. The rest timer runs from `stoppedAt` — the
    /// moment the user hit stop, not the moment ingest ends — so the countdown the
    /// page opens on is already the real one.
    private func ingest(url: URL, stoppedAt: Date, fromCamera: Bool) {
        Task {
            let result = await VideoStore.ingest(recordingAt: url, attemptID: attemptID)
            // A take filmed here also lands in Photos, the way any other video shot on
            // the phone would. Videos pulled *out* of the library are already there.
            if fromCamera {
                let saved = VideoStore.directory.appendingPathComponent(result.video)
                Task.detached { await PhotoLibraryExport.save(videoAt: saved) }
            }
            await MainActor.run {
                onCapture(CapturedAttempt(
                    videoFilename: result.video,
                    thumbnailFilename: result.thumbnail,
                    duration: result.duration,
                    stoppedAt: stoppedAt
                ))
                withAnimation(.smooth(duration: 0.35)) {
                    stopwatch.start(120, from: stoppedAt)
                }
                phase = .review
            }
        }
    }
}

/// PHPicker rather than SwiftUI's `PhotosPicker`, for the one setting that decides how
/// long the wait is: `.current` hands over the file as it already sits on disk, where
/// the default re-encodes every video on its way out of the library.
private struct VideoLibraryPicker: UIViewControllerRepresentable {
    var onPick: (NSItemProvider) -> Void
    var onCancel: () -> Void

    func makeUIViewController(context: Context) -> PHPickerViewController {
        var configuration = PHPickerConfiguration(photoLibrary: .shared())
        configuration.filter = .videos
        configuration.selectionLimit = 1
        configuration.preferredAssetRepresentationMode = .current
        let picker = PHPickerViewController(configuration: configuration)
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ picker: PHPickerViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, PHPickerViewControllerDelegate {
        private let parent: VideoLibraryPicker

        init(_ parent: VideoLibraryPicker) { self.parent = parent }

        func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
            guard let provider = results.first?.itemProvider else {
                parent.onCancel(); return
            }
            parent.onPick(provider)
        }
    }
}

/// Dips on touch the way the Camera shutter does — no highlight, just a nudge in scale.
private struct ShutterButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.92 : 1)
            .animation(.snappy(duration: 0.16), value: configuration.isPressed)
    }
}
