import XCTest
@testable import Hashiya

final class StudyEditorGeometryTests: XCTestCase {
    func testTopAndBottomReserveRealSpaceWithoutCoveringDocumentAndKeepItsSize() {
        for size in [CGSize(width: 375, height: 500), CGSize(width: 1024, height: 650)] {
            let bounds = CGRect(origin: CGPoint(x: 10, y: 20), size: size)
            let top = StudyEditorFrames.calculate(in: bounds, toolbarHeight: 104, placement: .top)
            let bottom = StudyEditorFrames.calculate(in: bounds, toolbarHeight: 104, placement: .bottom)
            XCTAssertEqual(top.document.size, bottom.document.size)
            XCTAssertEqual(top.document.height, bounds.height - 104)
            XCTAssertEqual(top.toolbar.minY, bounds.minY); XCTAssertEqual(bottom.toolbar.maxY, bounds.maxY)
            for frames in [top, bottom] {
                XCTAssertEqual(frames.document.height + frames.toolbar.height, bounds.height)
                XCTAssertEqual(frames.document.width, bounds.width)
                XCTAssertTrue(frames.document.intersection(frames.toolbar).isEmpty)
                XCTAssertEqual(frames.document.union(frames.toolbar), bounds)
            }
        }
    }
    func testFocusReservesNoSpaceAndCompactViewportNeverReceivesNegativeSize() {
        let bounds = CGRect(x: 0, y: 0, width: 300, height: 60)
        for position: StudyToolbarPlacement in [.top, .bottom] {
            let hidden = StudyEditorFrames.calculate(in: bounds, toolbarHeight: 0, placement: position)
            XCTAssertEqual(hidden.document, bounds); XCTAssertEqual(hidden.toolbar.height, 0)
            let compact = StudyEditorFrames.calculate(in: bounds, toolbarHeight: 104, placement: position)
            XCTAssertEqual(compact.document.height, 0); XCTAssertEqual(compact.toolbar.height, 60)
        }
    }
}
