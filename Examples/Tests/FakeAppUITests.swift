import XCTest
import UIKit

final class FakeAppUITests: XCTestCase {
    @MainActor func testIPadWindowsUseDistinctSceneContextsAndBannerHosts() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "Multiple app windows require iPad")
        let app = XCUIApplication()
        app.launch()
        let newWindow = app.buttons["demo.newWindow"].firstMatch
        XCTAssertTrue(newWindow.waitForExistence(timeout: 10))
        let firstContext = app.staticTexts["demo.sceneID"].firstMatch
        XCTAssertTrue(firstContext.waitForExistence(timeout: 10))
        let readyContext = NSPredicate { _, _ in UUID(uuidString: firstContext.label) != nil }
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: readyContext, object: firstContext)], timeout: 10), .completed)
        let originalID = firstContext.label
        newWindow.tap()

        // iPad windowing may hide the first window. This sample diagnostics label is
        // populated only by actual UIWindowScene attachment plus a loaded footer event.
        let diagnostics = app.staticTexts.matching(identifier: "demo.sceneContexts")
        let twoScenes = NSPredicate { _, _ in
            diagnostics.allElementsBoundByIndex.contains { Self.contextRows($0.label).count >= 2 }
        }
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: twoScenes, object: nil)], timeout: 20), .completed)
        let snapshot = diagnostics.allElementsBoundByIndex.map(\.label).first { Self.contextRows($0).count >= 2 } ?? ""
        let rows = Self.contextRows(snapshot)
        XCTAssertGreaterThanOrEqual(rows.count, 2)
        XCTAssertTrue(rows.contains { $0[0] == originalID })
        XCTAssertEqual(Set(rows.map { $0[0] }).count, rows.count, "Each real window owns a distinct SceneAds")
        XCTAssertEqual(Set(rows.map { $0[1] }).count, rows.count, "Contexts must bind to distinct actual UIWindowScene sessions")
        XCTAssertEqual(Set(rows.map { $0[2] }).count, rows.count, "Footers must use independent banner hosts")
        let visibleIDs = app.windows.descendants(matching: .staticText).matching(identifier: "demo.sceneID").allElementsBoundByIndex.map(\.label)
        for id in visibleIDs { XCTAssertTrue(rows.contains { $0[0] == id }) }
        let evidence = XCTAttachment(string: "Visible window contexts: \(visibleIDs)\nActual scene/context/footer records:\n\(snapshot)")
        evidence.lifetime = .keepAlways
        add(evidence)
    }

    private static func contextRows(_ value: String) -> [[String]] {
        value.split(separator: "\n").compactMap { line in
            let columns = line.split(separator: "|").map(String.init)
            guard columns.count == 3, UUID(uuidString: columns[0]) != nil,
                  !columns[1].isEmpty, UUID(uuidString: columns[2]) != nil else { return nil }
            return columns
        }
    }

    @MainActor func testPreparedInterstitialResumesGameAfterDismissal() {
        let app = XCUIApplication(); app.launch()
        let banner = app.otherElements["iad.fake.banner"].firstMatch
        XCTAssertTrue(banner.waitForExistence(timeout: 10))
        app.buttons["demo.prepare"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Ad prepared"].firstMatch.waitForExistence(timeout: 10))
        app.buttons["demo.next"].firstMatch.tap()
        let close = app.buttons["iad.fake.close"]
        XCTAssertTrue(close.waitForExistence(timeout: 10))
        close.tap()
        XCTAssertTrue(app.staticTexts["Level 2"].firstMatch.waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Activity running"].firstMatch.exists)
        let articleTab = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Article")).firstMatch
        XCTAssertTrue(articleTab.waitForExistence(timeout: 5))
        articleTab.tap()
        XCTAssertTrue(app.staticTexts["An article with a sponsor"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(banner.exists)
    }
}
