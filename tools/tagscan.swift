// Samples frames from each video and looks for grade tags ("V2", "V10") with Vision OCR.
// usage: swift tools/tagscan.swift data/videos
import AVFoundation
import Vision
import Foundation

let dir = URL(fileURLWithPath: CommandLine.arguments[1])
let files = try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)
    .filter { ["mov", "mp4"].contains($0.pathExtension.lowercased()) }
    .sorted { $0.lastPathComponent < $1.lastPathComponent }
let grade = try Regex(#"^[Vv]\s?(\d{1,2})$"#, as: (Substring, Substring).self)

for url in files {
    let asset = AVURLAsset(url: url)
    let seconds = (try? await asset.load(.duration).seconds) ?? 0
    let gen = AVAssetImageGenerator(asset: asset)
    gen.appliesPreferredTrackTransform = true
    gen.requestedTimeToleranceBefore = .zero
    gen.requestedTimeToleranceAfter = .zero
    var hits: [String: Int] = [:]
    var t = 0.0
    while t < seconds {
        if let (img, _) = try? await gen.image(at: CMTime(seconds: t, preferredTimescale: 600)) {
            let req = VNRecognizeTextRequest()
            req.recognitionLevel = .accurate
            req.usesLanguageCorrection = false
            req.minimumTextHeight = 0.005
            try? VNImageRequestHandler(cgImage: img).perform([req])
            for obs in req.results ?? [] {
                for cand in obs.topCandidates(3) {
                    let s = cand.string.trimmingCharacters(in: .whitespaces)
                    if let m = s.wholeMatch(of: grade) { hits["V\(m.1)", default: 0] += 1; break }
                }
            }
        }
        t += 1.0
    }
    let summary = hits.sorted { $0.value > $1.value }.map { "\($0.key)×\($0.value)" }.joined(separator: " ")
    print("\(url.lastPathComponent)\t\(Int(seconds))s\t\(summary.isEmpty ? "-" : summary)")
}
