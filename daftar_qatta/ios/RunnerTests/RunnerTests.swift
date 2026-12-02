import Flutter
import UIKit
import XCTest
@testable import Runner

class RunnerTests: XCTestCase {
  @MainActor
  func testStatementSharePresentsAndReleasesAfterCancellation() throws {
    let app = try XCTUnwrap(UIApplication.shared.delegate as? AppDelegate)
    let root = try XCTUnwrap(app.window?.rootViewController)
    XCTAssertNotNil(Bundle.main.object(forInfoDictionaryKey: "NSPhotoLibraryAddUsageDescription"))
    let renderer = UIGraphicsImageRenderer(size: CGSize(width: 20, height: 20))
    let png = renderer.pngData { context in
      UIColor.white.setFill()
      context.fill(CGRect(x: 0, y: 0, width: 20, height: 20))
    }
    let call = FlutterMethodCall(methodName: "shareImages", arguments: [
      "title": "كشف تجريبي",
      "images": [FlutterStandardTypedData(bytes: png)]
    ])
    let finished = expectation(description: "Share cancellation returns to Flutter")
    app.handle(call) { value in
      XCTAssertEqual(value as? Bool, false)
      finished.fulfill()
    }
    let presented = expectation(for: NSPredicate(format: "presentedViewController != nil"), evaluatedWith: root)
    wait(for: [presented], timeout: 12)
    let sheet = try XCTUnwrap(root.presentedViewController as? UIActivityViewController)
    app.handle(call) { value in
      XCTAssertEqual((value as? FlutterError)?.code, "busy")
    }
    let completion = sheet.completionWithItemsHandler
    sheet.completionWithItemsHandler = nil
    sheet.dismiss(animated: false) {
      completion?(nil, false, nil, nil)
    }
    wait(for: [finished], timeout: 5)
  }

  @MainActor
  func testStatementShareRejectsEmptyImages() throws {
    let app = try XCTUnwrap(UIApplication.shared.delegate as? AppDelegate)
    let call = FlutterMethodCall(methodName: "shareImages", arguments: [
      "title": "كشف تجريبي",
      "images": [FlutterStandardTypedData]()
    ])
    var result: String?
    app.handle(call) { value in result = (value as? FlutterError)?.code }
    XCTAssertEqual(result, "invalid_images")
  }
}
