#if canImport(SwiftUI) && canImport(UIKit) && (os(iOS) || os(tvOS))
import SwiftUI
import UIKit

/// A SwiftUI view that renders a Gravity ad with automatic impression tracking.
///
/// ```swift
/// GravityAdView(ad: ad, gravity: gravity, sessionId: sessionId)
/// ```
///
/// Fires the impression pixel the first time it appears on screen
/// and routes clicks through the tracked `clickUrl`.
@MainActor
public struct GravityAdView: View {
    private let ad: AdResponse
    private let gravity: Gravity
    private let sessionId: String
    private let showFeedback: Bool
    private let enableFrames: Bool
    private let frameLayout: FrameLayout
    private let frameSizeBudget: FrameSizeBudget
    private let onPrompt: PromptActionHandler?
    @Environment(\.colorScheme) private var colorScheme
    @State private var frameHeight: CGFloat = 160
    @State private var cardWidth: CGFloat = UIScreen.main.bounds.width
    @State private var execution = PromptExecution()

    @State private var feedbackSent = false

    public init(
        ad: AdResponse,
        gravity: Gravity,
        sessionId: String,
        showFeedback: Bool = true,
        enableFrames: Bool = true,
        frameLayout: FrameLayout = .auto,
        frameSizeBudget: FrameSizeBudget = FrameSizeBudget(),
        onPrompt: PromptActionHandler? = nil
    ) {
        self.ad = ad
        self.gravity = gravity
        self.sessionId = sessionId
        self.showFeedback = showFeedback
        self.enableFrames = enableFrames
        self.frameLayout = frameLayout
        self.frameSizeBudget = frameSizeBudget
        self.onPrompt = onPrompt
        if let frame = FrameSelection.select(ad) {
            let reserved = frame.size?.resolve(width: 0, viewport: Double(UIScreen.main.bounds.height), budget: frameSizeBudget, override: frameLayout).height ?? frame.height
            _frameHeight = State(initialValue: CGFloat(reserved))
        }
    }

    init(ad: AdResponse, gravity: Gravity, sessionId: String,
         onPrompt: PromptActionHandler?, execution: PromptExecution) {
        self.init(ad: ad, gravity: gravity, sessionId: sessionId, onPrompt: onPrompt)
        _execution = State(initialValue: execution)
    }

