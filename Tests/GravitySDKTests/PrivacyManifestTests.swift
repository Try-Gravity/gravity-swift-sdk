import Foundation
import XCTest
@testable import GravitySDK

final class PrivacyManifestTests: XCTestCase {
    func testPrivacyManifestIsBundledAndValid() throws {
        let url = try XCTUnwrap(
            Gravity.privacyManifestURL,
            "PrivacyInfo.xcprivacy must be bundled as a GravitySDK resource"
        )
        let data = try Data(contentsOf: url)
        let raw = try PropertyListSerialization.propertyList(from: data, format: nil)
        let plist = try XCTUnwrap(raw as? [String: Any])

        XCTAssertEqual(plist["NSPrivacyTracking"] as? Bool, true)
        let trackingDomains = try XCTUnwrap(plist["NSPrivacyTrackingDomains"] as? [String])
        XCTAssertTrue(
            trackingDomains.isEmpty,
            "NSPrivacyTrackingDomains must stay empty so contextual-only requests are not blocked when ATT is denied"
        )

        let accessedAPIs = try XCTUnwrap(plist["NSPrivacyAccessedAPITypes"] as? [[String: Any]])
        var reasonsByCategory: [String: [String]] = [:]
        for entry in accessedAPIs {
            if let category = entry["NSPrivacyAccessedAPIType"] as? String,
               let reasons = entry["NSPrivacyAccessedAPITypeReasons"] as? [String] {
                reasonsByCategory[category] = reasons
            }
        }
        XCTAssertEqual(reasonsByCategory["NSPrivacyAccessedAPICategoryUserDefaults"], ["CA92.1"])
        XCTAssertEqual(reasonsByCategory["NSPrivacyAccessedAPICategorySystemBootTime"], ["35F9.1"])

        let collectedTypes = try XCTUnwrap(plist["NSPrivacyCollectedDataTypes"] as? [[String: Any]])
        let declared = Set(collectedTypes.compactMap { $0["NSPrivacyCollectedDataType"] as? String })
        XCTAssertTrue(declared.contains("NSPrivacyCollectedDataTypeDeviceID"))
        XCTAssertTrue(declared.contains("NSPrivacyCollectedDataTypeUserID"))
        XCTAssertTrue(declared.contains("NSPrivacyCollectedDataTypeAdvertisingData"))
        XCTAssertTrue(declared.contains("NSPrivacyCollectedDataTypeOtherUserContent"))
        XCTAssertTrue(declared.contains("NSPrivacyCollectedDataTypeEmailAddress"))
        XCTAssertTrue(declared.contains("NSPrivacyCollectedDataTypePhoneNumber"))
        XCTAssertTrue(declared.contains("NSPrivacyCollectedDataTypeCoarseLocation"))
    }
}
