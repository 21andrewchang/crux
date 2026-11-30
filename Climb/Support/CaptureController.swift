@preconcurrency import AVFoundation
import Combine
import SwiftUI

/// Drives video capture for one attempt.
///
/// Stopping the recording is the moment that matters: it hands back the file *and*
/// marks the instant the rest timer starts from.
/// `@unchecked Sendable`: published state is only ever mutated on the main actor, and
/// the capture session is only ever touched on `sessionQueue`.
final class CaptureController: NSObject, ObservableObject, @unchecked Sendable {
    enum Status: Equatable {
        case configuring
        case ready
        case recording
        /// No usable camera — Simulator, or permission denied.
        case simulated(reason: String)
        case denied
    }

    @Published private(set) var status: Status = .configuring
    @Published private(set) var elapsed: TimeInterval = 0
    /// Zoom the way the user reads it — 1 means "1×", not the raw device factor.
    /// Starts on the stop the camera opens at, so the bar's lens button reads right
    /// from the first frame rather than after the session finishes configuring.
    @Published private(set) var zoom: CGFloat = CaptureController.preferredZoom
    /// The stops offered by the zoom picker; empty when there's nothing to pick.
    @Published private(set) var zoomOptions: [CGFloat] = []

    let session = AVCaptureSession()

    /// Called with the finished recording and the timestamp recording stopped.
    var onFinish: ((URL, Date) -> Void)?

    private let output = AVCaptureMovieFileOutput()
    private let sessionQueue = DispatchQueue(label: "com.andrewchang.Climb.capture")
    private var ticker: AnyCancellable?
    private var startedAt: Date?
    private var isSimulating = false
    private var device: AVCaptureDevice?
    /// Raw device factor that reads as "1×". On a phone with an ultra-wide lens the
    /// virtual device starts at the widest lens, so 1× sits at the first switch-over point.
    private var baseZoomFactor: CGFloat = 1

    // MARK: Setup

    @MainActor private var preview: CameraPreview.PreviewView?

    /// The live feed's view, made once and attached to the session the first time
    /// it is asked for.
    @MainActor var previewView: CameraPreview.PreviewView {
        if let preview { return preview }
        let view = CameraPreview.PreviewView()
        view.videoPreviewLayer.videoGravity = .resizeAspectFill
        view.videoPreviewLayer.session = session
        preview = view
        return view
    }

    /// Set by the first `prepare`, so the camera screen can ask again for a session
    /// the check-in already warmed up without configuring it twice.
    @MainActor private var didPrepare = false

    /// Starts the camera ahead of its screen — during the check-in — so it is already
    /// running when the screen appears. Only when access is already granted: the
    /// permission prompt belongs over the camera, not over a check-in question.
    @MainActor func prewarm() async {
        guard AVCaptureDevice.authorizationStatus(for: .video) == .authorized else { return }
        await prepare()
    }

