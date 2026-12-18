import SwiftUI
import UIKit

/// A transient presentation surface. It deliberately has no drawing, document,
/// UndoManager, file-store or recording reference. Exiting restores the exact
/// underlying canvas/tool; these contacts never reach PencilKit.
struct StudyLaserPointer: UIViewRepresentable {
    var enabled: Bool
    @Environment(\.accessibilityReduceMotion) private var reducedMotion
    func makeUIView(context: Context) -> StudyLaserView { StudyLaserView() }
    func updateUIView(_ view: StudyLaserView, context: Context) {
        view.reducedMotion = reducedMotion
        view.isHidden = !enabled; view.isUserInteractionEnabled = enabled
        view.isAccessibilityElement = enabled; view.accessibilityElementsHidden = !enabled
        if !enabled { view.clear() }
    }
    static func dismantleUIView(_ view: StudyLaserView, coordinator: ()) { view.clear() }
}
final class StudyLaserView: UIView {
    private var trail = StudyLaserTrail()
    private let beam = CAShapeLayer()
    private let dot = CAShapeLayer()
    private var previousSize = CGSize.zero
    var reducedMotion = false
    init() {
        super.init(frame: .zero)
        isOpaque = false; backgroundColor = .clear; isMultipleTouchEnabled = false; clipsToBounds = true
        isAccessibilityElement = true; accessibilityLabel = TayyaLocalized("مؤشر ليزر مؤقت")
        accessibilityIdentifier = "studyLaserSurface"; accessibilityTraits = .allowsDirectInteraction
        beam.strokeColor = UIColor.systemRed.cgColor; beam.fillColor = UIColor.clear.cgColor
        beam.lineWidth = 3; beam.lineCap = .round; beam.lineJoin = .round
        beam.shadowColor = UIColor.systemRed.cgColor; beam.shadowRadius = 4; beam.shadowOpacity = 0.65; beam.shadowOffset = .zero
        dot.fillColor = UIColor.systemRed.cgColor; dot.strokeColor = UIColor.white.cgColor; dot.lineWidth = 1
        layer.addSublayer(beam); layer.addSublayer(dot)
        clear()
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override func layoutSubviews() {
        super.layoutSubviews()
        if previousSize != bounds.size { clear(); previousSize = bounds.size }
    }
    override func didMoveToWindow() { super.didMoveToWindow(); if window == nil { clear() } }
    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) { clear(); append(touches, event: event) }
    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) { append(touches, event: event) }
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        append(touches, event: event)
        if reducedMotion { clear() }
    }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) { clear() }
    private func append(_ touches: Set<UITouch>, event: UIEvent?) {
        guard let touch = touches.first else { return }
        for sample in event?.coalescedTouches(for: touch) ?? [touch] {
            trail.append(sample.location(in: self), at: sample.timestamp)
        }
        let points = trail.visible(at: touch.timestamp)
        guard let current = points.last else { return }
        let path = UIBezierPath()
        if !reducedMotion, let start = points.first {
            path.move(to: start); for point in points.dropFirst() { path.addLine(to: point) }
        }
        CATransaction.begin(); CATransaction.setDisableActions(true)
        beam.path = path.cgPath; dot.path = UIBezierPath(ovalIn: CGRect(x: current.x - 5, y: current.y - 5, width: 10, height: 10)).cgPath
        for item in [beam, dot] {
            item.removeAllAnimations(); item.opacity = reducedMotion ? 1 : 0
            if !reducedMotion {
                let fade = CABasicAnimation(keyPath: "opacity"); fade.fromValue = 1; fade.toValue = 0
                fade.duration = StudyLaserTrail.lifetime; item.add(fade, forKey: "transient-fade")
            }
        }
        CATransaction.commit()
    }
    func clear() {
        trail.clear()
        CATransaction.begin(); CATransaction.setDisableActions(true)
        for item in [beam, dot] { item.removeAllAnimations(); item.path = nil; item.opacity = 0 }
        CATransaction.commit()
    }
}
