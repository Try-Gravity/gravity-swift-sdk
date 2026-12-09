import XCTest
#if canImport(SwiftUI) && canImport(AppKit) && os(macOS)
import AppKit
import SwiftUI
#endif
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

    func testFullSentenceLinkModeAndClientOverridePrecedence() throws {
        let serverFull = try decodeAd("""
        {
            "adText": "Deploy faster with Vercel edge functions.",
            "brandName": "Vercel",
            "clickUrl": "https://server.trygravity.ai/click?id=1",
            "inlineLinkMode": "full"
        }
        """)
        XCTAssertEqual(serverFull.inlineLinkMode, "full")

        let fullParts = GravityInlineAdFormat.split(serverFull)
        XCTAssertEqual(fullParts?.before, "")
        XCTAssertEqual(fullParts?.linkText, "Deploy faster with Vercel edge functions.")
        XCTAssertEqual(fullParts?.after, "")
        XCTAssertEqual(fullParts?.label, "Sponsored")

        XCTAssertEqual(
            GravityInlineAdFormat.markdown(serverFull),
            "[Deploy faster with Vercel edge functions.](https://server.trygravity.ai/click?id=1) *(Sponsored)*"
        )

        // Client override wins over server inlineLinkMode
        let overrideBrand = GravityInlineAdFormat.split(serverFull, linkMode: .brand)
        XCTAssertEqual(overrideBrand?.linkText, "Vercel")

        let serverBrand = try decodeAd("""
        {
            "adText": "Deploy faster with Vercel edge functions.",
            "brandName": "Vercel",
            "clickUrl": "https://server.trygravity.ai/click?id=1",
            "inlineLinkMode": "brand"
        }
        """)
        let overrideFull = GravityInlineAdFormat.split(serverBrand, linkMode: .full)
        XCTAssertEqual(overrideFull?.linkText, "Deploy faster with Vercel edge functions.")

        let attr = GravityInlineAdFormat.attributedString(for: serverFull)
        XCTAssertEqual(String(attr.characters), "Deploy faster with Vercel edge functions. (Sponsored)")
        let linkedRuns = attr.runs.filter { $0.link != nil }.map { String(attr[$0.range].characters) }
        XCTAssertEqual(linkedRuns, ["Deploy faster with Vercel edge functions."])
    }

    func testBrandWordBoundariesAndPunctuation() throws {
        let ringInBring = try decodeAd("""
        {
            "adText": "Bring peace of mind to your doorstep.",
            "brandName": "Ring",
            "clickUrl": "https://example.com/ring"
        }
        """)
        let ringParts = GravityInlineAdFormat.split(ringInBring)
        XCTAssertEqual(ringParts?.before, "")
        XCTAssertEqual(ringParts?.linkText, "Ring")
        XCTAssertEqual(ringParts?.after, ": Bring peace of mind to your doorstep.")

        let bringAndRing = try decodeAd("""
        {
            "adText": "Bring a Ring doorbell home.",
            "brandName": "Ring",
            "clickUrl": "https://example.com/ring"
        }
        """)
        let bothParts = GravityInlineAdFormat.split(bringAndRing)
        XCTAssertEqual(bothParts?.before, "Bring a ")
        XCTAssertEqual(bothParts?.linkText, "Ring")
        XCTAssertEqual(bothParts?.after, " doorbell home.")

        let cpp = try decodeAd("""
        {
            "adText": "Write faster C++ code today.",
            "brandName": "C++",
            "clickUrl": "https://example.com/cpp"
        }
        """)
        XCTAssertEqual(GravityInlineAdFormat.split(cpp)?.linkText, "C++")

        let yahoo = try decodeAd("""
        {
            "adText": "Search with Yahoo! today.",
            "brandName": "Yahoo!",
            "clickUrl": "https://example.com/yahoo"
        }
        """)
        XCTAssertEqual(GravityInlineAdFormat.split(yahoo)?.linkText, "Yahoo!")

        let dotNetDomain = try decodeAd("""
        {
            "adText": "Visit example.net today.",
            "brandName": ".NET",
            "clickUrl": "https://example.com/dotnet"
        }
        """)
        XCTAssertEqual(GravityInlineAdFormat.split(dotNetDomain)?.after, ": Visit example.net today.")
    }

    func testMarkdownEscapesBackticksAndPreservesClickableLink() throws {
        let backticked = try decodeAd("""
        {
            "adText": "Deploy with `Vercel` today.",
            "brandName": "Vercel",
            "clickUrl": "https://example.com/c"
        }
        """)
        let md = GravityInlineAdFormat.markdown(backticked)
        XCTAssertEqual(md, "Deploy with \\`[Vercel](https://example.com/c)\\` today. *(Sponsored)*")

        #if !os(Linux)
        let parsed = try AttributedString(markdown: md)
        let links = parsed.runs.compactMap { run -> (String, String)? in
            guard let url = run.link else { return nil }
            return (String(parsed[run.range].characters), url.absoluteString)
        }
        XCTAssertEqual(links.count, 1)
        XCTAssertEqual(links.first?.0, "Vercel")
        XCTAssertEqual(links.first?.1, "https://example.com/c")
        #endif

        let injected = try decodeAd("""
        {
            "adText": "See [other](https://evil.com) or Vercel.",
            "brandName": "Vercel",
            "clickUrl": "https://example.com/c"
        }
        """)
        XCTAssertEqual(
            GravityInlineAdFormat.markdown(injected),
            "See \\[other\\](https://evil.com) or [Vercel](https://example.com/c). *(Sponsored)*"
        )
    }

    #if canImport(SwiftUI) && canImport(AppKit) && os(macOS)
    @MainActor
    func testMacOSGravityInlineAdAndVisibilityProbes() throws {
        let ad = try decodeAd("""
        {
            "adText": "Deploy faster with Vercel edge functions.",
            "brandName": "Vercel",
            "clickUrl": "https://server.trygravity.ai/click?id=1",
            "impUrl": "https://server.trygravity.ai/imp?id=1",
            "inlineLinkMode": "full"
        }
        """)
        let gravity = Gravity(apiKey: "test_key")
        let inlineView = GravityInlineAd(ad: ad, gravity: gravity, prefix: "Done.", linkMode: .full)
        _ = inlineView.body

        let viewport = CGRect(x: 0, y: 0, width: 400, height: 300)
        let window = NSWindow(
            contentRect: viewport,
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        let container = NSView(frame: viewport)
        window.contentView = container
        let probe = AdProbeView(frame: CGRect(x: 10, y: 10, width: 200, height: 40))
        probe.isPolling = false
        container.addSubview(probe)

        let full = AdProbeView.measure(view: probe, in: viewport, windowVisible: true)
        XCTAssertEqual(full.fraction, 1.0, accuracy: 0.001)
        XCTAssertTrue(full.isMeasurable)

        let occluded = AdProbeView.measure(view: probe, in: viewport, windowVisible: false)
        XCTAssertEqual(occluded.fraction, 0.0, accuracy: 0.001)
        XCTAssertTrue(occluded.isMeasurable)

        let clipView = NSClipView(frame: CGRect(x: 0, y: 0, width: 60, height: 40))
        container.addSubview(clipView)
        probe.removeFromSuperview()
        probe.frame = CGRect(x: 0, y: 0, width: 200, height: 40)
        clipView.addSubview(probe)
        let clipped = AdProbeView.measure(view: probe, in: viewport, windowVisible: true)
        XCTAssertEqual(clipped.fraction, 0.3, accuracy: 0.01)
        XCTAssertTrue(clipped.isMeasurable)

        clipView.isHidden = true
        let hidden = AdProbeView.measure(view: probe, in: viewport, windowVisible: true)
        XCTAssertEqual(hidden.fraction, 0.0, accuracy: 0.001)
        clipView.isHidden = false

        let impProbe = NativeImpressionProbe.Probe(frame: CGRect(x: 0, y: 0, width: 200, height: 40))
        container.addSubview(impProbe)
        XCTAssertTrue(impProbe.isEligibleToFire(in: viewport, windowVisible: true))
        XCTAssertFalse(impProbe.isEligibleToFire(in: viewport, windowVisible: false))
        impProbe.removeFromSuperview()
        clipView.addSubview(impProbe)
        XCTAssertFalse(impProbe.isEligibleToFire(in: viewport, windowVisible: true))
        impProbe.removeFromSuperview()
        probe.removeFromSuperview()
    }
    #endif
}
