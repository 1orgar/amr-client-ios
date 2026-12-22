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
}
