import SwiftUI
import simd

/// The profile as a card you turn over, rather than a screen you go to.
///
/// A card because that is what the thing already is: one object, small enough to hold,
/// with the shape you climb on the front and the numbers behind it on the back. A sheet
/// would have made it a place — somewhere you navigate to and come back from — and the
/// profile is not a destination, it is something you glance at and put down.
///
/// The ground and the card answer to `isPresented` separately, the same way `EffortMenu`
/// does it: one transition over the pair scales the darkened page in along with the
/// card, which reads as the whole screen arriving rather than a card arriving on it.
struct ProfileCard: View {
    let isPresented: Bool
    /// Tapping the page around the card puts it down. There is no close mark on the
    /// card itself: the corner disc is the turn, and a card this size with a way out
    /// in every corner is more chrome than card.
    var onDismiss: () -> Void

    /// The arrival: almost all of the distance covered in the first third of the time,
    /// then a long settle. An ease-out curve rather than a spring — a spring's speed is
    /// a consequence of its stiffness, so making one arrive fast makes it overshoot,
    /// and every attempt to damp that out slows the start again. A curve lets the start
    /// be quick and the end be soft without the two arguing.
    /// Quintic ease-out. Fast, and with a start you can actually see: the previous
    /// curve put most of the distance into the first few frames, which the eye reads as
    /// a cut rather than a move — a thing that fast has no beginning, it is simply
    /// somewhere else. Pulling the first handle out gives the launch a moment to exist
    /// while leaving the long smooth stop alone.
    ///
    /// The duration is named on its own because something else waits on it: the shape
    /// on the card's face holds still until the card has landed, and the only honest
    /// way to say when that is, is the number the card is actually animating for.
    static let arrival: TimeInterval = 0.46
    private static let entrance = Animation.timingCurve(0.22, 1, 0.36, 1, duration: arrival)

    /// How far below its resting place the card starts.
    ///
    /// Set as a distance rather than left to `.move(edge:)`, which travels the whole
    /// height of the screen. Over that distance almost all of an ease-out is spent in
    /// the tail, so what you actually see is the slow end of the curve and the card
    /// reads as drifting up and stopping. Travelling only its own height puts the fast
    /// part of the curve inside the visible run: it arrives quickly and the deceleration
    /// is something that happens on screen rather than off it.
    private static let travel: CGFloat = 480

    /// How far the card drops on the way out — further than it rose.
    ///
    /// The arrival's 480 is a distance chosen for how the curve reads, not for where the
    /// edge of the screen is, and it does not actually clear it: a card 520 tall sitting
    /// in the middle of the phone still has its top third on screen 480 points down. On
    /// the way in that is invisible, because it happens in the first few frames at the
    /// fastest part of the move. On the way out it is the last thing you see — the card
    /// stops being drawn while a piece of it is still in the frame, which is the hiccup.
    /// Half the screen plus half the card, with room for the shadow, is the distance at
    /// which there is nothing left to cut.
    private static let drop: CGFloat = 760

    /// The same slide, back down, and quick about it.
    ///
    /// The path is the arrival's reversed but the timing is not, and neither end of the
    /// arrival's curve survives contact with an exit. A true time-reversal is an ease-in,
    /// which hangs where it stands before it goes. Keeping the ease-out is worse: it puts
    /// a long crawl at the end, and the end is exactly where the card is being taken off
    /// screen — a card that is barely moving when it is removed reads as a dropped frame
    /// rather than a departure. So it leans forward instead: away immediately, still
    /// gaining speed at the moment it leaves, so there is no frame where it is slow
    /// enough for the cut to be seen.
    private static let departure: TimeInterval = 0.2
    private static let exit = Animation.timingCurve(0.35, 0.15, 0.6, 0, duration: departure)

    /// How far off square the card starts, in degrees. Turned away to the left and
    /// swinging flat as it rises — enough to have a face that catches the light on the
    /// way in, not so much that it reads as a flip.
    private static let entranceTilt: Double = 26

