import SwiftUI
import UIKit

/// The one size every bottom-bar glyph is drawn at, in both bars. The system's
/// own bar icons measure ~27pt (not the 17–20pt you'd guess) and that's what
/// these were originally matched to — plus 26.71, video/timer 26.96, section a
/// couple down for its wider mark. Deliberately smaller than the system's now,
/// and deliberately ONE number: the marks read as a set rather than each being
/// optically balanced against the others.
let barGlyphPointSize: CGFloat = 17

/// The size the navigation bar's own marks are drawn at. The bar will not take a
/// `.font` on a `systemImage` item — it re-applies its own metric on top — so the
/// corner's marks are handed over as finished rasters at this size instead, the same
/// trick `barGlyph` plays on the bottom bar.
let topBarGlyphPointSize: CGFloat = 15

func topBarGlyph(_ name: String) -> Image {
    Image(uiImage: topBarGlyphImage(name))
}

/// The raster behind it — what `UINavigationBar`'s back indicator needs, since that
/// one is set as an image rather than built as a button.
func topBarGlyphImage(_ name: String) -> UIImage {
    barGlyphImage(name, pointSize: topBarGlyphPointSize)
}

/// A glyph rendered through UIKit's symbol configuration, so the raster matches
/// the system bottom bar pixel for pixel — and so the real bar and the keyboard
/// clone draw from the identical raster, which is what keeps the swap seamless.
func barGlyph(_ name: String,
              pointSize: CGFloat = barGlyphPointSize,
              weight: UIImage.SymbolWeight = .medium) -> Image {
    Image(uiImage: barGlyphImage(name, pointSize: pointSize, weight: weight))
}

/// The timer's own metric, and the one mark in the bar that gets one. Every other
/// glyph up there is a FILLED symbol; `timer` is a hairline ring, and a ring and a
/// solid disc drawn at the same point size do not read as the same size — the ring
/// reads smaller and lighter, which is what made the one always-visible mark on the
/// bar the faintest thing on it. ONE point up, at the same weight as the rest, is
/// the whole correction: 19 and a semibold stroke read as visibly the bigger mark
/// on the bar, which is the same mistake the other way. Measured: `timer` and
/// `circle.fill` share an identical 21×21 box at 17pt, so this is optical, not
/// geometric — do not "fix" it by matching the numbers.
let restGlyphPointSize: CGFloat = 18
let restGlyphWeight: UIImage.SymbolWeight = .medium

/// The raster behind `barGlyph`, before SwiftUI gets hold of it — the system bar
/// needs the `UIImage` itself so it can fade the mark into it (see `systemBarGlyph`).
func barGlyphImage(_ name: String,
                   pointSize: CGFloat,
                   weight: UIImage.SymbolWeight = .medium) -> UIImage {
    let config = UIImage.SymbolConfiguration(pointSize: pointSize, weight: weight)
    let image = UIImage(systemName: name, withConfiguration: config) ?? UIImage()
    return image.withRenderingMode(.alwaysTemplate)
}

/// The width the system bottom bar gives one of its buttons: the mark itself plus
/// 13pt of the bar's own label padding a side. The clone's slots used to be hard
/// numbers (58, 54.6667, 64.6667) measured off the live bar — but measured when the
/// marks were still the system's ~27pt, and `barGlyphPointSize` has come down to 22
/// since, which took the real bar's slots down with it and left the clone's pill the
/// wider of the two. Derived from the raster, they move together.
///
/// Checked against the live bar's own layout at 22pt: it lays its three items out at
/// 57.0, 49.3333 and 57.6667, four points apart, for a 172pt capsule — which is this
/// number, this spacing, and the same 28pt bar margin, exactly.
func barSlotWidth(_ name: String) -> CGFloat {
    barGlyphImage(name, pointSize: barGlyphPointSize).size.width + 26
}

/// The system bottom bar does not draw a handed-in raster at its own size — it
/// blows it up to the bar's icon box. Measured off the live bar: one 22pt
/// raster came out 23.0pt tall as a toolbar item and 18.0pt tall in the
/// keyboard clone's plain HStack, a consistent ~1.28× across all three marks.
/// So the real bar is handed a pre-shrunk raster and both bars land on the same
/// rendered mark. Re-measure this if the marks ever drift apart again: screenshot
/// both bars and compare glyph heights in pixels ÷ 3.
private let systemBarGlyphScale: CGFloat = 18.0 / 23.0

