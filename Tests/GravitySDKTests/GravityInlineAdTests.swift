import XCTest
@testable import GravitySDK

final class GravityInlineAdTests: XCTestCase {
    private func decodeAd(_ json: String) throws -> AdResponse {
        try JSONDecoder().decode(AdResponse.self, from: Data(json.utf8))
    }

    func testSplitHyperlinksBrandInsideAdText() throws {
        let ad = try decodeAd("""
        {
            "adText": "Deploy faster with Vercel edge functions.",
            "brandName": "Vercel",
            "clickUrl": "https://server.trygravity.ai/click?id=1",
            "impUrl": "https://server.trygravity.ai/imp?id=1"
        }
        """)
        let parts = GravityInlineAdFormat.split(ad)
        XCTAssertEqual(parts?.before, "Deploy faster with ")
        XCTAssertEqual(parts?.linkText, "Vercel")
        XCTAssertEqual(parts?.after, " edge functions.")
        XCTAssertEqual(parts?.url?.absoluteString, "https://server.trygravity.ai/click?id=1")
        XCTAssertEqual(parts?.label, "Sponsored")
    }

    func testSplitPrependsBrandWhenMissingFromCopy() throws {
        let ad = try decodeAd("""
        {
            "adText": "Ship apps in seconds.",
            "brandName": "Vercel",
            "clickUrl": "https://example.com/c"
        }
        """)
        let parts = GravityInlineAdFormat.split(ad)
        XCTAssertEqual(parts?.before, "")
        XCTAssertEqual(parts?.linkText, "Vercel")
        XCTAssertEqual(parts?.after, ": Ship apps in seconds.")
    }

    func testRejectsNonHttpClickURL() throws {
        let ad = try decodeAd("""
        {
            "adText": "Try Vercel",
            "brandName": "Vercel",
            "clickUrl": "javascript:alert(1)"
        }
        """)
        let parts = GravityInlineAdFormat.split(ad)
        XCTAssertNil(parts?.url)
    }

    func testMarkdownAndAttributedString() throws {
        let ad = try decodeAd("""
        {
            "adText": "Deploy faster with Vercel.",
            "brandName": "Vercel",
            "clickUrl": "https://server.trygravity.ai/click?id=1"
        }
        """)
        XCTAssertEqual(
            GravityInlineAdFormat.markdown(ad),
            "Deploy faster with [Vercel](https://server.trygravity.ai/click?id=1). *(Sponsored)*"
        )
        let attr = GravityInlineAdFormat.attributedString(for: ad, prefix: "Done.")
        XCTAssertEqual(String(attr.characters), "Done. Deploy faster with Vercel. (Sponsored)")
    }
}