    /// How far through the turn the card is, in degrees. One value drives everything:
    /// the rotation of both faces and which of them can be seen. The earlier version
    /// swapped the faces on a timer set to roughly half the animation, which is what
    /// put the front face on screen mirrored — a spring has no reliable midpoint in
    /// time, so the only thing that knows where the card actually is, is the angle.
    @State private var angle: Double = 0
    /// How far the finger currently on the card has turned it, on top of `angle`. Kept
    /// apart from it so letting go can settle from wherever the drag left off without
    /// the two having to be reconciled first.
    @State private var dragAngle: Double = 0
    /// The card is one size whichever way up it is. Sized here rather than by whichever
    /// face happens to be taller, or the panel resizes mid-turn — which is the stretch.
    private static let cardHeight: CGFloat = 520

    /// How far the eye is from the card, in points. Farther is flatter: a strong
    /// perspective foreshortens hard at the quarter turn, and on a panel this tall that
    /// reads as the card being squeezed rather than turned.
    private static let eye: CGFloat = 1500

    private static let turn = Animation.spring(response: 0.6, dampingFraction: 0.86)

    /// The arrival: quick off the mark and slow to settle. A spring with the damping up
    /// near one has no bounce left in it, which is what makes a fast start read as the
    /// card being thrown rather than sprung.


    /// How long the page takes to come up. Going down it rides the card's own exit
    /// instead: the card is now on screen for the whole of the way out, and a scrim that
    /// cleared in a tenth of that would drop the page back in behind a card still
    /// sliding over it.
    private static let dim: TimeInterval = 0.12

    var body: some View {
        ZStack {
            scrim

            ZStack {
                if isPresented { card }
            }
            .animation(isPresented ? Self.entrance : Self.exit, value: isPresented)
        }
        .ignoresSafeArea()
        .allowsHitTesting(isPresented)
        // In on the turn, out flat.
        //
        // Found by accident: reopening a card left face-down animated the angle back to
        // zero at the same time as the rise, and the card came up spinning. Worth
        // keeping and worth doing on purpose — it arrives as an object being flipped
        // into your hand rather than a panel being shown, and it lands square whichever
        // way up it was put down.
        .onChange(of: isPresented) { _, up in
            // Nothing to do on the way down. Squaring the angle here used to be
            // invisible under an exit that was over in a tenth of a second; against a
            // card that now takes the whole slide to leave, a card put down face-up
            // would flip itself over on the way out. It gets set square below, at the
            // start of the next arrival, which is the only moment anyone can see it.
            guard up else { return }
            angle = -Self.entranceTilt
            withAnimation(Self.entrance) { angle = 0 }
        }
    }

    private var scrim: some View {
        // Lighter than it was: the blur under it is now doing most of the work of
        // separating the card from the page, and the two stacked read as pitch.
        Color.black.opacity(isPresented ? 0.5 : 0)
            .ignoresSafeArea()
            .contentShape(.rect)
            .onTapGesture(perform: onDismiss)
            .animation(isPresented ? .easeInOut(duration: Self.dim)
                                   : .easeInOut(duration: Self.departure),
                       value: isPresented)
    }

