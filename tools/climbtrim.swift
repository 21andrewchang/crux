// climbtrim — prototype for the auto-trim detector.
//
// Finds the climb inside an attempt video, so the walk-up and the walk-back can be
// left out. Prints the bounds it would use, and optionally writes the trimmed clip.
//
//   swiftc -O -parse-as-library -o /tmp/climbtrim tools/climbtrim.swift
//   /tmp/climbtrim ~/Downloads/*.mov --out ~/Downloads/trimmed
//
// The macOS twin of what becomes Climb/Support/ClimbBounds.swift — run here so the
// numbers can be argued with before any of it touches the app.
//
// It finds people by subtracting the room, not by recognising them. Vision has three
// ways to find a person and all three fail on this footage: body pose, human
// rectangles and person segmentation each track the climber across the mat and then
// lose them completely the moment they get on the wall — segmentation returns a
// literally empty mask. They are trained on people standing up, and a climber five
// metres up an overhang with their back to the lens is not that.
//
// The phone, though, is lying on the mat and never moves. So the room is whatever
// each pixel shows most of the time, and a person is wherever the frame disagrees
// with it. That sees the climber in every single frame.
//
// The thing that makes this harder than "are the feet off the floor": the phone sits
// on the mat pointing up at the wall through an ultra-wide lens. Someone walking
// *towards the camera* has their feet at the very bottom of the frame; someone
// standing at the wall five metres away has their feet near the middle of it. Height
// in the frame measures distance from the lens, not height off the ground.
//
// What rescues it is that the same perspective is a straight line. For anyone
// standing on the mat, apparent size and foot height trade off against each other:
// the closer they are, the bigger they look and the lower their feet sit. Fit that
// line — the mat, seen from the floor — and a climber is simply anyone well above it.
// Everyone else in the gym standing around becomes free evidence for the fit.

import AVFoundation
import Foundation

// MARK: - Tuning

struct Tuning {
    /// Frames pulled per second of video.
    var sampleFPS: Double = 6
    /// Width the frames are reduced to. The blob only has to be locatable, not pretty.
    var frameWidth: Int = 256
    /// Never hold more than this many frames, whatever the clip's length — a long
    /// import samples coarser rather than filling memory.
    var maxFrames: Int = 420
    /// How far a pixel has to stray from the room before it counts as somebody.
    var diffThreshold: Int = 34
    /// Blobs smaller than this share of the frame are noise, not people. A climber at
    /// the far end of an ultra-wide lens still covers about half a percent of it.
    var minBlobArea: Double = 0.0025
    /// And shorter than this, they are a shadow or a shifting light. Height is the
    /// divisor in every number below, so a speck with a tiny one reads as a giant.
    var minBlobSpan: Double = 0.05
    /// If this much of the frame disagrees with the room, the phone was moved and
    /// none of the rest of this means anything.
    var cameraMovedFraction: Double = 0.35
    /// Somebody this tall in frame is on top of the lens, not on the wall. Relative to
    /// the biggest anyone gets in this clip, so it survives a phone set further back.
    var closeUpShare: Double = 0.55
    /// …but never call somebody a close-up for filling a third of the frame, or a clip
    /// where nobody ever walks past would trim itself to the bystander who came nearest.
    var minCloseUpSpan: Double = 0.34
    /// Kept before the climber arrives at the wall, and after they leave it.
    var leadIn: Double = 1.0
    var leadOut: Double = 1.5
    /// Below this, trimming isn't worth doing.
    var minSavedSeconds: Double = 2.0
    var minResultSeconds: Double = 3.0
}

// MARK: - Samples

/// One person, in one frame — really one blob of disagreement with the room.
/// Normalised, y up: 0 is the bottom of the upright frame.
struct Sighting {
    var time: Double
    /// Bottom of the blob — the feet, or whatever hangs lowest.
    var foot: Double
    /// Apparent height. Stands in for distance from the lens.
    var span: Double
    /// Share of the frame the blob covers.
    var area: Double
    var centre: CGPoint
}

// MARK: - Reading frames

