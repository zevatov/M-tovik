import XCTest
@testable import MTovik

/// Native macOS app bundle and resource smoke checks (Info.plist flags,
/// SemVer consistency, bundled dictionaries, and CoreML swipe models).
final class BundleAndPackagingTests: XCTestCase {

    func testAppVersionIsValidSemVerAndMatchesHostBundle() {
        let semverRegex = try! NSRegularExpression(pattern: #"^\d+\.\d+\.\d+$"#)
        let range = NSRange(AppVersion.current.startIndex..., in: AppVersion.current)
        XCTAssertNotNil(semverRegex.firstMatch(in: AppVersion.current, range: range))

        if let bundleVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String {
            XCTAssertEqual(bundleVersion, AppVersion.current)
        }
    }

    func testHostAppInfoPlistHasRequiredMenuBarAndAccessibilityKeys() {
        let info = Bundle.main.infoDictionary ?? [:]
        XCTAssertEqual(info["CFBundleIdentifier"] as? String, "com.mtovik.app")
        XCTAssertEqual(info["LSUIElement"] as? Bool, true)
        XCTAssertEqual(info["LSMultipleInstancesProhibited"] as? Bool, true)

        let usage = info["NSAccessibilityUsageDescription"] as? String ?? ""
        XCTAssertFalse(usage.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }

    func testBundleContainsAllDictionariesAndCoreMLSwipeModels() {
        let resources: [(name: String, ext: String)] = [
            ("frequency_en", "txt"),
            ("frequency_ru", "txt"),
            ("bigram_en", "bin"),
            ("bigram_ru", "bin"),
            ("FREQUENCY_DATA_LICENSE", "md")
        ]
        for item in resources {
            XCTAssertNotNil(
                Bundle.main.url(forResource: item.name, withExtension: item.ext),
                "Missing bundled resource: \(item.name).\(item.ext)"
            )
        }

        for modelName in ["SwipeCTC_EN", "SwipeCTC_RU"] {
            let modelURL = Bundle.main.url(forResource: modelName, withExtension: "mlmodelc")
                ?? Bundle.main.url(forResource: modelName, withExtension: "mlpackage")
            XCTAssertNotNil(modelURL, "Missing bundled CoreML model: \(modelName)")
        }
    }
}
