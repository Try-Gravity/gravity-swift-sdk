#if canImport(SwiftUI) && canImport(UIKit) && (os(iOS) || os(tvOS))
import SwiftUI

private struct AdFrameKey: PreferenceKey {
    static var defaultValue: CGRect = .zero
    static func reduce(value: inout CGRect, nextValue: () -> CGRect) {
        value = nextValue()
    }
}

/// UIKit twin of the ad's frame: it knows its hosting window and the clips
/// above it (clipping views such as scroll views, and layer masks, which is
/// how SwiftUI's `.clipped()`/`.clipShape` reach a hosted platform view),
/// which SwiftUI's global frame does not. A clip it can't measure makes the
/// ad count as not viewable.
final class AdProbeView: UIView {
    var onRefresh: (() -> Void)?
    var isPolling = true { didSet { updatePollTimer() } }
    private var pollTimer: Timer?

    override func didMoveToWindow() {
        super.didMoveToWindow()
        updatePollTimer()
        onRefresh?()
    }

    // Ancestors can resize or clip without moving the ad, which SwiftUI
    // reports nothing for, so sample while the ad is in a window and has not
    // yet counted.
    private func updatePollTimer() {
        pollTimer?.invalidate()
        pollTimer = nil
        if window != nil && isPolling {
            let timer = Timer(timeInterval: Viewability.pollInterval, repeats: true) { [weak self] _ in
                self?.onRefresh?()
            }
            RunLoop.main.add(timer, forMode: .common)
            pollTimer = timer
        }
    }

    deinit { pollTimer?.invalidate() }

    var measurement: (fraction: Double, isMeasurable: Bool) {
        guard let window else { return (0, false) }
        var clips: [ViewClip] = []
        var ancestor: UIView? = self
        while let view = ancestor, view !== window {
            if view.isHidden || view.alpha <= 0.01 { clips.append(.rect(.null)) }
            if view.clipsToBounds {
                let rect = view.convert(view.bounds, to: window)
                let radius = view.layer.cornerRadius
                if radius > 0 && view.layer.maskedCorners != [.layerMinXMinYCorner, .layerMaxXMinYCorner, .layerMinXMaxYCorner, .layerMaxXMaxYCorner] {
                    clips.append(.unmeasurable)
                } else if radius > 0 {
                    let path = UIBezierPath(roundedRect: view.bounds, cornerRadius: radius)
                    clips.append(.shape(bounds: rect) { path.contains(view.convert($0, from: window)) })
                } else {
                    clips.append(.rect(rect))
                }
            }
            if let mask = view.layer.mask {
                let frame = mask.frame
                if frame.isEmpty || frame.isInfinite {
                    clips.append(.unmeasurable)
                } else if let shape = mask as? CAShapeLayer {
                    guard let path = shape.path else {
                        clips.append(.unmeasurable)
                        ancestor = view.superview
                        continue
                    }
                    let rule: CGPathFillRule = shape.fillRule == .evenOdd ? .evenOdd : .winding
                    clips.append(.shape(bounds: view.convert(frame, to: window)) {
                        let point = view.convert($0, from: window)
                        return path.contains(
                            CGPoint(x: point.x - frame.minX, y: point.y - frame.minY), using: rule
                        )
                    })
                } else if mask.contents == nil && mask.sublayers == nil && mask.cornerRadius == 0 {
                    clips.append(.rect(view.convert(frame, to: window)))
                } else {
                    clips.append(.unmeasurable)
                }
            }
            ancestor = view.superview
        }
        let fraction = ViewabilityTracker.visibleFraction(
            of: convert(bounds, to: window), in: window.bounds, clippedBy: clips
        )
        return (fraction, ViewabilityTracker.isMeasurable(clips))
    }
}

private final class AdProbeBox {
    weak var view: AdProbeView?
}

private struct AdProbe: UIViewRepresentable {
    let box: AdProbeBox
    let isPolling: Bool
    let onRefresh: () -> Void

    func makeUIView(context: Context) -> AdProbeView {
        let view = AdProbeView()
        view.isUserInteractionEnabled = false
        box.view = view
        return view
    }

    func updateUIView(_ view: AdProbeView, context: Context) {
        view.onRefresh = onRefresh
        view.isPolling = isPolling
    }
}

private struct ViewabilityModifier: ViewModifier {
    let ad: AdResponse
    let gravity: Gravity

    @State private var observation = ViewabilityObservation()
    @State private var probe = AdProbeBox()
    @State private var isPolling = true
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        content
            .background(
                GeometryReader { proxy in
                    Color.clear.preference(key: AdFrameKey.self, value: proxy.frame(in: .global))
                }
            )
            .background(AdProbe(box: probe, isPolling: isPolling, onRefresh: refreshVisibleFraction))
            .onPreferenceChange(AdFrameKey.self) { _ in refreshVisibleFraction() }
            .task(id: ad.impUrl) {
                observation.setAd(ad, gravity: gravity)
                isPolling = observation.isPolling
            }
            .task(id: scenePhase) { observation.tracker.isActive = scenePhase == .active }
            .onAppear { observation.tracker.isAttached = true }
            .onDisappear { observation.tracker.isAttached = false }
    }

    // Keep sampling after `viewable` until `measured` has gone out, since the
    // billed pixel can land after the dwell completes (for example during a
    // drag). Until the pixel lands that wait is only a set lookup per tick, with
    // no view-tree walk. Once it has, one measurability check ends the polling;
    // a clip that becomes measurable later is picked up by the next preference
    // change or window move.
    private func refreshVisibleFraction() {
        isPolling = observation.refresh { probe.view?.measurement }
    }
}

