import Foundation

/// Responsive card layout tier shared across engine and SDKs (pt / CSS px).
public enum GravityCardLayoutTier: String, Sendable, Equatable {
    case wide
    case medium
    case narrow
}

/// Shared responsive card breakpoints (pt / CSS px) across engine and SDKs.
public enum GravityCardLayout {
    public static let wideBreakpoint: Double = 480
    public static let mediumBreakpoint: Double = 380

    public static func tier(for width: Double) -> GravityCardLayoutTier {
        guard width.isFinite, width > 0 else { return .medium }
        if width >= wideBreakpoint { return .wide }
        if width >= mediumBreakpoint { return .medium }
        return .narrow
    }

    public static func isWide(width: Double) -> Bool {
        tier(for: width) == .wide
    }
}

/// Controls whether the engine fills every declared placement (`all`) or selects
/// the best candidate placement(s) automatically (`auto`).
public enum PlacementSelectionMode: String, Sendable, Equatable {
    case all
    case auto
}

/// Container dimensions in points (logical CSS px) for pixel-accurate copy budgets.
public struct SlotSize: Sendable, Equatable {
    public let width: Int?
    public let height: Int?
    public let maxHeight: Int?

    public init(width: Int? = nil, height: Int? = nil, maxHeight: Int? = nil) {
        self.width = width
        self.height = height
        self.maxHeight = maxHeight
    }

    func merged(with defaults: SlotSize?) -> SlotSize {
        SlotSize(
            width: width ?? defaults?.width,
            height: height ?? defaults?.height,
            maxHeight: maxHeight ?? defaults?.maxHeight
        )
    }

    func toDict() -> [String: Any]? {
        var dict: [String: Any] = [:]
        if let width, width > 0 { dict["width"] = width }
        if let height, height > 0 { dict["height"] = height }
        if let maxHeight, maxHeight > 0 { dict["maxHeight"] = maxHeight }
        return dict.isEmpty ? nil : dict
    }
}

/// Host typography metrics for pixel-accurate copy budgets.
public struct TextMetrics: Sendable, Equatable {
    public let fontFamily: String?
    public let fontSize: Double?

    public init(fontFamily: String? = nil, fontSize: Double? = nil) {
        self.fontFamily = fontFamily
        self.fontSize = fontSize
    }

    func merged(with defaults: TextMetrics?) -> TextMetrics {
        TextMetrics(
            fontFamily: fontFamily ?? defaults?.fontFamily,
            fontSize: fontSize ?? defaults?.fontSize
        )
    }

    func toDict() -> [String: Any]? {
        var dict: [String: Any] = [:]
        if let fontFamily, !fontFamily.isEmpty { dict["fontFamily"] = fontFamily }
        if let fontSize, fontSize.isFinite, fontSize >= 10, fontSize <= 32 {
            dict["fontSize"] = (fontSize * 10).rounded() / 10
        }
        return dict.isEmpty ? nil : dict
    }
}

/// An ad placement slot in your UI.
public struct Placement: Sendable {
    public let placement: String
    public let placementId: String
    public let maxAdTextChars: Int?
    public let units: [String]?
    public let supportsPromptAction: Bool?
    public let slot: SlotSize?
    public let text: TextMetrics?

    public init(
        placement: String,
        placementId: String,
        maxAdTextChars: Int? = nil,
        units: [String]? = nil,
        supportsPromptAction: Bool? = nil,
        slot: SlotSize? = nil,
        text: TextMetrics? = nil
    ) {
        self.placement = placement
        self.placementId = placementId
        self.maxAdTextChars = maxAdTextChars
        self.units = units
        self.supportsPromptAction = supportsPromptAction
        self.slot = slot
        self.text = text
    }

    /// Below the AI response — the most common slot.
    public static func belowResponse(
        id: String = "main",
        maxAdTextChars: Int? = nil,
        units: [String]? = nil,
        supportsPromptAction: Bool? = nil,
        slot: SlotSize? = nil,
        text: TextMetrics? = nil
    ) -> Placement {
        Placement(
            placement: "below_response",
            placementId: id,
            maxAdTextChars: maxAdTextChars,
            units: units,
            supportsPromptAction: supportsPromptAction,
            slot: slot,
            text: text
        )
    }

    public static func inlineResponse(
        id: String = "main",
        maxAdTextChars: Int? = nil,
        units: [String]? = nil,
        supportsPromptAction: Bool? = nil,
        slot: SlotSize? = nil,
        text: TextMetrics? = nil
    ) -> Placement {
        Placement(
            placement: "inline_response",
            placementId: id,
            maxAdTextChars: maxAdTextChars,
            units: units,
            supportsPromptAction: supportsPromptAction,
            slot: slot,
            text: text
        )
    }

    public static func aboveResponse(
        id: String = "main",
        maxAdTextChars: Int? = nil,
        units: [String]? = nil,
        supportsPromptAction: Bool? = nil,
        slot: SlotSize? = nil,
        text: TextMetrics? = nil
    ) -> Placement {
        Placement(
            placement: "above_response",
            placementId: id,
            maxAdTextChars: maxAdTextChars,
            units: units,
            supportsPromptAction: supportsPromptAction,
            slot: slot,
            text: text
        )
    }

    func toDict(
        supportsPromptAction publisherSupportsPromptAction: Bool = false,
        defaultSlot: SlotSize? = nil,
        defaultText: TextMetrics? = nil
    ) -> [String: Any] {
        var dict: [String: Any] = ["placement": placement, "placement_id": placementId]
        if let maxAdTextChars { dict["max_ad_text_chars"] = maxAdTextChars }
        if let units { dict["units"] = units }
        if publisherSupportsPromptAction && supportsPromptAction == true {
            dict["supportsPromptAction"] = true
        }
        let effectiveSlot = slot?.merged(with: defaultSlot) ?? defaultSlot
        if let slotDict = effectiveSlot?.toDict() {
            dict["slot"] = slotDict
        }
        let effectiveText = text?.merged(with: defaultText) ?? defaultText
        if let textDict = effectiveText?.toDict() {
            dict["text"] = textDict
        }
        return dict
    }
}
