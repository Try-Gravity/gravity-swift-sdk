import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import XCTest
@testable import GravitySDK

final class ConsentTests: XCTestCase {
    private var defaults: UserDefaults!
    private let suiteName = "ConsentTests"

    override func setUp() {
        super.setUp()
        defaults = UserDefaults(suiteName: suiteName)
        defaults.removePersistentDomain(forName: suiteName)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
        super.tearDown()
    }

    func testNoCMPKeysReturnsNil() {
        XCTAssertNil(ConsentSignal.fromCMP(defaults))
    }

    func testReadsTCFStringAndGdprApplies() {
        defaults.set("CPtest.consent", forKey: "IABTCF_TCString")
        defaults.set(1, forKey: "IABTCF_gdprApplies")

        let consent = ConsentSignal.fromCMP(defaults)
        XCTAssertEqual(consent?.tcfString, "CPtest.consent")
        XCTAssertEqual(consent?.gdprApplies, true)
        XCTAssertNil(consent?.usPrivacy)
    }

    func testGdprDoesNotApply() {
        defaults.set(0, forKey: "IABTCF_gdprApplies")

        let consent = ConsentSignal.fromCMP(defaults)
        XCTAssertEqual(consent?.gdprApplies, false)
        XCTAssertNil(consent?.tcfString)
    }

    func testReadsUSPrivacyString() {
        defaults.set("1YNN", forKey: "IABUSPrivacy_String")

        let consent = ConsentSignal.fromCMP(defaults)
        XCTAssertEqual(consent?.usPrivacy, "1YNN")
        XCTAssertNil(consent?.gdprApplies)
    }

    func testEmptyStringsTreatedAsAbsent() {
        defaults.set("", forKey: "IABTCF_TCString")
        defaults.set("", forKey: "IABUSPrivacy_String")

        XCTAssertNil(ConsentSignal.fromCMP(defaults))
    }

    func testToDictOmitsAbsentFields() {
        let dict = ConsentSignal(gdprApplies: true, tcfString: "CPabc").toDict()
        XCTAssertEqual(dict["gdprApplies"] as? Bool, true)
        XCTAssertEqual(dict["tcfString"] as? String, "CPabc")
        XCTAssertNil(dict["usPrivacy"])
    }

    func testToDictEmptyWhenNoFields() {
        XCTAssertTrue(ConsentSignal().toDict().isEmpty)
    }

    /// `readCMPConsent: false` must keep CMP storage out of requests entirely;
    /// an explicit `consent:` argument is still sent.
    func testReadCMPConsentOptOut() async {
        let standard = UserDefaults.standard
        standard.set("CPopt.out", forKey: "IABTCF_TCString")
        defer { standard.removeObject(forKey: "IABTCF_TCString") }

        func body(_ gravity: Gravity, consent: ConsentSignal? = nil) async -> [String: Any] {
            await gravity.buildRequestBody(
                messages: [Message(role: "user", content: "hi")],
                sessionId: "s", userId: "u", placements: [.belowResponse()],
                userIP: nil, hashedIdentity: nil, extraUserFields: nil,
                extraDeviceFields: nil, production: nil, relevancy: nil,
                consent: consent
            )
        }

        // honorATT: false keeps the host process's real ATT status (varies by
        // test platform) out of these CMP-focused assertions.
        let onByDefault = await body(Gravity(apiKey: "k", honorATT: false))
        XCTAssertEqual((onByDefault["consent"] as? [String: Any])?["tcfString"] as? String, "CPopt.out")

        let optedOut = await body(Gravity(apiKey: "k", readCMPConsent: false, honorATT: false))
        XCTAssertNil(optedOut["consent"])

        let explicit = await body(
            Gravity(apiKey: "k", readCMPConsent: false, honorATT: false),
            consent: ConsentSignal(usPrivacy: "1YNN")
        )
        XCTAssertEqual((explicit["consent"] as? [String: Any])?["usPrivacy"] as? String, "1YNN")
    }

    func testReadsGPPStringAndSectionIds() {
        defaults.set("DBABMA~CPtest", forKey: "IABGPP_HDR_GppString")
        defaults.set("7_8", forKey: "IABGPP_GppSID")

        let consent = ConsentSignal.fromCMP(defaults)
        XCTAssertEqual(consent?.gpp, "DBABMA~CPtest")
        XCTAssertEqual(consent?.gppSid, [7, 8])
        XCTAssertNil(consent?.tcfString)
    }

    func testUnreadableGPPSectionIdsAreDropped() {
        defaults.set("DBABMA~CPtest", forKey: "IABGPP_HDR_GppString")
        defaults.set("7_x", forKey: "IABGPP_GppSID")

        let consent = ConsentSignal.fromCMP(defaults)
        XCTAssertEqual(consent?.gpp, "DBABMA~CPtest")
        XCTAssertNil(consent?.gppSid)
    }

    func testGPPSectionIdsAloneReturnNil() {
        defaults.set("", forKey: "IABGPP_HDR_GppString")
        defaults.set("7", forKey: "IABGPP_GppSID")

        XCTAssertNil(ConsentSignal.fromCMP(defaults))
    }

