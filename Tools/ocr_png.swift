import AppKit
import CoreImage
import Foundation
import Vision

/// Prints the English text Vision reads in a PNG. Used to check the paywall screenshot.
let path = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : ""
guard !path.isEmpty, let image = NSImage(contentsOfFile: path),
      let tiff = image.tiffRepresentation,
      let ciImage = CIImage(data: tiff) else {
    fputs("Could not read image\n", stderr)
    exit(1)
}

let request = VNRecognizeTextRequest()
request.recognitionLevel = .accurate
request.recognitionLanguages = ["en-US"]
request.usesLanguageCorrection = false
let handler = VNImageRequestHandler(ciImage: ciImage)
do {
    try handler.perform([request])
} catch {
    fputs("Vision failed: \(error)\n", stderr)
    exit(1)
}
let lines = (request.results ?? []).compactMap { observation in
    observation.topCandidates(1).first?.string
}
print(lines.joined(separator: "\n"))