    @MainActor func prepare() async {
        #if DEBUG
        print("[Camera] prepare (already: \(didPrepare)) status \(status)")
        #endif
        // Already set up: leaving the camera tears the feed down, so coming back has to
        // start it again — otherwise the preview sits frozen on its last frame.
        guard !didPrepare else {
            if status == .ready || status == .recording { setRunning(true) }
            return
        }
        didPrepare = true
        let authorized = await requestCameraAccess()
        guard authorized else {
            await MainActor.run { self.status = .denied }
            return
        }

        // Device discovery takes a beat; on the main thread it was a stutter in
        // whatever was animating at the time, which was the check-in.
        let found: AVCaptureDevice? = await withCheckedContinuation { continuation in
            sessionQueue.async { continuation.resume(returning: Self.bestBackCamera()) }
        }
        guard let camera = found else {
            await MainActor.run {
                self.status = .simulated(reason: "No camera on this device. Recording will be simulated.")
                // Stand-in stops so the picker still lays out while developing on the Simulator.
                self.zoomOptions = [0.5, 1, 2]
                self.zoom = Self.preferredZoom
            }
            return
        }
        device = camera

        let configured = await withCheckedContinuation { continuation in
            sessionQueue.async {
                // Left to itself the capture session takes the audio session over and
                // stops whatever music is playing the moment the mic comes on. Owning it
                // instead, set to mix, keeps the music going under the recording.
                self.session.automaticallyConfiguresApplicationAudioSession = false
                try? AVAudioSession.sharedInstance().setCategory(
                    .playAndRecord, mode: .videoRecording,
                    options: [.mixWithOthers, .defaultToSpeaker, .allowBluetoothA2DP])
                // A call holding the mic refuses this; then the mic is left out from
                // the start, rather than added and failing the session a second in.
                let audioActive = (try? AVAudioSession.sharedInstance().setActive(true)) != nil
                let useMic = audioActive && !Self.micRefused

                self.session.beginConfiguration()
                self.session.sessionPreset = .high
                // On iPad the app runs in a window beside others; without this the
                // camera is cut off whenever it isn't the only thing on screen.
                if self.session.isMultitaskingCameraAccessSupported {
                    self.session.isMultitaskingCameraAccessEnabled = true
                }
                defer { self.session.commitConfiguration() }

                do {
                    let videoInput = try AVCaptureDeviceInput(device: camera)
                    guard self.session.canAddInput(videoInput) else {
                        continuation.resume(returning: false); return
                    }
                    self.session.addInput(videoInput)

                    if useMic, let mic = AVCaptureDevice.default(for: .audio),
                       let audioInput = try? AVCaptureDeviceInput(device: mic),
                       self.session.canAddInput(audioInput) {
                        self.session.addInput(audioInput)
                    }

                    guard self.session.canAddOutput(self.output) else {
                        continuation.resume(returning: false); return
                    }
                    self.session.addOutput(self.output)

                    self.baseZoomFactor = Self.baseZoomFactor(for: camera)
                    if (try? camera.lockForConfiguration()) != nil {
                        camera.videoZoomFactor = max(self.baseZoomFactor * Self.preferredZoom,
                                                     camera.minAvailableVideoZoomFactor)
                        camera.unlockForConfiguration()
                    }
                    continuation.resume(returning: true)
                } catch {
                    continuation.resume(returning: false)
                }
            }
        }

        guard configured else {
            await MainActor.run {
                self.status = .simulated(reason: "Camera unavailable. Recording will be simulated.")
            }
            return
        }

        // Attached before the session starts: hooking a preview layer up to a session
        // that is already running blocks the main thread for most of a second, which
        // was the freeze between Continue and the camera.
        _ = previewView

        observeSession()
        sessionQueue.async {
            self.session.startRunning()
            // A running session with a mic input mutes every haptic in the app — the
            // rest picker's ticks, the shutter, all of it. iOS lets them through only
            // when asked, and the capture session reconfigures the audio session as it
            // starts, so this goes after `startRunning`.
            try? AVAudioSession.sharedInstance().setAllowHapticsAndSystemSoundsDuringRecording(true)
        }
        let stops = Self.zoomStops(for: camera, base: baseZoomFactor)
        // Attempts are filmed close to the wall, so the widest lens is the useful default.
        let start = stops.contains(Self.preferredZoom) ? Self.preferredZoom : 1
        await MainActor.run {
            self.zoomOptions = stops
            self.setZoom(start)
            self.status = .ready
        }
    }

    /// Watches for the system stopping the feed under us — a runtime error (the media
    /// server resetting, often memory) or an interruption (another app, the audio
    /// session, pressure). Either one leaves the preview frozen on its last frame, so
    /// each is logged and the session started again once it is allowed to run.
    private func observeSession() {
        let center = NotificationCenter.default
        center.addObserver(forName: AVCaptureSession.runtimeErrorNotification,
                           object: session, queue: nil) { [weak self] note in
            let error = note.userInfo?[AVCaptureSessionErrorKey] as? AVError
            print("[Capture] runtime error: \(String(describing: error?.code.rawValue)) \(String(describing: error))")
            guard let self else { return }
            self.sessionQueue.async {
                // Another app holds the mic at a higher priority — a FaceTime or video
                // call is the usual one — and the session dies trying to take it. Video
                // matters more than sound here, so carry on without the microphone.
                if self.isAudioPriorityError(error) {
                    _ = Self.clearsMicRefusal
                    Self.micRefused = true
                    self.dropMicrophone()
                }
                if !self.session.isRunning { self.session.startRunning() }
            }
        }
        center.addObserver(forName: AVCaptureSession.wasInterruptedNotification,
                           object: session, queue: nil) { note in
            let raw = note.userInfo?[AVCaptureSessionInterruptionReasonKey] as? Int
            print("[Capture] interrupted, reason \(String(describing: raw))")
        }
        center.addObserver(forName: AVCaptureSession.interruptionEndedNotification,
                           object: session, queue: nil) { [weak self] _ in
            print("[Capture] interruption ended")
            guard let self else { return }
            self.sessionQueue.async {
                if !self.session.isRunning { self.session.startRunning() }
            }
        }
        center.addObserver(forName: AVCaptureSession.didStopRunningNotification,
                           object: session, queue: nil) { _ in
            print("[Capture] stopped running")
        }
    }

