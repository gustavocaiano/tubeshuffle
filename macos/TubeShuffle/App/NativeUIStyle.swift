import AppKit
import SwiftUI

struct NativeUIBounds: PreferenceKey {
    static var defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

extension View {
    func nativeBounds(_ name: String) -> some View {
        background(GeometryReader { geometry in
            Color.clear.preference(key: NativeUIBounds.self, value: [name: geometry.frame(in: .named("native.window"))])
        })
    }
}

// Native equivalents of the web player's charcoal surfaces and white controls.
enum NativeUIStyle {
    static let background = Color(red: 0.031, green: 0.031, blue: 0.027)
    static let secondary = Color.white.opacity(0.58)
    static let border = Color.white.opacity(0.10)
    static let card = Color.white.opacity(0.045)
}

struct NativeCard: ViewModifier {
    var radius: CGFloat = 26
    func body(content: Content) -> some View {
        content.background(NativeUIStyle.card, in: RoundedRectangle(cornerRadius: radius))
            .overlay(RoundedRectangle(cornerRadius: radius).strokeBorder(NativeUIStyle.border, lineWidth: 1))
            .shadow(color: .black.opacity(0.18), radius: 16, y: 8)
    }
}

struct NativeActionStyle: ButtonStyle {
    var prominent = false
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 13, weight: .medium))
            .padding(.horizontal, 14).frame(minHeight: 36)
            .foregroundStyle(prominent ? Color.black : Color.white.opacity(0.88))
            .background(prominent ? Color.white : Color.white.opacity(configuration.isPressed ? 0.14 : 0.065), in: RoundedRectangle(cornerRadius: 11))
            .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(Color.white.opacity(prominent ? 0 : 0.10)))
            .opacity(enabled ? 1 : 0.38)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.96 : 1)
    }
}

enum NativePlaylistLayoutMode: String, CaseIterable {
    case cards
    case list

    var title: String {
        switch self {
        case .cards: return "Cards"
        case .list: return "List"
        }
    }

    var symbol: String {
        switch self {
        case .cards: return "square.grid.2x2"
        case .list: return "list.bullet"
        }
    }
}

struct NativeIconButton: View {
    let symbol: String
    let label: String
    var action: () -> Void
    var body: some View {
        Button(action: action) { Image(systemName: symbol).font(.system(size: 15, weight: .medium)).frame(width: 36, height: 36).contentShape(Rectangle()) }
            .buttonStyle(.plain).help(label).accessibilityLabel(label)
    }
}

/// Compact icon-only button at rest that smoothly expands its label on hover.
/// Always keeps tooltip and accessibility labels so controls stay clean without losing clarity.
struct NativeHoverActionButton: View {
    let symbol: String
    let label: String
    var helpText: String? = nil
    var badge: String? = nil
    var prominent = false
    var active = false
    var destructive = false
    var spinning = false
    var compact = false
    var action: () -> Void
    @State private var hovered = false
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var height: CGFloat { compact ? 30 : 34 }
    private var showsText: Bool { hovered || badge != nil }

    private var foreground: Color {
        if prominent { return .black }
        if destructive { return hovered ? Color(red: 1, green: 0.48, blue: 0.46) : Color.white.opacity(0.76) }
        if active { return .white }
        return Color.white.opacity(hovered ? 0.96 : 0.80)
    }

    private var fill: Color {
        if prominent { return .white }
        if destructive && hovered { return Color.red.opacity(0.18) }
        if active { return Color.white.opacity(hovered ? 0.22 : 0.15) }
        return Color.white.opacity(hovered ? 0.13 : 0.065)
    }

