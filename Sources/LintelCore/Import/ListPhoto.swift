import CoreGraphics
import Foundation
import Vision

/// The words of a list that was photographed, line by line. Handwriting is read too, though not reliably, so what comes out is meant to be
/// looked over and never to be ordered from as it is.
public enum ListPhoto {
    public static func text(in image: CGImage) throws -> String {
        let r = VNRecognizeTextRequest()
        r.recognitionLevel = .accurate
        // Words are guessed at with this on, and "nos" and "D2" aren't in a dictionary.
        r.usesLanguageCorrection = false
        do { try VNImageRequestHandler(cgImage: image).perform([r]) } catch { throw ImportError.unreadable("The words on this picture couldn't be read. Try once more, or type the list.") }
        let found = (r.results ?? []).compactMap { o in o.topCandidates(1).first.map { (text: $0.string, box: o.boundingBox) } }
        return rows(found).joined(separator: "\n")
    }

    /// Pieces that stand side by side belong to one line, as the columns of a table do.
    static func rows(_ all: [(text: String, box: CGRect)]) -> [String] {
        var rows: [[(text: String, box: CGRect)]] = []
        for p in all.sorted(by: { $0.box.midY > $1.box.midY }) {
            if let i = rows.lastIndex(where: { r in abs(r[0].box.midY - p.box.midY) < 0.55 * max(r[0].box.height, p.box.height) }) { rows[i].append(p) } else { rows.append([p]) }
        }
        return rows.map { $0.sorted { $0.box.minX < $1.box.minX }.map(\.text).joined(separator: "  ") }
    }
}