    private var actionIdentity: Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        var identity = (try? encoder.encode([ad.id, ad.clickUrl ?? ""])) ?? Data()
        if let action = ad.action { identity.append((try? encoder.encode(action)) ?? Data()) }
        return identity
    }

    public var body: some View {
        Group {
            #if os(iOS)
            if enableFrames, let frame = FrameSelection.select(ad) {
                FrameAdapter(ad: ad, gravity: gravity, sessionId: sessionId,
                             theme: colorScheme == .dark ? "dark" : "light", layout: frameLayout,
                             budget: frameSizeBudget, onPrompt: onPrompt, height: $frameHeight)
                    .frame(maxWidth: frame.overlay ? 420 : .infinity)
                    .frame(height: frameHeight)
                    .frame(maxWidth: .infinity, alignment: frame.overlay ? .trailing : .leading)
            } else if ad.promptAction != nil && onPrompt != nil {
                nativeCard
            } else if RendererSpec.renderableSpec(for: ad) != nil {
                SpecAdView(ad: ad, gravity: gravity, sessionId: sessionId, showFeedback: showFeedback)
            } else {
                nativeCard
            }
            #else
            nativeCard
            #endif
        }
        .id(ad.id)
        .onChange(of: actionIdentity) { _ in execution.invalidate() }
        .onDisappear { execution.invalidate() }
        .trackViewability(of: ad, gravity: gravity)
    }

    private func activate() {
        execution.activate(ad: ad, handler: onPrompt, frame: false, open: { [ad, gravity] url in
            if gravity.handleDeeplinkClick(ad, url: url) { return true }
            guard UIApplication.shared.canOpenURL(url) else { return false }
            UIApplication.shared.open(url)
            return true
        }, completion: { _, _ in })
    }

    private var cardTier: GravityCardLayoutTier {
        GravityCardLayout.tier(for: Double(cardWidth))
    }

    private var isWideCard: Bool {
        cardTier == .wide
    }

    private var isNarrowCard: Bool {
        cardTier == .narrow
    }

    private var accessibilityActivationTrait: AccessibilityTraits {
        ad.promptAction != nil && onPrompt != nil ? .isButton : .isLink
    }

    private var brandHeaderRow: some View {
        HStack(spacing: 6) {
            if let faviconURL = ad.favicon, let url = URL(string: faviconURL) {
                AsyncImage(url: url) { image in
                    image.resizable().aspectRatio(contentMode: .fit)
                } placeholder: {
                    Color.gray.opacity(0.2)
                }
                .frame(width: 16, height: 16)
                .clipShape(RoundedRectangle(cornerRadius: 3))
                .accessibilityHidden(true)
            }
            if let brand = ad.brandName {
                Text(brand)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.primary)
            }
            Spacer()
            // Secondary, not tertiary: the disclosure must meet the
            // 4.5:1 text contrast minimum in light and dark mode.
            Text("Sponsored")
                .font(.caption2.weight(.medium))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background(Color.primary.opacity(0.06), in: Capsule())
        }
    }

    private var copyStack: some View {
        VStack(alignment: .leading, spacing: isWideCard ? 2 : 4) {
            if let title = ad.title {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let text = ad.adText {
                Text(text)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    @ViewBuilder
    private var ctaButton: some View {
        if let cta = ad.cta {
            Button {
                activate()
            } label: {
                Text(cta)
                    .font((isNarrowCard ? Font.subheadline : Font.caption).weight(.semibold))
                    .lineLimit(1)
                    .frame(maxWidth: isNarrowCard ? .infinity : nil, minHeight: isNarrowCard ? 44 : 34)
                    .padding(.horizontal, isNarrowCard ? 14 : 12)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(isNarrowCard ? .regular : .small)
            .fixedSize(horizontal: !isNarrowCard, vertical: true)
        }
    }

    @ViewBuilder
    private var feedbackControls: some View {
        if showFeedback && !feedbackSent {
            HStack(spacing: FeedbackHitTarget.spacing) {
                Button {
                    feedbackSent = true
                    gravity.sendFeedback(
                        sessionId: sessionId, ad: ad,
                        sentiment: .thumbsUp
                    )
                } label: {
                    Image(systemName: "hand.thumbsup")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .modifier(FeedbackHitTarget())
                }
                .buttonStyle(.plain)
                .padding(FeedbackHitTarget.layoutInset)
                .accessibilityLabel("Like this ad")

                Button {
                    feedbackSent = true
                    gravity.sendFeedback(
                        sessionId: sessionId, ad: ad,
                        sentiment: .thumbsDown,
                        reasons: ["not_interested"]
                    )
                } label: {
                    Image(systemName: "hand.thumbsdown")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .modifier(FeedbackHitTarget())
                }
                .buttonStyle(.plain)
                .padding(FeedbackHitTarget.layoutInset)
                .accessibilityLabel("Not interested in this ad")
            }
        }
    }

    private var nativeCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            if isWideCard {
                brandHeaderRow
                    .accessibilityElement(children: .combine)
                HStack(alignment: .center, spacing: 16) {
                    copyStack
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityElement(children: .combine)
                        .accessibilityAddTraits(accessibilityActivationTrait)
                        .accessibilityAction { activate() }
                    HStack(spacing: 10) {
                        ctaButton
                        feedbackControls
                    }
                }
            } else {
                // VoiceOver reads the brand, disclosure, title and copy as one
                // element whose activation does what tapping the card does.
                VStack(alignment: .leading, spacing: 8) {
                    brandHeaderRow
                    copyStack
                }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(accessibilityActivationTrait)
                .accessibilityAction { activate() }

                if isNarrowCard {
                    VStack(alignment: .leading, spacing: 8) {
                        ctaButton
                        if showFeedback && !feedbackSent {
                            HStack {
                                Spacer()
                                feedbackControls
                            }
                        }
                    }
                } else {
                    HStack {
                        ctaButton
                        Spacer()
                        feedbackControls
                    }
                }
            }
        }
        .padding(.horizontal, isWideCard ? 16 : (isNarrowCard ? 13 : 14))
        .padding(.vertical, isWideCard ? 14 : 12)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: isNarrowCard ? 11 : 12))
        .overlay(
            RoundedRectangle(cornerRadius: isNarrowCard ? 11 : 12)
                .stroke(Color.primary.opacity(0.09), lineWidth: 1)
        )
        .contentShape(RoundedRectangle(cornerRadius: isNarrowCard ? 11 : 12))
        .onTapGesture {
            activate()
        }
        .background(
            GeometryReader { proxy in
                Color.clear
                    .onAppear {
                        if proxy.size.width > 0 { cardWidth = proxy.size.width }
                    }
                    .onChange(of: proxy.size.width) { newWidth in
                        if newWidth > 0 { cardWidth = newWidth }
                    }
            }
        )
        .background(NativeImpressionProbe(ad: ad, gravity: gravity).allowsHitTesting(false))
    }
}

/// Gives a small feedback glyph Apple's 44x44 pt minimum hit region: the
/// label is padded by `inset` on every side (a 12 pt glyph becomes 44 pt) and
/// the button's negative `layoutInset` gives the padding back, so the row
/// keeps the glyph's own size at every Dynamic Type size. `spacing` keeps
/// neighbouring hit regions from overlapping.
struct FeedbackHitTarget: ViewModifier {
    static let inset: CGFloat = 16
    static let layoutInset: CGFloat = -inset
    static let spacing: CGFloat = 2 * inset

    func body(content: Content) -> some View {
        content
            .padding(Self.inset)
            .contentShape(Rectangle())
    }
}

@MainActor
struct NativeImpressionProbe: UIViewRepresentable {
    let ad: AdResponse
    let gravity: Gravity

    final class Probe: UIView {
        var timer: Timer?
        var visible: (() -> Void)?
        override func didMoveToWindow() {
            super.didMoveToWindow()
            timer?.invalidate()
            guard window != nil else { return }
            timer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in
                Task { @MainActor in self?.check() }
            }
            check()
        }
        func check() {
            guard let window, UIApplication.shared.applicationState == .active, bounds.width > 0, bounds.height > 0 else { return }
            var rect = convert(bounds, to: window).intersection(window.bounds)
            var ancestor: UIView? = self
            while let view = ancestor {
                if view.isHidden || view.alpha <= 0.01 { return }
                if view.clipsToBounds { rect = rect.intersection(view.convert(view.bounds, to: window)) }
                ancestor = view.superview
            }
            if !rect.isNull && rect.width * rect.height >= bounds.width * bounds.height * 0.5 { visible?() }
        }
    }
    func makeUIView(context: Context) -> Probe {
        let view = Probe()
        view.visible = { gravity.trackImpression(ad) }
        return view
    }
    func updateUIView(_ view: Probe, context: Context) { view.visible = { gravity.trackImpression(ad) } }
    static func dismantleUIView(_ view: Probe, coordinator: ()) { view.timer?.invalidate(); view.visible = nil }
}
#endif
