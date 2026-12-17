import CryptoKit
import PDFKit
import PencilKit
import UIKit

/// All PDFKit/view access stays on the existing editor's main actor. The cache
/// contains only words actually encountered on a path, not whole PDF documents.
@MainActor final class PDFTextHighlighter {
    struct Proposal {
        var strokes: [PKStroke]
        var segments: [TextHighlightSegment]
    }
    private final class Entry: NSObject {
        let signature: String
        var words: [NSRange: TextHighlightWord] = [:]
        init(_ signature: String) { self.signature = signature }
    }
    private let cache = NSCache<PDFPage, Entry>()
    init() { cache.countLimit = 16 }
    func removeAll() { cache.removeAllObjects() }

    static func digest(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", Int($0)) }.joined()
    }
    static func sourceDigest(_ page: PDFPage) throws -> String {
        let media = page.bounds(for: .mediaBox), crop = page.bounds(for: .cropBox)
        let geometry = [media.minX, media.minY, media.width, media.height,
                        crop.minX, crop.minY, crop.width, crop.height, CGFloat(page.rotation)].map(Double.init)
        guard geometry.allSatisfy({ $0.isFinite }), media.width > 0, media.height > 0,
              crop.width > 0, crop.height > 0 else { throw TextHighlightCache.Failure.invalidIndex }
        var data = Data((page.string ?? "").utf8)
        data.append(0); data.append(try JSONEncoder().encode(geometry))
        return digest(data)
    }
    static func drawingPoint(_ point: CGPoint, on page: PDFPage, in view: PDFView, canvas: PKCanvasView) -> CGPoint {
        PrecisionInkController.drawingPoint(canvas.convert(view.convert(point, from: page), from: view), in: canvas)
    }
    static func pagePoint(_ point: CGPoint, on page: PDFPage, in view: PDFView, canvas: PKCanvasView) -> CGPoint {
        let native = CGPoint(x: point.x * canvas.zoomScale, y: point.y * canvas.zoomScale)
        return view.convert(canvas.convert(native, to: view), to: page)
    }

    func words(on page: PDFPage, along path: [CGPoint], radius: CGFloat) -> [TextHighlightWord] {
        guard let text = page.string, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              radius.isFinite, radius >= 0, let signature = try? Self.sourceDigest(page) else { return [] }
        let entry: Entry
        if let old = cache.object(forKey: page), old.signature == signature { entry = old }
        else { entry = Entry(signature); cache.setObject(entry, forKey: page) }
        var matches: [NSRange: TextHighlightWord] = [:]
        for point in Self.samples(path) {
            if let known = entry.words.values.first(where: { $0.bounds.contains(point) }) {
                matches[known.sourceRange] = known; continue
            }
            guard let selection = page.selectionForWord(at: point), selection.numberOfTextRanges(on: page) == 1,
                  selection.selectionsByLine().count == 1, let selected = selection.string else { continue }
            let word = selected.trimmingCharacters(in: .whitespacesAndNewlines)
            // A native selection spanning several words/lines is not evidence
            // of a word box. Keep the original free stroke when uncertain.
            guard !word.isEmpty, word.split(whereSeparator: { $0.isWhitespace }).count == 1 else { continue }
            let range = selection.range(at: 0, on: page)
            let raw = selection.bounds(for: page)
            guard range.location >= 0, range.location != NSNotFound, range.length > 0,
                  [raw.minX, raw.minY, raw.width, raw.height].allSatisfy({ $0.isFinite }),
                  raw.width > 0, raw.height > 0 else { continue }
            let box = raw.intersection(page.bounds(for: .cropBox))
            guard !box.isNull, box.width > 0, box.height > 0,
                  box.insetBy(dx: -radius, dy: -radius).contains(point) else { continue }
            // Do not invent a shared line identity from aligned boxes: narrow
            // columns and table cells can have exactly the same baseline.
            let value = TextHighlightWord(text: word, bounds: box, sourceRange: range)
            matches[range] = value; entry.words[range] = value
            if entry.words.count > 512, let evicted = entry.words.keys.first { entry.words.removeValue(forKey: evicted) }
        }
        return matches.values.sorted { $0.sourceRange.location < $1.sourceRange.location }
    }

