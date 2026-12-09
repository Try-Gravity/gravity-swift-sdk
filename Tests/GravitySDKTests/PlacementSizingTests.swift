import Foundation
import XCTest
@testable import GravitySDK

final class PlacementSizingTests: XCTestCase {
    func testCardLayoutBreakpointsMatchSharedSpec() {
        XCTAssertEqual(GravityCardLayout.wideBreakpoint, 480)
        XCTAssertEqual(GravityCardLayout.mediumBreakpoint, 380)
        XCTAssertEqual(GravityCardLayout.tier(for: 640), .wide)
        XCTAssertEqual(GravityCardLayout.tier(for: 480), .wide)
        XCTAssertEqual(GravityCardLayout.tier(for: 479), .medium)
        XCTAssertEqual(GravityCardLayout.tier(for: 380), .medium)
        XCTAssertEqual(GravityCardLayout.tier(for: 379), .narrow)
        XCTAssertEqual(GravityCardLayout.tier(for: 320), .narrow)
        XCTAssertEqual(GravityCardLayout.tier(for: 0), .medium)
        XCTAssertTrue(GravityCardLayout.isWide(width: 520))
        XCTAssertFalse(GravityCardLayout.isWide(width: 440))
    }

    func testPlacementSerializesSlotTextAndSelectionOptions() async {
        let gravity = Gravity(apiKey: "pub_test", readCMPConsent: false, honorATT: false)
        let body = await gravity.buildRequestBody(
            messages: [Message(role: "user", content: "best coffee grinder")],
            sessionId: "sess-1",
            userId: "user-1",
            placements: [
                .belowResponse(
                    id: "slot-below",
                    slot: SlotSize(width: 640, height: 140),
                    text: TextMetrics(fontFamily: "SF Pro", fontSize: 15.0)
                ),
                .aboveResponse(
                    id: "slot-top",
                    slot: SlotSize(width: 320)
                ),
            ],
            userIP: nil,
            hashedIdentity: nil,
            extraUserFields: nil,
            extraDeviceFields: nil,
            production: nil,
            relevancy: nil,
            placementSelection: .auto,
            maxFilledPlacements: 1
        )
        XCTAssertEqual(body["placementSelection"] as? String, "auto")
        XCTAssertEqual(body["maxFilledPlacements"] as? Int, 1)

        let placements = body["placements"] as? [[String: Any]]
        XCTAssertEqual(placements?.count, 2)
        let firstSlot = placements?.first?["slot"] as? [String: Any]
        let firstText = placements?.first?["text"] as? [String: Any]
        XCTAssertEqual(firstSlot?["width"] as? Int, 640)
        XCTAssertEqual(firstSlot?["height"] as? Int, 140)
        XCTAssertEqual(firstText?["fontFamily"] as? String, "SF Pro")
        XCTAssertEqual(firstText?["fontSize"] as? Double, 15.0)
    }

    func testAdForPlacementMatchesOrReturnsNil() throws {
        let json = """
        [{"adText":"Fast Postgres","placement_id":"slot-below"}]
        """.data(using: .utf8)!
        let ads = try JSONDecoder().decode([AdResponse.Wire].self, from: json).map(\.ad)
        XCTAssertEqual(Gravity.ad(forPlacement: "slot-below", in: ads)?.adText, "Fast Postgres")
        XCTAssertNil(Gravity.ad(forPlacement: "slot-top", in: ads))
        XCTAssertNil(Gravity.ad(forPlacement: "", in: ads))
    }
}
