import UIKit

/// Observes an opt-in handwriting contact without owning or canceling PencilKit
/// input. A stationary contact offers a shape after 0.6 seconds.
final class ShapePauseGestureRecognizer: UIGestureRecognizer {
    var paused: (([CGPoint]) -> Void)?
    var moved: (() -> Void)?
    var canceled: (() -> Void)?
    private var points: [CGPoint] = []
    private var pending: DispatchWorkItem?
    private var generation = 0
    private var contact: UITouch?

    override func canPrevent(_ preventedGestureRecognizer: UIGestureRecognizer) -> Bool { false }
    override func canBePrevented(by preventingGestureRecognizer: UIGestureRecognizer) -> Bool { false }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        guard contact == nil, touches.count == 1, let touch = touches.first, let view else { cancelObservation(); return }
        contact = touch; points = [touch.location(in: view)]
        state = .began
        schedulePause()
    }
    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let contact, touches.contains(contact), let view else { return }
        let point = contact.location(in: view)
        if let last = points.last, hypot(point.x - last.x, point.y - last.y) < 1 { return }
        moved?()
        points.append(point)
        if points.count > 1024 { points = points.enumerated().compactMap { $0.offset.isMultiple(of: 2) ? $0.element : nil } }
        state = .changed
        schedulePause()
    }
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        pending?.cancel(); pending = nil
        if let contact, touches.contains(contact) { state = .ended }
    }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) { cancelObservation() }
    override func reset() {
        pending?.cancel(); pending = nil; generation += 1
        points = []; contact = nil
        super.reset()
    }
    private func schedulePause() {
        pending?.cancel(); generation += 1
        let expected = generation
        let item = DispatchWorkItem { [weak self] in
            guard let self, self.generation == expected, self.state == .began || self.state == .changed else { return }
            self.paused?(self.points)
        }
        pending = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: item)
    }
    private func cancelObservation() {
        pending?.cancel(); pending = nil; generation += 1
        canceled?()
        state = state == .began || state == .changed ? .cancelled : .failed
    }
}
