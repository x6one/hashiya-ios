import UIKit

struct InkContactSample {
    var location: CGPoint
    var time: TimeInterval
    var force: CGFloat
    var azimuth: CGFloat
    var altitude: CGFloat
}

/// A pan may begin after UIKit has rebased its translation. Keep the real
/// contact in the attached canvas's coordinates, rather than deriving it from
/// the recognition threshold. This also keeps short endpoint drags unambiguous.
final class InkPanGestureRecognizer: UIPanGestureRecognizer {
    private(set) var firstContact: CGPoint?
    var capturesContacts = false
    private(set) var contacts: [InkContactSample] = []
    private(set) var contactDate: Date?
    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        if firstContact == nil, let touch = touches.first, let view {
            firstContact = touch.location(in: view)
        }
        capture(touches, event: event)
        super.touchesBegan(touches, with: event)
    }
    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        capture(touches, event: event)
        super.touchesMoved(touches, with: event)
    }
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        capture(touches, event: event)
        super.touchesEnded(touches, with: event)
    }
    private func capture(_ touches: Set<UITouch>, event: UIEvent) {
        guard capturesContacts, let touch = touches.first, let view else { return }
        if contactDate == nil { contactDate = Date() }
        for contact in event.coalescedTouches(for: touch) ?? [touch] {
            let pencil = contact.type == .pencil
            let force = pencil && contact.maximumPossibleForce > 0 ? min(1, max(0, contact.force / contact.maximumPossibleForce)) : 1
            let sample = InkContactSample(location: contact.location(in: view), time: contact.timestamp, force: force,
                azimuth: pencil ? contact.azimuthAngle(in: view) : 0, altitude: pencil ? contact.altitudeAngle : .pi / 2)
            guard sample.location.x.isFinite, sample.location.y.isFinite, sample.time.isFinite,
                  sample.force.isFinite, sample.azimuth.isFinite, sample.altitude.isFinite else { continue }
            if let previous = contacts.last {
                if sample.time < previous.time { continue }
                if sample.time == previous.time, sample.location == previous.location,
                   sample.force == previous.force, sample.azimuth == previous.azimuth, sample.altitude == previous.altitude { continue }
            }
            contacts.append(sample)
        }
    }
    override func reset() {
        super.reset()
        firstContact = nil; contacts = []; contactDate = nil
    }
}
