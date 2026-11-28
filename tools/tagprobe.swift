// Tiled OCR on frames of one video: upscales overlapping tiles so small tags survive.
// usage: swift tools/tagprobe.swift <video> [stepSeconds]
import AVFoundation
import Vision
import CoreImage
import Foundation

let url = URL(fileURLWithPath: CommandLine.arguments[1])
let step = CommandLine.arguments.count > 2 ? Double(CommandLine.arguments[2])! : 2
let asset = AVURLAsset(url: url)
let seconds = try await asset.load(.duration).seconds
let gen = AVAssetImageGenerator(asset: asset)
gen.appliesPreferredTrackTransform = true
let ctx = CIContext()

func ocr(_ img: CGImage) -> [(String, Float, CGRect)] {
    let req = VNRecognizeTextRequest()
    req.recognitionLevel = .accurate
    req.usesLanguageCorrection = false
    req.minimumTextHeight = 0
    try? VNImageRequestHandler(cgImage: img).perform([req])
    return (req.results ?? []).compactMap { o in o.topCandidates(1).first.map { ($0.string, $0.confidence, o.boundingBox) } }
}

var t = 0.0
while t < seconds {
    let (frame, _) = try await gen.image(at: CMTime(seconds: t, preferredTimescale: 600))
    let W = frame.width, H = frame.height
    let cols = 3, rows = 5
    let tw = W / cols, th = H / rows
    var found: [String] = []
    for r in 0..<rows { for c in 0..<cols {
        let rect = CGRect(x: max(0, c * tw - tw / 4), y: max(0, r * th - th / 4), width: tw * 3 / 2, height: th * 3 / 2).intersection(CGRect(x: 0, y: 0, width: W, height: H))
        guard let tile = frame.cropping(to: rect) else { continue }
        let up = CIImage(cgImage: tile).transformed(by: CGAffineTransform(scaleX: 3, y: 3))
        guard let big = ctx.createCGImage(up, from: up.extent) else { continue }
        for (s, conf, _) in ocr(big) { found.append("\(s)(\(String(format: "%.1f", conf)))@r\(r)c\(c)") }
    }}
    print("t=\(Int(t))s  \(W)x\(H)  " + (found.isEmpty ? "-" : found.joined(separator: "  ")))
    t += step
}