/// `barGlyph` for the real system bottom bar, pre-shrunk by `systemBarGlyphScale`
/// so it renders at the same size the keyboard clone draws it.
///
/// `opacity` is drawn INTO the raster rather than layered on with the modifier,
/// for the same reason the size is: the bar re-renders a toolbar item's label its
/// own way, and an `.opacity` on the button — like a `.font` — never reaches the
/// mark. Only `.disabled` dimmed these, by an amount of the system's choosing that
/// left this bar darker than the keyboard clone. Baked in, both bars fade the same
/// glyph by the same 12% (a template image keeps nothing but its alpha, so a mark
/// drawn at 12% tints to a mark at 12%).
///
/// Which is also why the faded one skips the pre-shrink: redrawing the mark costs
/// it its symbol-ness, and the bar's blow-up is something it does to SYMBOLS. A
/// plain raster is drawn at the size it arrives — the size the keyboard clone draws
/// it at — so pre-shrinking a faded glyph would leave it the smaller of the two.
func systemBarGlyph(_ name: String, opacity: Double = 1) -> Image {
    let isFaded = opacity < 1
    let image = barGlyphImage(
        name,
        pointSize: isFaded ? barGlyphPointSize : barGlyphPointSize * systemBarGlyphScale
    )
    guard isFaded else { return Image(uiImage: image) }

    let format = UIGraphicsImageRendererFormat.preferred()
    format.scale = image.scale
    let faded = UIGraphicsImageRenderer(size: image.size, format: format).image { _ in
        image.draw(at: .zero, blendMode: .normal, alpha: opacity)
    }
    return Image(uiImage: faded.withRenderingMode(.alwaysTemplate))
}

/// The hybrid bottom bar's shared state. The leading pill is ordinary system
/// bottom-bar items on each page — which is what buys the native search-field
/// → pill morph on push — but the TIMER is global: one capsule (and its
/// duration panel) floating above the whole navigation stack, always there,
/// because the system toolbar could never render it right (content lagged its
/// capsule, glass lost its rim, it entered pushes late). The stopwatch living
/// here means a running rest countdown survives navigation. Each page's system
/// bar holds an invisible same-width slot open under the capsule and relays
/// its taps — the bar band swallows touches aimed at overlays.
@Observable
@MainActor
final class BottomBarModel {
    let stopwatch = StopwatchModel()
    /// False while the keyboard clone owns the bar (flipped by BarParkModel).
    var parkedVisible = true
    /// Mirrored from the session page so the timer panel can sit on the
    /// capsule in either bar position.
    var isEditing = false
    /// Mirrored from the session page: the capsule is rendered
    /// globally, above the navigation stack, so this is how the note being walked
    /// through tells it to sit dark. Cleared as that page leaves.
    var isRestLocked = false
    var keyboardHeight: CGFloat = 0
    /// The timer capsule's live width, measured off the global overlay so the
    /// pages' system bars can hold a same-sized slot open under it.
    var capsuleWidth: CGFloat = 48
    /// Distance from the screen's trailing edge to the capsule's trailing
    /// edge: the system bar's own side margin, per the live-bar measurements
    /// the keyboard clone was built from. A constant on purpose — deriving it
    /// from placeholder geometry meant chasing animating (and sometimes
    /// pre-layout) bar frames, which flung the capsule around.
    /// Pulled in from the system bar's own 28 to the 16 the page's cards sit at, so
    /// the bar's outer edge lines up with the outer edge of an attempt card rather than
    /// standing 12pt inside it.
    var capsuleTrailingInset: CGFloat = 16

    /// The search field is up — it has the keyboard, or something is typed in it. Set
    /// by the page off `searchFocused`, which is the field itself and so is never
    /// wrong; the system's `\.isSearching` environment value never arrived.
    var searchFieldFocused = false

    /// Rest is a thing on the page that is showing. Opt-in, and only the session note
    /// opts in: rest is what you do between attempts, so the capsule belongs to the
    /// page where attempts are. Everywhere else — the dashboard above all — it was a
    /// control for something you are not doing, standing in the bottom bar and taking
    /// a bite out of the search field to do it.
    var restsHere = false

    /// The search field is up, and the capsule gets off the screen until it is not.
    ///
    /// The field takes the whole bar when it is active: the system lays it out edge to
    /// edge and does not honour the invisible slot the page holds open, so the capsule
    /// lands on top of the field's own clear button and the search cannot be closed.
    /// Stepping the capsule up a row was tried first and is the more elegant answer on
    /// paper — the timer is meant to be there always — but a control floating over the
    /// results is standing in front of the thing you are reading, and searching is a
    /// few seconds long. It comes back the moment the field is put down.
    var isSearchFieldActive: Bool { searchFieldFocused }

