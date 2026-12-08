import XCTest

@MainActor
final class SetHeartRateUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testActiveWorkoutSetMarkingTimingAndHistoryPersistence() {
        let app = launch()
        defer { app.terminate() }

        XCTAssertTrue(app.staticTexts["Upper Body"].firstMatch.waitForExistence(timeout: 5))
        let start = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "startTemplate-")).firstMatch
        reveal(start, in: app)
        start.tap()

        let firstMenu = app.buttons["setHeartRateMenu-1"].firstMatch
        let timing = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Timing set")).firstMatch
        let cancel = app.buttons["cancelSetTimer-1"].firstMatch
        choose("Start Timed Set", from: firstMenu, in: app)
        reveal(cancel, in: app)
        XCTAssertTrue(timing.waitForExistence(timeout: 5))
        cancel.tap()
        XCTAssertTrue(cancel.waitForNonExistence(timeout: 5))
        XCTAssertFalse(timing.exists)
        XCTAssertEqual(firstMenu.value as? String, "Marked for heart rate")

        choose("Start Timed Set", from: firstMenu, in: app)
        XCTAssertTrue(cancel.waitForExistence(timeout: 5))
        let completeFirst = app.buttons["completeSet-1"].firstMatch
        reveal(completeFirst, in: app)
        completeFirst.tap()
        XCTAssertTrue(cancel.waitForNonExistence(timeout: 5))

        let secondMenu = app.buttons["setHeartRateMenu-2"].firstMatch
        choose("Mark for Heart Rate", from: secondMenu, in: app)
        XCTAssertEqual(secondMenu.value as? String, "Marked for heart rate")
        let completeSecond = app.buttons["completeSet-2"].firstMatch
        reveal(completeSecond, in: app)
        completeSecond.tap()

        app.buttons["finishWorkoutButton"].tap()
        app.buttons["confirmFinishWorkoutButton"].firstMatch.tap()
        let summary = app.buttons["closeWorkoutSummaryButton"]
        if summary.waitForExistence(timeout: 5) { summary.tap() }

        openHistory("Upper Body", in: app)
        assertSavedSetIndicators(in: app)
        app.terminate()
        app.launchArguments.removeAll { $0 == "--reset-ui-testing" }
        app.launch()
        openHistory("Upper Body", in: app)
        assertSavedSetIndicators(in: app)
    }

    func testWorkoutDetailHeartRateCorrelationRequiresExplicitLoadAndFiltersSets() {
        let app = launch(withHeartRateFixture: true)
        defer { app.terminate() }
        openHistory("Fixture Upper Body", in: app)

        let load = app.buttons["loadWorkoutHeartRateButton"]
        let chart = element("workoutHeartRateChart", in: app)
        reveal(load, in: app)
        XCTAssertFalse(chart.exists)
        XCTAssertFalse(app.alerts.firstMatch.exists)
        XCTAssertFalse(XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch.exists)
        load.tap()
        XCTAssertTrue(chart.waitForExistence(timeout: 5))
        reveal(chart, in: app)

        let filter = app.buttons["workoutHeartRateFilterPicker"]
        let pager = app.scrollViews["workoutHeartRateSetPager"]
        let position = element("workoutHeartRateSetPosition", in: app)
        let estimated = pager.staticTexts.matching(NSPredicate(format: "label ENDSWITH %@", "Est. window")).firstMatch

        XCTAssertTrue(app.staticTexts["Session Heart Rate"].exists)
        reveal(pager, in: app)
        assertSetPosition("Set 1 of 2", on: position)
        XCTAssertFalse(estimated.exists)
        pager.swipeRight()
        assertSetPosition("Set 1 of 2", on: position)
        pager.swipeLeft()
        assertSetPosition("Set 2 of 2", on: position)
        pager.swipeLeft()
        assertSetPosition("Set 2 of 2", on: position)
        pager.swipeRight()
        assertSetPosition("Set 1 of 2", on: position)

        for (title, reading) in [("Avg HR", "127 bpm"), ("Peak HR", "148 bpm"), ("60s Recovery", "-22 bpm")] {
            let metric = pager.descendants(matching: .any).matching(
                NSPredicate(format: "label BEGINSWITH %@ AND label CONTAINS %@", title, reading)
            ).firstMatch
            reveal(metric, in: app)
        }

        choose("All sets", from: filter, in: app, upward: false)
        reveal(pager, in: app)
        assertSetPosition("Set 1 of 4", on: position)
        pager.swipeLeft()
        assertSetPosition("Set 2 of 4", on: position)
        XCTAssertTrue(estimated.waitForExistence(timeout: 5))
        choose("Marked sets", from: filter, in: app, upward: false)
        reveal(pager, in: app)
        assertSetPosition("Set 1 of 2", on: position)
        XCTAssertFalse(estimated.exists)
    }

    func testHealthDashboardSetHeartRateTrendsRequireExplicitLoadAndResetOnRangeChange() {
        let app = launch(withHeartRateFixture: true)
        defer { app.terminate() }

        let health = app.tabBars.buttons["Health"]
        XCTAssertTrue(health.waitForExistence(timeout: 5))
        health.tap()
        let activity = app.segmentedControls["healthSectionPicker"].buttons["Activity"]
        XCTAssertTrue(activity.waitForExistence(timeout: 5))
        activity.tap()

        let load = app.buttons["loadSetHeartRateTrendsButton"]
        let chart = element("healthSetHeartRateTrendChart", in: app)
        reveal(load, in: app)
        XCTAssertTrue(load.label.contains("Load Set Heart Rate"))
        XCTAssertFalse(chart.exists)
        load.tap()
        let exercise = app.buttons["healthSetHeartRateExercisePicker"]
        reveal(exercise, in: app)
        reveal(chart, in: app)

        let filter = app.segmentedControls["healthSetHeartRateFilterPicker"]
        let marked = filter.buttons["Marked sets"]
        let all = filter.buttons["All sets"]
        reveal(all, in: app, upward: false)
        XCTAssertTrue(marked.isSelected)
        all.tap()
        XCTAssertTrue(all.isSelected)
        XCTAssertTrue(chart.waitForExistence(timeout: 5))
        marked.tap()
        XCTAssertTrue(marked.isSelected)
        XCTAssertTrue(chart.waitForExistence(timeout: 5))

        choose("Month", from: app.buttons["healthDateRangePicker"], in: app, upward: false)
        XCTAssertTrue(chart.waitForNonExistence(timeout: 5))
        XCTAssertFalse(exercise.exists)
        reveal(load, in: app)
        XCTAssertTrue(load.label.contains("Load Set Heart Rate"))
    }

    func testWorkoutDetailLoadAppleHealthButtonHasBalancedInlineIconAndAccessibilityLayout() throws {
        let standardApp = launch(withHeartRateFixture: true, contentSize: "UICTContentSizeCategoryL")
        do {
            defer { standardApp.terminate() }
            openHistory("Fixture Upper Body", in: standardApp)

            let load = standardApp.buttons["loadWorkoutHeartRateButton"]
            reveal(load, in: standardApp)
            XCTAssertEqual(load.label, "Load Apple Health")

            let insets = try XCTUnwrap(
                prominentButtonForegroundInsets(in: load.screenshot().image),
                "Expected visible foreground icon and label inside the Load Apple Health button"
            )
            XCTAssertLessThanOrEqual(
                abs(insets.leading - insets.trailing),
                6,
                "Expected balanced leading (\(insets.leading)pt) and trailing (\(insets.trailing)pt) insets inside Load Apple Health button"
            )
            XCTAssertLessThan(
                insets.leading,
                insets.pillWidth * 0.20,
                "Expected visible leading icon without list-row gutter (leading=\(insets.leading)pt, width=\(insets.pillWidth)pt)"
            )
        }

        let largeApp = launch(withHeartRateFixture: true, contentSize: "UICTContentSizeCategoryAccessibilityXXXL")
        defer { largeApp.terminate() }
        openHistory("Fixture Upper Body", in: largeApp)

        let load = largeApp.buttons["loadWorkoutHeartRateButton"]
        reveal(load, in: largeApp)
        XCTAssertEqual(load.label, "Load Apple Health")
        XCTAssertGreaterThanOrEqual(load.frame.minX, largeApp.frame.minX)
        XCTAssertLessThanOrEqual(load.frame.maxX, largeApp.frame.maxX)

        load.tap()
        XCTAssertTrue(element("workoutHeartRateChart", in: largeApp).waitForExistence(timeout: 5))
    }

    private func launch(withHeartRateFixture: Bool = false, contentSize: String? = nil) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing", "--reset-ui-testing", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        if withHeartRateFixture {
            app.launchArguments += ["--health-dashboard-ui-fixture", "--set-heart-rate-ui-fixture"]
        }
        if let contentSize {
            app.launchArguments += ["-UIPreferredContentSizeCategoryName", contentSize]
        }
        app.launch()
        return app
    }

    private func openHistory(_ workout: String, in app: XCUIApplication) {
        let history = app.tabBars.buttons["History"]
        XCTAssertTrue(history.waitForExistence(timeout: 10))
        history.tap()
        let row = app.buttons["historyWorkout-\(workout)"].firstMatch
        reveal(row, in: app)
        row.tap()
        XCTAssertTrue(app.navigationBars[workout].waitForExistence(timeout: 5))
    }

    private func assertSavedSetIndicators(in app: XCUIApplication) {
        let timed = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Timed ")).firstMatch
        reveal(timed, in: app)
        let marked = app.descendants(matching: .any).matching(
            NSPredicate(format: "label == %@", "Marked for heart rate")
        )
        XCTAssertTrue(marked.element(boundBy: 1).waitForExistence(timeout: 5))
        XCTAssertFalse(element("workoutHeartRateChart", in: app).exists)
    }

    private func choose(_ option: String, from menu: XCUIElement, in app: XCUIApplication, upward: Bool = true) {
        reveal(menu, in: app, upward: upward)
        menu.tap()
        let choice = app.buttons[option].firstMatch
        XCTAssertTrue(choice.waitForExistence(timeout: 5))
        choice.tap()
    }

    private func element(_ identifier: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)[identifier].firstMatch
    }

    private func assertSetPosition(_ value: String, on position: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        let matches = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", value), object: position)
        XCTAssertEqual(XCTWaiter.wait(for: [matches], timeout: 5), .completed, file: file, line: line)
    }

    private func prominentButtonForegroundInsets(in image: UIImage) -> (leading: CGFloat, trailing: CGFloat, pillWidth: CGFloat)? {
        guard let cgImage = image.cgImage else { return nil }
        let width = cgImage.width
        let height = cgImage.height
        let scale = max(image.scale, 1)
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let rendered = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let baseAddress = buffer.baseAddress,
                  let context = CGContext(
                      data: baseAddress,
                      width: width,
                      height: height,
                      bitsPerComponent: 8,
                      bytesPerRow: width * 4,
                      space: CGColorSpaceCreateDeviceRGB(),
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                  ) else { return false }
            context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard rendered else { return nil }

        var minX = width, maxX = -1, minY = height, maxY = -1
        for y in 0..<height {
            for x in 0..<width {
                let offset = (y * width + x) * 4
                let r = pixels[offset], g = pixels[offset + 1], b = pixels[offset + 2]
                if b > 180 && r < 90 && g > 90 {
                    if x < minX { minX = x }
                    if x > maxX { maxX = x }
                    if y < minY { minY = y }
                    if y > maxY { maxY = y }
                }
            }
        }
        guard maxX > minX, maxY > minY else { return nil }

        let pillWidth = maxX - minX
        let pillHeight = maxY - minY
        let edgeInset = Int(4 * scale)
        guard pillWidth > edgeInset * 2 else { return nil }

        let bandStartY = minY + Int(Double(pillHeight) * 0.35)
        let bandEndY = minY + Int(Double(pillHeight) * 0.65)
        var firstWhiteX = pillWidth
        var lastWhiteX = -1
        for y in bandStartY..<bandEndY {
            for x in (minX + edgeInset)..<(maxX - edgeInset) {
                let offset = (y * width + x) * 4
                let r = pixels[offset], g = pixels[offset + 1], b = pixels[offset + 2]
                if r > 180 && g > 180 && b > 180 {
                    let relativeX = x - minX
                    if relativeX < firstWhiteX { firstWhiteX = relativeX }
                    if relativeX > lastWhiteX { lastWhiteX = relativeX }
                }
            }
        }
        guard lastWhiteX >= firstWhiteX else { return nil }

        return (
            leading: CGFloat(firstWhiteX) / scale,
            trailing: CGFloat(pillWidth - lastWhiteX) / scale,
            pillWidth: CGFloat(pillWidth) / scale
        )
    }

    private func reveal(_ control: XCUIElement, in app: XCUIApplication, upward: Bool = true) {
        for _ in 0..<10 {
            if control.exists && control.isHittable { return }
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.12, dy: upward ? 0.74 : 0.34))
            let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.12, dy: upward ? 0.34 : 0.74))
            start.press(forDuration: 0.05, thenDragTo: end)
        }
        XCTAssertTrue(control.exists && control.isHittable, "Could not reveal \(control)")
    }
}
