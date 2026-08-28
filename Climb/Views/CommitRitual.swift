import SwiftUI

/// The pieces of the pledge at the foot of the profile: the thing you hold, and what
/// happens to the grade while you hold it.
///
/// The profile screen was built on three beats and the third one was the wall. With
/// nothing to buy, the plan under the grades was a second portrait rather than a thing
/// to do, and no amount of moving it around fixed that — a screen with nothing to act
/// on has no third beat however it is laid out. So the act is put back: the grade you
/// are on is the grade you are on until you hold your thumb down and say otherwise, and
/// then the whole chart moves.
///
/// The look is a hatch rather than a launch. The first pass at it threw sixty-odd rays
/// out of the number like a firework, and a firework is the wrong idea twice over: it
/// goes *off*, once, and it happens to the air around the thing rather than to the
/// thing. What is wanted is something under pressure giving way — a bloom that swells
/// and a ring of light on the floor under it — so the grade reads as coming out of what
/// it was rather than being applauded.
///
/// Cracks were tried across the glyph and cut. They are the right image for an egg,
/// which is a thing that breaks and stays broken; a grade is not broken by being
/// improved on, and the splits read as damage rather than as change. The light does the
/// work instead — it gets bright enough to take the number with it, and the swap
/// happens where nobody can see it.

// MARK: - The thing you hold

/// A thumbprint and two words, on nothing.
///
/// No capsule. The whole screen takes the touch — there is exactly one thing to do here
/// and nowhere else to put a finger — so a button would be drawing a target around
/// something that doesn't need aiming at, and would say "this bit is pressable" about a
/// screen where everything is. What is left is the smallest possible instruction and a
/// print that fills as it is obeyed.
struct HoldToCommit: View {
    /// How far through the hold, 0 to 1.
    let progress: Double
    /// Whether a thumb is down right now.
    let holding: Bool

    /// The room this takes, which is also the room the screen keeps for whatever
    /// replaces it. A print over a line of type is a good deal taller than the capsule
    /// that comes after it, and a footer that changes height when it changes contents
    /// drags everything laid out against it — the plan above was sliding down at the
    /// end of the pledge for no reason anybody could see.
    static let height: CGFloat = 88

    private var print: some View {
        Image(systemName: "touchid")
            .font(.system(size: 44, weight: .light))
    }

    var body: some View {
        VStack(spacing: 12) {
            ZStack {
                // The print unlit, which is what it is nearly all the time.
                print.foregroundStyle(Color.paper.opacity(0.28))

                // And the same print lit, revealed from the bottom up as the hold runs.
                // Bottom up rather than left to right: this is a thing filling, and
                // things fill against gravity's line, not across it.
                print
                    .foregroundStyle(Color.paper)
                    .mask(alignment: .bottom) {
                        GeometryReader { geometry in
                            Rectangle()
                                .frame(height: geometry.size.height * progress)
                                .frame(maxHeight: .infinity, alignment: .bottom)
                        }
                    }
            }

            Text("Hold to Commit")
                .font(.headline)
                .foregroundStyle(Color.paper.opacity(0.45 + 0.35 * progress))
        }
        // Breathing under the thumb rather than pressing down: there is no surface here
        // to push into, so the feedback is the print growing into the hold instead.
        .scaleEffect(holding ? 1.06 : 1)
        .animation(.spring(response: 0.35, dampingFraction: 0.7), value: holding)
    }
}

// MARK: - The light