/// The decoder hands frames over exactly as they were written, transform unapplied,
/// so portrait video arrives on its side. Everything downstream talks about up and
/// down, so it is turned upright here.
enum Turn { case none, right, left, upsideDown }

func turn(for transform: CGAffineTransform) -> Turn {
    switch (transform.a, transform.b, transform.c, transform.d) {
    case (0, 1, -1, 0): return .right
    case (0, -1, 1, 0): return .left
    case (-1, 0, 0, -1): return .upsideDown
    default: return .none
    }
}

/// Every sampled frame, reduced to one grey byte per pixel and turned upright.
struct Reel {
    var frames: [[UInt8]] = []
    var times: [Double] = []
    var width = 0
    var height = 0
    var count: Int { frames.count }
}

func readReel(_ url: URL, tuning: Tuning) async throws -> (reel: Reel, duration: Double) {
    let asset = AVURLAsset(url: url)
    let duration = try await asset.load(.duration).seconds
    guard let track = try await asset.loadTracks(withMediaType: .video).first else {
        throw Err("no video track")
    }
    let natural = try await track.load(.naturalSize)
    let facing = turn(for: try await track.load(.preferredTransform))
    let sideways = facing == .right || facing == .left

    let displayWidth = sideways ? natural.height : natural.width
    let displayHeight = sideways ? natural.width : natural.height
    let scale = Double(tuning.frameWidth) / displayWidth
    let width = Int((displayWidth * scale).rounded())
    let height = Int((displayHeight * scale).rounded())

    // Long clips sample coarser rather than filling memory with frames nobody reads.
    let fps = min(tuning.sampleFPS, Double(tuning.maxFrames) / max(duration, 1))

    let reader = try AVAssetReader(asset: asset)
    let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
        kCVPixelBufferWidthKey as String: sideways ? height : width,
        kCVPixelBufferHeightKey as String: sideways ? width : height,
    ])
    output.alwaysCopiesSampleData = false
    reader.add(output)
    reader.startReading()

    var reel = Reel(width: width, height: height)
    var next = 0.0
    while let buffer = output.copyNextSampleBuffer() {
        let time = CMSampleBufferGetPresentationTimeStamp(buffer).seconds
        guard time >= next else { continue }
        next = time + 1 / fps
        guard let pixels = CMSampleBufferGetImageBuffer(buffer) else { continue }
        reel.frames.append(grey(from: pixels, width: width, height: height, facing: facing))
        reel.times.append(time)
    }
    return (reel, duration)
}

/// BGRA in, one upright grey plane out.
func grey(from pixels: CVPixelBuffer, width: Int, height: Int, facing: Turn) -> [UInt8] {
    CVPixelBufferLockBaseAddress(pixels, .readOnly)
    defer { CVPixelBufferUnlockBaseAddress(pixels, .readOnly) }
    let sourceWidth = CVPixelBufferGetWidth(pixels)
    let sourceHeight = CVPixelBufferGetHeight(pixels)
    let stride = CVPixelBufferGetBytesPerRow(pixels)
    guard let base = CVPixelBufferGetBaseAddress(pixels)?.assumingMemoryBound(to: UInt8.self)
    else { return [UInt8](repeating: 0, count: width * height) }

    var plane = [UInt8](repeating: 0, count: width * height)
    plane.withUnsafeMutableBufferPointer { out in
        for y in 0..<height {
            for x in 0..<width {
                var sx = x, sy = y
                switch facing {
                case .right: sx = sourceWidth - 1 - y; sy = x
                case .left: sx = y; sy = sourceHeight - 1 - x
                case .upsideDown: sx = width - 1 - x; sy = height - 1 - y
                case .none: break
                }
                sx = min(max(sx, 0), sourceWidth - 1)
                sy = min(max(sy, 0), sourceHeight - 1)
                let p = sy * stride + sx * 4
                // Rec.601 on BGRA, in integers.
                out[y * width + x] = UInt8((Int(base[p]) * 29 + Int(base[p + 1]) * 150
                                            + Int(base[p + 2]) * 77) >> 8)
            }
        }
    }
    return plane
}

// MARK: - Finding people