    /// Set when the mic was refused for priority, so every later camera this launch
    /// starts without it instead of failing the same way. Cleared on returning to the
    /// app, by when the call that held it has often ended.
    nonisolated(unsafe) private static var micRefused = false
    private static let clearsMicRefusal: Any = NotificationCenter.default.addObserver(
        forName: UIApplication.willEnterForegroundNotification, object: nil, queue: nil
    ) { _ in micRefused = false }

    /// `AVAudioSession.ErrorCode.insufficientPriority` ('!pri'), however deep it sits.
    private func isAudioPriorityError(_ error: AVError?) -> Bool {
        let priority = AVAudioSession.ErrorCode.insufficientPriority.rawValue
        var current: NSError? = error.map { $0 as NSError }
        while let e = current {
            if e.code == priority { return true }
            current = e.userInfo[NSUnderlyingErrorKey] as? NSError
        }
        return false
    }

    /// Takes the microphone out of the session, so it can run on video alone. On
    /// `sessionQueue`.
    private func dropMicrophone() {
        let mics = session.inputs.compactMap { $0 as? AVCaptureDeviceInput }
            .filter { $0.device.hasMediaType(.audio) }
        guard !mics.isEmpty else { return }
        print("[Capture] microphone unavailable; recording without sound")
        session.beginConfiguration()
        mics.forEach(session.removeInput)
        session.commitConfiguration()
    }

    /// Zoom the camera opens at when the phone can reach it.
    static let preferredZoom: CGFloat = 0.5

    // MARK: Zoom

    func setZoom(_ display: CGFloat) {
        zoom = display
        guard let device else { return }
        let target = min(max(display * baseZoomFactor, device.minAvailableVideoZoomFactor),
                         device.maxAvailableVideoZoomFactor)
        sessionQueue.async {
            guard (try? device.lockForConfiguration()) != nil else { return }
            device.ramp(toVideoZoomFactor: target, withRate: 24)
            device.unlockForConfiguration()
        }
    }

