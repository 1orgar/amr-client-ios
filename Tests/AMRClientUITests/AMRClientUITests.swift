import XCTest

@MainActor
final class AMRClientUITests: XCTestCase {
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

        struct ShotSpec {
            let filename: String
            let args: [String]
            let waitSeconds: TimeInterval
        }

        let specs: [ShotSpec] = [
            ShotSpec(filename: "01_SplitHome.png", args: ["--demo", "--tab-home"], waitSeconds: 4.0),
            ShotSpec(filename: "02_StandBy_TV_Mode.png", args: ["--demo", "--open-tv"], waitSeconds: 4.5),
            ShotSpec(filename: "03_SignalPath.png", args: ["--demo", "--tab-home", "--open-signal"], waitSeconds: 4.0),
            ShotSpec(filename: "04_InlineBooklet.png", args: ["--demo", "--tab-home", "--open-booklet"], waitSeconds: 4.5),
            ShotSpec(filename: "05_AICurator.png", args: ["--demo", "--tab-search", "--search-scope-bridge"], waitSeconds: 4.0),
            ShotSpec(filename: "06_AlbumDetail.png", args: ["--demo", "--tab-library", "--open-album"], waitSeconds: 4.5),
            ShotSpec(filename: "07_Queue.png", args: ["--demo", "--tab-queue"], waitSeconds: 4.0),
            ShotSpec(filename: "08_System.png", args: ["--demo", "--tab-home", "--open-system"], waitSeconds: 4.0)
        ]

        let outputURL = URL(fileURLWithPath: outputDir, isDirectory: true)
        try FileManager.default.createDirectory(at: outputURL, withIntermediateDirectories: true)

        for spec in specs {
            let app = XCUIApplication()
            app.terminate()
            app.launchArguments = ["-amr.preferred_language.v1", lang, "-AppleLanguages", "(\(lang))", "-AppleLocale", locale] + spec.args
            app.launch()
            XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10))
            XCUIDevice.shared.orientation = .landscapeLeft
            Thread.sleep(forTimeInterval: spec.waitSeconds)

            let screenshot = XCUIScreen.main.screenshot()
            let fileURL = outputURL.appendingPathComponent(spec.filename)
            try screenshot.pngRepresentation.write(to: fileURL)
        }
    }
}
