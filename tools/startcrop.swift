// For each video: find when the climber leaves the ground, where their hands were just
// before, and crop that spot from the clearest frame (no body over it). Then fingerprint
// every crop with Vision and write the pairwise distances.
// Reads data/pose/*.json, writes data/crops/<name>.jpg and data/starts.json.
// usage: swift tools/startcrop.swift
import AVFoundation
import Vision
import CoreImage
import Foundation

struct Sample: Codable { let t: Double; let joints: [String: [Double]] }
struct Start: Codable { let name: String; let tStart: Double; let tEnd: Double; let hand: [Double]; let tCrop: Double; let covered: Int }

let ankles = ["left_foot_joint", "right_foot_joint"]
let wrists = ["left_hand_joint", "right_hand_joint"]

func median(_ xs: [Double]) -> Double? { xs.isEmpty ? nil : xs.sorted()[xs.count / 2] }

/// Lowest foot per sample (bigger y = lower in frame), nil when no ankle seen.
func footY(_ s: Sample) -> Double? { ankles.compactMap { s.joints[$0]?[1] }.max() }

func findStart(_ samples: [Sample]) -> (Double, Double, [Double])? {
    let feet = samples.compactMap(footY)
    guard feet.count > 8, let ground = median(feet.sorted().suffix(max(4, feet.count / 5)).map { $0 }) else { return nil }
    // Off the ground = lowest foot at least 4% of frame height above the floor line, held 1s.
    let off = samples.map { s -> Bool in footY(s).map { $0 < ground - 0.04 } ?? false }
    var start: Int?
    for i in 0..<samples.count where off[i] {
        let run = off[i..<min(off.count, i + 4)]
        if run.count == 4 && run.allSatisfy({ $0 }) { start = i; break }
    }
    guard let si = start else { return nil }
    var ei = si
    for i in si..<samples.count where off[i] { ei = i }
    // Hands during the 1.5s before leaving the ground.
    let before = samples.filter { $0.t >= samples[si].t - 1.5 && $0.t <= samples[si].t }
    let xs = before.flatMap { s in wrists.compactMap { s.joints[$0]?[0] } }
    let ys = before.flatMap { s in wrists.compactMap { s.joints[$0]?[1] } }
    guard let hx = median(xs), let hy = median(ys) else { return nil }
    return (samples[si].t, samples[ei].t, [hx, hy])
}

let poseDir = URL(fileURLWithPath: "data/pose")
let cropDir = URL(fileURLWithPath: "data/crops")
try FileManager.default.createDirectory(at: cropDir, withIntermediateDirectories: true)
let ctx = CIContext()
var starts: [Start] = []
var prints: [VNFeaturePrintObservation] = []

for file in try FileManager.default.contentsOfDirectory(at: poseDir, includingPropertiesForKeys: nil).sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
    let name = file.deletingPathExtension().lastPathComponent
    let samples = try JSONDecoder().decode([Sample].self, from: Data(contentsOf: file))
    guard let (tStart, tEnd, hand) = findStart(samples) else { print(name, "no climb found"); continue }

    // Crop box: a square 30% of frame width around the start hands, in unit coords.
    let video = URL(fileURLWithPath: "data/videos/\(name).mov")
    let asset = AVURLAsset(url: video)
    let gen = AVAssetImageGenerator(asset: asset)
    gen.appliesPreferredTrackTransform = true
    gen.requestedTimeToleranceBefore = .zero; gen.requestedTimeToleranceAfter = .zero
    guard let (probe, _) = try? await gen.image(at: .zero) else { continue }
    let W = Double(probe.width), H = Double(probe.height)
    let side = 0.30 * W
    let box = CGRect(x: min(max(0, hand[0] * W - side / 2), W - side), y: min(max(0, hand[1] * H - side / 2), H - side), width: side, height: side)
    let unit = CGRect(x: box.minX / W, y: box.minY / H, width: box.width / W, height: box.height / H).insetBy(dx: -0.03, dy: -0.03)

    // Clearest frame: fewest joints inside the box, then closest in time to the start.
    let scored = samples.filter { $0.t < tStart || $0.t > tEnd + 1 }.map { s -> (Int, Double, Double) in
        let inside = s.joints.values.filter { unit.contains(CGPoint(x: $0[0], y: $0[1])) }.count
        return (inside, abs(s.t - tStart), s.t)
    }.sorted { ($0.0, $0.1) < ($1.0, $1.1) }
    guard let best = scored.first, let (frame, _) = try? await gen.image(at: CMTime(seconds: best.2, preferredTimescale: 600)),
          let crop = frame.cropping(to: box) else { print(name, "no frame"); continue }

    let dest = CGImageDestinationCreateWithURL(cropDir.appendingPathComponent("\(name).jpg") as CFURL, "public.jpeg" as CFString, 1, nil)!
    CGImageDestinationAddImage(dest, crop, [kCGImageDestinationLossyCompressionQuality: 0.9] as CFDictionary)
    CGImageDestinationFinalize(dest)

    let req = VNGenerateImageFeaturePrintRequest()
    try VNImageRequestHandler(cgImage: crop).perform([req])
    guard let fp = req.results?.first else { continue }
    prints.append(fp)
    starts.append(Start(name: name, tStart: tStart, tEnd: tEnd, hand: hand, tCrop: best.2, covered: best.0))
    print(name, String(format: "start %.1fs end %.1fs hand (%.2f, %.2f) crop@%.1fs covered=%d", tStart, tEnd, hand[0], hand[1], best.2, best.0))
}

var dist: [[Float]] = Array(repeating: Array(repeating: 0, count: prints.count), count: prints.count)
for i in prints.indices { for j in prints.indices where j > i {
    var d: Float = 0
    try prints[i].computeDistance(&d, to: prints[j])
    dist[i][j] = d; dist[j][i] = d
}}
struct Out: Codable { let starts: [Start]; let dist: [[Float]] }
try JSONEncoder().encode(Out(starts: starts, dist: dist)).write(to: URL(fileURLWithPath: "data/starts.json"))
print("fingerprinted", prints.count)