    /// The widest virtual device available, so one camera can cover ultra-wide
    /// through telephoto and the zoom picker gets every stop the phone has.
    private static func bestBackCamera() -> AVCaptureDevice? {
        let preference: [AVCaptureDevice.DeviceType] = [
            .builtInTripleCamera, .builtInDualWideCamera, .builtInDualCamera, .builtInWideAngleCamera,
        ]
        let discovery = AVCaptureDevice.DiscoverySession(deviceTypes: preference,
                                                         mediaType: .video,
                                                         position: .back)
        for type in preference {
            if let match = discovery.devices.first(where: { $0.deviceType == type }) { return match }
        }
        return AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)
    }

    /// Device factor that reads as 1×: the ultra-wide → wide switch-over, or 1 if there's no ultra-wide.
    private static func baseZoomFactor(for device: AVCaptureDevice) -> CGFloat {
        let hasUltraWide = device.constituentDevices.contains { $0.deviceType == .builtInUltraWideCamera }
        guard hasUltraWide, let first = device.virtualDeviceSwitchOverVideoZoomFactors.first else { return 1 }
        return CGFloat(truncating: first)
    }

    /// The 0.5 / 1 / 2 / 5-style stops this camera can actually hit, in display units.
    private static func zoomStops(for device: AVCaptureDevice, base: CGFloat) -> [CGFloat] {
        let minimum = device.minAvailableVideoZoomFactor / base
        let maximum = device.maxAvailableVideoZoomFactor / base

        var stops: Set<CGFloat> = [1]
        if minimum <= 0.5 { stops.insert(0.5) }
        if maximum >= 2 { stops.insert(2) }

        // Telephoto lenses beyond 1× get their own stop, rounded to the nearest half.
        for factor in device.virtualDeviceSwitchOverVideoZoomFactors {
            let display = (CGFloat(truncating: factor) / base * 2).rounded() / 2
            if display > 1, display <= maximum { stops.insert(display) }
        }

        return stops.count > 1 ? stops.sorted() : []
    }

    private func requestCameraAccess() async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: return true
        case .notDetermined: return await AVCaptureDevice.requestAccess(for: .video)
        default:
            // The Simulator reports no device at all; treat that as "fall back", not "denied".
            return AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) == nil
        }
    }

    /// Stops or restarts the feed without tearing the session down — used while a
    /// full-screen timer covers the camera, which also gives the app its haptics back.
    func setRunning(_ running: Bool) {
        print("[Capture] setRunning(\(running))")
        sessionQueue.async {
            if running, !self.session.isRunning { self.session.startRunning() }
            if !running, self.session.isRunning { self.session.stopRunning() }
        }
    }

    func teardown() {
        print("[Capture] teardown")
        ticker?.cancel()
        sessionQueue.async {
            if self.session.isRunning { self.session.stopRunning() }
            // Hand the audio session back. Recording set it to play-and-record, and
            // left there it kept every replay in the app from starting: the player
            // took play() and sat paused. Ambient mixes with music and plays muted
            // video the way the feed wants.
            let audio = AVAudioSession.sharedInstance()
            try? audio.setActive(false, options: .notifyOthersOnDeactivation)
            try? audio.setCategory(.ambient, mode: .default, options: [.mixWithOthers])
        }
    }

    // MARK: Recording

    func startRecording() {
        guard status == .ready || isSimulatedStatus else { return }
        startedAt = Date()
        elapsed = 0
        status = .recording
        ticker = Timer.publish(every: 0.05, on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] _ in
                guard let self, let startedAt = self.startedAt else { return }
                self.elapsed = Date().timeIntervalSince(startedAt)
            }

        if isSimulatedStatus {
            isSimulating = true
            return
        }

        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("attempt-\(UUID().uuidString).mov")
        sessionQueue.async {
            // Only onto a live feed. With the camera interrupted (an iPad window
            // sharing the screen, a call) the output has no active connection, and
            // starting then throws an exception that takes the whole app down.
            guard self.session.isRunning, self.output.connection(with: .video)?.isActive == true else {
                print("[Capture] no live camera; recording not started")
                #if targetEnvironment(simulator)
                // The simulator's stand-in camera never goes live: record a sample
                // instead, so the flow can still be walked here.
                DispatchQueue.main.async { self.isSimulating = true }
                return
                #endif
                DispatchQueue.main.async {
                    self.ticker?.cancel()
                    self.startedAt = nil
                    self.elapsed = 0
                    if self.status == .recording { self.status = .ready }
                }
                return
            }
            self.output.startRecording(to: url, recordingDelegate: self)
        }
    }

    func stopRecording() {
        guard status == .recording else { return }
        ticker?.cancel()
        let duration = elapsed

        if isSimulating {
            isSimulating = false
            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent("attempt-\(UUID().uuidString).mov")
            Task {
                try? await SampleMovieMaker.makeMovie(duration: max(duration, 0.5), at: url)
                let stoppedAt = Date()
                await MainActor.run {
                    self.status = .ready
                    self.onFinish?(url, stoppedAt)
                }
            }
            return
        }

        sessionQueue.async { self.output.stopRecording() }
    }

    private var isSimulatedStatus: Bool {
        if case .simulated = status { return true }
        return false
    }
}

extension CaptureController: AVCaptureFileOutputRecordingDelegate {
    func fileOutput(_ output: AVCaptureFileOutput,
                    didFinishRecordingTo outputFileURL: URL,
                    from connections: [AVCaptureConnection],
                    error: (any Error)?) {
        let stoppedAt = Date()
        DispatchQueue.main.async {
            self.status = .ready
            guard error == nil else { return }
            self.onFinish?(outputFileURL, stoppedAt)
        }
    }
}

/// Live camera feed. The view is the controller's own, already attached to the
/// session, so showing it costs nothing.
struct CameraPreview: UIViewRepresentable {
    let capture: CaptureController

    func makeUIView(context: Context) -> PreviewView {
        #if DEBUG
        print("[Camera] preview view made \(Date().timeIntervalSince1970)")
        #endif
        return capture.previewView
    }

    func updateUIView(_ uiView: PreviewView, context: Context) {}

    final class PreviewView: UIView {
        override static var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var videoPreviewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    }
}