    /// The whole object turns, not the picture on it.
    ///
    /// Both sides are mounted at all times and the pair is rotated together, so the
    /// glass, the corners and the shadow travel with the contents — a card whose panel
    /// stayed still while its face swapped over would be a screen with a transition on
    /// it, which is the thing this is not. The back is pre-rotated half a turn so that
    /// when the pair is upside down it is the side reading the right way up, and each
    /// face is hidden past the quarter turn so neither is ever seen mirrored.
    private var card: some View {
        face(.front)
            .modifier(Slab(angle: angle + dragAngle, back: face(.back)))
            // Under the whole object rather than under each face: a shadow on the
            // face alone falls across the edge next to it.
            .shadow(color: .black.opacity(0.6), radius: 34, y: 16)
            .gesture(spin)
        .padding(.horizontal, 24)
        // Slid in from off the bottom of the screen, at full opacity the whole way.
        //
        // The fade was the thing that made it look conjured: a card that is already
        // half-transparent in the middle of the screen never came from anywhere. Coming
        // in off the edge solid means the eye reads a real object entering the frame —
        // it was always there, it was just further down the table than you could see.
        //
        // Out the way it came. Shrinking away where it stood was the other version, and
        // it said the card had been dismissed rather than put down — a thing that
        // vanishes in place was never anywhere. The same move, back down the same line;
        // only the distance differs, and only because the exit has to finish the journey
        // the entrance was allowed to start mid-way through.
        .transition(.asymmetric(insertion: .offset(y: Self.travel),
                                removal: .offset(y: Self.drop)))
    }

    /// Turning the card by hand.
    ///
    /// The angle follows the finger while it is down, and letting go settles it one way
    /// or the other: over to the next face if the drag went far enough or was quick
    /// enough to mean it, back where it was if not. Never more than one turn, whatever
    /// the flick — a card that spins three times off a hard swipe is a toy, and the
    /// finger can only carry it as far as flat anyway.
    private static let degreesPerPoint: Double = 0.9
    /// How far the card has to be carried, in degrees, before letting go finishes the
    /// turn rather than undoing it.
    private static let commit: Double = 45
    /// How far a quick flick would have carried it, in degrees, to count the same.
    private static let flick: Double = 90

    private var spin: some Gesture {
        DragGesture(minimumDistance: 8)
            .onChanged { value in
                dragAngle = min(180, max(-180, value.translation.width * Self.degreesPerPoint))
            }
            .onEnded { value in
                let dragged = min(180, max(-180, value.translation.width * Self.degreesPerPoint))
                let predicted = value.predictedEndTranslation.width * Self.degreesPerPoint
                let turns = abs(dragged) > Self.commit || abs(predicted) > Self.flick
                let target = turns ? angle + (dragged < 0 ? -180 : 180) : angle
                // Fold the drag into the settled angle before animating. Zeroing
                // `dragAngle` on its own puts the card back where the finger picked it
                // up, and the animation then has to travel the whole way from there.
                // Moving the same amount out of one and into the other leaves the card
                // exactly where it is, with nothing left to undo.
                angle += dragged
                dragAngle = 0
                if turns { Haptics.cardTurned() }
                withAnimation(Self.turn) { angle = target }
            }
    }

    private func flip() {
        Haptics.cardTurned()
        withAnimation(Self.turn) { angle += 180 }
    }

    /// How thick the card is, in points. A face rotated in SwiftUI is a plane: turn it
    /// edge-on and it is gone. A card is not — it has an edge, and the edge is what you
    /// see at the quarter turn.
    private static let thickness: CGFloat = 8
    /// How far the middle of the edge stands proud of the faces. The profile is a
    /// curve rather than a right angle — an iPhone 6 edge, not a playing card's — so
    /// the edge is widest at its middle and pulls in to meet each face. Small: head-on
    /// this is the sliver of edge you see around a rounded phone, not a border.
    private static let bulge: CGFloat = 1
    /// How finely the edge is built: bands round its curved profile, and points along
    /// each corner's arc. Across the bands the shading is a gradient, so few are
    /// needed; along the arc it is flat per segment, so the segments have to be short
    /// enough — a couple of points each — that the steps between them are under the
    /// eye's threshold.
    private static let bands = 6
    private static let arcPoints = 22