    /// Physical-bottom inset up to the timer capsule's bottom edge: parked,
    /// the capsule bottom lands at 28 (the system bar's own metric); editing,
    /// it hangs off the reported keyboard frame.
    ///
    /// The accessory's own box says 56 (a 64pt bar whose capsule bottom sits 8
    /// above it), but the frame the keyboard reports runs a further capsule-height
    /// past the bar it carries, and anything hung off 56 floats 48pt high — which
    /// is exactly the gap the duration panel used to show here while the parked one
    /// sat flush. 84 is what the live keyboard actually needs — landed by eye
    /// between 104 (panel tucked under the capsule) and 80 (floating off it).
    var timerBottomInset: CGFloat {
        isEditing ? max(28, keyboardHeight - 84) : 28
    }
}

/// Countdown state behind the stopwatch item in the note's bottom bar.
@Observable
final class StopwatchModel {
    /// Countdown target; nil until a duration is picked from the menu.
    private(set) var duration: TimeInterval?
    private var startedAt: Date?

    /// Once started, the button shows the live countdown beside the icon.
    var hasStarted: Bool { duration != nil }

    /// The duration choices are showing: idle, the detached popup; running,
    /// the panel grown out from behind the countdown capsule.
    var isChoosing = false
    /// The running panel's rows' visibility, split from `isChoosing` because a
    /// close must yank the row content the instant it starts — watching the
    /// options ride the collapsing panel down read badly — while the rows
    /// themselves animate out of the layout to give the shrink its height.
    var showsOptions = false

    func openMenu() {
        showsOptions = true
        withAnimation(.smooth(duration: 0.35)) { isChoosing = true }
    }

    /// Every close path funnels here: capsule re-tap, outside tap, or picking
    /// a duration.
    func closeMenu() {
        showsOptions = false
        withAnimation(.smooth(duration: 0.35)) { isChoosing = false }
    }

    func toggleMenu() {
        isChoosing ? closeMenu() : openMenu()
    }

    /// Kick off a fresh countdown with the picked duration, less one second so a
    /// round-minute pick opens on X:59 rather than sitting on 10:00 for a beat —
    /// the countdown reads as already running. (It cost nothing in layout once the
    /// capsule went fixed-width; originally it was there to stop the drop from
    /// 10:00 to 9:59 shrinking the capsule mid-flight.) Picking while one is
    /// already running simply overrides it.
    ///
    /// `from` backdates the start: the rest countdown after an attempt runs from the
    /// moment the recording stopped, not the moment Finish was tapped. A backdated
    /// start is already mid-flight, so it keeps the full duration — the X:59 trim
    /// only applies to fresh menu picks.
    func start(_ duration: TimeInterval, from startDate: Date? = nil) {
        self.duration = startDate == nil ? duration - 1 : duration
        startedAt = startDate ?? Date()
    }

    func remaining(at date: Date) -> TimeInterval {
        let elapsed = startedAt.map { date.timeIntervalSince($0) } ?? 0
        return max(0, (duration ?? 0) - elapsed)
    }
}

/// When the parked system bar shows, Notes-style: never a crossfade with the
/// keyboard bar, and never a timer. The keyboard bar slides down with the
/// keyboard, and the swap is keyed to where that bar actually is on screen: a
/// display link reads its live (presentation-layer) position every frame, and a
/// few points before it would land on the parked capsule both flips happen at
/// once — clone off, system bar on — so the sliding bar can never quite reach
/// the parked position, which is exactly how Notes does it.
///
/// The flips are UIKit `isHidden` toggles, not SwiftUI state changes:
/// removing/reinserting the toolbar items makes the system play its own
/// insertion animation no matter what the transaction says, but a hidden view
/// is simply not drawn — instant both ways. The items themselves stay in the
/// toolbar permanently.
@MainActor
final class BarParkModel: NSObject {
    /// Anchor into the view hierarchy; the chrome is re-found through its
    /// window on every flip, so pushes and pops can rebuild it freely.
    weak var anchor: UIView?
    /// The accessory clone riding the keyboard, registered by the note editor
    /// when it builds its input accessory view.
    weak var keyboardBar: UIView? {
        didSet { register(accessory: keyboardBar) }
    }
    /// Every clone the note has built — one per page. Parking hides all of them:
    /// `keyboardBar` is only ever the last page to claim the keyboard, and a
    /// clone left shown by a page turn is a bar stranded over the note.
    private var accessories: [WeakView] = []
    /// Mirrors the chrome flips for SwiftUI content that must swap in step —
    /// the overlay-drawn timer capsule hides and shows exactly when the parked
    /// chrome does. Called with `true` when the parked bar is showing.
    var onParkedVisibilityChange: ((Bool) -> Void)?

    /// Swap this many points of travel before the clone would land on the
    /// parked capsule — late enough to read as one bar arriving, early enough
    /// that the clone visibly never gets there.
    private static let lead: CGFloat = 10

