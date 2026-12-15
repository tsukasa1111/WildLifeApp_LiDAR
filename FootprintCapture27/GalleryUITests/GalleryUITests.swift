import XCTest
import UIKit

final class GalleryUITests: XCTestCase {
    // CI installs a single deer capture in the simulator's Documents folder.
    func testFilterRecoveryAndDetail() {
        let app = XCUIApplication()
        continueAfterFailure = false
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        addTeardownBlock {
            let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            attachment.name = "gallery-test-screen"
            attachment.lifetime = .keepAlways
            self.add(attachment)
        }
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let allowLocation = springboard.buttons["Allow While Using App"]
        if allowLocation.waitForExistence(timeout: 3) { allowLocation.tap() }
        let card = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND identifier ENDSWITH %@", "gallery.record.", "-ci-fixture")).firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        attachScreen("gallery")
        app.buttons["撮影画面の見本"].tap()
        XCTAssertTrue(app.navigationBars["撮影画面の見本"].waitForExistence(timeout: 5))
        app.buttons["撮影中"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["preview.progress"].exists)
        attachScreen("preview")
        let sampleShot = app.buttons["写真を1枚撮影"]
        for _ in 0..<3 { sampleShot.tap() }
        XCTAssertTrue(app.staticTexts["50枚の撮影が完了しました"].exists)
        app.buttons["閉じる"].tap()
        let options = app.buttons["gallery.options"]
        XCTAssertTrue(options.exists)
        options.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        app.buttons["動物の種類"].firstMatch.tap()
        app.buttons["イノシシ"].firstMatch.tap()

        let reset = app.buttons["絞り込みを解除"]
        XCTAssertTrue(reset.waitForExistence(timeout: 5))
        XCTAssertFalse(card.exists)
        reset.tap()
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.tap()
        search.typeText("99999999")
        XCTAssertTrue(reset.waitForExistence(timeout: 5))
        XCTAssertFalse(card.exists)
        reset.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5))
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        card.tap()
        XCTAssertTrue(app.navigationBars["キャプチャ詳細"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["足跡画像を確認"].waitForExistence(timeout: 5))
        attachScreen("detail")
        let pointCloud = app.buttons["点群データを表示"]
        XCTAssertTrue(pointCloud.waitForExistence(timeout: 5))
        if !pointCloud.isHittable { app.swipeUp() }
        pointCloud.tap()
        XCTAssertTrue(app.staticTexts["400,000点"].waitForExistence(timeout: 60))
        XCTAssertTrue(app.staticTexts["全点を表示中"].exists)
        verifyRenderedCloud()
        app.buttons["軽量"].tap()
        let sampled = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "点を抽出して表示")).firstMatch
        XCTAssertTrue(sampled.waitForExistence(timeout: 5))
        verifyRenderedCloud("cloud-light")
        app.buttons["詳細"].tap()
        XCTAssertTrue(app.staticTexts["全点を表示中"].waitForExistence(timeout: 5))
        XCTAssertFalse(sampled.exists)
        verifyRenderedCloud("cloud-restored")
        XCTAssertTrue(app.staticTexts["400,000点"].exists)
        app.descendants(matching: .any)["cloud.source"].firstMatch.tap()
        let features = app.buttons["写真の特徴点"].firstMatch
        XCTAssertTrue(features.waitForExistence(timeout: 5))
        attachScreen("cloud-choices")
        features.tap()
        XCTAssertTrue(app.staticTexts["6,400点"].waitForExistence(timeout: 15))
        app.navigationBars["点群データ"].buttons["閉じる"].tap()
        XCTAssertTrue(app.navigationBars["キャプチャ詳細"].waitForExistence(timeout: 5))
        if !app.buttons["足跡画像を確認"].isHittable { app.swipeDown() }
        verifyFootprintMarkup(in: app)
        app.buttons["編集"].tap()
        XCTAssertTrue(app.navigationBars["記録の編集"].waitForExistence(timeout: 5))
        let withoutTrack = app.buttons["足跡なし"]
        let animal = app.descendants(matching: .any)["editor.animal"].firstMatch
        XCTAssertTrue(animal.exists)
        withoutTrack.tap()
        XCTAssertFalse(animal.exists)
        app.buttons["キャンセル"].tap()
        app.buttons["編集"].tap()
        XCTAssertTrue(animal.waitForExistence(timeout: 5))
        attachScreen("editor")
        withoutTrack.tap()
        app.buttons["保存"].tap()
        XCTAssertTrue(app.navigationBars["キャプチャ詳細"].waitForExistence(timeout: 5))
        app.navigationBars["キャプチャ詳細"].buttons["閉じる"].tap()
        let updated = NSPredicate(format: "label CONTAINS %@", "足跡なし")
        let changedCard = app.buttons.matching(updated).firstMatch
        XCTAssertTrue(changedCard.waitForExistence(timeout: 5))
        attachScreen("gallery-edited")
        app.terminate()
        app.launch()
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        XCTAssertTrue(card.label.contains("足跡なし"))
    }
    func testRecordingFormSwitchesBetweenTrackAndSurveySite() {
        let app = XCUIApplication()
        app.launchArguments = ["-testMetadataForm"]
        app.launch()
        XCTAssertTrue(app.navigationBars["痕跡の記録"].waitForExistence(timeout: 8))
        app.buttons["足跡なし"].tap()
        XCTAssertTrue(app.navigationBars["調査地点の記録"].exists)
        attachScreen("record-form")
        app.buttons["足跡あり"].tap()
        XCTAssertTrue(app.navigationBars["痕跡の記録"].exists)
    }

    private func verifyFootprintMarkup(in app: XCUIApplication) {
        XCTAssertTrue(app.buttons["足跡画像を確認"].waitForExistence(timeout: 5))
        app.buttons["足跡画像を確認"].tap()
        app.buttons["画像を選択"].tap()
        app.buttons["写真 1"].tap()
        app.buttons["足跡を編集"].tap()
        let canvas = app.descendants(matching: .any)["annotation.canvas"].firstMatch
        XCTAssertTrue(canvas.waitForExistence(timeout: 5))
        app.buttons["大"].tap()
        for x in [0.25, 0.75] {
            canvas.coordinate(withNormalizedOffset: CGVector(dx: x, dy: 0.5)).tap()
        }
        XCTAssertTrue(app.staticTexts["2 / 10"].exists)
        app.buttons["すべての印を消す"].tap()
        XCTAssertTrue(app.buttons["すべて消す"].exists)
        attachScreen("clear-confirm")
        app.buttons["残す"].tap()
        XCTAssertTrue(app.staticTexts["2 / 10"].exists)
        attachScreen("markup")
        app.buttons["保存"].tap()
        XCTAssertTrue(canvas.waitForNonExistence(timeout: 10))
        XCTAssertTrue(app.descendants(matching: .any)["photo.marked"].firstMatch.waitForExistence(timeout: 5))
        app.buttons["画像を選択"].tap()
        XCTAssertTrue(app.buttons["写真 1"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons["写真 1"].value as? String, "印つき")
        attachScreen("photo-picker")
        app.buttons["写真 2"].tap()
        XCTAssertTrue(app.staticTexts["元の写真"].waitForExistence(timeout: 5))
        app.buttons["画像を選択"].tap()
        app.buttons["写真 1"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["photo.marked"].firstMatch.waitForExistence(timeout: 5))
        app.buttons["元の写真"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["photo.original"].firstMatch.waitForExistence(timeout: 5))
        app.buttons["印つき"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["photo.marked"].firstMatch.waitForExistence(timeout: 5))
        attachScreen("marked-photo")
        app.buttons["次の写真"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["photo.original"].firstMatch.waitForExistence(timeout: 5))
        app.buttons["前の写真"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["photo.marked"].firstMatch.waitForExistence(timeout: 5))
        app.buttons["足跡を編集"].tap()
        XCTAssertTrue(app.staticTexts["2 / 10"].waitForExistence(timeout: 5))
        app.buttons["キャンセル"].tap()
        app.navigationBars["足跡画像確認"].buttons["閉じる"].tap()
        XCTAssertTrue(app.navigationBars["キャプチャ詳細"].waitForExistence(timeout: 5))
    }

    // The count appears before SceneKit has submitted its first frame. Wait
    // for the fixture's cyan surface, not just the surrounding SwiftUI controls.
    private func verifyRenderedCloud(_ name: String = "cloud") {
        let deadline = ProcessInfo.processInfo.systemUptime + 30
        repeat {
            let shot = XCUIScreen.main.screenshot()
            if let image = shot.image.cgImage, hasCloudPixels(image) {
                let attachment = XCTAttachment(screenshot: shot)
                attachment.name = name
                attachment.lifetime = .keepAlways
                add(attachment)
                return
            }
            Thread.sleep(forTimeInterval: 0.3)
        } while ProcessInfo.processInfo.systemUptime < deadline
        attachScreen(name + "-blank")
        XCTFail("40万点の件数表示後も、点群の色が描画領域に現れませんでした。")
    }

    private func hasCloudPixels(_ image: CGImage) -> Bool {
        let width = image.width, height = image.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        pixels.withUnsafeMutableBytes { bytes in
            let context = CGContext(data: bytes.baseAddress, width: width, height: height,
                                    bitsPerComponent: 8, bytesPerRow: width * 4,
                                    space: CGColorSpaceCreateDeviceRGB(),
                                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue)!
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
        var count = 0
        for y in stride(from: height * 44 / 100, to: height * 80 / 100, by: 3) {
            for x in stride(from: width / 9, to: width * 8 / 9, by: 3) {
                let offset = (y * width + x) * 4
                let red = Int(pixels[offset])
                let green = Int(pixels[offset + 1])
                let blue = Int(pixels[offset + 2])
                if blue > 100 && green > 55 && blue > red + 25 { count += 1 }
            }
        }
        return count > 250
    }

    private func attachScreen(_ name: String) {
        let image = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        image.name = name
        image.lifetime = .keepAlways
        add(image)
    }
}