    private var stroke: Color {
        if prominent { return .clear }
        if destructive && hovered { return Color.red.opacity(0.32) }
        if active { return Color.white.opacity(0.24) }
        return Color.white.opacity(hovered ? 0.18 : 0.10)
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: showsText ? 6 : 0) {
                if spinning {
                    ProgressView().controlSize(.small).frame(width: 14, height: 14)
                } else {
                    Image(systemName: symbol)
                        .font(.system(size: compact ? 12 : 13, weight: .semibold))
                        .frame(width: 15)
                }
                if hovered {
                    Text(badge.map { "\(label) · \($0)" } ?? label)
                        .font(.system(size: compact ? 11 : 12, weight: .medium))
                        .lineLimit(1)
                        .fixedSize()
                        .transition(.opacity.combined(with: .move(edge: .leading)))
                } else if let badge {
                    Text(badge)
                        .font(.system(size: 11, weight: .semibold))
                        .lineLimit(1)
                        .fixedSize()
                }
            }
            .padding(.horizontal, showsText ? (compact ? 10 : 12) : 0)
            .frame(minWidth: height, minHeight: height, maxHeight: height)
            .foregroundStyle(foreground)
            .background(fill, in: Capsule())
            .overlay(Capsule().strokeBorder(stroke, lineWidth: 1))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .opacity(enabled ? 1 : 0.36)
        .onHover { inside in
            guard enabled else { hovered = false; return }
            if reduceMotion { hovered = inside }
            else { withAnimation(.spring(response: 0.22, dampingFraction: 0.84)) { hovered = inside } }
        }
        .onChange(of: enabled) { _, isEnabled in if !isEnabled { hovered = false } }
        .help(helpText ?? label)
        .accessibilityLabel(badge.map { "\(label), \($0)" } ?? label)
    }
}

/// Compact pill for segmented icon/label toggles (e.g. Cards/List, Video/Focus).
struct NativeSegmentedOptionButton: View {
    let symbol: String
    let label: String
    let selected: Bool
    var iconOnly = false
    var compact = false
    var action: () -> Void
    @State private var hovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var showsLabel: Bool { !iconOnly || hovered }

    var body: some View {
        Button(action: action) {
            HStack(spacing: showsLabel ? 5 : 0) {
                Image(systemName: symbol)
                    .font(.system(size: compact ? 11 : 12, weight: .medium))
                if showsLabel {
                    Text(label)
                        .font(.system(size: compact ? 11 : 12, weight: .medium))
                        .lineLimit(1)
                        .fixedSize()
                }
            }
            .padding(.horizontal, showsLabel ? (compact ? 9 : 11) : 9)
            .frame(height: compact ? 26 : 30)
            .foregroundStyle(selected ? Color.black : (hovered ? Color.white : NativeUIStyle.secondary))
            .background(selected ? Color.white : Color.white.opacity(hovered ? 0.08 : 0), in: RoundedRectangle(cornerRadius: 8))
            .contentShape(RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain)
        .onHover { inside in
            if reduceMotion { hovered = inside }
            else { withAnimation(.spring(response: 0.22, dampingFraction: 0.84)) { hovered = inside } }
        }
        .help(label)
        .accessibilityLabel(label)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct NativeSwitch: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            HStack(spacing: 8) {
                configuration.label.foregroundStyle(NativeUIStyle.secondary)
                Capsule().fill(Color.white.opacity(configuration.isOn ? 0.90 : 0.18))
                    .frame(width: 28, height: 16)
                    .overlay(Circle().fill(configuration.isOn ? Color.black : Color.white).frame(width: 12, height: 12).offset(x: configuration.isOn ? 6 : -6))
            }.contentShape(Rectangle()).frame(minHeight: 32)
        }.buttonStyle(.plain).accessibilityValue(configuration.isOn ? "On" : "Off")
    }
}

struct NativeArtwork: View {
    let videoID: String
    var thumbnail = ""
    var bundledDemo = false
    var radius: CGFloat = 10

    static func url(thumbnail: String, videoID: String) -> URL? {
        if let url = URL(string: thumbnail), url.scheme == "https", url.host == "i.ytimg.com",
           url.user == nil, url.password == nil { return url }
        guard videoID.range(of: "^[A-Za-z0-9_-]{11}$", options: .regularExpression) != nil else { return nil }
        return URL(string: "https://i.ytimg.com/vi/\(videoID)/hqdefault.jpg")
    }