    private var watcher: CADisplayLink?
    /// The stray-bar sweep's own link, and how long it keeps looking — see
    /// `sweepStrayToolbars`.
    private var sweeper: CADisplayLink?
    private var sweepUntil: CFTimeInterval = 0
    private var deadline: Task<Void, Never>?
    /// Cached for the per-frame tick; the flips themselves re-find the chrome.
    private weak var watchedChrome: UIView?
    /// Exactly the chrome this model hid, and the only thing it will ever show
    /// again. A push leaves the page behind's bar in the window for as long as
    /// the morph runs, and UIKit hides it when the morph lands — showing a bar
    /// we did not hide resurrects that one, frozen wherever its animation was
    /// interrupted, which is the second bar that used to appear over a note
    /// opened straight into (and then over the list behind it).
    private var lifted: [WeakView] = []
    /// The trigger only arms once the clone has been seen *above* the parked
    /// spot. On its way up it starts below (rising from offscreen with the
    /// keyboard), and an unarmed trigger must not read that as "arrived".
    private var armed = false
    private var tickCount = 0

    // MARK: Diagnostics — Documents/barpark.log, pulled off the device with
    // devicectl. Rip out once the handoff is signed off.
#if DEBUG
    // Flip to true to write Documents/barpark.log while chasing a timer bug.
    private static let debugLogging = false
    #else
    // Release — TestFlight and the App Store — can never carry a development switch,
    // whatever the line above happens to say when a build is cut.
    private static let debugLogging = false
    #endif
    private var logHandle: FileHandle?

    private func log(_ line: String) {
        guard Self.debugLogging else { return }
        if logHandle == nil {
            let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("barpark.log")
            FileManager.default.createFile(atPath: url.path, contents: Data())
            logHandle = try? FileHandle(forWritingTo: url)
        }
        logHandle?.write(Data((line + "\n").utf8))
    }

    /// Keyboard is rising — the accessory clone takes over this instant, and
    /// the watcher starts following it so any way down (animated dismiss,
    /// interactive drag) trips the swap at the same spot.
    func lift() {
        deadline?.cancel()
        armed = false
        onParkedVisibilityChange?(false)
        keyboardBar?.isHidden = false
        // Every bar in the window, not just the first one found: mid-push there
        // are two, and hiding the wrong one leaves the real bar on screen under
        // the clone. Each is remembered so only these are shown again.
        //
        // Added to rather than replaced: lifting twice without a park in between is
        // ordinary — the keyboard notification and the page taking focus both ask —
        // and the second ask finds the bar already hidden. Forgetting it there is
        // forgetting to ever show it again, which is a note left with no bar at all.
        let hiding = chromeViews().filter { !$0.isHidden }
        for view in hiding { view.isHidden = true }
        lifted.removeAll { $0.view == nil }
        lifted.append(contentsOf: hiding.filter { view in
            !lifted.contains { $0.view === view }
        }.map(WeakView.init))
        watchedChrome = hiding.first ?? watchedChrome
        log("lift: bar=\(keyboardBar.map(String.init(describing:)) ?? "nil") chrome=\(watchedChrome.map(String.init(describing:)) ?? "nil")")
        startWatching()
    }

