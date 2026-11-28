// SPDX-License-Identifier: AGPL-3.0-only
import XCTest

/// Run with a private isolated resource store that has a completed original
/// conversion in staging and no committed primary receipt.
final class OfflineWorldRecovery: XCTestCase {
    func testOfflineRecoveryAndColdReopen() throws {
        checkRecovery(recoverFirst: true)
    }

    func testColdReopenAfterPublishedRecovery() throws {
        checkRecovery(recoverFirst: false)
    }

    private func checkRecovery(recoverFirst: Bool) {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .landscapeLeft
        let app = XCUIApplication(bundleIdentifier: "com.zema.zgtasa")
        app.launchArguments = ["--isolated-original-disc-test", "--original-disc-test-slot=386"]
        defer { app.terminate() }

        func openGameFiles() {
            app.launch()
            let game = app.buttons["mainMenu.game"]
            XCTAssertTrue(game.waitForExistence(timeout: 45))
            game.tap()
            let files = app.buttons["GAME FILES"]
            XCTAssertTrue(files.waitForExistence(timeout: 15))
            files.tap()
        }

        func openWorld(buttonTitle: String, name: String) {
            let play = app.buttons["gamefiles.playOriginalDisc"]
            XCTAssertTrue(play.waitForExistence(timeout: 20))
            XCTAssertEqual(play.label, buttonTitle)
            play.tap()
            let world = app.descendants(matching: .any)["gameplay.world"]
            let ready = NSPredicate(format: "value BEGINSWITH %@ AND value CONTAINS %@ AND value CONTAINS %@ AND value CONTAINS %@",
                                    "grounded ", "gpu=true", "actor=true", "transportReady=false")
            let visible = XCTNSPredicateExpectation(predicate: ready, object: world)
            XCTAssertEqual(XCTWaiter.wait(for: [visible], timeout: 780), .completed, app.debugDescription)
            let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            shot.name = name
            shot.lifetime = .keepAlways
            add(shot)
        }

        openGameFiles()
        if recoverFirst {
            openWorld(buttonTitle: "RESUME INSTALLATION", name: "recovered-offline-world")
            app.terminate()
            openGameFiles()
        }
        openWorld(buttonTitle: "PLAY OFFLINE", name: "cold-reopened-offline-world")
    }
}