    private var bundledImage: NSImage? {
        guard bundledDemo, let url = Bundle.main.url(forResource: videoID, withExtension: "jpg", subdirectory: "DemoArtwork") else { return nil }
        return NSImage(contentsOf: url)
    }

    var body: some View {
        GeometryReader { geometry in
            Group {
                if let image = bundledImage {
                    Image(nsImage: image).resizable().scaledToFill()
                } else if let url = Self.url(thumbnail: thumbnail, videoID: videoID) {
                    AsyncImage(url: url) { phase in
                        if let image = phase.image { image.resizable().scaledToFill() }
                        else { fallback }
                    }
                } else { fallback }
            }.frame(width: geometry.size.width, height: geometry.size.height).clipped()
        }
        .clipShape(RoundedRectangle(cornerRadius: radius))
        .overlay(RoundedRectangle(cornerRadius: radius).strokeBorder(Color.white.opacity(0.1)))
        .accessibilityHidden(true)
    }
    private var fallback: some View {
        ZStack { Color.white.opacity(0.06); Image(systemName: "music.note").font(.title3).foregroundStyle(.white.opacity(0.30)) }
    }
}

/// Explicit proposals prevent WKWebView's intrinsic size from widening the window.
/// Short windows reduce the video box; the page scrolls vertically, never horizontally.
struct NativePlayerLayout {
    let contentWidth: CGFloat
    let playerWidth: CGFloat
    let queueWidth: CGFloat
    private(set) var videoHeight: CGFloat = 0
    let horizontal: Bool
    let inset: CGFloat
    let compactChrome: Bool
    let narrow: Bool
    let stage: Bool
    let focus: Bool
    let showArtwork: Bool
    var stageDeckWidth: CGFloat {
        guard stage else { return playerWidth }
        return focus ? min(playerWidth, 460) : playerWidth
    }
    var stackedViewControls: Bool { stageDeckWidth - cardInset * 2 < 260 }
    var stackedVolume: Bool { playerWidth - cardInset * 2 < 360 }
    var cardInset: CGFloat { compactChrome ? 12 : 16 }
    var pageTopInset: CGFloat { if narrow { return 8 }; return compactChrome ? 12 : 24 }
    var sectionSpacing: CGFloat { compactChrome ? 12 : 20 }
    var navigationHeight: CGFloat { if narrow { return 40 }; return compactChrome ? 44 : 54 }
    var headingHeight: CGFloat { if narrow { return 80 }; return compactChrome ? 44 : 60 }
    var viewControlsHeight: CGFloat { if stackedViewControls { return 70 }; return compactChrome ? 34 : 38 }
    var transportHeight: CGFloat {
        if stage { return compactChrome ? 108 : 116 }
        return (compactChrome ? 68 : 80) + (stackedVolume ? 26 : 0)
    }
    var mediaHeight: CGFloat {
        if !focus { return videoHeight }
        if stage { return showArtwork ? 104 : 0 }
        return showArtwork ? 128 : 0
    }
    var deckOverhead: CGFloat {
        if stage {
            // Reserve space for the revealed Stage controls so WKWebView keeps
            // the same 16:9 dimensions across resting and revealed states.
            let spacing = CGFloat((compactChrome ? 10 : 12) * 3)
            return viewControlsHeight + (compactChrome ? 54 : 60) + transportHeight + spacing + cardInset * 2
        }
        return viewControlsHeight + (compactChrome ? 48 : 64) + transportHeight
            + (compactChrome ? 24 : 36) + cardInset * 2
    }
    var deckHeight: CGFloat { mediaHeight + deckOverhead }
    var videoWidth: CGFloat { min(stageDeckWidth - cardInset * 2, videoHeight * 16 / 9) }
    init(width: CGFloat, height: CGFloat, stage: Bool = false, focus: Bool = false, showArtwork: Bool = true, scale: CGFloat = 1) {
        self.stage = stage
        self.focus = focus
        self.showArtwork = showArtwork
        narrow = width < 660
        compactChrome = height < 800 || stage || narrow
        if narrow { inset = 12 } else { inset = width < 900 ? 20 : 28 }
        contentWidth = max(280, min(1240, width - inset * 2))
        horizontal = contentWidth >= 940 && !stage
        queueWidth = horizontal ? min(328, contentWidth * 0.28) : contentWidth
        playerWidth = horizontal ? contentWidth - queueWidth - 20 : contentWidth
        var top = stage ? inset : pageTopInset
        if !stage { top += navigationHeight + headingHeight + sectionSpacing }
        let bottom = stage ? inset + 4 / scale : 8 / scale
        let ideal = (stageDeckWidth - cardInset * 2) * 9 / 16
        let viewportLimit = max(200 / scale, height - top - bottom - deckOverhead)
        videoHeight = min(ideal, viewportLimit)
    }
}

