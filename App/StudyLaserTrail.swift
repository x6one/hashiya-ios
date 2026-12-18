import Foundation

struct StudyLaserTrail {
    struct Sample { var point: CGPoint; var time: TimeInterval }
    static let lifetime: TimeInterval = 0.6
    private(set) var samples: [Sample] = []
    mutating func append(_ point: CGPoint, at time: TimeInterval) {
        guard point.x.isFinite, point.y.isFinite, time.isFinite,
              samples.last.map({ time >= $0.time }) ?? true else { return }
        samples.removeAll { time - $0.time >= Self.lifetime }
        samples.append(Sample(point: point, time: time))
        if samples.count > 128 { samples.removeFirst(samples.count - 128) }
    }
    func visible(at time: TimeInterval) -> [CGPoint] {
        guard time.isFinite else { return [] }
        return samples.filter { time >= $0.time && time - $0.time < Self.lifetime }.map(\.point)
    }
    mutating func clear() { samples.removeAll(keepingCapacity: true) }
}
