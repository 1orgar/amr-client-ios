import XCTest

@MainActor
final class AMRClientUITests: XCTestCase {
    private struct ShotSpec {
        let filename: String
        let args: [String]
        let waitSeconds: TimeInterval
    }

    func testCapturePortraitIPhoneScreenshots() throws {
        XCUIDevice.shared.orientation = .portrait

        let env = ProcessInfo.processInfo.environment
        let defaults = UserDefaults.standard
        guard let outputDir = env["AMR_SCREENSHOT_DIR"] ?? defaults.string(forKey: "AMR_SCREENSHOT_DIR"),
              !outputDir.isEmpty else {
            return
        }

        let lang = env["AMR_SCREENSHOT_LANG"] ?? defaults.string(forKey: "AMR_SCREENSHOT_LANG") ?? "en"
        let locale = env["AMR_SCREENSHOT_LOCALE"] ?? defaults.string(forKey: "AMR_SCREENSHOT_LOCALE") ?? "en_US"

        let specs: [ShotSpec] = [
            ShotSpec(filename: "01_NowPlaying.png", args: ["--demo", "--portrait", "--tab-now-playing"], waitSeconds: 3.8),
            ShotSpec(filename: "02_SignalPath.png", args: ["--demo", "--portrait", "--tab-home", "--open-signal"], waitSeconds: 3.8),
            ShotSpec(filename: "03_Home.png", args: ["--demo", "--portrait", "--tab-home"], waitSeconds: 3.8),
            ShotSpec(filename: "04_AICurator.png", args: ["--demo", "--portrait", "--tab-search", "--search-scope-bridge"], waitSeconds: 3.8),
            ShotSpec(filename: "05_AlbumDetail.png", args: ["--demo", "--portrait", "--tab-library", "--open-album"], waitSeconds: 4.2),
            ShotSpec(filename: "06_ArtistDetail.png", args: ["--demo", "--portrait", "--tab-library", "--lib-artists", "--open-artist"], waitSeconds: 4.2),
            ShotSpec(filename: "07_Queue.png", args: ["--demo", "--portrait", "--tab-queue"], waitSeconds: 3.8),
            ShotSpec(filename: "08_System.png", args: ["--demo", "--portrait", "--tab-home", "--open-system"], waitSeconds: 3.8)
        ]

        try captureSuite(specs: specs, outputDir: outputDir, lang: lang, locale: locale, orientation: .portrait)
    }