    func testToDictIncludesGpp() {
        let dict = ConsentSignal(gpp: "DBABMA~CPtest", gppSid: [7, 8]).toDict()
        XCTAssertEqual(dict["gpp"] as? String, "DBABMA~CPtest")
        XCTAssertEqual(dict["gppSid"] as? [Int], [7, 8])
        XCTAssertNil(ConsentSignal().toDict()["gpp"])
        XCTAssertNil(ConsentSignal().toDict()["gppSid"])
    }

    func testRequestBodyCarriesGPPAndExplicitValuesWin() async {
        let standard = UserDefaults.standard
        standard.set("DBABMA~CPcmp", forKey: "IABGPP_HDR_GppString")
        standard.set("7", forKey: "IABGPP_GppSID")
        defer {
            standard.removeObject(forKey: "IABGPP_HDR_GppString")
            standard.removeObject(forKey: "IABGPP_GppSID")
        }

        func consent(_ explicit: ConsentSignal?) async -> [String: Any]? {
            await Gravity(apiKey: "k", honorATT: false).buildRequestBody(
                messages: [Message(role: "user", content: "hi")],
                sessionId: "s", userId: "u", placements: [.belowResponse()],
                userIP: nil, hashedIdentity: nil, extraUserFields: nil,
                extraDeviceFields: nil, production: nil, relevancy: nil,
                consent: explicit
            )["consent"] as? [String: Any]
        }

        let fromCMP = await consent(nil)
        XCTAssertEqual(fromCMP?["gpp"] as? String, "DBABMA~CPcmp")
        XCTAssertEqual(fromCMP?["gppSid"] as? [Int], [7])

        let explicit = await consent(ConsentSignal(gpc: true, gpp: "DBABMA~CPapp", gppSid: [8]))
        XCTAssertEqual(explicit?["gpp"] as? String, "DBABMA~CPapp")
        XCTAssertEqual(explicit?["gppSid"] as? [Int], [8])
        XCTAssertEqual(explicit?["gpc"] as? Bool, true)
    }

    func testMergingAttOptOutKeepsGpp() {
        let merged = ConsentSignal.merging(
            ConsentSignal(gpp: "DBABMA~CPtest", gppSid: [7]), attOptsOut: true
        )
        XCTAssertEqual(merged?.gpc, true)
        XCTAssertEqual(merged?.gpp, "DBABMA~CPtest")
        XCTAssertEqual(merged?.gppSid, [7])
    }

    func testToDictIncludesGpc() {
        let dict = ConsentSignal(gpc: true).toDict()
        XCTAssertEqual(dict["gpc"] as? Bool, true)
        XCTAssertNil(ConsentSignal().toDict()["gpc"])
    }

    func testMergingAttOptOutAssertsGpc() {
        // Opt-out with no other signal creates one carrying only gpc.
        let created = ConsentSignal.merging(nil, attOptsOut: true)
        XCTAssertEqual(created?.gpc, true)
        XCTAssertNil(created?.tcfString)

        // Opt-out merges into an existing CMP signal without dropping it.
        let merged = ConsentSignal.merging(
            ConsentSignal(usPrivacy: "1YNN"), attOptsOut: true
        )
        XCTAssertEqual(merged?.gpc, true)
        XCTAssertEqual(merged?.usPrivacy, "1YNN")

        // Authorized tracking / no ATT signal leaves the input untouched —
        // it must never unset an opt-out the publisher already sent.
        XCTAssertNil(ConsentSignal.merging(nil, attOptsOut: false))
        XCTAssertNil(ConsentSignal.merging(nil, attOptsOut: nil))
        let preserved = ConsentSignal.merging(
            ConsentSignal(gpc: true), attOptsOut: false
        )
        XCTAssertEqual(preserved?.gpc, true)
    }

    func testToDictIncludesZdrAndMergingPreservesIt() {
        let dict = ConsentSignal(gpc: true, zdr: true).toDict()
        XCTAssertEqual(dict["gpc"] as? Bool, true)
        XCTAssertEqual(dict["zdr"] as? Bool, true)
        XCTAssertNil(ConsentSignal().toDict()["zdr"])

        let merged = ConsentSignal.merging(ConsentSignal(zdr: true), attOptsOut: true)
        XCTAssertEqual(merged?.gpc, true)
        XCTAssertEqual(merged?.zdr, true)
    }