extension View {
    /// Shadow-measures MRC viewability for `ad`: sends the `measured` beacon once
    /// the billed pixel has fired and the ad's visibility is measurable, and
    /// `viewable` once at least 50% has been in view for 1 continuous second
    /// while the scene is active. It never changes when the pixel fires.
    func trackViewability(of ad: AdResponse, gravity: Gravity) -> some View {
        modifier(ViewabilityModifier(ad: ad, gravity: gravity))
    }
}
#elseif canImport(SwiftUI) && canImport(AppKit) && os(macOS)
import AppKit
import QuartzCore
import SwiftUI

private struct AdFrameKey: PreferenceKey {
    static var defaultValue: CGRect = .zero
    static func reduce(value: inout CGRect, nextValue: () -> CGRect) {
        value = nextValue()
    }
}

/// AppKit twin of the ad's frame for macOS MRC viewability measurement.
final class AdProbeView: NSView {
    var onRefresh: (() -> Void)?
    var isPolling = true { didSet { updatePollTimer() } }
    private var pollTimer: Timer?

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        updatePollTimer()
        onRefresh?()
    }

    private func updatePollTimer() {
        pollTimer?.invalidate()
        pollTimer = nil
        if window != nil && isPolling {
            let timer = Timer(timeInterval: Viewability.pollInterval, repeats: true) { [weak self] _ in
                self?.onRefresh?()
            }
            RunLoop.main.add(timer, forMode: .common)
            pollTimer = timer
        }
    }

    deinit { pollTimer?.invalidate() }

    private static func isWindowVisible(_ window: NSWindow) -> Bool {
        window.isVisible
            && !window.isMiniaturized
            && window.occlusionState.contains(.visible)
            && !(NSApp?.isHidden ?? false)
    }

    static func viewClipsToBounds(_ view: NSView) -> Bool {
        if view is NSClipView || view.layer?.masksToBounds == true {
            return true
        }
        if #available(macOS 14.0, *) {
            return view.clipsToBounds
        }
        return false
    }

    static func measure(
        view probe: NSView,
        in viewport: CGRect,
        windowVisible: Bool
    ) -> (fraction: Double, isMeasurable: Bool) {
        guard windowVisible else { return (0, true) }
        var clips: [ViewClip] = []
        var ancestor: NSView? = probe
        while let view = ancestor {
            if view.isHidden || view.alphaValue <= 0.01 {
                clips.append(.rect(.null))
            }
            if viewClipsToBounds(view) {
                let rect = view.convert(view.bounds, to: nil)
                let radius = view.layer?.cornerRadius ?? 0
                let allCorners: CACornerMask = [
                    .layerMinXMinYCorner,
                    .layerMaxXMinYCorner,
                    .layerMinXMaxYCorner,
                    .layerMaxXMaxYCorner,
                ]
                if radius > 0, let masked = view.layer?.maskedCorners, masked != allCorners {
                    clips.append(.unmeasurable)
                } else if radius > 0, view.bounds.width > 0, view.bounds.height > 0 {
                    let clamped = min(radius, view.bounds.width / 2, view.bounds.height / 2)
                    let path = CGPath(
                        roundedRect: view.bounds,
                        cornerWidth: clamped,
                        cornerHeight: clamped,
                        transform: nil
                    )
                    clips.append(.shape(bounds: rect) { path.contains(view.convert($0, from: nil)) })
                } else {
                    clips.append(.rect(rect))
                }
            }
            if let mask = view.layer?.mask {
                let frame = mask.frame
                if frame.isEmpty || frame.isInfinite {
                    clips.append(.unmeasurable)
                } else if let shape = mask as? CAShapeLayer {
                    guard let path = shape.path else {
                        clips.append(.unmeasurable)
                        ancestor = view.superview
                        continue
                    }
                    let rule: CGPathFillRule = shape.fillRule == .evenOdd ? .evenOdd : .winding
                    clips.append(.shape(bounds: view.convert(frame, to: nil)) {
                        let point = view.convert($0, from: nil)
                        return path.contains(
                            CGPoint(x: point.x - frame.minX, y: point.y - frame.minY),
                            using: rule
                        )
                    })
                } else if mask.contents == nil && mask.sublayers == nil && mask.cornerRadius == 0 {
                    clips.append(.rect(view.convert(frame, to: nil)))
                } else {
                    clips.append(.unmeasurable)
                }
            }
            ancestor = view.superview
        }
        let fraction = ViewabilityTracker.visibleFraction(
            of: probe.convert(probe.bounds, to: nil),
            in: viewport,
            clippedBy: clips
        )
        return (fraction, ViewabilityTracker.isMeasurable(clips))
    }

    var measurement: (fraction: Double, isMeasurable: Bool) {
        guard let window else { return (0, false) }
        let viewport = window.contentView.map { $0.convert($0.bounds, to: nil) }
            ?? CGRect(origin: .zero, size: window.frame.size)
        return Self.measure(view: self, in: viewport, windowVisible: Self.isWindowVisible(window))
    }
}