    /// The card's own projection: one matrix everything is drawn through.
    ///
    /// Rolled by hand rather than taken from `rotation3DEffect`, because the edge is
    /// drawn point by point and has to land exactly where the faces do, and the only
    /// way to be sure two things agree about where a corner is, is to put them through
    /// the same numbers. Card space has its origin at the centre, x to the right, y
    /// down, z towards the eye; a positive angle turns the right-hand edge away. Row
    /// vectors, Core Animation's way round.
    private static func projection(angle: Double) -> CATransform3D {
        let turned = angle * .pi / 180
        let c = CGFloat(cos(turned)), s = CGFloat(sin(turned))
        var m = CATransform3DIdentity
        m.m11 = c; m.m13 = -s; m.m14 = s / eye
        m.m31 = s; m.m33 = c;  m.m34 = -c / eye
        return m
    }

    /// Where a point in card space lands, relative to the card's centre.
    private static func project(_ x: CGFloat, _ y: CGFloat, _ z: CGFloat,
                                through m: CATransform3D) -> CGPoint {
        let px = x * m.m11 + y * m.m21 + z * m.m31 + m.m41
        let py = x * m.m12 + y * m.m22 + z * m.m32 + m.m42
        let w  = x * m.m14 + y * m.m24 + z * m.m34 + m.m44
        return CGPoint(x: px / w, y: py / w)
    }

    /// The projection for one face's view, whose own coordinates start at its top-left
    /// corner. The back is mirrored before it goes through, so it reads the right way
    /// round when the card is turned over, and each face sits half the thickness from
    /// the centre plane.
    private static func faceTransform(angle: Double, isBack: Bool, size: CGSize)
        -> ProjectionTransform {
        var t = CATransform3DMakeTranslation(-size.width / 2, -size.height / 2, 0)
        if isBack { t = CATransform3DConcat(t, CATransform3DMakeScale(-1, 1, 1)) }
        t = CATransform3DConcat(t, CATransform3DMakeTranslation(0, 0, isBack ? -thickness / 2
                                                                            :  thickness / 2))
        t = CATransform3DConcat(t, projection(angle: angle))
        t = CATransform3DConcat(t, CATransform3DMakeTranslation(size.width / 2, size.height / 2, 0))
        return ProjectionTransform(t)
    }

    /// The card's outline, sampled, with the outward normal at each point: the four
    /// corner arcs in turn, clockwise from the top-right, the straight edges implied by
    /// the gap between one arc's end and the next one's start.
    private static func outline(width: CGFloat, height: CGFloat, radius r: CGFloat)
        -> [(p: CGPoint, n: CGPoint)] {
        let cx = width / 2 - r, cy = height / 2 - r
        let corners = [CGPoint(x: cx, y: -cy), CGPoint(x: cx, y: cy),
                       CGPoint(x: -cx, y: cy), CGPoint(x: -cx, y: -cy)]
        var out: [(p: CGPoint, n: CGPoint)] = []
        for (q, corner) in corners.enumerated() {
            for i in 0...arcPoints {
                let quarter = Double.pi / 2
                let start = -quarter + Double(q) * quarter
                let a = start + quarter * Double(i) / Double(arcPoints)
                let n = CGPoint(x: CGFloat(cos(a)), y: CGFloat(sin(a)))
                out.append((CGPoint(x: corner.x + r * n.x, y: corner.y + r * n.y), n))
            }
        }
        return out
    }

    /// Where the light is, and the half-vector for its glint. From above, a little to
    /// the left, and in front — the same corner the card's own bevel says it is in.
    private static let light: SIMD3<Double> = simd_normalize(.init(-0.35, -0.75, 0.55))
    private static let glint: SIMD3<Double> = simd_normalize(light + .init(0, 0, 1))