/// The bloom behind the grade.
///
/// Soft, and with no edge anywhere. That is the whole difference between this and the
/// rays it replaces: a spike says *radiating*, and a glow that simply gets stronger says
/// *building*, which is the thing a hold is doing.
///
/// There was a ring of light on the floor under it for a while, borrowed from the egg
/// this is all modelled on. It is right there and wrong here: an egg is an object with a
/// weight, sitting on a surface, and the ring is its shadow cast back at it. A grade is
/// a number on a black screen. It is not standing on anything, so lighting the ground
/// under it invents a floor the rest of the screen does not have.
struct HatchGlow: View {
    /// How bright it is, 0 to 1. Bent towards the start by the caller, so a thumb
    /// landing gets an answer at once.
    let progress: Double
    /// How big it is, 0 to 1 — read straight off the hold rather than off the curve
    /// above it.
    ///
    /// Size and brightness are given separate numbers because they want opposite
    /// shapes. Brightness has to arrive immediately or the touch feels unacknowledged;
    /// size has to arrive slowly or there is nothing left for the next three seconds to
    /// do. Driven off one value, making the light answer quickly made it *start* large,
    /// which spends the whole hold's worth of growth in its first tenth.
    let spread: Double
    /// The colour of the light. Follows the grade, so what is coming off it is the rank
    /// it is turning into.
    let tint: Color

    var body: some View {
        ZStack {
            // The bloom. A radial gradient rather than a blurred circle, because a
            // blurred circle still has a size you can see and this should not.
            RadialGradient(stops: [.init(color: tint.opacity(0.55 * progress), location: 0),
                                   .init(color: tint.opacity(0.28 * progress), location: 0.35),
                                   .init(color: tint.opacity(0.08 * progress), location: 0.68),
                                   .init(color: .clear, location: 1)],
                           center: .center, startRadius: 0, endRadius: 200)
                // From genuinely small. The old floor of a bit over half size meant the
                // glow was never small at any point — it appeared at half its final
                // width and grew by the same again, which reads as a light being turned
                // up rather than one being lit.
                .scaleEffect(0.16 + 0.94 * spread)
                .blendMode(.plusLighter)
        }
        .allowsHitTesting(false)
    }
}

// MARK: - The blow

/// The ring that goes out of the grade at the moment it changes.
///
/// One ring, not three, and it leaves rather than arrives: it starts inside the number
/// and is off the screen before it has been looked at properly. That is what makes it
/// read as force rather than as decoration — a shockwave you have time to admire is a
/// halo.
///
/// It thins as it widens, the way a real one loses energy, and it is blurred enough
/// that at full stretch it is a suggestion of an edge rather than an edge. A hard ring
/// crossing the labels would read as a UI element sweeping past them.
struct Shockwave: View {
    /// 0 before it goes and 1 once it is spent.
    let progress: Double
    let tint: Color

    var body: some View {
        Circle()
            .stroke(tint.opacity(0.85 * (1 - progress) * (1 - progress)),
                    lineWidth: 2 + 16 * (1 - progress))
            .blur(radius: 4 + 8 * progress)
            .scaleEffect(0.15 + 2.6 * progress)
            .blendMode(.plusLighter)
            .allowsHitTesting(false)
            .opacity(progress > 0.001 && progress < 0.999 ? 1 : 0)
    }
}

// MARK: - The orb

/// The white light that takes the grade away and gives it back.
///
/// The core is blown out and the falloff is *coloured*. That colour is the thing that
/// makes it light rather than a shape: a white centre fading to white and then to
/// nothing is a disc with a soft edge however carefully the stops are placed, because
/// every part of it is the same hue and the eye reads one flat object. Real light going
/// through anything comes back tinted at the rim — the middle clips to white and the
/// colour survives only at the edge, which is exactly where the shape stops being an
/// edge. One band of hue is worth any number of extra stops.
///
/// The rim is the goal's colour, not the current grade's. The light eating the old
/// number is already the rank of the new one, so the answer is announced by the thing
/// that hides it a beat before it can be read.
///
/// Added rather than painted. `plusLighter` is the difference between white pigment laid
/// over the number and the number being *overexposed*: painted, the glyph is hidden
/// behind something; added, the glyph is still there and simply cannot be made out any
/// more, which is what happens when something goes into a bright light.
///
/// The size comes from outside, because the point of it is the shape of that size over
/// time: a dot that snaps open, creeps, throws itself wide and falls in on itself. An
/// orb that simply grew would be a fade with extra steps.
struct HatchOrb: View {
    /// 1 puts the blown-out core at about half again the width of the number. 0 is
    /// nothing at all.
    let scale: Double
    /// The rim, and the spill around it.
    let tint: Color