    /// Keyboard is dismissing over `duration`. The watcher does the real swap
    /// off the bar's position; this is only a backstop for when the position
    /// can't be read, so the chrome can never get stuck hidden.
    func parkBy(_ duration: TimeInterval) {
        deadline?.cancel()
        deadline = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64((duration + 0.05) * 1_000_000_000))
            guard !Task.isCancelled else { return }
            // The keyboard can be back up by the time this fires — finishing an
            // attempt dismisses its sheet and hands focus straight back to the
            // note — and parking then would hide the bar the user is looking at.
            // A live keyboard is the one thing that keeps the accessory in a
            // window, so that's the test.
            if self?.keyboardBar?.window != nil {
                self?.log("park deadline skipped: keyboard up")
                return
            }
            self?.log("park via deadline")
            self?.park()
        }
    }

    /// Leaving the screen: whatever state the swap was in, the bar chrome is
    /// shared navigation furniture and must come back.
    func restore() {
        stopWatching()
        deadline?.cancel()
        hideAccessories()
        showLifted()
        onParkedVisibilityChange?(true)
    }

    private func park() {
        stopWatching()
        deadline?.cancel()
        armed = false
        hideAccessories()
        showLifted()
        onParkedVisibilityChange?(true)
    }

    /// Every clone this note built, not just the one that took focus last: four
    /// pages mean four of them, and the page that was typed in is not always the
    /// page that registered itself most recently.
    private func hideAccessories() {
        for bar in accessories.compactMap({ $0.view }) { bar.isHidden = true }
    }

    /// Back on screen: only the chrome `lift` hid, and nothing else in the window.
    private func showLifted() {
        for view in lifted.compactMap({ $0.view }) { view.isHidden = false }
        lifted = []
    }

    private func startWatching() {
        guard watcher == nil else { return }
        let link = CADisplayLink(target: self, selector: #selector(tick))
        link.add(to: .main, forMode: .common)
        watcher = link
    }

    private func stopWatching() {
        watcher?.invalidate()
        watcher = nil
    }

    @objc private func tick() {
        guard let bar = keyboardBar, let window = bar.window,
              let barTop = Self.liveScreenTop(of: bar)
        else { return }
        // Where the clone's top sits when its capsule lines up with the parked
        // one, measured off the live system bar: capsule bottom 28pt above the
        // screen bottom + 48pt capsule + the clone's own 8pt top padding. The
        // chrome view can't anchor this — it reports a full-window frame.
        let arrivalTop = window.bounds.height - 76 - 8
        tickCount += 1
        if tickCount % 10 == 0 {
            let chromeTop = (watchedChrome ?? chrome).map { $0.convert($0.bounds, to: nil).minY }
            log("tick bar=\(barTop) arrival=\(arrivalTop) chrome=\(String(describing: chromeTop)) armed=\(armed)")
        }
        // Swap `lead` points before alignment — but only descending: crossing
        // the line on the way down, having first been above it.
        if barTop < arrivalTop - Self.lead {
            armed = true
        } else if armed {
            log("park via position: bar=\(barTop) arrival=\(arrivalTop)")
            park()
        }
    }

    /// Where `view` is drawn *right now*. Model frames jump to the animation's
    /// end value the moment it starts, so the mid-slide position only exists in
    /// the presentation tree — and it's an ancestor the keyboard animates, not
    /// the accessory itself, so the offsets are summed up the whole layer chain.
    private static func liveScreenTop(of view: UIView) -> CGFloat? {
        var y: CGFloat = 0
        var node: CALayer? = view.layer
        while let layer = node {
            let live = layer.presentation() ?? layer
            y += live.frame.minY - live.bounds.minY
            node = layer.superlayer
        }
        return y
    }

    private func register(accessory: UIView?) {
        guard let accessory else { return }
        accessories.removeAll { $0.view == nil || $0.view === accessory }
        accessories.append(WeakView(view: accessory))
    }

    private var chrome: UIView? { chromeViews().first }

    private func chromeViews() -> [UIView] {
        guard let window = anchor?.window else { return [] }
        var found: [UIView] = []
        Self.collectFloatingBars(in: window, into: &found)
        return found
    }

    private static func collectFloatingBars(in view: UIView, into found: inout [UIView]) {
        if String(describing: type(of: view)) == "FloatingBarContainerView" {
            found.append(view)
            return
        }
        for subview in view.subviews { collectFloatingBars(in: subview, into: &found) }
    }

    /// The second bar. A keyboard raised by the header's title field — which is
    /// what opening a brand new note does on its own — makes SwiftUI build a
    /// bottom bar of the OLD kind as well: a `UIKitToolbar` on the navigation
    /// stack's own host, holding this page's three buttons, laid out with the
    /// keyboard's inset. It hides behind the keyboard while typing and is then
    /// left standing 58pt above the real bar for as long as the note is open —
    /// and over the list behind it, since the stack's host outlives the push.
    /// SwiftUI never takes it down, so this does.
    ///
    /// Safe by construction: every bottom bar this app draws is a floating one
    /// (`FloatingBarContainerView`), so a toolbar found outside one is the ghost
    /// and nothing else. Hidden rather than removed — the view is SwiftUI's, and
    /// pulling it out of the hierarchy is not ours to do.
    func hideStrayToolbars() {
        guard let window = anchor?.window else { return }
        Self.hideStrayToolbars(in: window, insideFloatingBar: false)
    }

    /// The same sweep, every frame for `seconds`. One pass is not enough: the stray
    /// bar is built somewhere inside the keyboard's own animation, so a sweep timed
    /// off the notification either runs before it exists or a few frames after it is
    /// already on screen — which is the flash of two bars. Watching for it frame by
    /// frame while the keyboard is moving takes it down before it is ever drawn.
    func sweepStrayToolbars(for seconds: TimeInterval) {
        hideStrayToolbars()
        sweepUntil = max(sweepUntil, CACurrentMediaTime() + seconds)
        guard sweeper == nil else { return }
        let link = CADisplayLink(target: self, selector: #selector(sweepTick))
        link.add(to: .main, forMode: .common)
        sweeper = link
    }

    @objc private func sweepTick() {
        hideStrayToolbars()
        guard CACurrentMediaTime() > sweepUntil else { return }
        sweeper?.invalidate()
        sweeper = nil
    }

    /// Stops the frame-by-frame sweep; the page is leaving and takes its bars with it.
    func stopSweeping() {
        sweeper?.invalidate()
        sweeper = nil
        sweepUntil = 0
    }

    private static func hideStrayToolbars(in view: UIView, insideFloatingBar: Bool) {
        let name = String(describing: type(of: view))
        if name == "UIKitToolbar" {
            if !insideFloatingBar {
                // Dropped below the screen rather than hidden. A healthy note has no
                // toolbar of this kind at all — checked page by page, keyboard up and
                // down — so this only ever moves the ghost; going by position keeps
                // the bar's own views intact and drawable should the system ever have
                // a use for them, which `isHidden` would not.
                let drop = (view.window?.bounds.height ?? 1000) + 200
                if view.transform.ty != drop {
                    view.transform = CGAffineTransform(translationX: 0, y: drop)
                }
            }
            return
        }
        let inside = insideFloatingBar || name == "FloatingBarContainerView"
        for subview in view.subviews { hideStrayToolbars(in: subview, insideFloatingBar: inside) }
    }
}

/// The bars are owned by UIKit and SwiftUI; this model only ever borrows them.
private struct WeakView {
    weak var view: UIView?
}

/// Invisible; its only job is giving `BarParkModel` a live window to search.
struct BarParkAnchor: UIViewRepresentable {
    let model: BarParkModel

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = false
        model.anchor = view
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {
        model.anchor = view
    }
}

extension View {
    /// The system animates bottom bar items across a push/pop with a fairly bouncy
    /// spring. Overriding the transaction flattens whatever animation reaches these
    /// items into the app's standard smooth curve, taking the overshoot out of the
    /// toolbar morph. Only reaches content we own — the search field animates itself.
    func dampedToolbarMorph() -> some View {
        transaction { t in
            guard t.animation != nil else { return }
            t.animation = .smooth(duration: 0.35)
        }
    }
}

/// The countdown's digits: monospaced so every digit is interchangeable — that
/// plus the sizing twin is what makes one width fit every countdown.
let restDigitFont = Font.system(size: 18, weight: .semibold).monospacedDigit()

/// The idle word. Smaller and lighter than the digits it stands in for: "Rest" is
/// a label for a control nothing is happening on yet, and the running clock is the
/// only thing on the bar that should read as loud.
let restIdleFont = Font.system(size: 17, weight: .medium)

/// The face's shell — timer glyph, the gap, and the box the label lives in — with
/// whatever is counting handed in. ONE component: both bars, both attempt sheets
/// and the intro's canned rest draw from this, so the capsule is the same object
/// everywhere it appears and there is one place to change its metrics.
///
/// The label sits in a box held open by an invisible twin of the widest string it
/// can ever show, so the capsule is ONE size forever: picking a duration doesn't
/// grow it, ticking down past a digit doesn't shrink it, and the search field the
/// bar sizes against this thing never moves.
struct RestFace<Label: View>: View {
    @ViewBuilder var label: Label

    var body: some View {
        HStack(spacing: 0) {
            // The same raster the idle disc shows, so starting a countdown
            // never resizes, restyles, or shifts the icon. Its own insets rather
            // than a 48pt slot: centred in one, the glyph stood as far from the
            // label as it did from the capsule's edge, which read as two things
            // rather than one control. The numbers look lopsided and are not: a
            // symbol raster carries ~1.5pt of side bearing, so 5 here is the same
            // daylight as ~7 and the leading 13 reads as the trailing 14. Tried 2:
            // the ring and the digits touch, and the capsule reads as one blob.
            barGlyph("timer", pointSize: restGlyphPointSize, weight: restGlyphWeight)
                .padding(.leading, 13)
                .padding(.trailing, 5)
            ZStack {
                // The sizing twin: the longest label the capsule can ever show
                // (5 monospaced characters, wider than "Rest"). Invisible, but
                // it's what holds the box — and so the capsule — at one width.
                Text("10:00")
                    .font(restDigitFont)
                    .hidden()
                label
                    // TimelineView greedily fills the width it's offered;
                    // pin it to the text's own size so the twin sets the box.
                    .fixedSize()
            }
            .padding(.trailing, 14)
        }
    }
}

/// The stopwatch's face in BOTH states — timer glyph beside a label that reads
/// "Rest" until a duration is picked and the live countdown after. Deliberately
/// ONE layout holding ONE Text rather than a branch per state: swapping subtrees
/// gave the new one its natural width in a single frame, so starting a countdown
/// snapped the capsule's width and read as a flash.
struct StopwatchFace: View {
    var stopwatch: StopwatchModel

    var body: some View {
        RestFace {
            // Half-second ticks keep whole-second digits honest without
            // a per-frame timeline; idle it just re-renders the same word.
            TimelineView(.periodic(from: .now, by: 0.5)) { context in
                Text(stopwatch.hasStarted
                     ? stopwatch.remaining(at: context.date).clockString
                     : "Rest")
                    .font(stopwatch.hasStarted ? restDigitFont : restIdleFont)
            }
        }
    }
}

/// The bar that rides the keyboard while the note is being edited. The parked bar
/// is the real system bottom bar (which cannot be moved — SwiftUI re-pins its
/// chrome every frame), so this clone takes over the moment the keyboard rises,
/// attached as the text view's input accessory so UIKit moves it with the
/// keyboard for free. Its metrics are measured off the live system bar so the
/// swap reads as the same bar travelling up: 48pt capsules, 28pt side margins,
/// 4pt between the pill's buttons.

struct EditingToolbar: View {
    var stopwatch: StopwatchModel
    var onAddClimb: () -> Void
    var onAddSection: () -> Void
    var onStartAttempt: () -> Void
    var onAddFocus: () -> Void = {}
    /// Which of the four have been handed over yet — see `TutorialGate`. A reference,
    /// not a copy of its answers, because this bar is hosted once and kept: rebuilding
    /// it would tear the accessory out from under a live keyboard, so the only way its
    /// buttons can light mid-session is by watching an object that changes underneath
    /// it. Nil is every bar built before there was a reveal to run — all four live.
    var gate: TutorialGate?

    private func isLit(_ tool: TutorialGate.Tool) -> Bool { gate?.isLit(tool) ?? true }

    var body: some View {
        GlassEffectContainer(spacing: 12) {
            HStack(spacing: 10) {
                HStack(spacing: 4) {
                    // One point size for all three (see `barGlyphPointSize`), and
                    // slots sized the way the system bar sizes its own (see
                    // `barSlotWidth`), so the pill keeps its footprint and the swap
                    // doesn't shift.
                    Button(action: onAddSection) {
                        barGlyph("folder.fill")
                            .frame(width: barSlotWidth("folder.fill"), height: 48)
                            .contentShape(.rect)
                    }
                    .tutorialLock(isLit(.folder))
                    Button(action: onAddClimb) {
                        barGlyph("circle.fill")
                            .frame(width: barSlotWidth("circle.fill"), height: 48)
                            .contentShape(.rect)
                    }
                    .tutorialLock(isLit(.climb))
                    Button(action: onStartAttempt) {
                        barGlyph("video.fill")
                            .frame(width: barSlotWidth("video.fill"), height: 48)
                            .contentShape(.rect)
                    }
                    .tutorialLock(isLit(.attempt))
                    // Last, past the camera — the same order the system bar puts them
                    // in. The two bars swap places over a keyboard, so an item missing
                    // from one or sitting in a different slot is a button that moves
                    // under your thumb as the keyboard comes up.
                    Button(action: onAddFocus) {
                        barGlyph("target")
                            .frame(width: barSlotWidth("target"), height: 48)
                            .contentShape(.rect)
                    }
                    .tutorialLock(isLit(.focus))
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: .capsule)

                Spacer()

                stopwatchCapsule
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity)
    }

    private var stopwatchCapsule: some View {
        TimerCapsule(stopwatch: stopwatch)
    }
}

/// The timer button, whole — our glass, our content, one SwiftUI tree — used
/// verbatim by BOTH bars: the keyboard accessory drops it in directly, and the
/// parked bar hosts it as a toolbar item with the system's shared capsule
/// hidden (`sharedBackgroundVisibility(.hidden)`), because content animating
/// inside the system's own capsule lagged its chrome. "Rest" idle or the
/// running countdown, at ONE unchanging width either way (see `StopwatchFace`);
/// a tap toggles the duration panel, and picking a duration swaps the label
/// underneath without the capsule — or the search field sized against it —
/// moving at all.
struct TimerCapsule: View {
    var stopwatch: StopwatchModel
    /// Darkened out and deaf to taps while the tutorial's walkthrough is running —
    /// the same treatment the bar's other buttons get before their step arrives.
    var isLocked = false
    var body: some View {
        Button {
            stopwatch.toggleMenu()
        } label: {
            // "Rest" sits permanently where the countdown will once a
            // duration is picked, in a box sized for the countdown, so
            // neither opening the drawer nor starting a rest moves a thing.
            StopwatchFace(stopwatch: stopwatch)
                .frame(height: 48)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .capsule)
        .animation(.smooth(duration: 0.35), value: stopwatch.hasStarted)
        .allowsHitTesting(!isLocked)
        .animation(.smooth(duration: 0.35), value: isLocked)
    }
}

/// The timer capsule's duration panel, grown upward out of the real bar button's
/// top edge — idle (where the capsule first stretches leftward to say "Rest") and
/// running alike. The capsule in the bar keeps receiving every tap (open and
/// close both) while this panel is pure backdrop: its own glass card sitting
/// clear ABOVE the capsule rather than behind it, sized by an invisible twin of
/// the capsule's current face so the two line up in width. Opening therefore
/// reads as the choices rising out of the button, with nothing swapped, nothing
/// restyled, and nothing drawn over the button itself. Hosted full-screen and
/// permanently by the session view, so the grow always animates and the
/// tap-anywhere-outside catcher comes with it; hit-testing is off entirely
/// while closed.
struct TimerBubble: View {
    var stopwatch: StopwatchModel
    /// Distance from the physical screen bottom up to the capsule's bottom edge.
    var bottomInset: CGFloat
    /// Distance from the screen's trailing edge to the capsule's trailing edge. The
    /// bars park at the page's 16pt margin; the camera's own row sits at 28.
    var trailingInset: CGFloat = 16

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            Color.clear
                .contentShape(.rect)
                .onTapGesture { stopwatch.closeMenu() }
                .allowsHitTesting(stopwatch.isChoosing)
            panel
                .padding(.trailing, trailingInset)
                // Above the capsule, not behind it: its bottom inset, plus the
                // 48pt capsule itself and 8pt of daylight between the two glasses
                // — enough to read as two pieces, close enough to read as one
                // control. Wherever the capsule is — parked, or riding the
                // keyboard — the panel follows it and clears it by the same gap.
                .padding(.bottom, bottomInset + 56)
        }
        .ignoresSafeArea()
    }

    private var panel: some View {
        VStack(alignment: .leading, spacing: 0) {
            if stopwatch.isChoosing {
                ForEach([10, 5, 2], id: \.self) { minutes in
                    Button {
                        withAnimation(.smooth(duration: 0.35)) {
                            stopwatch.start(TimeInterval(minutes * 60))
                        }
                        stopwatch.closeMenu()
                    } label: {
                        Text("\(minutes):00")
                            .font(restDigitFont)
                            .padding(.horizontal, 14)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            // Tighter than a list row: three of these is the
                            // whole panel, and at 44 apiece it stood taller
                            // than it had anything to say.
                            .frame(height: 36)
                            .contentShape(.rect)
                    }
                }
                // Yanked invisible the instant a close starts (`showsOptions`
                // flips with no animation), so the shrink animates over empty
                // glass instead of sliding the options down through it.
                .opacity(stopwatch.showsOptions ? 1 : 0)
                .transition(.identity)
            }
            // Invisible twin of the capsule's content, at the capsule's own
            // insets, flattened to nothing: width is all it is here for — the
            // panel matching the button it rises out of — now that the capsule's
            // own 48pt is no longer part of this card.
            StopwatchFace(stopwatch: stopwatch)
                .frame(height: 0)
                .hidden()
        }
        // The rows are flush to each other; the glass gets its breath at the two
        // ends, so the top and bottom choices aren't sitting in the corner curves.
        .padding(.vertical, 8)
        .fixedSize(horizontal: true, vertical: false)
        .buttonStyle(.plain)
        // The capsule's own radius, so the card above reads as the same family
        // of glass as the button below it.
        .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 24))
        .opacity(stopwatch.isChoosing ? 1 : 0)
        .allowsHitTesting(stopwatch.isChoosing)
    }
}

