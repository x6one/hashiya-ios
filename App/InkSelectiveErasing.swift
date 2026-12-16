import UIKit
import PencilKit

enum InkEraseTarget { case ink, highlight }

/// Selective erasing removes whole matching strokes. Existing native vector and
/// bitmap erasers remain separate; no drawing file or masked stroke is rewritten.
enum InkSelectiveErasing {
    static func removing(in drawing: PKDrawing, along path: [CGPoint], target: InkEraseTarget, radius: CGFloat) -> PKDrawing? {
        guard !path.isEmpty, radius.isFinite, radius > 0,
              path.allSatisfy({ $0.x.isFinite && $0.y.isFinite }) else { return nil }
        var contacts = [path[0]]
        for (start, end) in zip(path, path.dropFirst()) {
            let distance = hypot(end.x - start.x, end.y - start.y)
            guard distance.isFinite else { return nil }
            let count = Int(min(4096, max(1, ceil(distance / max(1, radius / 2)))))
            for step in 1...count {
                let fraction = CGFloat(step) / CGFloat(count)
                contacts.append(CGPoint(x: start.x + (end.x - start.x) * fraction, y: start.y + (end.y - start.y) * fraction))
            }
        }
        var removed = false
        let kept = drawing.strokes.filter { stroke in
            let matches = target == .highlight ? stroke.ink.inkType == .marker : stroke.ink.inkType != .marker
            guard matches else { return true }
            let bounds = stroke.renderBounds.insetBy(dx: -radius, dy: -radius)
            let candidates = contacts.filter { bounds.contains($0) }
            guard !candidates.isEmpty else { return true }
            let single = PKDrawing(strokes: [stroke])
            let hit = candidates.contains { InkStrokeEditing.hitIndex(in: single, at: $0, tolerance: radius) != nil }
            removed = removed || hit
            return !hit
        }
        return removed ? PKDrawing(strokes: kept) : nil
    }
}

enum InkEraserPreferences {
    static let temporaryKey = "tayya.eraserReturnsToPrevious"
    static var temporary: Bool { UserDefaults.standard.bool(forKey: temporaryKey) }
}
