import Foundation
import PencilKit
import UIKit

/// A cache fingerprint of public rendered stroke properties, never a replacement
/// stroke ID or a serialized PKDrawing envelope. No canvas/history/file writes.
@MainActor enum InkVisualFingerprint {
    enum Failure: Error { case unsupportedColor, invalidGeometry }
    private struct Snapshot: Codable {
        var ink: String
        var rgba: [UInt32]
        var seed: UInt32
        var transform: [UInt32]
        var mask: [UInt32]?
        var points: [[UInt32]]
    }
    private static func bits(_ value: Double) throws -> UInt32 {
        let stored = Float(value)
        guard value.isFinite, stored.isFinite else { throw Failure.invalidGeometry }
        return stored == 0 ? 0 : stored.bitPattern
    }
    private static func components(_ color: UIColor) throws -> [Double] {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let converted = color.cgColor.converted(to: space, intent: .defaultIntent, options: nil),
              let values = converted.components, values.count == 4,
              values.allSatisfy({ $0.isFinite }) else { throw Failure.unsupportedColor }
        return values.map(Double.init)
    }
    static func color(_ value: UIColor) throws -> HighlightRGB {
        let rgba = try components(value)
        guard let rgb = HighlightRGB(red: min(1, max(0, rgba[0])), green: min(1, max(0, rgba[1])),
                                     blue: min(1, max(0, rgba[2]))) else { throw Failure.unsupportedColor }
        return rgb
    }
    static func value(_ stroke: PKStroke) throws -> String {
        let transform = stroke.transform
        let matrix = try [transform.a, transform.b, transform.c, transform.d, transform.tx, transform.ty].map { try bits(Double($0)) }
        let points = try stroke.path.map { point in
            try [Double(point.location.x), Double(point.location.y), point.timeOffset, Double(point.size.width), Double(point.size.height),
                 Double(point.opacity), Double(point.force), Double(point.azimuth), Double(point.altitude)].map(bits)
        }
        let snapshot = Snapshot(ink: String(describing: stroke.ink.inkType), rgba: try components(stroke.ink.color).map(bits),
            seed: stroke.randomSeed, transform: matrix, mask: try mask(stroke.mask), points: points)
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
        return PDFTextHighlighter.digest(try encoder.encode(snapshot))
    }
    private static func mask(_ path: UIBezierPath?) throws -> [UInt32]? {
        guard let path else { return nil }
        var values: [UInt32] = [path.usesEvenOddFillRule ? 1 : 0], failure: Error?
        path.cgPath.applyWithBlock { pointer in
            guard failure == nil else { return }
            let item = pointer.pointee, count: Int
            switch item.type {
            case .moveToPoint, .addLineToPoint: count = 1
            case .addQuadCurveToPoint: count = 2
            case .addCurveToPoint: count = 3
            case .closeSubpath: count = 0
            @unknown default: failure = Failure.invalidGeometry; return
            }
            values.append(UInt32(item.type.rawValue))
            do {
                for index in 0..<count { values += [try bits(Double(item.points[index].x)), try bits(Double(item.points[index].y))] }
            } catch { failure = error }
        }
        if let failure { throw failure }
        return values
    }
}
