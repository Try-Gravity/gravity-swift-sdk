import Foundation
#if canImport(SwiftUI)
import SwiftUI
#endif

/// Segments of an inline text ad with the brand name hyperlinked (no card/box).
public struct InlineAdParts: Equatable, Sendable {
    public let before: String
    public let linkText: String
    public let after: String
    public let url: URL?
    public let label: String?

    public init(before: String, linkText: String, after: String, url: URL?, label: String?) {
        self.before = before
        self.linkText = linkText
        self.after = after
        self.url = url
        self.label = label
    }
}

/// Pure helpers for formatting inline text ads across Apple platforms.
public enum GravityInlineAdFormat {
    /// Split an ad into inline text segments so only the brand name is hyperlinked.
    public static func split(
        _ ad: AdResponse?,
        showLabel: Bool = true,
        labelText: String = "Sponsored"
    ) -> InlineAdParts? {
        guard let ad else { return nil }
        let text = (ad.adText ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }

        let url = safeHttpURL(ad.clickUrl ?? ad.url)
        let trimmedLabel = labelText.trimmingCharacters(in: .whitespacesAndNewlines)
        let label = showLabel ? (trimmedLabel.isEmpty ? "Sponsored" : trimmedLabel) : nil
        let brand = (ad.brandName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)

        if !brand.isEmpty {
            if let range = brandMatchRange(brand: brand, in: text) {
                return InlineAdParts(
                    before: String(text[..<range.lowerBound]),
                    linkText: String(text[range]),
                    after: String(text[range.upperBound...]),
                    url: url,
                    label: label
                )
            }
            return InlineAdParts(
                before: "",
                linkText: brand,
                after: ": \(text)",
                url: url,
                label: label
            )
        }

        return InlineAdParts(before: "", linkText: text, after: "", url: url, label: label)
    }

    /// Format an ad as a single inline Markdown sentence with `[Brand](clickUrl)`.
    public static func markdown(
        _ ad: AdResponse?,
        showLabel: Bool = true,
        labelText: String = "Sponsored"
    ) -> String {
        guard let parts = split(ad, showLabel: showLabel, labelText: labelText) else {
            return ""
        }
        let linked: String
        if let url = parts.url {
            let escapedText = parts.linkText
                .replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "[", with: "\\[")
                .replacingOccurrences(of: "]", with: "\\]")
            let escapedURL = url.absoluteString
                .replacingOccurrences(of: "(", with: "%28")
                .replacingOccurrences(of: ")", with: "%29")
            linked = "[\(escapedText)](\(escapedURL))"
        } else {
            linked = parts.linkText
        }
        let body = "\(parts.before)\(linked)\(parts.after)"
        guard let label = parts.label else { return body }
        return "\(body) *(\(label))*"
    }

    /// Build an `AttributedString` with the brand name hyperlinked for inline SwiftUI `Text`.
    @available(iOS 15, macOS 12, tvOS 15, watchOS 8, *)
    public static func attributedString(
        for ad: AdResponse?,
        prefix: String? = nil,
        separator: String = " ",
        showLabel: Bool = true,
        labelText: String = "Sponsored"
    ) -> AttributedString {
        var result = AttributedString()
        let hasPrefix = prefix.map { !$0.isEmpty } ?? false
        if let prefix, !prefix.isEmpty {
            result.append(AttributedString(prefix))
        }
        guard let parts = split(ad, showLabel: showLabel, labelText: labelText) else {
            return result
        }
        if hasPrefix {
            result.append(AttributedString(separator))
        }
        if !parts.before.isEmpty {
            result.append(AttributedString(parts.before))
        }
        var linkSegment = AttributedString(parts.linkText)
        if let url = parts.url {
            linkSegment.link = url
            #if canImport(SwiftUI)
            linkSegment.underlineStyle = .single
            #endif
        }
        result.append(linkSegment)
        if !parts.after.isEmpty {
            result.append(AttributedString(parts.after))
        }
        if let label = parts.label {
            result.append(AttributedString(" (\(label))"))
        }
        return result
    }

    private static func safeHttpURL(_ raw: String?) -> URL? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              (scheme == "https" || scheme == "http"),
              url.host != nil else {
            return nil
        }
        return url
    }

    private static func brandMatchRange(brand: String, in text: String) -> Range<String.Index>? {
        let escaped = NSRegularExpression.escapedPattern(for: brand)
        if let regex = try? NSRegularExpression(pattern: "\\b\(escaped)\\b", options: .caseInsensitive),
           let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
           let range = Range(match.range, in: text) {
            return range
        }
        return text.range(of: brand, options: .caseInsensitive)
    }
}

#if canImport(SwiftUI) && canImport(UIKit) && (os(iOS) || os(tvOS))
import SwiftUI
import UIKit

/// Plain inline text ad for SwiftUI — no card, border, or box.
///
/// Renders as plain `Text` with only the brand name hyperlinked and automatic
/// viewability/impression tracking. When `prefix` is provided, it renders directly
/// above the sponsored text so impression and viewability bounds measure only the ad.
@MainActor
public struct GravityInlineAd: View {
    private let ad: AdResponse?
    private let gravity: Gravity
    private let prefix: String?
    private let separator: String
    private let showLabel: Bool
    private let labelText: String

    public init(
        ad: AdResponse?,
        gravity: Gravity,
        prefix: String? = nil,
        separator: String = " ",
        showLabel: Bool = true,
        labelText: String = "Sponsored"
    ) {
        self.ad = ad
        self.gravity = gravity
        self.prefix = prefix
        self.separator = separator
        self.showLabel = showLabel
        self.labelText = labelText
    }

    public var body: some View {
        let hasAd = ad != nil && GravityInlineAdFormat.split(ad, showLabel: showLabel, labelText: labelText) != nil
        let adAttributed = GravityInlineAdFormat.attributedString(
            for: ad,
            prefix: nil,
            separator: separator,
            showLabel: showLabel,
            labelText: labelText
        )
        Group {
            if let ad, hasAd {
                let adText = Text(adAttributed)
                    .environment(\.openURL, OpenURLAction { url in
                        if gravity.handleDeeplinkClick(ad, url: url) {
                            return .handled
                        }
                        return .systemAction
                    })
                    .background(NativeImpressionProbe(ad: ad, gravity: gravity).allowsHitTesting(false))
                    .trackViewability(of: ad, gravity: gravity)

                if let prefix, !prefix.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(prefix)
                        adText
                    }
                } else {
                    adText
                }
            } else if let prefix, !prefix.isEmpty {
                Text(prefix)
            }
        }
    }
}
#endif
