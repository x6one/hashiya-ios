import XCTest
@testable import Hashiya

final class StudyLaserTrailTests: XCTestCase {
    func testTrailExpiresCompletelyAndDoesNotResurrectWhenClockMovesBackwards() {
        var trail = StudyLaserTrail()
        trail.append(CGPoint(x: 10, y: 20), at: 1)
        trail.append(CGPoint(x: 30, y: 40), at: 1.2)
        XCTAssertEqual(trail.visible(at: 1.3), [CGPoint(x: 10, y: 20), CGPoint(x: 30, y: 40)])
        XCTAssertEqual(trail.visible(at: 1.7), [CGPoint(x: 30, y: 40)])
        XCTAssertTrue(trail.visible(at: 1.9).isEmpty)
        XCTAssertTrue(trail.visible(at: 0.5).isEmpty)
    }
    func testInvalidAndOutOfOrderContactsAreRejectedAndTrailIsBounded() {
        var trail = StudyLaserTrail()
        trail.append(CGPoint(x: 10, y: 20), at: 2)
        trail.append(CGPoint(x: 99, y: 99), at: 1)
        trail.append(CGPoint(x: CGFloat.nan, y: 0), at: 3)
        trail.append(CGPoint(x: 0, y: 0), at: .infinity)
        XCTAssertEqual(trail.samples.count, 1)
        for index in 0..<500 { trail.append(CGPoint(x: index, y: index), at: 2 + Double(index) / 1000) }
        XCTAssertLessThanOrEqual(trail.samples.count, 128)
        XCTAssertEqual(trail.samples.last?.point, CGPoint(x: 499, y: 499))
    }
    func testNewGestureAndToolExitClearEveryTransientPoint() {
        var trail = StudyLaserTrail()
        trail.append(CGPoint(x: 10, y: 20), at: 2)
        XCTAssertFalse(trail.visible(at: 2.1).isEmpty)
        trail.clear()
        XCTAssertTrue(trail.samples.isEmpty)
        XCTAssertTrue(trail.visible(at: 2.1).isEmpty)
    }
}