    func testRotateAndCaptureLandscapeScreenshots() throws {
        XCUIDevice.shared.orientation = .landscapeLeft

        let env = ProcessInfo.processInfo.environment
        let defaults = UserDefaults.standard
        guard let outputDir = env["AMR_SCREENSHOT_DIR"] ?? defaults.string(forKey: "AMR_SCREENSHOT_DIR"),
              !outputDir.isEmpty else {
            // Simple rotation / Demo Mode smoke check when run via standard test schemes.
            let app = XCUIApplication()
            app.launchArguments = ["--demo"]
            app.launch()
            XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10))
            return
        }

        let lang = env["AMR_SCREENSHOT_LANG"] ?? defaults.string(forKey: "AMR_SCREENSHOT_LANG") ?? "en"
        let locale = env["AMR_SCREENSHOT_LOCALE"] ?? defaults.string(forKey: "AMR_SCREENSHOT_LOCALE") ?? "en_US"

        let specs: [ShotSpec] = [
            ShotSpec(filename: "01_SplitHome.png", args: ["--demo", "--tab-home"], waitSeconds: 3.8),
            ShotSpec(filename: "02_StandBy_TV_Mode.png", args: ["--demo", "--open-tv"], waitSeconds: 4.2),
            ShotSpec(filename: "03_SignalPath.png", args: ["--demo", "--tab-home", "--open-signal"], waitSeconds: 3.8),
            ShotSpec(filename: "04_InlineBooklet.png", args: ["--demo", "--tab-home", "--open-booklet"], waitSeconds: 4.2),
            ShotSpec(filename: "05_AICurator.png", args: ["--demo", "--tab-search", "--search-scope-bridge"], waitSeconds: 3.8),
            ShotSpec(filename: "06_AlbumDetail.png", args: ["--demo", "--tab-library", "--open-album"], waitSeconds: 4.2),
            ShotSpec(filename: "07_Queue.png", args: ["--demo", "--tab-queue"], waitSeconds: 3.8),
            ShotSpec(filename: "08_System.png", args: ["--demo", "--tab-home", "--open-system"], waitSeconds: 3.8)
        ]

        try captureSuite(specs: specs, outputDir: outputDir, lang: lang, locale: locale, orientation: .landscapeLeft)
    }

    private func captureSuite(
        specs: [ShotSpec],
        outputDir: String,
        lang: String,
        locale: String,
        orientation: UIDeviceOrientation
    ) throws {
        let outputURL = URL(fileURLWithPath: outputDir, isDirectory: true)
        try FileManager.default.createDirectory(at: outputURL, withIntermediateDirectories: true)

        let env = ProcessInfo.processInfo.environment
        let onlyFilter = env["AMR_SCREENSHOT_ONLY"]
            .map { Set($0.split(separator: ",").map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }) }

        let activeSpecs = specs.filter { spec in
            guard let onlyFilter, !onlyFilter.isEmpty else { return true }
            return onlyFilter.contains(spec.filename)
        }

        for spec in activeSpecs {
            let app = XCUIApplication()
            app.terminate()
            Thread.sleep(forTimeInterval: 0.4)
            app.launchEnvironment["AMR_UI_LANG"] = lang
            app.launchArguments = ["-AppleLanguages", "(\(lang))", "-AppleLocale", locale] + spec.args
            app.launch()
            XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10))
            XCUIDevice.shared.orientation = orientation
            Thread.sleep(forTimeInterval: spec.waitSeconds)

            let screenshot = XCUIScreen.main.screenshot()
            let fileURL = outputURL.appendingPathComponent(spec.filename)
            try screenshot.pngRepresentation.write(to: fileURL)
        }
    }

    // MARK: - Automated UI / UX End-to-End Verification (Demo Mode)

    private func launchDemoApp(args: [String], orientation: UIDeviceOrientation = .portrait) -> XCUIApplication {
        let app = XCUIApplication()
        app.terminate()
        app.launchEnvironment["AMR_UI_LANG"] = "en"
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "--demo"] + args
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 12), "AMRClientApp failed to reach foreground")
        XCUIDevice.shared.orientation = orientation
        return app
    }

    func testUIUXPortraitTabNavigationAndHome() throws {
        let app = launchDemoApp(args: ["--portrait", "--tab-home"])
        XCTAssertTrue(app.staticTexts["Home"].waitForExistence(timeout: 8))

        for tabTitle in ["Playlists", "Library", "Queue", "Search", "Home"] {
            let tabButton = app.buttons[tabTitle].firstMatch
            XCTAssertTrue(tabButton.waitForExistence(timeout: 5), "Missing bottom tab button: \(tabTitle)")
            tabButton.tap()
            Thread.sleep(forTimeInterval: 0.35)
        }
        XCTAssertEqual(app.state, .runningForeground)
    }

    func testUIUXSignalPathThreeTabsStableMenusAndNoStereoMaster() throws {
        let app = launchDemoApp(args: ["--portrait", "--tab-home", "--open-signal"])
        XCTAssertTrue(app.navigationBars["Signal Path"].waitForExistence(timeout: 8))

        // Regression check: Stereo Master Enforcement toggle must not appear in Signal Path
        XCTAssertFalse(app.staticTexts["Stereo Master Enforcement"].exists)

        // Verify 3-tab segmented switcher: Path & Output -> DSP & Room -> Analysis
        let dspTab = app.buttons["DSP & Room"].firstMatch
        XCTAssertTrue(dspTab.waitForExistence(timeout: 5))
        dspTab.tap()
        Thread.sleep(forTimeInterval: 0.4)

        // Verify progressive disclosure of Instant A / B Compare & Mastering/DRC
        let abHeader = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'INSTANT A / B'")).firstMatch
        if abHeader.waitForExistence(timeout: 4) {
            abHeader.tap()
            XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'Blind Test'")).firstMatch.waitForExistence(timeout: 4))
        }

        let masteringHeader = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'Mastering'")).firstMatch
        if masteringHeader.waitForExistence(timeout: 4) {
            masteringHeader.tap()
            Thread.sleep(forTimeInterval: 0.3)
        }

        // Switch to Analysis tab (activates live 20 Hz FFT/RTA only on this tab)
        let analysisTab = app.buttons["Analysis"].firstMatch
        XCTAssertTrue(analysisTab.waitForExistence(timeout: 5))
        analysisTab.tap()
        Thread.sleep(forTimeInterval: 0.8)

        // Dismiss cleanly
        let doneButton = app.buttons["Done"].firstMatch
        XCTAssertTrue(doneButton.waitForExistence(timeout: 5))
        doneButton.tap()
        XCTAssertEqual(app.state, .runningForeground)
    }

    func testUIUXAlbumCompactHeaderAndDeclutteredTrackActions() throws {
        let app = launchDemoApp(args: ["--portrait", "--tab-library", "--open-album"])

        // Compact header must expose icon-only Play & Shuffle (via accessibility labels) plus Next & Queue below
        XCTAssertTrue(app.buttons["Play"].firstMatch.waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["Shuffle"].firstMatch.exists)
        XCTAssertTrue(app.buttons["Next"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Queue"].firstMatch.exists)

        // Regression check: big red "Remove from Library" pill must NOT be in the Album header
        XCTAssertFalse(app.buttons["Remove from Library"].exists)

        // Open Track Actions sheet via first track's "..." button
        let trackActionsBtn = app.buttons["Track Actions"].firstMatch
        XCTAssertTrue(trackActionsBtn.waitForExistence(timeout: 5))
        trackActionsBtn.tap()

        XCTAssertTrue(app.navigationBars["Track Actions"].waitForExistence(timeout: 6))
        // Regression check: duplicate "Go to Artist in Library" and dangerous "Remove Artist from Library" removed
        XCTAssertFalse(app.staticTexts["Go to Artist in Library"].exists)
        XCTAssertFalse(app.staticTexts["Remove Artist from Library"].exists)

        let closeBtn = app.buttons["Close"].firstMatch
        XCTAssertTrue(closeBtn.waitForExistence(timeout: 4))
        closeBtn.tap()
        XCTAssertEqual(app.state, .runningForeground)
    }

    func testUIUXQueueCleanToolbarAndSleepTimer() throws {
        let app = launchDemoApp(args: ["--portrait", "--tab-queue"])
        XCTAssertTrue(app.navigationBars["Queue"].waitForExistence(timeout: 8))

        // Clean 2-button toolbar: Sleep Timer + Queue Options menu (no cramped "+ To Playlist" / "Clear" bar buttons)
        let sleepBtn = app.buttons["Sleep Timer"].firstMatch
        XCTAssertTrue(sleepBtn.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Queue Options"].firstMatch.exists)

        sleepBtn.tap()
        XCTAssertTrue(app.navigationBars["Sleep Timer"].waitForExistence(timeout: 6))

        let fifteenMin = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] '15'")).firstMatch
        XCTAssertTrue(fifteenMin.waitForExistence(timeout: 4))
        fifteenMin.tap()
        Thread.sleep(forTimeInterval: 0.35)

        let cancelTimer = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'Cancel'")).firstMatch
        if cancelTimer.waitForExistence(timeout: 3) {
            cancelTimer.tap()
        }

        let doneBtn = app.buttons["Done"].firstMatch
        if doneBtn.waitForExistence(timeout: 4) {
            doneBtn.tap()
        }
        XCTAssertEqual(app.state, .runningForeground)
    }

    func testUIUXSystemInfoLocalVolumeButtonsSetting() throws {
        let app = launchDemoApp(args: ["--portrait", "--tab-home", "--open-system"])
        XCTAssertTrue(app.navigationBars["System & Device"].waitForExistence(timeout: 8))

        // Scroll down to System Controls card and verify local iOS "+/-" volume button toggle
        let scroll = app.scrollViews.firstMatch
        for _ in 0..<4 {
            if app.switches.matching(NSPredicate(format: "label CONTAINS[c] 'Volume'")).count >= 2 {
                break
            }
            scroll.swipeUp()
            Thread.sleep(forTimeInterval: 0.25)
        }

        let volToggle = app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] 'Show Volume'")).firstMatch
        XCTAssertTrue(volToggle.waitForExistence(timeout: 5), "Expected local iOS 'Show Volume − / + Buttons' setting in System & Device")

        let doneBtn = app.buttons["Done"].firstMatch
        XCTAssertTrue(doneBtn.waitForExistence(timeout: 4))
        doneBtn.tap()
        XCTAssertEqual(app.state, .runningForeground)
    }
}