/// The room: what each pixel shows most of the time. A median rather than a mean, so
/// somebody standing in one spot for a few seconds doesn't smear into the wall.
func room(of reel: Reel) -> [UInt8] {
    let pixels = reel.width * reel.height
    guard reel.count > 0 else { return [UInt8](repeating: 0, count: pixels) }
    let step = max(1, reel.count / 41)
    let picks = Swift.stride(from: 0, to: reel.count, by: step).map { $0 }

    var background = [UInt8](repeating: 0, count: pixels)
    var column = [UInt8](repeating: 0, count: picks.count)
    for pixel in 0..<pixels {
        for (slot, frame) in picks.enumerated() { column[slot] = reel.frames[frame][pixel] }
        column.sort()
        background[pixel] = column[picks.count / 2]
    }
    return background
}

/// Everyone in one frame: the blobs where the frame disagrees with the room, boxed.
func people(in frame: [UInt8], against background: [UInt8], reel: Reel, at time: Double,
            tuning: Tuning) -> (sightings: [Sighting], changed: Double) {
    let width = reel.width, height = reel.height
    let pixels = width * height
    var mask = [Bool](repeating: false, count: pixels)
    var changed = 0
    for p in 0..<pixels where abs(Int(frame[p]) - Int(background[p])) > tuning.diffThreshold {
        mask[p] = true
        changed += 1
    }

    var seen = [Bool](repeating: false, count: pixels)
    var found: [Sighting] = []
    var queue: [Int] = []
    let minimum = Int(Double(pixels) * tuning.minBlobArea)

    for seed in 0..<pixels where mask[seed] && !seen[seed] {
        queue.removeAll(keepingCapacity: true)
        queue.append(seed)
        seen[seed] = true
        var area = 0, left = width, right = 0, top = height, bottom = 0, cursor = 0
        while cursor < queue.count {
            let p = queue[cursor]; cursor += 1
            let x = p % width, y = p / width
            area += 1
            left = min(left, x); right = max(right, x)
            top = min(top, y); bottom = max(bottom, y)
            if x > 0, mask[p - 1], !seen[p - 1] { seen[p - 1] = true; queue.append(p - 1) }
            if x < width - 1, mask[p + 1], !seen[p + 1] { seen[p + 1] = true; queue.append(p + 1) }
            if y > 0, mask[p - width], !seen[p - width] { seen[p - width] = true; queue.append(p - width) }
            if y < height - 1, mask[p + width], !seen[p + width] { seen[p + width] = true; queue.append(p + width) }
        }
        let span = Double(bottom - top) / Double(height)
        guard area >= minimum, span >= tuning.minBlobSpan else { continue }
        // Rows are counted downwards and everything after this reads upwards.
        found.append(Sighting(
            time: time,
            foot: 1 - Double(bottom) / Double(height),
            span: span,
            area: Double(area) / Double(pixels),
            centre: CGPoint(x: Double(left + right) / 2 / Double(width),
                            y: 1 - Double(top + bottom) / 2 / Double(height))))
    }
    return (found, Double(changed) / Double(pixels))
}

/// Every frame's people, or nothing at all if the phone turned out not to be still.
func sample(_ url: URL, tuning: Tuning) async throws
    -> (frames: [[Sighting]], times: [Double], duration: Double, moved: Bool)
{
    let (reel, duration) = try await readReel(url, tuning: tuning)
    guard reel.count >= 8 else { return ([], [], duration, false) }
    let background = room(of: reel)

    var frames: [[Sighting]] = []
    var churn: [Double] = []
    for (index, frame) in reel.frames.enumerated() {
        let (found, changed) = people(in: frame, against: background, reel: reel,
                                      at: reel.times[index], tuning: tuning)
        frames.append(found)
        churn.append(changed)
    }
    // A handheld shot disagrees with its own room everywhere at once. Nothing below
    // this line would mean anything, so say so rather than inventing a climb.
    let moved = percentile(churn, 0.50) > tuning.cameraMovedFraction
    return (frames, reel.times, duration, moved)
}

// MARK: - The bounds

