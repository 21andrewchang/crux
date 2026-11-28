// Body pose over each video, 4 samples a second. Writes data/pose/<name>.json:
// one entry per sample with every confident joint in top-left-origin unit coords.
// usage: swift tools/posescan.swift data/videos [file-prefix]
import AVFoundation
import Vision
import Foundation

struct Sample: Codable { let t: Double; let joints: [String: [Double]] }

let dir = URL(fileURLWithPath: CommandLine.arguments[1])
let prefix = CommandLine.arguments.count > 2 ? CommandLine.arguments[2] : ""
let out = URL(fileURLWithPath: "data/pose")
try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
let files = try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)
    .filter { $0.pathExtension.lowercased() == "mov" && $0.lastPathComponent.hasPrefix(prefix) }
    .sorted { $0.lastPathComponent < $1.lastPathComponent }

for url in files {
    let asset = AVURLAsset(url: url)
    let seconds = try await asset.load(.duration).seconds
    let gen = AVAssetImageGenerator(asset: asset)
    gen.appliesPreferredTrackTransform = true
    gen.maximumSize = CGSize(width: 540, height: 960)
    gen.requestedTimeToleranceBefore = .zero; gen.requestedTimeToleranceAfter = .zero
    var samples: [Sample] = []
    var t = 0.0
    while t < seconds {
        var joints: [String: [Double]] = [:]
        if let (img, _) = try? await gen.image(at: CMTime(seconds: t, preferredTimescale: 600)) {
            let req = VNDetectHumanBodyPoseRequest()
            try? VNImageRequestHandler(cgImage: img).perform([req])
            // The person with the most confident joints is the climber.
            let people = (req.results ?? []).compactMap { try? $0.recognizedPoints(.all) }
            if let p = people.max(by: { $0.values.filter { $0.confidence > 0.3 }.count < $1.values.filter { $0.confidence > 0.3 }.count }) {
                for (k, q) in p where q.confidence > 0.3 {
                    joints[k.rawValue.rawValue] = [Double(q.location.x), 1 - Double(q.location.y)]
                }
            }
        }
        samples.append(Sample(t: t, joints: joints))
        t += 0.25
    }
    let name = url.deletingPathExtension().lastPathComponent
    try JSONEncoder().encode(samples).write(to: out.appendingPathComponent("\(name).json"))
    print(name, samples.count, "samples,", samples.filter { !$0.joints.isEmpty }.count, "with a person")
}