    func proposal(for stroke: PKStroke, on page: PDFPage, in view: PDFView, canvas: PKCanvasView) -> Proposal? {
        guard stroke.ink.inkType == .marker, stroke.mask == nil, canvas.window != nil,
              page.document === view.document else { return nil }
        let path = stroke.path.interpolatedPoints(by: .distance(3)).map {
            Self.pagePoint($0.location.applying(stroke.transform), on: page, in: view, canvas: canvas)
        }
        guard path.count >= 2 else { return nil }
        let points = Array(stroke.path)
        let widths = points.map { $0.size.width }.filter { $0.isFinite && $0 > 0 }
        guard let width = widths.first else { return nil }
        let center = points[0].location.applying(stroke.transform)
        let a = Self.pagePoint(center, on: page, in: view, canvas: canvas)
        let b = Self.pagePoint(CGPoint(x: center.x, y: center.y + width / 2), on: page, in: view, canvas: canvas)
        let radius = hypot(b.x - a.x, b.y - a.y)
        let native = words(on: page, along: path, radius: radius)
        let segments = TextFollowingHighlight.segments(in: native, along: path, radius: radius)
        guard !segments.isEmpty else { return nil }
        var result = Proposal(strokes: [], segments: [])
        for segment in segments {
            let box = segment.bounds
            let start = Self.drawingPoint(CGPoint(x: box.minX, y: box.midY), on: page, in: view, canvas: canvas)
            let end = Self.drawingPoint(CGPoint(x: box.maxX, y: box.midY), on: page, in: view, canvas: canvas)
            let top = Self.drawingPoint(CGPoint(x: box.midX, y: box.minY), on: page, in: view, canvas: canvas)
            let bottom = Self.drawingPoint(CGPoint(x: box.midX, y: box.maxY), on: page, in: view, canvas: canvas)
            guard var fitted = InkStrokeEditing.line(from: start, to: end, ink: stroke.ink,
                width: hypot(bottom.x - top.x, bottom.y - top.y), creationDate: stroke.path.creationDate) else { return nil }
            fitted.mask = Self.wordMask(box, on: page, in: view, canvas: canvas)
            if canvas.drawing.strokes.contains(where: { Self.sameVisibleMarker($0, fitted) }) { continue }
            result.strokes.append(fitted); result.segments.append(segment)
        }
        return result
    }

    private static func wordMask(_ box: CGRect, on page: PDFPage, in view: PDFView, canvas: PKCanvasView) -> UIBezierPath {
        let points = [CGPoint(x: box.minX, y: box.minY), CGPoint(x: box.maxX, y: box.minY),
                      CGPoint(x: box.maxX, y: box.maxY), CGPoint(x: box.minX, y: box.maxY)]
            .map { drawingPoint($0, on: page, in: view, canvas: canvas) }
        let path = UIBezierPath(); path.move(to: points[0])
        for point in points.dropFirst() { path.addLine(to: point) }
        path.close(); return path
    }
    private static func scalar(_ value: CGFloat) -> UInt32 {
        let stored = Float(value)
        return stored == 0 ? 0 : stored.bitPattern
    }
    private static func mask(_ stroke: PKStroke) -> [UInt32]? {
        guard let source = stroke.mask else { return nil }
        let path = UIBezierPath(cgPath: source.cgPath); path.apply(stroke.transform)
        var values: [UInt32] = [source.usesEvenOddFillRule ? 1 : 0]
        path.cgPath.applyWithBlock { pointer in
            let item = pointer.pointee
            values.append(UInt32(item.type.rawValue))
            let count: Int
            switch item.type {
            case .moveToPoint, .addLineToPoint: count = 1
            case .addQuadCurveToPoint: count = 2
            case .addCurveToPoint: count = 3
            case .closeSubpath: count = 0
            @unknown default: values.append(UInt32.max); return
            }
            for index in 0..<count { values += [scalar(item.points[index].x), scalar(item.points[index].y)] }
        }
        return values
    }
    private static func color(_ value: UIColor) -> [UInt32]? {
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        guard value.getRed(&red, green: &green, blue: &blue, alpha: &alpha) else { return nil }
        return [red, green, blue, alpha].map(scalar)
    }
    private static func sameVisibleMarker(_ a: PKStroke, _ b: PKStroke) -> Bool {
        guard a.ink.inkType == .marker, b.ink.inkType == .marker,
              let firstColor = color(a.ink.color), firstColor == color(b.ink.color),
              let firstMask = mask(a), firstMask == mask(b), a.path.count == b.path.count else { return false }
        let scaleA = CGSize(width: hypot(a.transform.a, a.transform.b), height: hypot(a.transform.c, a.transform.d))
        let scaleB = CGSize(width: hypot(b.transform.a, b.transform.b), height: hypot(b.transform.c, b.transform.d))
        for index in 0..<a.path.count {
            let first = a.path[index], second = b.path[index]
            let p = first.location.applying(a.transform), q = second.location.applying(b.transform)
            let x = [p.x, p.y, first.size.width * scaleA.width, first.size.height * scaleA.height, first.force, first.opacity].map(scalar)
            let y = [q.x, q.y, second.size.width * scaleB.width, second.size.height * scaleB.height, second.force, second.opacity].map(scalar)
            if x != y { return false }
        }
        return true
    }
    private static func samples(_ path: [CGPoint]) -> [CGPoint] {
        guard path.count >= 2, path.allSatisfy({ $0.x.isFinite && $0.y.isFinite }) else { return [] }
        let pairs = Array(zip(path, path.dropFirst()))
        let lengths = pairs.map { hypot($0.1.x - $0.0.x, $0.1.y - $0.0.y) }
        let length = lengths.reduce(0, +)
        guard length.isFinite, length > 0 else { return [] }
        let step = max(2, length / 2047)
        var result = [path[0]], wanted = step, walked: CGFloat = 0
        for (index, pair) in pairs.enumerated() {
            let distance = lengths[index]
            if distance > 0 {
                while wanted <= walked + distance && result.count < 2048 {
                    let fraction = (wanted - walked) / distance
                    result.append(CGPoint(x: pair.0.x + (pair.1.x - pair.0.x) * fraction,
                                          y: pair.0.y + (pair.1.y - pair.0.y) * fraction))
                    wanted += step
                }
            }
            walked += distance
        }
        if let last = path.last, result.last != last { result.append(last) }
        return result
    }
}