private final class AdProbeBox {
    weak var view: AdProbeView?
}

private struct AdProbe: NSViewRepresentable {
    let box: AdProbeBox
    let isPolling: Bool
    let onRefresh: () -> Void

    func makeNSView(context: Context) -> AdProbeView {
        let view = AdProbeView()
        box.view = view
        return view
    }

    func updateNSView(_ view: AdProbeView, context: Context) {
        view.onRefresh = onRefresh
        view.isPolling = isPolling
    }

    static func dismantleNSView(_ view: AdProbeView, coordinator: ()) {
        view.isPolling = false
        view.onRefresh = nil
    }
}

private struct ViewabilityModifier: ViewModifier {
    let ad: AdResponse
    let gravity: Gravity

    @State private var observation = ViewabilityObservation()
    @State private var probe = AdProbeBox()
    @State private var isPolling = true
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        content
            .background(
                GeometryReader { proxy in
                    Color.clear.preference(key: AdFrameKey.self, value: proxy.frame(in: .global))
                }
            )
            .background(AdProbe(box: probe, isPolling: isPolling, onRefresh: refreshVisibleFraction))
            .onPreferenceChange(AdFrameKey.self) { _ in refreshVisibleFraction() }
            .task(id: ad.impUrl) {
                observation.setAd(ad, gravity: gravity)
                isPolling = observation.isPolling
            }
            .task(id: scenePhase) { observation.tracker.isActive = scenePhase == .active }
            .onAppear { observation.tracker.isAttached = true }
            .onDisappear { observation.tracker.isAttached = false }
    }

    private func refreshVisibleFraction() {
        isPolling = observation.refresh { probe.view?.measurement }
    }
}

extension View {
    func trackViewability(of ad: AdResponse, gravity: Gravity) -> some View {
        modifier(ViewabilityModifier(ad: ad, gravity: gravity))
    }
}

@MainActor
struct NativeImpressionProbe: NSViewRepresentable {
    let ad: AdResponse
    let gravity: Gravity

    final class Probe: NSView {
        var timer: Timer?
        var visible: (() -> Void)?
        private var trackedImpUrl: String?
        private var hasFired = false

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stopPolling()
            guard window != nil, !hasFired else { return }
            startPolling()
        }

        func configure(impUrl: String?, onVisible: @escaping () -> Void) {
            if trackedImpUrl != impUrl {
                trackedImpUrl = impUrl
                hasFired = false
            }
            guard !hasFired else { return }
            visible = onVisible
            startPolling()
        }

        func startPolling() {
            guard window != nil, !hasFired, timer == nil else { return }
            let t = Timer(timeInterval: 0.2, repeats: true) { [weak self] _ in
                Task { @MainActor in self?.check() }
            }
            RunLoop.main.add(t, forMode: .common)
            timer = t
            check()
        }

        func stopPolling() {
            timer?.invalidate()
            timer = nil
        }

        deinit { timer?.invalidate() }

        func isEligibleToFire(in viewport: CGRect, windowVisible: Bool) -> Bool {
            guard windowVisible, bounds.width > 0, bounds.height > 0 else { return false }
            var rect = convert(bounds, to: nil).intersection(viewport)
            var ancestor: NSView? = self
            while let view = ancestor {
                if view.isHidden || view.alphaValue <= 0.01 { return false }
                if AdProbeView.viewClipsToBounds(view) {
                    rect = rect.intersection(view.convert(view.bounds, to: nil))
                }
                ancestor = view.superview
            }
            return !rect.isNull && rect.width * rect.height >= bounds.width * bounds.height * 0.5
        }

        func check() {
            guard !hasFired, let window else { return }
            let viewport = window.contentView.map { $0.convert($0.bounds, to: nil) }
                ?? CGRect(origin: .zero, size: window.frame.size)
            let windowVisible = window.isVisible
                && !window.isMiniaturized
                && window.occlusionState.contains(.visible)
                && !(NSApp?.isHidden ?? false)
            if isEligibleToFire(in: viewport, windowVisible: windowVisible) {
                hasFired = true
                let callback = visible
                visible = nil
                stopPolling()
                callback?()
            }
        }
    }

    func makeNSView(context: Context) -> Probe {
        let view = Probe()
        view.configure(impUrl: ad.impUrl) { gravity.trackImpression(ad) }
        return view
    }

    func updateNSView(_ view: Probe, context: Context) {
        view.configure(impUrl: ad.impUrl) { gravity.trackImpression(ad) }
    }

    static func dismantleNSView(_ view: Probe, coordinator: ()) {
        view.stopPolling()
        view.visible = nil
    }
}
#endif