/// The physical bottom of the screen up to the top of the home-indicator strip.
/// The duration panel is placed against the screen rather than the safe area, so
/// anything hanging a capsule off a safe-area inset has to add this back on.
func screenBottomInset() -> CGFloat {
    UIApplication.shared.connectedScenes
        .compactMap { ($0 as? UIWindowScene)?.keyWindow }
        .first?.safeAreaInsets.bottom ?? 0
}

extension View {
    /// Hangs the duration panel off a capsule that is NOT the global bar's. The
    /// bar's panel is hosted once, above the whole navigation stack — but a sheet
    /// covers that, so the attempt screens carry their own copy of it over their
    /// own capsule. Same panel, same model: picking a duration here is picking it
    /// on the one clock the app has.
    ///
    /// `bottomInset` and `trailingInset` are where THIS screen's capsule sits,
    /// measured from the physical screen edges.
    func restPanelHost(_ stopwatch: StopwatchModel,
                       bottomInset: CGFloat,
                       trailingInset: CGFloat = 16) -> some View {
        overlay {
            TimerBubble(stopwatch: stopwatch,
                        bottomInset: bottomInset,
                        trailingInset: trailingInset)
        }
        // A sheet can be flung away with the panel open, and the model is global:
        // leaving it choosing would drop an open panel onto the note underneath.
        .onDisappear { stopwatch.closeMenu() }
    }
}