    func testAdRequestSetsSecGPCHeaderOnlyOnTrackingOptOut() async {
        let gravity = Gravity(apiKey: "k", readCMPConsent: false, honorATT: false)

        let optedOut = await gravity.buildRequestComponents(
            messages: [Message(role: "user", content: "hi")],
            sessionId: "s", userId: "u", placements: [.belowResponse()],
            userIP: nil, hashedIdentity: nil, extraUserFields: nil,
            extraDeviceFields: nil, production: nil, relevancy: nil,
            consent: ConsentSignal(gpc: true, zdr: true)
        )
        XCTAssertTrue(optedOut.sendGPCHeader)
        XCTAssertEqual((optedOut.body["consent"] as? [String: Any])?["gpc"] as? Bool, true)
        XCTAssertEqual((optedOut.body["consent"] as? [String: Any])?["zdr"] as? Bool, true)

        let lmtOptOut = await gravity.buildRequestComponents(
            messages: [Message(role: "user", content: "hi")],
            sessionId: "s", userId: "u", placements: [.belowResponse()],
            userIP: nil, hashedIdentity: nil, extraUserFields: nil,
            extraDeviceFields: ["lmt": 1, "ifa": "6D92078A-8246-4BA4-AE5B-76104861E7DC"],
            production: nil, relevancy: nil
        )
        XCTAssertTrue(lmtOptOut.sendGPCHeader)
        XCTAssertNil((lmtOptOut.body["device"] as? [String: Any])?["ifa"])
        XCTAssertEqual((lmtOptOut.body["device"] as? [String: Any])?["lmt"] as? Int, 1)

        // Consented EU TCF must NOT assert Sec-GPC: 1, which would override TCF consent.
        let consentedTCF = await gravity.buildRequestComponents(
            messages: [Message(role: "user", content: "hi")],
            sessionId: "s", userId: "u", placements: [.belowResponse()],
            userIP: nil, hashedIdentity: nil, extraUserFields: nil,
            extraDeviceFields: nil, production: nil, relevancy: nil,
            consent: ConsentSignal(gdprApplies: true, tcfString: "CPtest.consent")
        )
        XCTAssertFalse(consentedTCF.sendGPCHeader)

        let noSignal = await gravity.buildRequestComponents(
            messages: [Message(role: "user", content: "hi")],
            sessionId: "s", userId: "u", placements: [.belowResponse()],
            userIP: nil, hashedIdentity: nil, extraUserFields: nil,
            extraDeviceFields: nil, production: nil, relevancy: nil
        )
        XCTAssertFalse(noSignal.sendGPCHeader)
    }

    func testSendFeedbackPropagatesConsentSetsGPCHeaderAndStripsOptedOutUserId() throws {
        let ad = try JSONDecoder().decode(
            AdResponse.self,
            from: Data(#"{"adText":"Ad","title":"Title","impUrl":"https://ads.test/imp?p=1","placement":"below_response","placementId":"main"}"#.utf8)
        )
        let gravity = Gravity(apiKey: "k", readCMPConsent: false, honorATT: false)

        let optOutReq = try XCTUnwrap(gravity.buildFeedbackRequest(
            sessionId: "s",
            ad: ad,
            sentiment: .thumbsDown,
            reasons: ["irrelevant"],
            userId: "user_123",
            consent: ConsentSignal(gpc: true, zdr: true)
        ))
        XCTAssertEqual(optOutReq.value(forHTTPHeaderField: "Sec-GPC"), "1")
        let optOutBody = try XCTUnwrap(
            JSONSerialization.jsonObject(with: try XCTUnwrap(optOutReq.httpBody)) as? [String: Any]
        )
        XCTAssertNil(optOutBody["userId"])
        let optOutConsent = optOutBody["consent"] as? [String: Any]
        XCTAssertEqual(optOutConsent?["gpc"] as? Bool, true)
        XCTAssertEqual(optOutConsent?["zdr"] as? Bool, true)

        let allowedReq = try XCTUnwrap(gravity.buildFeedbackRequest(
            sessionId: "s",
            ad: ad,
            sentiment: .thumbsUp,
            userId: "user_123",
            consent: ConsentSignal(usPrivacy: "1YNN")
        ))
        XCTAssertNil(allowedReq.value(forHTTPHeaderField: "Sec-GPC"))
        let allowedBody = try XCTUnwrap(
            JSONSerialization.jsonObject(with: try XCTUnwrap(allowedReq.httpBody)) as? [String: Any]
        )
        XCTAssertEqual(allowedBody["userId"] as? String, "user_123")
        XCTAssertEqual((allowedBody["consent"] as? [String: Any])?["usPrivacy"] as? String, "1YNN")
    }

    func testSendFeedbackReadsCMPConsentByDefault() throws {
        let standard = UserDefaults.standard
        standard.set("CPfeedback.cmp", forKey: "IABTCF_TCString")
        standard.set(1, forKey: "IABTCF_gdprApplies")
        defer {
            standard.removeObject(forKey: "IABTCF_TCString")
            standard.removeObject(forKey: "IABTCF_gdprApplies")
        }

        let ad = try JSONDecoder().decode(
            AdResponse.self,
            from: Data(#"{"adText":"Ad","impUrl":"https://ads.test/imp?p=1"}"#.utf8)
        )
        let req = try XCTUnwrap(Gravity(apiKey: "k", honorATT: false).buildFeedbackRequest(
            sessionId: "s", ad: ad, sentiment: .thumbsUp
        ))
        let body = try XCTUnwrap(
            JSONSerialization.jsonObject(with: try XCTUnwrap(req.httpBody)) as? [String: Any]
        )
        let consent = body["consent"] as? [String: Any]
        XCTAssertEqual(consent?["tcfString"] as? String, "CPfeedback.cmp")
        XCTAssertEqual(consent?["gdprApplies"] as? Bool, true)
    }
}