    /// The falloff, and most of the work.
    ///
    /// Eleven stops rather than five, and the colour given two thirds of the radius to
    /// die across. A short ramp — white, then a band of hue, then out — draws a disc
    /// with a coloured outline, and an outline is a line: the eye finds the edge, and
    /// once it has found an edge it is looking at an object. Spread the same colour
    /// over enough distance and there is never a point where it stops, so there is
    /// nothing to find.
    ///
    /// The band nearest the core is mixed towards white rather than being the tint
    /// outright, because that is what a bright thing seen through anything actually
    /// does — it desaturates towards the middle, where it is clipping, and only recovers
    /// its colour once it is dim enough to have a colour.
    private func falloff(_ radius: CGFloat) -> RadialGradient {
        RadialGradient(stops: [.init(color: .white, location: 0),
                               .init(color: .white, location: 0.26),
                               .init(color: .white.opacity(0.97), location: 0.34),
                               .init(color: tint.mix(with: .white, by: 0.62).opacity(0.92), location: 0.42),
                               .init(color: tint.opacity(0.78), location: 0.52),
                               .init(color: tint.opacity(0.54), location: 0.62),
                               .init(color: tint.opacity(0.34), location: 0.71),
                               .init(color: tint.opacity(0.19), location: 0.79),
                               .init(color: tint.opacity(0.09), location: 0.87),
                               .init(color: tint.opacity(0.035), location: 0.94),
                               .init(color: .clear, location: 1)],
                       center: .center, startRadius: 0, endRadius: radius)
    }

    var body: some View {
        ZStack {
            // The spill. Almost nothing per pixel and enormous, which between them are
            // what stop the whole thing having a size you can name.
            Circle()
                .fill(RadialGradient(stops: [.init(color: tint.opacity(0.22), location: 0),
                                             .init(color: tint.opacity(0.10), location: 0.28),
                                             .init(color: tint.opacity(0.035), location: 0.55),
                                             .init(color: tint.opacity(0.01), location: 0.78),
                                             .init(color: .clear, location: 1)],
                                     center: .center, startRadius: 0, endRadius: 460))
                .frame(width: 920, height: 920)

            // A second copy of the orb, larger, fainter, blurred further and pushed a
            // little off centre. It exists to break the circle: two concentric perfect
            // discs are still a perfect disc, and two that do not quite agree about
            // where the middle is have no clean edge anywhere. This is the cheapest
            // thing on the screen and it does more for the look than any stop above it.
            Circle()
                .fill(falloff(280))
                .frame(width: 560, height: 560)
                .scaleEffect(1.22)
                .offset(x: -14, y: 10)
                .blur(radius: 26)
                .opacity(0.55)

            Circle()
                .fill(falloff(265))
                .frame(width: 530, height: 530)
                .blur(radius: 12)

            // The streak. One soft bar laid across the ball at an angle, and drawn last
            // so it survives the core rather than being buried under it. A light source
            // has a shape, and the shape a bright one takes is a line through it —
            // without this the orb is a planet.
            LinearGradient(stops: [.init(color: .clear, location: 0),
                                   .init(color: .white.opacity(0.35), location: 0.42),
                                   .init(color: .white.opacity(0.75), location: 0.5),
                                   .init(color: .white.opacity(0.35), location: 0.58),
                                   .init(color: .clear, location: 1)],
                           startPoint: .top, endPoint: .bottom)
                .frame(width: 700, height: 120)
                .blur(radius: 26)
                .rotationEffect(.degrees(-28))
        }
        .scaleEffect(scale)
        .blendMode(.plusLighter)
        .opacity(scale > 0.002 ? 1 : 0)
        .allowsHitTesting(false)
    }
}