func percentile(_ values: [Double], _ p: Double) -> Double {
    guard !values.isEmpty else { return 0 }
    let sorted = values.sorted()
    return sorted[Int((Double(sorted.count - 1) * p).rounded())]
}

/// How big the nearest person looks in each frame, smoothed.
///
/// Apparent size is distance from the lens, and distance from the lens is the whole
/// problem: the walk-up and the walk-back are the parts where somebody is right on
/// top of the camera. A frame with nobody in it reads as zero, which is small, which
/// is correctly not-the-walk.
func nearness(_ frames: [[Sighting]]) -> [Double] {
    let raw = frames.map { $0.map(\.span).max() ?? 0 }
    // Three-frame median: a blob that splits in two for one frame shouldn't read as
    // the subject suddenly retreating.
    return raw.indices.map { i in
        let window = [raw[max(0, i - 1)], raw[i], raw[min(raw.count - 1, i + 1)]].sorted()
        return window[1]
    }
}

/// The size the subject settles at once they are on the wall.
///
/// Most of an attempt video is the attempt, so the quiet, small level is simply the
/// level most of the clip sits at. Everything above it is somebody near the lens.
func plateau(of nearness: [Double]) -> Double {
    percentile(nearness.filter { $0 > 0 }, 0.40)
}

struct Bounds {
    var start: Double
    var end: Double
    /// Where the close-ups were, if there were any — what got cut, and why.
    var headCloseUp: Double?
    var tailCloseUp: Double?
    var nearness: [Double] = []
    var times: [Double] = []
    var plateau: Double = 0
    var arrival: Double = 0
}

func bounds(for frames: [[Sighting]], times: [Double], duration: Double, tuning: Tuning) -> Bounds? {
    guard frames.count >= 12 else { return nil }
    let near = nearness(frames)
    let last = frames.count - 1

    // A close-up is relative: the biggest anyone gets in this clip, against a floor so
    // that a video with no walk-past doesn't promote its largest bystander.
    let peak = near.max() ?? 0
    let threshold = max(tuning.minCloseUpSpan, peak * tuning.closeUpShare)

    // The approach: the last time somebody filled the lens before the clip settled.
    let headWindow = 0...Int(Double(last) * 0.5)
    let headCloseUp = headWindow.reversed().first { near[$0] >= threshold }
    // The return: the first time it happened again on the way out.
    let tailWindow = Int(Double(last) * 0.5)...last
    let tailCloseUp = tailWindow.first { near[$0] >= threshold }

    // Arrived at the wall: back down to the size the clip spends most of its time at.
    // Not the smallest they ever get — that is somewhere in the middle of the climb,
    // and waiting for it would cut off the start of the go.
    let settled = plateau(of: near)
    let arrival = max(settled * 1.4, settled + 0.03)

    var startIndex = 0
    if let headCloseUp {
        let ceiling = Int(Double(last) * 0.7)
        startIndex = (headCloseUp...max(headCloseUp, ceiling)).first { near[$0] <= arrival } ?? 0
    }
    var endIndex = last
    if let tailCloseUp {
        let floor = Int(Double(last) * 0.3)
        endIndex = (min(tailCloseUp, floor)...tailCloseUp).reversed()
            .first { near[$0] <= arrival } ?? last
    }
    guard endIndex > startIndex else { return nil }

    let start = max(0, times[startIndex] - tuning.leadIn)
    let end = min(duration, times[endIndex] + tuning.leadOut)
    guard end - start >= tuning.minResultSeconds,
          duration - (end - start) >= tuning.minSavedSeconds
    else { return nil }

    return Bounds(start: start, end: end,
                  headCloseUp: headCloseUp.map { times[$0] },
                  tailCloseUp: tailCloseUp.map { times[$0] },
                  nearness: near, times: times, plateau: settled, arrival: arrival)
}

// MARK: - Export

func export(_ url: URL, to destination: URL, start: Double, end: Double) async throws {
    let asset = AVURLAsset(url: url)
    guard let session = AVAssetExportSession(asset: asset,
                                             presetName: AVAssetExportPresetHighestQuality)
    else { throw Err("no export session") }
    try? FileManager.default.removeItem(at: destination)
    session.timeRange = CMTimeRange(
        start: CMTime(seconds: start, preferredTimescale: 600),
        end: CMTime(seconds: end, preferredTimescale: 600))
    try await session.export(to: destination, as: .mov)
}