    /// The edge, drawn.
    ///
    /// A small mesh: the outline is swept round the curved profile in `bands` rings,
    /// each ring a little further through the thickness and a little further out from
    /// the centre plane, and every quad between two rings is projected and filled on
    /// its own. Each is shaded with a gradient from the grey its inner ring wants to
    /// the grey its outer ring wants, worked out from where the surface points there —
    /// dark facing away from the light, bright facing it, brighter where it catches the
    /// glint — so neighbouring bands meet at the same colour and the profile reads as
    /// one curve rather than six strips.
    ///
    /// Painted far to near, nothing left out. Dropping the quads that face away was
    /// the first version, and it was wrong at the corners: a quad's normal and its
    /// projected shape disagree there about which way it faces, and a quad missing
    /// from the rim is a hole you see the page through. Painting all of them in depth
    /// order and letting the near ones cover the far ones is what a solid does.
    ///
    /// Filled without antialiasing, inside a clip that has it. Antialiased fills that
    /// share an edge each leave half a pixel of whatever is under them showing along
    /// it, and on a hundred quads that is a hundred hairlines — the seams. Aliasing
    /// the quads and antialiasing the one path they add up to gives a solid rim with
    /// a soft outer edge.
    private static func drawEdge(in ctx: inout GraphicsContext, size: CGSize,
                                 width: CGFloat, angle: Double) {
        let m = projection(angle: angle)
        let centre = CGPoint(x: size.width / 2, y: size.height / 2)
        let half = thickness / 2
        let turned = angle * .pi / 180
        let c = cos(turned), s = sin(turned)

        // The rings, projected. Ring 0 is the back face's outline, the last the front's.
        var rings: [[CGPoint]] = []
        var depths: [CGFloat] = []
        var profiles: [(out: Double, fore: Double)] = []
        for k in 0...bands {
            let phi = .pi * Double(k) / Double(bands)
            let stand = bulge * CGFloat(sin(phi))
            let z = -half * CGFloat(cos(phi))
            depths.append(z)
            let along = hypot(half * sin(phi), bulge * cos(phi))
            profiles.append((half * sin(phi) / along, -bulge * cos(phi) / along))
            rings.append(outline(width: width + 2 * stand, height: cardHeight + 2 * stand,
                                 radius: radius + stand).map {
                let q = project($0.p.x, $0.p.y, z, through: m)
                return CGPoint(x: q.x + centre.x, y: q.y + centre.y)
            })
        }
        let flat = outline(width: width, height: cardHeight, radius: radius)
        let count = flat.count

        /// The grey the surface is at one ring, along one segment of the outline.
        func level(ring k: Int, segment i: Int) -> Double {
            let j = (i + 1) % count
            var n = SIMD3<Double>(flat[i].n.x + flat[j].n.x, flat[i].n.y + flat[j].n.y, 0)
            n = simd_normalize(n) * profiles[k].out + .init(0, 0, profiles[k].fore)
            // Turned with the card.
            let r = SIMD3<Double>(n.x * c + n.z * s, n.y, -n.x * s + n.z * c)
            let diffuse = max(0, simd_dot(r, light))
            let shine = pow(max(0, simd_dot(r, glint)), 14)
            return 0.10 + 0.26 * diffuse + 0.18 * shine
        }

        var silhouette = Path()
        var quads: [(path: Path, from: CGPoint, to: CGPoint,
                     inner: Double, outer: Double, depth: Double)] = []
        for k in 0..<bands {
            for i in 0..<count {
                let j = (i + 1) % count
                let a = rings[k][i], b = rings[k][j], d = rings[k + 1][j], e = rings[k + 1][i]
                let quad = polygon([a, b, d, e])
                silhouette.addPath(quad)
                // How near the eye the middle of this quad is, once turned.
                let x = (flat[i].p.x + flat[j].p.x) / 2
                let z = (depths[k] + depths[k + 1]) / 2
                let depth = -Double(x) * s + Double(z) * c
                quads.append((quad,
                              CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2),
                              CGPoint(x: (d.x + e.x) / 2, y: (d.y + e.y) / 2),
                              level(ring: k, segment: i), level(ring: k + 1, segment: i),
                              depth))
            }
        }
        quads.sort { $0.depth < $1.depth }

