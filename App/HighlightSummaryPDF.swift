import CoreText
import PDFKit
import UIKit
import SwiftUI

/// Stream one real excerpt at a time into an explicit PDF CGContext. Never keep
/// a global UIKit drawing context across an await or retain a book of images.
@MainActor enum HighlightSummaryPDF {
    struct Item {
        var id: String
        var color: HighlightRGB
        var colorName: String
        var pageNumber: Int
        var snippet: String?
    }
    enum Failure: Error, Equatable { case empty, destinationExists, cannotCreate, cannotLayout }
    static func write(items: [Item], title: String, documentTitle: String, pagePrefix: String, rightToLeft: Bool,
                      destination: URL, image: @MainActor (Item) async throws -> UIImage) async throws -> URL {
        guard !items.isEmpty else { throw Failure.empty }
        guard !FileManager.default.fileExists(atPath: destination.path) else { throw Failure.destinationExists }
        try Task.checkCancellation()
        var bounds = CGRect(x: 0, y: 0, width: 595, height: 842)
        let info = [kCGPDFContextTitle as String: title + " — " + documentTitle, kCGPDFContextCreator as String: "Tayya"] as CFDictionary
        guard let consumer = CGDataConsumer(url: destination as CFURL), let context = CGContext(consumer: consumer, mediaBox: &bounds, info) else { throw Failure.cannotCreate }
        let writer = Writer(context: context, title: title, documentTitle: documentTitle, pagePrefix: pagePrefix, rtl: rightToLeft)
        var completed = false
        defer {
            writer.close()
            if !completed { try? FileManager.default.removeItem(at: destination) }
        }
        for item in items {
            try Task.checkCancellation()
            let excerpt = try await image(item)
            try Task.checkCancellation()
            try autoreleasepool { try writer.append(item, image: excerpt) }
        }
        try Task.checkCancellation()
        writer.close()
        guard let reopened = PDFDocument(url: destination), reopened.pageCount > 0 else { throw Failure.cannotCreate }
        completed = true
        return destination
    }
    private static func attributed(_ value: String, size: CGFloat, bold: Bool = false, rtl: Bool = false, color: UIColor) -> NSAttributedString {
        let font = bold ? UIFont.boldSystemFont(ofSize: size) : UIFont.systemFont(ofSize: size)
        let native = CTFontCreateWithName(font.fontName as CFString, size, nil)
        var alignment: CTTextAlignment = rtl ? .right : .natural
        var direction: CTWritingDirection = rtl ? .rightToLeft : .natural
        let style = withUnsafePointer(to: &alignment) { a in
            withUnsafePointer(to: &direction) { d in
                let settings = [CTParagraphStyleSetting(spec: .alignment, valueSize: MemoryLayout<CTTextAlignment>.size, value: a),
                                CTParagraphStyleSetting(spec: .baseWritingDirection, valueSize: MemoryLayout<CTWritingDirection>.size, value: d)]
                return CTParagraphStyleCreate(settings, settings.count)
            }
        }
        return NSAttributedString(string: value, attributes: [.init(kCTFontAttributeName as String): native,
            .init(kCTForegroundColorAttributeName as String): color.cgColor, .init(kCTParagraphStyleAttributeName as String): style])
    }
    @MainActor private final class Writer {
        let context: CGContext
        let title: String, documentTitle: String, pagePrefix: String
        let rtl: Bool
        let width: CGFloat = 595, height: CGFloat = 842, margin: CGFloat = 36
        let ink = UIColor(TayyaTheme.brandInk).resolvedColor(with: UITraitCollection(userInterfaceStyle: .light))
        let detail = UIColor(TayyaTheme.detail).resolvedColor(with: UITraitCollection(userInterfaceStyle: .light))
        let paper = UIColor(TayyaTheme.paper).resolvedColor(with: UITraitCollection(userInterfaceStyle: .light))
        var top: CGFloat = 0, page = 0, open = false, closed = false
        var available: CGFloat { height - margin - top }
        var contentWidth: CGFloat { width - 2 * margin }
        init(context: CGContext, title: String, documentTitle: String, pagePrefix: String, rtl: Bool) {
            self.context = context; self.title = title; self.documentTitle = documentTitle; self.pagePrefix = pagePrefix; self.rtl = rtl
        }
        func close() {
            guard !closed else { return }
            finishPage(); context.closePDF(); closed = true
        }
        private func finishPage() {
            guard open else { return }
            line("Tayya · \(page)", size: 10, bold: false, at: height - 28, color: detail)
            context.endPDFPage(); open = false
        }
        private func beginPage() {
            finishPage(); context.beginPDFPage(nil); open = true; page += 1
            context.setFillColor(paper.cgColor); context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            line(title, size: 20, bold: true, at: margin, color: ink)
            line(documentTitle, size: 13, bold: false, at: margin + 29, color: detail)
            top = margin + 60
        }
        /// A long document name is visibly ellipsized; its complete value is in
        /// the PDF title metadata. Selected source snippets are NEVER truncated.
        private func line(_ text: String, size: CGFloat, bold: Bool, at y: CGFloat, color: UIColor) {
            let value = attributed(text, size: size, bold: bold, rtl: rtl, color: color)
            let original = CTLineCreateWithAttributedString(value)
            let ellipsis = CTLineCreateWithAttributedString(attributed("…", size: size, bold: bold, color: color))
            let fitted = CTLineCreateTruncatedLine(original, Double(contentWidth), .end, ellipsis) ?? original
            let offset = CTLineGetPenOffsetForFlush(fitted, rtl ? 1 : 0, Double(contentWidth))
            context.saveGState(); context.textMatrix = .identity
            context.textPosition = CGPoint(x: margin + CGFloat(offset), y: height - y - size)
            CTLineDraw(fitted, context); context.restoreGState()
        }
        private func frame(_ value: NSAttributedString, start: Int, height space: CGFloat, width: CGFloat) throws -> (end: Int, used: CGFloat) {
            let setter = CTFramesetterCreateWithAttributedString(value)
            let path = CGPath(rect: CGRect(x: margin, y: height - top - space, width: width, height: space), transform: nil)
            let frame = CTFramesetterCreateFrame(setter, CFRange(location: start, length: 0), path, nil)
            let visible = CTFrameGetVisibleStringRange(frame)
            context.saveGState(); context.textMatrix = .identity; CTFrameDraw(frame, context); context.restoreGState()
            guard let lines = CTFrameGetLines(frame) as? [CTLine] else { throw Failure.cannotLayout }
            guard let last = lines.last else { return (visible.location + visible.length, 0) }
            var origins = [CGPoint](repeating: .zero, count: lines.count), descent: CGFloat = 0
            CTFrameGetLineOrigins(frame, CFRange(location: 0, length: 0), &origins)
            _ = CTLineGetTypographicBounds(last, nil, &descent, nil)
            return (visible.location + visible.length, ceil(space - (origins[lines.count - 1].y - descent)))
        }
        private func heading(_ item: Item) throws {
            let value = attributed(item.colorName + " · " + pagePrefix + " \(item.pageNumber)", size: 14, bold: true, rtl: rtl, color: ink)
            let setter = CTFramesetterCreateWithAttributedString(value)
            let size = CTFramesetterSuggestFrameSizeWithConstraints(setter, CFRange(location: 0, length: 0), nil,
                CGSize(width: contentWidth - 20, height: 1_000_000), nil)
            let needed = ceil(size.height) + 3
            if !open || available < needed + 30 { beginPage() }
            let hex = UInt32(item.color.key, radix: 16) ?? 0
            let color = UIColor(red: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1)
            context.setFillColor(color.cgColor)
            context.fillEllipse(in: CGRect(x: width - margin - 10, y: height - top - 13, width: 10, height: 10))
            let result = try frame(value, start: 0, height: needed, width: contentWidth - 20)
            guard result.end == value.length else { throw Failure.cannotLayout }
            top += result.used + 10
        }
        func append(_ item: Item, image: UIImage) throws {
            guard image.size.width > 0, image.size.height > 0 else { throw Failure.cannotLayout }
            if !open || available < 100 { beginPage() }
            try heading(item)
            if let snippet = item.snippet?.trimmingCharacters(in: .whitespacesAndNewlines), !snippet.isEmpty {
                let value = attributed(snippet, size: 15, color: .black)
                var offset = 0
                while offset < value.length {
                    if available < 28 { beginPage(); try heading(item) }
                    let result = try frame(value, start: offset, height: available, width: contentWidth)
                    guard result.end > offset else { throw Failure.cannotLayout }
                    offset = result.end; top += result.used + 10
                    if offset < value.length { beginPage(); try heading(item) }
                }
            }
            let scale = min(1, min(contentWidth / image.size.width, 320 / image.size.height))
            let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
            if available < size.height + 12 { beginPage(); try heading(item) }
            let rect = CGRect(x: margin + (contentWidth - size.width) / 2, y: top, width: size.width, height: size.height)
            context.saveGState(); context.translateBy(x: 0, y: height); context.scaleBy(x: 1, y: -1)
            UIGraphicsPushContext(context); image.draw(in: rect); UIGraphicsPopContext(); context.restoreGState()
            top += size.height + 24
        }
    }
}