enum NativeInterfaceZoom {
    static let levels: [Double] = [0.8, 0.9, 1, 1.1, 1.25]
    static func clamped(_ value: Double) -> Double {
        guard value.isFinite else { return 1 }
        return min(levels.last!, max(levels.first!, value))
    }
    static func increased(_ value: Double) -> Double { levels.first { $0 > clamped(value) + 0.001 } ?? levels.last! }
    static func decreased(_ value: Double) -> Double { levels.last { $0 < clamped(value) - 0.001 } ?? levels.first! }
}

private struct NativeZoomKey: FocusedValueKey { typealias Value = Binding<Double> }
extension FocusedValues {
    var nativeInterfaceZoom: Binding<Double>? {
        get { self[NativeZoomKey.self] }
        set { self[NativeZoomKey.self] = newValue }
    }
}

struct NativeZoomCommands: Commands {
    @FocusedBinding(\.nativeInterfaceZoom) private var zoom
    var body: some Commands {
        CommandGroup(after: .toolbar) {
            Button("Zoom In") { if let zoom { self.zoom = NativeInterfaceZoom.increased(zoom) } }
                .keyboardShortcut("+", modifiers: .command).disabled(zoom == nil || (zoom ?? 1) >= 1.25)
            Button("Zoom Out") { if let zoom { self.zoom = NativeInterfaceZoom.decreased(zoom) } }
                .keyboardShortcut("-", modifiers: .command).disabled(zoom == nil || (zoom ?? 1) <= 0.8)
            Button("Actual Size") { zoom = 1 }.keyboardShortcut("0", modifiers: .command).disabled(zoom == nil)
        }
    }
}

/// Handles both keyboard layouts with a dedicated + key and Cmd+= / Cmd+Shift+=.
/// The local monitor belongs to this native window; sheets and other windows pass through.
struct NativeZoomKeyboard: NSViewRepresentable {
    @Binding var zoom: Double
    func makeNSView(context: Context) -> NativeZoomKeyView { NativeZoomKeyView() }
    func updateNSView(_ view: NativeZoomKeyView, context: Context) {
        view.changeZoom = { action in
            switch action {
            case .increase: zoom = NativeInterfaceZoom.increased(zoom)
            case .decrease: zoom = NativeInterfaceZoom.decreased(zoom)
            case .reset: zoom = 1
            }
        }
    }
    static func dismantleNSView(_ view: NativeZoomKeyView, coordinator: ()) { view.removeMonitor() }
}

final class NativeZoomKeyView: NSView {
    enum Action { case increase, decrease, reset }
    var changeZoom: ((Action) -> Void)?
    private var monitor: Any?
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        removeMonitor()
        guard window != nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, let window = self.window, event.window === window,
                  window.attachedSheet == nil, let action = Self.action(for: event) else { return event }
            self.changeZoom?(action)
            return nil
        }
    }
    static func action(for event: NSEvent) -> Action? {
        let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
        guard modifiers == .command || modifiers == [.command, .shift] else { return nil }
        switch event.charactersIgnoringModifiers {
        case "+", "=": return .increase
        case "-": return .decrease
        case "0" where modifiers == .command: return .reset
        default: return nil
        }
    }
    func removeMonitor() { if let monitor { NSEvent.removeMonitor(monitor) }; monitor = nil }
    deinit { if let monitor { NSEvent.removeMonitor(monitor) } }
}

