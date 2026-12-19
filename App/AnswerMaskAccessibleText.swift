import PDFKit
import Foundation

/// Reveal only text whose native geometry is fully visible. In particular, a
/// whole-word/line selection must not speak another still-covered answer.
@MainActor enum AnswerMaskAccessibleText {
    static func text(on page: PDFPage, revealed region: CGRect, covered: [CGRect]) -> String? {
        func visible(_ box: CGRect) -> Bool {
            !box.isNull && box.size.width > 0 && box.size.height > 0
                && [box.minX, box.minY, box.maxX, box.maxY].allSatisfy({ $0.isFinite })
                && region.contains(box) && !covered.contains(where: { $0.intersects(box) })
        }
        var pieces: [String] = []
        if let value = page.string, page.numberOfCharacters == (value as NSString).length {
            let source = value as NSString
            var result = "", separator = false
            source.enumerateSubstrings(in: NSRange(location: 0, length: source.length), options: .byComposedCharacterSequences) { substring, range, _, _ in
                guard let substring else { return }
                if substring.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { separator = !result.isEmpty; return }
                var bounds = CGRect.null
                for index in range.location..<NSMaxRange(range) {
                    let box = page.characterBounds(at: index)
                    if !box.isNull && box.size.width > 0 && box.size.height > 0 { bounds = bounds.union(box) }
                }
                guard visible(bounds) else { separator = !result.isEmpty; return }
                if separator { result += " " }; result += substring; separator = false
            }
            if !result.isEmpty { pieces.append(result) }
        }
        // PDFAnnotation.type is the bare PDF name, whereas the public subtype
        // enum uses a leading slash. Compare the two APIs in the same form.
        let rawType = PDFAnnotationSubtype.freeText.rawValue
        let textType = rawType.hasPrefix("/") ? String(rawType.dropFirst()) : rawType
        for annotation in page.annotations where annotation.shouldDisplay && annotation.type == textType {
            guard visible(annotation.bounds), let value = annotation.contents?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !value.isEmpty, !pieces.contains(value) else { continue }
            pieces.append(value)
        }
        return pieces.isEmpty ? nil : pieces.joined(separator: "\n")
    }
}