        // The near face, as a flat dark backing under the real one — so the last few
        // degrees of its fade go to card colour rather than to the page.
        let near = polygon(c >= 0 ? rings[bands] : rings[0])
        silhouette.addPath(near)

        ctx.clip(to: silhouette)
        let hard = FillStyle(antialiased: false)
        for quad in quads {
            ctx.fill(quad.path,
                     with: .linearGradient(Gradient(colors: [Color(white: quad.inner),
                                                             Color(white: quad.outer)]),
                                           startPoint: quad.from, endPoint: quad.to),
                     style: hard)
        }
        ctx.fill(near, with: .color(Color(white: 0.08)), style: hard)
    }

    /// A closed path through the points, wound the same way whichever way they came:
    /// the silhouette is the union of every quad under the nonzero rule, and two quads
    /// wound opposite ways would cancel where they overlap.
    private static func polygon(_ pts: [CGPoint]) -> Path {
        var area: CGFloat = 0
        for i in pts.indices {
            let a = pts[i], b = pts[(i + 1) % pts.count]
            area += a.x * b.y - b.x * a.y
        }
        var path = Path()
        path.addLines(area < 0 ? pts.reversed() : pts)
        path.closeSubpath()
        return path
    }

    /// The whole card as a solid: the edge drawn underneath, the two faces projected
    /// over it, all through the one matrix for the one angle. Animatable so the edge
    /// and the faces are worked out from the angle the card is really at, every frame.
    private struct Slab<Back: View>: ViewModifier, Animatable {
        var angle: Double
        let back: Back

        var animatableData: Double {
            get { angle }
            set { angle = newValue }
        }

        func body(content: Content) -> some View {
            GeometryReader { geo in
                let size = CGSize(width: min(360, geo.size.width), height: ProfileCard.cardHeight)
                ZStack {
                    Canvas { ctx, canvas in
                        ProfileCard.drawEdge(in: &ctx, size: canvas, width: size.width, angle: angle)
                    }
                    .allowsHitTesting(false)

                    content
                        .modifier(Flip(angle: angle, isBack: false, size: size))
                    back
                        .modifier(Flip(angle: angle, isBack: true, size: size))
                }
                .frame(width: geo.size.width, height: geo.size.height)
            }
        }
    }

    /// One face, put through the card's projection, and hidden once it is turned away.
    private struct Flip: ViewModifier {
        let angle: Double
        let isBack: Bool
        let size: CGSize

        func body(content: Content) -> some View {
            content
                .opacity(opacity)
                .projectionEffect(ProfileCard.faceTransform(angle: angle, isBack: isBack, size: size))
        }

        /// Out just before the card is edge-on rather than at the instant it is — only
        /// the last few degrees, enough to keep the final frame from being a cut. The
        /// long fade this used to be was covering for the card having no edge.
        private var opacity: Double {
            let turned = ((angle.truncatingRemainder(dividingBy: 360)) + 360)
                .truncatingRemainder(dividingBy: 360)
            // How far this face is from square-on to the viewer, 0…180.
            let away = isBack ? abs(180 - turned) : min(turned, 360 - turned)
            return max(0, min(1, (90 - away) / 6))
        }
    }

    private func face(_ side: ProfileView.Face) -> some View {
        VStack(spacing: 0) {
            header
            ProfileView(isReview: true, face: side)
                .padding(.horizontal, 18)

            Spacer(minLength: 0)
        }
        // No top inset of its own: the mark in the corner sets its own distance from
        // both edges, and a padding here on top of that would only be measured from
        // one of them.
        .padding(.top, 0)
        .padding(.bottom, 18)
        .frame(maxWidth: 360)
        .frame(height: Self.cardHeight, alignment: .top)
        // The rank colour is on the front only. It is the light behind the grade, and
        // the back has no grade — the same wash under a table of numbers is just a
        // tinted panel.
        .background { panel(lit: side == .front) }
    }

    /// The card stock: dark grey lit the same way the grade is.
    ///
    /// The same `Theme.metal` ramp the numbers are set in, just run over a grey instead
    /// of a rank colour — lifted towards white at the top, let down towards black at the
    /// bottom — so the card and the grade on it are lit from the same direction. Glass
    /// was the other option and it is the wrong one here: a lens takes its colour from
    /// whatever is behind it, and a card wants to be an object in its own right.
    /// Near black, and lit like a solid.
    ///
    /// Two parts, and the second is what does the work. The fill is a very subtle
    /// gradient — a shade lighter at the top-left corner than the bottom-right, small
    /// enough that it never reads as a colour, only as the face not being flat. The
    /// edge is a hairline whose brightness runs *along the diagonal*: bright where the
    /// light catches at the top-left, almost gone across the middle, bright again at
    /// the bottom-right where it wraps. That is the difference between a border and a
    /// bevel — a stroke of one opacity all the way round reads as a drawn outline, and
    /// a stroke that brightens at two opposite corners reads as an edge with thickness.
    private static let radius: CGFloat = 30

    private static let fill = LinearGradient(
        colors: [Color(white: 0.105), Color(white: 0.062)],
        startPoint: .topLeading, endPoint: .bottomTrailing)

    /// Light on two corners and nowhere else.
    ///
    /// Angular rather than linear, and that is the whole difference. A linear gradient
    /// brightens everything it crosses — run it corner to corner and the long vertical
    /// sides come up with it, which reads as an outline drawn round the card. Sweeping
    /// the brightness *around* the centre instead means it can be placed at an angle:
    /// a short arc at the top-left where the light lands, another at the bottom-right
    /// where it wraps off the far edge, and the sides left as dark as the fill.
    ///
    /// In SwiftUI's angles zero points right and they run clockwise, so the bottom-right
    /// corner sits at 45° (0.125 of the way round) and the top-left at 225° (0.625).
    /// The bands either side of those are deliberately tight — a wide one is just the
    /// linear version again, and the effect only reads as a reflection while most of
    /// the edge has none.
    private static let unlit = Color.white.opacity(0.03)
    private static let lit = Color.white.opacity(0.26)
    /// The bottom-right peak, kept under the top-left one. It is the corner turning
    /// away from the light rather than into it, and it already carries a tail along the
    /// bottom — matched in brightness the pair read as two lights instead of one.
    private static let litLow = Color.white.opacity(0.17)

    /// Two short glints, rolled clockwise off the corners.
    ///
    /// `roll` moves where the brightest point sits; `arc` decides how much of the edge
    /// is lit at all. They are separate on purpose — the previous version widened the
    /// band to get the light leaning the right way, which walked it down the vertical
    /// sides and turned a glint into an outline. Kept this short, the left and right
    /// edges carry nothing: the light exists at two points and dies within a few
    /// degrees of them, which is what a hard surface actually does.
    private static let roll = 0.033
    private static let arc = 0.028
    /// How far the bottom-right glint carries on along the bottom edge before it dies.
    private static let tail = 0.155
    /// What is left of the light along that tail — well under the glint itself, so the
    /// bottom reads as lit rather than as a second highlight.
    private static let glow = Color.white.opacity(0.085)

    private static let bottomRight = 0.125 + roll
    private static let topLeft = 0.625 + roll

    /// Two glints, one of which runs on.
    ///
    /// The top-left is a point and nothing more. The bottom-right is a point with a
    /// tail: the light carries left along the whole bottom edge and fades out before
    /// the corner, which is what gives the card a bottom to sit on. Only that edge gets
    /// it — a tail on both would be an outline again, and the asymmetry is the thing
    /// that reads as one light source rather than a stroke that happens to vary.
    private static let edge = AngularGradient(
        stops: [.init(color: unlit, location: 0.000),
                .init(color: unlit, location: bottomRight - arc),
                .init(color: litLow, location: bottomRight),
                .init(color: glow, location: bottomRight + tail * 0.42),
                .init(color: unlit, location: bottomRight + tail),
                .init(color: unlit, location: topLeft - arc),
                .init(color: lit, location: topLeft),
                .init(color: unlit, location: topLeft + arc),
                .init(color: unlit, location: 1.000)],
        center: .center)

    /// Whether the card carries the rank light itself. Off: the glow lives at the foot
    /// of the page instead, where it lights everything rather than one object, and two
    /// of them at once would be two light sources in one room. Kept here because the
    /// card version is the better one if the page ever loses its own.
    private static let showsGlow = true

    /// The rank colour rising up the card from the middle of its foot.
    ///
    /// It used to come off the top-left, behind the grade. Moved to the bottom so the
    /// grade and the chart sit on dark stock and the colour is what they stand on — a
    /// light under the card rather than one shone at it — and centred so it does not
    /// lean either way.
    private var glow: some View {
        EllipticalGradient(
            colors: [glowTint.opacity(0.34),
                     glowTint.opacity(0.11),
                     .clear],
            center: UnitPoint(x: 0.5, y: 1.0),
            startRadiusFraction: 0,
            endRadiusFraction: 0.78)
            // Stretched a little wide and pulled in vertically, anchored to the bottom.
            // An ellipse fitted to the card is taller than it is broad, so it comes off
            // the foot as a narrow cone up the middle — a spotlight pointed at the card
            // rather than light lying on it. Only a little wider, though: stretched far
            // enough that the curve leaves the frame, the taper goes with it and what is
            // left is a rectangle of colour with a soft top edge.
            .scaleEffect(x: 1.35, y: 0.82, anchor: .bottom)
            .blendMode(.plusLighter)
            .allowsHitTesting(false)
    }

    /// The rank colour the card is lit in.
    private var glowTint: Color { ProfileView.rankTint }

    /// The back is the card's own grey as metal: the same ramp the grade is set in —
    /// lifted towards white at the top, let down towards black at the bottom — run
    /// over the stock's colour instead of a rank's, with a little of the flake so the
    /// surface has a grain. Brushed lines were tried and read as a texture laid on; a
    /// rank-coloured plate was tried and was a different card. This is the same card,
    /// with the light on it the way it is on the number.
    private static let backMetal = LinearGradient.metal(Color(white: 0.09))

    private func panel(lit: Bool) -> some View {
        RoundedRectangle(cornerRadius: Self.radius, style: .continuous)
            .fill(lit ? AnyShapeStyle(Self.fill) : AnyShapeStyle(Self.backMetal))
            .flake(lit ? 0 : 0.35)
            .overlay {
                if Self.showsGlow && lit {
                    glow.clipShape(.rect(cornerRadius: Self.radius, style: .continuous))
                }
            }
            .overlay {
                RoundedRectangle(cornerRadius: Self.radius, style: .continuous)
                    .strokeBorder(Self.edge, lineWidth: 1)
            }
    }

    /// Just the turn: the mark on its own, no disc under it.
    ///
    /// A filled disc is a button asking to be found. This one does not need to be —
    /// there is one other thing on the card and turning it over is the only thing to
    /// do with it — so the mark is set light grey and left to sit in the corner at the
    /// same distance from the top as from the side, which is what stops it reading as
    /// hung off either edge.
    private static let corner: CGFloat = 14

    private var header: some View {
        HStack {
            Spacer(minLength: 0)

            Button(action: flip) {
                Image(systemName: "arrow.trianglehead.2.clockwise.rotate.90")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Color.paper.opacity(0.45))
                    .frame(width: 32, height: 32)
                    .contentShape(.circle)
            }
            .buttonStyle(.plain)
        }
        .padding(.top, Self.corner)
        .padding(.trailing, Self.corner)
    }
}
