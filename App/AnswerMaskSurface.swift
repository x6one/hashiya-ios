import UIKit
import SwiftUI

/// A separate study layer. It owns no PDF, PKDrawing, UndoManager, recorder or
/// file writer. A controller explicitly commits rectangles and reveal state.
@MainActor final class AnswerMaskSurface: UIView, UIGestureRecognizerDelegate {
    enum Mode: Equatable { case inactive, study, create, replace(UUID) }
    var onActivate: ((UUID) -> Void)?
    var onCommit: ((AnswerMaskRegion, UUID?) -> Void)?
    var onLayout: (() -> Void)?
    private(set) var blocksUncalibratedSource = false
    private var mode: Mode = .inactive
    private var crop = CGRect.zero
    private var mapping: PDFInkMapping?
    private var masks: [AnswerMask] = []
    private var revealed = Set<UUID>()
    private var paths: [UUID: CGPath] = [:]
    private var shapes: [UUID: CAShapeLayer] = [:]
    private var elements: [UUID: MaskElement] = [:]
    private var coveredLabel = "", revealedLabel = "", waitingLabel = ""
    private var sourceText: ((UUID) -> String?)?
    private let shield = CAShapeLayer(), draft = CAShapeLayer()
    private var dragStart: CGPoint?
    private let coordinatedScrolls = NSHashTable<UIScrollView>.weakObjects()
    private lazy var pan = UIPanGestureRecognizer(target: self, action: #selector(drag(_:)))
    private lazy var tap = UITapGestureRecognizer(target: self, action: #selector(activate(_:)))

    private final class MaskElement: UIAccessibilityElement {
        var action: (() -> Bool)?
        override func accessibilityActivate() -> Bool { action?() ?? false }
    }
    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear; isOpaque = false; clipsToBounds = true; isAccessibilityElement = false
        layer.addSublayer(shield); layer.addSublayer(draft)
        shield.isHidden = true; draft.isHidden = true
        pan.minimumNumberOfTouches = 1; pan.maximumNumberOfTouches = 1
        addGestureRecognizer(pan); addGestureRecognizer(tap); tap.require(toFail: pan)
        pan.delegate = self; tap.delegate = self
        pan.isEnabled = false; tap.isEnabled = false; isUserInteractionEnabled = false
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        // Masks consume one-finger input; the ancestor PDF keeps its native
        // two-finger zoom even when both touches start on an opaque mask.
        otherGestureRecognizer is UIPinchGestureRecognizer
    }
    override func didMoveToWindow() { super.didMoveToWindow(); onLayout?() }
    override func layoutSubviews() {
        super.layoutSubviews()
        if blocksUncalibratedSource { shield.path = CGPath(rect: bounds, transform: nil) }
        onLayout?()
    }
    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection); redraw()
    }
    func configure(masks: [AnswerMask], revealed: Set<UUID>, crop: CGRect, mapping: PDFInkMapping?, mode: Mode,
                   coveredLabel: String, revealedLabel: String, waitingLabel: String, sourceText: ((UUID) -> String?)? = nil) {
        if self.mode != mode || self.crop != crop || self.mapping != mapping {
            dragStart = nil; draft.isHidden = true; pan.isEnabled = false
        }
        self.masks = masks; self.revealed = revealed; self.crop = crop; self.mapping = mapping; self.mode = mode
        self.coveredLabel = coveredLabel; self.revealedLabel = revealedLabel; self.waitingLabel = waitingLabel; self.sourceText = sourceText
        redraw()
        isUserInteractionEnabled = mode != .inactive
        pan.isEnabled = !blocksUncalibratedSource && (mode == .create || replacing != nil)
        tap.isEnabled = !blocksUncalibratedSource && mode == .study
    }
    private var replacing: UUID? { if case let .replace(id) = mode { return id }; return nil }
    func coordinateScrolling(with scroll: UIScrollView) {
        guard !coordinatedScrolls.contains(scroll) else { return }
        scroll.panGestureRecognizer.require(toFail: pan)
        coordinatedScrolls.add(scroll)
    }
    private func path(_ region: AnswerMaskRegion) -> CGPath? {
        guard let mapping, let points = AnswerMaskGeometry.corners(region, crop: crop, mapping: mapping), let first = points.first else { return nil }
        let path = CGMutablePath(); path.move(to: first)
        points.dropFirst().forEach { path.addLine(to: $0) }; path.closeSubpath(); return path
    }
    private func redraw() {
        CATransaction.begin(); CATransaction.setDisableActions(true); defer { CATransaction.commit() }
        let ink = UIColor(TayyaTheme.brandInk).withAlphaComponent(1).cgColor
        let copper = UIColor(TayyaTheme.copper).withAlphaComponent(1).cgColor
        shield.fillColor = ink; shield.opacity = 1
        draft.fillColor = UIColor(TayyaTheme.brandInk).withAlphaComponent(0.18).cgColor
        draft.strokeColor = copper; draft.lineWidth = 2
        paths.removeAll()
        if mode != .inactive, mapping?.inverse != nil {
            for mask in masks { paths[mask.id] = path(mask.region) }
        }
        let hasCrop = AnswerMaskGeometry.sourceRect(AnswerMaskRegion(x: 0, y: 0, width: 1, height: 1), crop: crop) != nil
        blocksUncalibratedSource = mode != .inactive && (!hasCrop || mapping?.inverse == nil || paths.count != masks.count)
        for element in elements.values { element.accessibilityValue = nil; element.action = nil }
        let retained = mode == .inactive || blocksUncalibratedSource ? Set<UUID>() : Set(masks.map(\.id))
        for id in Array(shapes.keys) where !retained.contains(id) { shapes.removeValue(forKey: id)?.removeFromSuperlayer() }
        elements = elements.filter { retained.contains($0.key) }
        shield.isHidden = !blocksUncalibratedSource; shield.path = CGPath(rect: bounds, transform: nil)
        if blocksUncalibratedSource {
            let waiting = UIAccessibilityElement(accessibilityContainer: self)
            waiting.accessibilityLabel = waitingLabel; waiting.accessibilityFrameInContainerSpace = bounds
            accessibilityElements = [waiting]; return
        }
        if mode == .inactive { accessibilityElements = []; return }
        for mask in masks {
            guard let path = paths[mask.id] else { continue }
            let shape: CAShapeLayer
            if let existing = shapes[mask.id] { shape = existing }
            else { shape = CAShapeLayer(); shapes[mask.id] = shape; layer.insertSublayer(shape, below: shield) }
            shape.path = path; shape.isHidden = false; shape.opacity = 1; shape.strokeColor = ink; shape.lineWidth = 1.5
            shape.fillColor = revealed.contains(mask.id) ? UIColor.clear.cgColor : ink
            let element = elements[mask.id] ?? MaskElement(accessibilityContainer: self)
            elements[mask.id] = element
            element.accessibilityIdentifier = "answerMask-" + mask.id.uuidString
            element.accessibilityLabel = revealed.contains(mask.id) ? revealedLabel : coveredLabel
            element.accessibilityTraits = .button; element.accessibilityFrameInContainerSpace = path.boundingBoxOfPath
            // Never extract or cache a hidden answer for accessibility.
            if revealed.contains(mask.id) { element.accessibilityValue = sourceText?(mask.id) }
            element.action = { [weak self] in
                guard let self, self.mode == .study, !self.blocksUncalibratedSource, let activate = self.onActivate else { return false }
                activate(mask.id); return true
            }
        }
        accessibilityElements = masks.compactMap { elements[$0.id] }
    }
    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        guard mode != .inactive, bounds.contains(point) else { return false }
        if blocksUncalibratedSource || mode == .create || replacing != nil { return true }
        return hitMask(point) != nil
    }
    private func hitMask(_ point: CGPoint) -> UUID? {
        for mask in masks.reversed() {
            guard let path = paths[mask.id] else { continue }
            if path.contains(point) { return mask.id }
            let frame = convert(path.boundingBoxOfPath, to: window), location = convert(point, to: window)
            if frame.width < 44 || frame.height < 44 {
                let target = frame.insetBy(dx: -max(0, (44 - frame.width) / 2), dy: -max(0, (44 - frame.height) / 2))
                if target.contains(location) { return mask.id }
            }
        }
        return nil
    }
    @objc private func activate(_ gesture: UITapGestureRecognizer) {
        guard gesture.state == .ended, mode == .study, !blocksUncalibratedSource,
              let id = hitMask(gesture.location(in: self)) else { return }
        onActivate?(id)
    }
    @objc private func drag(_ gesture: UIPanGestureRecognizer) {
        guard !blocksUncalibratedSource, mode == .create || replacing != nil, let mapping else { return }
        let point = gesture.location(in: self)
        if gesture.state == .began {
            let delta = gesture.translation(in: self); dragStart = CGPoint(x: point.x - delta.x, y: point.y - delta.y)
        }
        if gesture.state == .cancelled || gesture.state == .failed { dragStart = nil; draft.isHidden = true; return }
        guard let start = dragStart else { return }
        let region = AnswerMaskGeometry.region(from: start, to: point, crop: crop, mapping: mapping)
        draft.path = region.flatMap { path($0) }; draft.isHidden = region == nil
        if gesture.state == .ended {
            let target = replacing; dragStart = nil; draft.isHidden = true
            if let region { onCommit?(region, target) }
        }
    }
}