func nativeTimeLabel(_ seconds: Double) -> String {
    let value = Int(max(0, seconds.isFinite ? seconds : 0))
    return String(format: "%d:%02d", value / 60, value % 60)
}

/// Tracks window focus and pointer hover (including when the window is unfocused
/// on the side) so Stage mode reveals controls on hover or app focus.
struct NativeWindowInteractionObserver: NSViewRepresentable {
    let active: Bool
    @Binding var hovered: Bool
    @Binding var focused: Bool

    func makeNSView(context: Context) -> NativeWindowInteractionView {
        let view = NativeWindowInteractionView()
        view.onChange = { isHovered, isFocused in
            if hovered != isHovered { hovered = isHovered }
            if focused != isFocused { focused = isFocused }
        }
        view.isActive = active
        return view
    }

    func updateNSView(_ view: NativeWindowInteractionView, context: Context) {
        view.onChange = { isHovered, isFocused in
            if hovered != isHovered { hovered = isHovered }
            if focused != isFocused { focused = isFocused }
        }
        view.setActive(active)
    }

    static func dismantleNSView(_ view: NativeWindowInteractionView, coordinator: ()) {
        view.detach()
    }
}

final class NativeWindowInteractionView: NSView {
    var onChange: ((_ hovered: Bool, _ focused: Bool) -> Void)?
    var isActive = false
    private weak var observedWindow: NSWindow?
    private var trackingArea: NSTrackingArea?

    func setActive(_ active: Bool) {
        guard isActive != active else {
            if active, observedWindow !== window { reattach() }
            return
        }
        isActive = active
        if active { reattach() }
        else { detach() }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if isActive { reattach() }
        else { detach() }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let area = trackingArea {
            removeTrackingArea(area)
            trackingArea = nil
        }
        guard isActive, window != nil else { return }
        let area = NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    private func reattach() {
        detach()
        guard isActive, let window else { return }
        observedWindow = window
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(handleWindowOrAppChange(_:)),
                           name: NSWindow.didBecomeKeyNotification, object: window)
        center.addObserver(self, selector: #selector(handleWindowOrAppChange(_:)),
                           name: NSWindow.didResignKeyNotification, object: window)
        center.addObserver(self, selector: #selector(handleWindowOrAppChange(_:)),
                           name: NSWindow.didResizeNotification, object: window)
        center.addObserver(self, selector: #selector(handleWindowOrAppChange(_:)),
                           name: NSApplication.didBecomeActiveNotification, object: NSApplication.shared)
        center.addObserver(self, selector: #selector(handleWindowOrAppChange(_:)),
                           name: NSApplication.didResignActiveNotification, object: NSApplication.shared)
        updateTrackingAreas()
        DispatchQueue.main.async { [weak self] in
            self?.syncState()
        }
    }

    @objc private func handleWindowOrAppChange(_ notification: Notification) {
        syncState()
    }

    override func mouseEntered(with event: NSEvent) {
        guard isActive else { return }
        onChange?(true, currentFocused())
    }

    override func mouseExited(with event: NSEvent) {
        guard isActive else { return }
        onChange?(false, currentFocused())
    }

    private func currentFocused() -> Bool {
        guard let window = observedWindow ?? self.window else { return false }
        return (window.isKeyWindow || window.attachedSheet != nil) && NSApplication.shared.isActive
    }

    private func isPointerOverWindow(_ window: NSWindow) -> Bool {
        guard let contentView = window.contentView else { return false }
        let location = contentView.convert(window.mouseLocationOutsideOfEventStream, from: nil)
        guard contentView.bounds.contains(location) else { return false }
        let topWindowNumber = NSWindow.windowNumber(at: NSEvent.mouseLocation, belowWindowWithWindowNumber: 0)
        return topWindowNumber == window.windowNumber
    }

    private func syncState() {
        guard isActive, let window = observedWindow ?? self.window else { return }
        onChange?(isPointerOverWindow(window), currentFocused())
    }

    func detach() {
        NotificationCenter.default.removeObserver(self)
        if let area = trackingArea { removeTrackingArea(area) }
        trackingArea = nil
        observedWindow = nil
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }
}