// MARK: - Running

struct Err: Error, CustomStringConvertible {
    let description: String
    init(_ d: String) { description = d }
}

func clock(_ t: Double) -> String {
    String(format: "%d:%04.1f", Int(t) / 60, t.truncatingRemainder(dividingBy: 60))
}

@main
struct Main {
    static func main() async {
        var tuning = Tuning()
        var inputs: [URL] = []
        var outputDirectory: URL?
        var verbose = false
        var trace = false

        var arguments = Array(CommandLine.arguments.dropFirst())
        func take() -> String? {
            guard let first = arguments.first else { return nil }
            arguments.removeFirst()
            return first
        }
        while let argument = take() {
            switch argument {
            case "--out": outputDirectory = take().map { URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath) }
            case "--fps": tuning.sampleFPS = take().flatMap(Double.init) ?? tuning.sampleFPS
            case "--width": tuning.frameWidth = take().flatMap(Int.init) ?? tuning.frameWidth
            case "--lead-in": tuning.leadIn = take().flatMap(Double.init) ?? tuning.leadIn
            case "--lead-out": tuning.leadOut = take().flatMap(Double.init) ?? tuning.leadOut
            case "--share": tuning.closeUpShare = take().flatMap(Double.init) ?? tuning.closeUpShare
            case "--min-closeup": tuning.minCloseUpSpan = take().flatMap(Double.init) ?? tuning.minCloseUpSpan
            case "-v", "--verbose": verbose = true
            case "--trace": trace = true; verbose = true
            default: inputs.append(URL(fileURLWithPath: (argument as NSString).expandingTildeInPath))
            }
        }

        guard !inputs.isEmpty else {
            print("usage: climbtrim <video…> [--out dir] [--fps 6] [--width 256] [--share 0.55] [--min-closeup 0.34] [--lead-in 1.0] [--lead-out 1.5] [-v] [--trace]")
            exit(1)
        }
        if let outputDirectory {
            try? FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)
        }

        for url in inputs {
            let name = url.deletingPathExtension().lastPathComponent.prefix(8).description
            let began = Date()
            do {
                let (frames, times, duration, moved) = try await sample(url, tuning: tuning)
                let analysed = Date().timeIntervalSince(began)
                if moved {
                    print(String(format: "%@  %@   no trim — camera moved  [%.1fs]", name, clock(duration), analysed))
                    continue
                }
                guard let found = bounds(for: frames, times: times, duration: duration, tuning: tuning) else {
                    print(String(format: "%@  %@   no trim  [%.1fs]", name, clock(duration), analysed))
                    continue
                }
                print(String(format: "%@  %@ → %@ – %@   keep %@  (cut %.1fs head, %.1fs tail)  [%.1fs]",
                             name, clock(duration), clock(found.start), clock(found.end),
                             clock(found.end - found.start),
                             found.start, duration - found.end, analysed))
                if verbose {
                    func mark(_ t: Double?) -> String { t.map { clock($0) } ?? "none" }
                    print(String(format: "          close-ups: head %@, tail %@ | plateau %.3f, arrival %.3f",
                                 mark(found.headCloseUp), mark(found.tailCloseUp),
                                 found.plateau, found.arrival))
                }
                if trace {
                    for (i, value) in found.nearness.enumerated() where i % 3 == 0 {
                        let t = found.times[i]
                        let bar = String(repeating: "█", count: Int(value * 60))
                        let inside = t >= found.start && t <= found.end
                        print(String(format: "            %@ %@%.3f %@", clock(t),
                                     inside ? "keep " : "     ", value, bar))
                    }
                }
                if let outputDirectory {
                    let out = outputDirectory.appendingPathComponent("\(name)-trimmed.mov")
                    try await export(url, to: out, start: found.start, end: found.end)
                }
            } catch {
                print("\(name)  failed: \(error)")
            }
        }
    }
}
