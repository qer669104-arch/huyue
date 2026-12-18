import SwiftUI
import UIKit
import QuartzCore
import AVKit
import AVFoundation
import ImageIO

// MARK: - Theme

enum Theme {
    static var groupedBackground: Color { Color(uiColor: .systemGroupedBackground) }
    static var cardBackground: Color { Color(uiColor: .secondarySystemGroupedBackground) }
    static var insetBackground: Color { Color(uiColor: .tertiarySystemGroupedBackground) }

    /// Deterministic pleasant color for initial-letter avatars.
    static func color(for seed: String) -> Color {
        let palette: [Color] = [.orange, .blue, .green, .purple, .pink, .teal, .indigo, .red]
        var hash = 0
        for scalar in seed.unicodeScalars { hash = (hash &* 31) &+ Int(scalar.value) }
        return palette[((hash % palette.count) + palette.count) % palette.count]
    }
}

/// User-selectable theme (accent) color, persisted as hex. Injected as
/// an environment object at the app root so every view reading
/// `theme.accent` re-renders live when the color changes.
/// Default is the Hupu orange #FF6B00.
@MainActor
final class ThemeStore: ObservableObject {
    static let storageKey = "themeColorHex"
    static let defaultHex = "FF6B00"

    /// @Published (not @AppStorage) so every view observing the store
    /// re-renders the moment the color changes; persisted manually.
    /// Shared with the home-screen widgets via App Group. If free-cert
    /// signing strips the App Group capability, the suite is nil and
    /// widgets fall back to the default orange; the app is unaffected.
    static let appGroup = "group.com.hannah.huyue"

    @Published var themeColorHex: String {
        didSet {
            UserDefaults.standard.set(themeColorHex, forKey: Self.storageKey)
            UserDefaults(suiteName: Self.appGroup)?
                .set(themeColorHex, forKey: Self.storageKey)
        }
    }

    init() {
        themeColorHex = UserDefaults.standard.string(forKey: Self.storageKey) ?? Self.defaultHex
        // Keep the widget suite in sync even if the color never changes.
        UserDefaults(suiteName: Self.appGroup)?
            .set(themeColorHex, forKey: Self.storageKey)
    }

    var accent: Color { Color(hex: themeColorHex) ?? Color(hex: Self.defaultHex)! }

    /// Slightly deeper shade of the accent for gradient banners.
    var accentDeep: Color { accent.darkened(by: 0.16) }

    var accentGradient: LinearGradient {
        LinearGradient(colors: [accent, accentDeep],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    struct Preset: Identifiable {
        let name: String
        let hex: String
        var id: String { hex }
        var color: Color { Color(hex: hex)! }
    }

    static let presets: [Preset] = [
        Preset(name: "虎扑橙", hex: "FF6B00"),
        Preset(name: "活力红", hex: "FF3B30"),
        Preset(name: "玫粉", hex: "FF2D55"),
        Preset(name: "葡萄紫", hex: "AF52DE"),
        Preset(name: "靛蓝", hex: "5856D6"),
        Preset(name: "天空蓝", hex: "007AFF"),
        Preset(name: "湖水青", hex: "32ADE6"),
        Preset(name: "薄荷绿", hex: "00C7BE"),
        Preset(name: "草绿", hex: "34C759"),
        Preset(name: "琥珀", hex: "F5A623")
    ]

    var currentPresetName: String? {
        Self.presets.first { $0.hex.caseInsensitiveCompare(themeColorHex) == .orderedSame }?.name
    }
}

extension Color {
    /// Parses "FF6B00" / "#FF6B00".
    init?(hex: String) {
        var text = hex.trimmingCharacters(in: .whitespaces)
        if text.hasPrefix("#") { text.removeFirst() }
        guard text.count == 6, let value = UInt64(text, radix: 16) else { return nil }
        self.init(red: Double((value >> 16) & 0xFF) / 255,
                  green: Double((value >> 8) & 0xFF) / 255,
                  blue: Double(value & 0xFF) / 255)
    }

    var hexString: String {
        let ui = UIColor(self)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        ui.getRed(&r, green: &g, blue: &b, alpha: &a)
        return String(format: "%02X%02X%02X",
                      Int((r * 255).rounded()),
                      Int((g * 255).rounded()),
                      Int((b * 255).rounded()))
    }

    func darkened(by amount: CGFloat) -> Color {
        let ui = UIColor(self)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        guard ui.getRed(&r, green: &g, blue: &b, alpha: &a) else { return self }
        let factor = max(0, 1 - amount)
        return Color(red: Double(r * factor),
                     green: Double(g * factor),
                     blue: Double(b * factor))
    }

    /// Blends toward `other` by `amount` (0 = self, 1 = other).
    /// Used to pre-tint ambient background colors with the accent.
    func mixed(with other: Color, amount: CGFloat) -> Color {
        var r1: CGFloat = 0, g1: CGFloat = 0, b1: CGFloat = 0, a1: CGFloat = 0
        var r2: CGFloat = 0, g2: CGFloat = 0, b2: CGFloat = 0, a2: CGFloat = 0
        guard UIColor(self).getRed(&r1, green: &g1, blue: &b1, alpha: &a1),
              UIColor(other).getRed(&r2, green: &g2, blue: &b2, alpha: &a2)
        else { return self }
        let t = min(max(amount, 0), 1)
        return Color(red: Double(r1 + (r2 - r1) * t),
                     green: Double(g1 + (g2 - g1) * t),
                     blue: Double(b1 + (b2 - b1) * t))
    }
}

// MARK: - Ambient background

/// Apple-style ambient backdrop (think Apple Music / Weather):
/// a pearl (light) or deep charcoal-navy (dark) vertical gradient
/// with a soft theme-tinted glow washing down from the top and a
/// fainter one in the bottom corner. One static layer per screen —
/// no blur of scrolling content, no continuous animation — so list
/// performance is untouched. MeshGradient on iOS 18+, layered
/// radial gradients on iOS 17. Follows the theme color and the
/// 背景风格 setting live, crossfading on change.
struct AmbientBackgroundView: View {
    @EnvironmentObject private var theme: ThemeStore
    @EnvironmentObject private var settings: SettingsStore
    @Environment(\.colorScheme) private var colorScheme

    private var isDark: Bool { colorScheme == .dark }
    private var style: BackgroundStyleOption { settings.backgroundStyle }

    /// Gradient stops, top → bottom.
    private var baseColors: [Color] {
        switch (style, isDark) {
        case (.deep, true):
            return [Color(red: 0.055, green: 0.075, blue: 0.13),
                    Color(red: 0.03, green: 0.04, blue: 0.075),
                    Color(red: 0.008, green: 0.014, blue: 0.04)]
        case (_, true):
            return [Color(red: 0.085, green: 0.10, blue: 0.145),
                    Color(red: 0.045, green: 0.055, blue: 0.085),
                    Color(red: 0.02, green: 0.028, blue: 0.045)]
        case (.deep, false):
            return [Color(red: 0.955, green: 0.96, blue: 0.975),
                    Color(red: 0.93, green: 0.935, blue: 0.955),
                    Color(red: 0.885, green: 0.895, blue: 0.925)]
        case (_, false):
            return [Color(red: 0.985, green: 0.985, blue: 0.995),
                    Color(red: 0.955, green: 0.96, blue: 0.975),
                    Color(red: 0.925, green: 0.93, blue: 0.95)]
        }
    }

    /// How strongly the accent tints the top glow.
    private var glowAmount: CGFloat {
        switch (style, isDark) {
        case (.deep, true): return 0.42
        case (_, true): return 0.32
        case (.deep, false): return 0.26
        case (_, false): return 0.17
        }
    }

    var body: some View {
        Group {
            if style == .pure {
                Theme.groupedBackground
            } else if #available(iOS 18.0, *) {
                meshBackground
            } else {
                layeredBackground
            }
        }
        .ignoresSafeArea()
        .animation(Motion.elegant, value: theme.themeColorHex)
        .animation(Motion.elegant, value: settings.backgroundStyleRaw)
    }

    @available(iOS 18.0, *)
    private var meshBackground: some View {
        let top = baseColors[0]
        let mid = baseColors[1]
        let bottom = baseColors[2]
        let glowTop = top.mixed(with: theme.accent, amount: glowAmount)
        let glowCorner = top.mixed(with: theme.accent, amount: glowAmount * 0.55)
        let glowBottom = bottom.mixed(with: theme.accentDeep, amount: glowAmount * 0.4)
        return MeshGradient(
            width: 3, height: 3,
            points: [
                [0, 0], [0.5, 0], [1, 0],
                [0, 0.45], [0.5, 0.45], [1, 0.45],
                [0, 1], [0.5, 1], [1, 1]
            ],
            colors: [
                glowCorner, glowTop, glowCorner,
                mid, mid.mixed(with: theme.accent, amount: glowAmount * 0.22), mid,
                bottom, glowBottom, bottom
            ]
        )
    }

    private var layeredBackground: some View {
        ZStack {
            LinearGradient(colors: baseColors,
                           startPoint: .top, endPoint: .bottom)
            RadialGradient(
                colors: [theme.accent.opacity(isDark ? 0.30 : 0.15), Color.clear],
                center: UnitPoint(x: 0.5, y: -0.05),
                startRadius: 0, endRadius: 480)
            RadialGradient(
                colors: [theme.accentDeep.opacity(isDark ? 0.16 : 0.08), Color.clear],
                center: UnitPoint(x: 1.05, y: 1.05),
                startRadius: 0, endRadius: 420)
        }
    }
}

// MARK: - Motion

/// Coherent spring motion system: Q弹 (slight overshoot) for touch,
/// elegant (near-critically damped) for content, snappy for small
/// state changes. Transform/opacity only — never layout — so long
/// lists stay smooth. Reduce Motion gates every spring below.
enum Motion {
    /// Interactive press/release: visible overshoot, still tasteful.
    static let springy = Animation.spring(response: 0.35, dampingFraction: 0.68)
    /// Content entering / crossfading: smooth settle, minimal bounce.
    static let elegant = Animation.spring(response: 0.45, dampingFraction: 0.85)
    /// Small state changes (numbers, pills, segmented content).
    static let snappy = Animation.spring(response: 0.28, dampingFraction: 0.82)
    /// Gentle fade for images, state views, Reduce Motion fallback.
    static let fade = Animation.easeOut(duration: 0.3)
}

/// Press feedback for tappable cards: scales down slightly and
/// springs back with a hint of overshoot on release. Reduce Motion
/// keeps only a faint opacity change.
struct SpringyCardButtonStyle: ButtonStyle {
    var pressedScale: CGFloat = 0.97
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? pressedScale : 1)
            .opacity(configuration.isPressed ? 0.94 : 1)
            .animation(reduceMotion ? Motion.fade : Motion.springy,
                       value: configuration.isPressed)
    }
}

extension ButtonStyle where Self == SpringyCardButtonStyle {
    static var springyCard: SpringyCardButtonStyle { SpringyCardButtonStyle() }
    static func springyCard(scale: CGFloat) -> SpringyCardButtonStyle {
        SpringyCardButtonStyle(pressedScale: scale)
    }
}

/// Remembers which rows already played their entrance, so scrolling
/// back or pull-to-refresh with the same ids never replays it.
final class EntranceRegistry {
    static let shared = EntranceRegistry()
    private var seen: Set<String> = []
    private let lock = NSLock()

    func hasSeen(_ id: String) -> Bool {
        lock.lock(); defer { lock.unlock() }
        return seen.contains(id)
    }

    /// Returns true the first time an id is claimed.
    func claim(_ id: String) -> Bool {
        lock.lock(); defer { lock.unlock() }
        // Bound memory in long sessions; forgetting old ids only
        // risks a replayed entrance, never correctness.
        if seen.count > 2000 { seen.removeAll() }
        return seen.insert(id).inserted
    }
}

/// Staggered fade + rise entrance for list cards on first load.
/// Delay caps at the 11th item; later rows (load-more) rise as they
/// scroll into view. Reduce Motion shows content immediately.
private struct StaggeredEntranceModifier: ViewModifier {
    let id: String
    let index: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown: Bool
    @State private var decided = false

    init(id: String, index: Int) {
        self.id = id
        self.index = index
        _shown = State(initialValue: EntranceRegistry.shared.hasSeen(id))
    }

    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .offset(y: shown || reduceMotion ? 0 : 14)
            .scaleEffect(shown || reduceMotion ? 1 : 0.985)
            .onAppear {
                guard !decided else { return }
                decided = true
                if reduceMotion || index >= 12 || !EntranceRegistry.shared.claim(id) {
                    // Rows past the first screenful (load-more) show
                    // instantly: animating them mid-scroll costs frames.
                    shown = true
                } else {
                    let delay = Double(min(index, 10)) * 0.035
                    withAnimation(Motion.elegant.delay(delay)) { shown = true }
                }
            }
    }
}

/// Simple fade-in once a view (typically a loaded image) appears.
private struct FadeInModifier: ViewModifier {
    var duration: Double = 0.3
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false

    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .onAppear {
                if reduceMotion {
                    shown = true
                } else {
                    withAnimation(.easeOut(duration: duration)) { shown = true }
                }
            }
    }
}

/// Subtle crossfade + settle when a tab becomes selected.
private struct TabContentMotionModifier: ViewModifier {
    let isSelected: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .opacity(isSelected ? 1 : 0)
            .scaleEffect(isSelected || reduceMotion ? 1 : 0.99)
            .animation(reduceMotion ? Motion.fade : Motion.elegant, value: isSelected)
    }
}

extension View {
    /// Staggered first-load entrance; `id` must be stable and unique
    /// per row across the app (prefix it with the screen name).
    func staggeredEntrance(id: String, index: Int) -> some View {
        modifier(StaggeredEntranceModifier(id: id, index: index))
    }

    func fadeInOnAppear(duration: Double = 0.3) -> some View {
        modifier(FadeInModifier(duration: duration))
    }

    func tabContentMotion(isSelected: Bool) -> some View {
        modifier(TabContentMotionModifier(isSelected: isSelected))
    }
}

/// Icon + count with a rolling numeric transition when the value
/// changes (e.g. after pull-to-refresh).
struct CountLabel: View {
    let value: Int
    let systemImage: String
    var color: Color = .secondary

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: systemImage)
            Text(value.formatted())
                .contentTransition(.numericText())
                .animation(Motion.snappy, value: value)
        }
        .foregroundStyle(color)
    }
}

/// Pulsing live indicator dot. Static under Reduce Motion.
struct LiveDotView: View {
    var color: Color = .red
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if reduceMotion {
            dot
        } else {
            dot.phaseAnimator([1.0, 0.3]) { view, phase in
                view
                    .opacity(phase)
                    .scaleEffect(0.8 + 0.2 * phase)
            } animation: { _ in
                .easeInOut(duration: 0.8)
            }
        }
    }

    private var dot: some View {
        Circle()
            .fill(color)
            .frame(width: 6, height: 6)
    }
}



// MARK: - 120Hz

/// 强制 120Hz 高刷. Two halves:
/// - Info.plist `CADisableMinimumFrameDurationOnPhone = true`
///   (project.yml) removes iOS's 60Hz cap on custom animations.
/// - At runtime a retained CADisplayLink requests a high
///   frame-rate range (`preferredFrameRateRange` is a
///   CADisplayLink property, iOS 15+ — not CALayer). Scrolling
///   ProMotion is largely system-driven; this asks for
///   80–120fps and lets animations run past 60, but the system
///   can still throttle for power/thermals — no app can
///   literally force the panel refresh rate.
enum HighRefreshRate {
    static let storageKey = "force120Hz"

    static var isEnabled: Bool {
        UserDefaults.standard.object(forKey: storageKey) as? Bool ?? true
    }

    @MainActor
    static func apply(enabled: Bool) {
        HighRefreshRateManager.shared.apply(enabled: enabled)
    }
}

/// Owns the display link that carries the frame-rate request.
/// The link's callback is a no-op: its presence on the main
/// run loop with a high preferred range is what asks the
/// system for high refresh. Turning the setting off
/// invalidates and drops the link, restoring default pacing.
@MainActor
private final class HighRefreshRateManager {
    static let shared = HighRefreshRateManager()

    private var displayLink: CADisplayLink?
    private let target = DisplayLinkTarget()

    func apply(enabled: Bool) {
        guard enabled else {
            displayLink?.invalidate()
            displayLink = nil
            return
        }
        let link: CADisplayLink
        if let existing = displayLink {
            link = existing
        } else {
            link = CADisplayLink(
                target: target,
                selector: #selector(DisplayLinkTarget.tick(_:))
            )
            link.add(to: .main, forMode: .common)
            displayLink = link
        }
        link.preferredFrameRateRange = CAFrameRateRange(
            minimum: 80, maximum: 120, preferred: 120
        )
        link.isPaused = false
    }
}

/// Weak-target proxy so the display link (which retains its
/// target) never forms a retain cycle with the manager.
private final class DisplayLinkTarget: NSObject {
    @objc func tick(_ link: CADisplayLink) {
        // Intentionally empty — see HighRefreshRateManager.
    }
}

// MARK: - Liquid Glass

/// Restrained Liquid Glass for floating / interactive overlay
/// elements only (capsule buttons, badges, video play button,
/// image-preview controls) — never list cards, which stay solid.
/// iOS 26 uses the native `glassEffect`; older systems fall back to
/// ultra-thin material + hairline + soft shadow in the same shape,
/// so the design reads the same everywhere. Tint follows the theme
/// accent at call sites. Content padding must be applied before
/// this modifier (it replaces the old `.background(..., in:)`).
private struct LiquidGlassModifier<S: InsettableShape>: ViewModifier {
    let shape: S
    var tint: Color? = nil
    var interactive: Bool = false

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.glassEffect(glass, in: shape)
        } else {
            content
                .background {
                    ZStack {
                        shape.fill(.ultraThinMaterial)
                        if let tint {
                            shape.fill(tint)
                        }
                    }
                }
                .overlay(shape.strokeBorder(Color.primary.opacity(0.08), lineWidth: 1))
                .shadow(color: Color.black.opacity(0.05), radius: 4, x: 0, y: 1)
        }
    }

    @available(iOS 26.0, *)
    private var glass: Glass {
        var glass = Glass.regular
        if let tint {
            glass = glass.tint(tint)
        }
        if interactive {
            glass = glass.interactive()
        }
        return glass
    }
}

extension View {
    /// Liquid Glass in an arbitrary shape (iOS 26 native, material
    /// fallback below). `interactive` adds the system's touch
    /// response for tappable elements; keep it off for static badges.
    func liquidGlass<S: InsettableShape>(in shape: S,
                                tint: Color? = nil,
                                interactive: Bool = false) -> some View {
        modifier(LiquidGlassModifier(shape: shape, tint: tint, interactive: interactive))
    }

    func liquidGlassCapsule(tint: Color? = nil, interactive: Bool = false) -> some View {
        liquidGlass(in: Capsule(), tint: tint, interactive: interactive)
    }

    /// Cheap flat-tint capsule for elements repeated inside list rows
    /// (badges, status pills, reply capsules). Real `glassEffect`
    /// per row is a known scroll-jank source; on a solid card this
    /// flat tint + hairline reads nearly identical. Real glass stays
    /// on floating elements only.
    func flatTintCapsule(tint: Color) -> some View {
        flatTint(in: Capsule(), tint: tint)
    }

    /// Flat-tint variant of `liquidGlass(in:)` for in-row chips.
    /// A top gloss wash + gradient hairline gives the glass read
    /// without a material blur or `glassEffect` per row.
    func flatTint<S: InsettableShape>(in shape: S, tint: Color) -> some View {
        self
            .background {
                ZStack {
                    shape.fill(tint)
                    shape.fill(LinearGradient(
                        colors: [Color.white.opacity(0.38), Color.clear],
                        startPoint: .top, endPoint: .center))
                }
            }
            .overlay(shape.strokeBorder(
                LinearGradient(
                    colors: [Color.white.opacity(0.55),
                             Color.primary.opacity(0.07)],
                    startPoint: .top, endPoint: .bottom),
                lineWidth: 1))
    }

    /// Groups nearby glass elements so they blend/morph together
    /// (iOS 26); plain pass-through on older systems.
    @ViewBuilder
    func glassGroup() -> some View {
        if #available(iOS 26.0, *) {
            GlassEffectContainer { self }
        } else {
            self
        }
    }

    /// Prominent action button: Liquid Glass on iOS 26, bordered
    /// prominent before. Tint follows the app theme color.
    @ViewBuilder
    func prominentActionButtonStyle() -> some View {
        if #available(iOS 26.0, *) {
            self.buttonStyle(.glassProminent)
        } else {
            self.buttonStyle(.borderedProminent)
        }
    }
}

/// 「查看回复」glass capsule used in thread replies and match
/// comments. Interactive only when it is itself the button; inside
/// a whole-card NavigationLink it stays a static affordance.
struct ViewRepliesCapsuleView: View {
    @EnvironmentObject private var theme: ThemeStore
    let count: Int
    var interactive: Bool = false

    var body: some View {
        HStack(spacing: 4) {
            Label(count.formatted(), systemImage: "bubble.right.fill")
            Text("查看回复")
            Image(systemName: "chevron.right")
                .font(.caption2.weight(.bold))
        }
        .foregroundStyle(theme.accent)
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .flatTintCapsule(tint: theme.accent.opacity(0.16))
    }
}

/// Centered glass load-more capsule (sub-replies / player comments).
struct LoadMoreCapsuleView: View {
    @EnvironmentObject private var theme: ThemeStore
    let title: String
    let isLoading: Bool

    var body: some View {
        HStack(spacing: 6) {
            if isLoading {
                ProgressView()
                    .controlSize(.small)
            } else {
                Label(title, systemImage: "chevron.down")
                    .font(.subheadline.weight(.medium))
            }
        }
        .foregroundStyle(theme.accent)
        .padding(.horizontal, 18)
        .padding(.vertical, 9)
        .liquidGlassCapsule(tint: theme.accent.opacity(0.22), interactive: true)
    }
}

extension View {
    /// White/dark card with continuous corners and hairline (no shadow: list perf).
    func cardStyle(padding: CGFloat = 14, cornerRadius: CGFloat = 16) -> some View {
        self
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.cardBackground,
                        in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(
                // Hairline with a faint top inner highlight, like
                // Apple's own cards; gradient stroke is cheap.
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [Color.white.opacity(0.55),
                                     Color.primary.opacity(0.05),
                                     Color.primary.opacity(0.09)],
                            startPoint: .top, endPoint: .bottom),
                        lineWidth: 1)
            )
            // No per-row shadow: shadow rendering on every card in a
            // scrolling list is expensive; the hairline carries the
            // separation on the grouped background.
    }

    /// List row chrome for card rows on a grouped background.
    func cardRow(top: CGFloat = 5, bottom: CGFloat = 5) -> some View {
        self
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: top, leading: 16, bottom: bottom, trailing: 16))
    }

    /// Ambient backdrop for plain lists of cards.
    func groupedList() -> some View {
        self
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(AmbientBackgroundView())
    }
}

/// Premium glass-look card for the thread detail page (OP card,
/// replies, sub-replies), matching the fix19 board grid cards:
/// translucent fill so the ambient gradient glows through, a top
/// gloss wash, a theme-tinted corner glow, gradient hairline with
/// top highlight, and a soft ambient shadow. Deliberately no
/// material blur and no per-row `glassEffect` — translucent solid
/// + gradients read as glass on the ambient backdrop without the
/// scroll cost that caused the earlier lag. `highlighted` adds a
/// faint theme wash （亮了的回复）.
private struct PremiumCardModifier: ViewModifier {
    @EnvironmentObject private var theme: ThemeStore
    @Environment(\.colorScheme) private var colorScheme
    var padding: CGFloat = 14
    var cornerRadius: CGFloat = 20
    var highlighted: Bool = false

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
    }

    private var isDark: Bool { colorScheme == .dark }

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                ZStack {
                    // Translucent base: ambient backdrop shows
                    // through faintly, like frosted glass.
                    shape.fill(Theme.cardBackground.opacity(isDark ? 0.78 : 0.82))
                    // Top gloss wash.
                    shape.fill(LinearGradient(
                        colors: [Color.white.opacity(isDark ? 0.10 : 0.50),
                                 Color.clear],
                        startPoint: .top, endPoint: .center))
                    // Theme corner glow, top-leading.
                    shape.fill(RadialGradient(
                        colors: [theme.accent.opacity(isDark ? 0.18 : 0.11),
                                 Color.clear],
                        center: UnitPoint(x: 0.08, y: 0),
                        startRadius: 0, endRadius: 240))
                    if highlighted {
                        shape.fill(theme.accent.opacity(isDark ? 0.09 : 0.055))
                    }
                }
            }
            .overlay(
                shape.strokeBorder(
                    LinearGradient(
                        colors: [Color.white.opacity(isDark ? 0.30 : 0.75),
                                 Color.primary.opacity(0.05),
                                 Color.primary.opacity(0.10)],
                        startPoint: .top, endPoint: .bottom),
                    lineWidth: 1)
            )
            .shadow(color: Color.black.opacity(isDark ? 0.32 : 0.07),
                    radius: 12, x: 0, y: 4)
    }
}

extension View {
    /// Glass-look premium card (see PremiumCardModifier).
    func premiumCardStyle(padding: CGFloat = 14,
                          cornerRadius: CGFloat = 20,
                          highlighted: Bool = false) -> some View {
        modifier(PremiumCardModifier(padding: padding,
                                     cornerRadius: cornerRadius,
                                     highlighted: highlighted))
    }
}

/// Quoted-content inset shared by thread replies, sub-replies,
/// match comments and profile replies. Elegant tinted rounded
/// rect with a small glass 引用 chip — no left vertical bar
/// (removed at the user's request).
struct QuoteInsetView<Content: View>: View {
    @EnvironmentObject private var theme: ThemeStore
    @Environment(\.colorScheme) private var colorScheme
    let username: String
    @ViewBuilder var content: () -> Content

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: 14, style: .continuous)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                Image(systemName: "quote.opening")
                    .font(.caption2.weight(.bold))
                Text("引用")
                    .font(.caption2.weight(.semibold))
                Text(username)
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(theme.accent)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .flatTintCapsule(tint: theme.accent.opacity(0.14))

            content()
                .opacity(0.82)
        }
        .padding(11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            ZStack {
                shape.fill(Theme.insetBackground.opacity(
                    colorScheme == .dark ? 0.72 : 0.80))
                shape.fill(LinearGradient(
                    colors: [Color.white.opacity(
                                colorScheme == .dark ? 0.07 : 0.40),
                             Color.clear],
                    startPoint: .top, endPoint: .center))
                shape.fill(RadialGradient(
                    colors: [theme.accent.opacity(
                                colorScheme == .dark ? 0.13 : 0.08),
                             Color.clear],
                    center: UnitPoint(x: 0.05, y: 0),
                    startRadius: 0, endRadius: 170))
            }
        }
        .overlay(
            shape.strokeBorder(
                LinearGradient(
                    colors: [Color.white.opacity(
                                colorScheme == .dark ? 0.24 : 0.65),
                             Color.primary.opacity(0.06)],
                    startPoint: .top, endPoint: .bottom),
                lineWidth: 1)
        )
    }
}

// MARK: - Haptics

/// Central haptic switch. Every `.haptic(...)` call respects the
/// 震动反馈 toggle in Profile (default on).
enum Haptics {
    static let storageKey = "hapticFeedbackEnabled"
}

private struct HapticFeedbackModifier<Trigger: Equatable>: ViewModifier {
    @AppStorage(Haptics.storageKey) private var enabled = true
    let feedback: SensoryFeedback
    let trigger: Trigger

    func body(content: Content) -> some View {
        content.sensoryFeedback(feedback, trigger: trigger) { _, _ in enabled }
    }
}

extension View {
    /// Native SwiftUI haptic that fires when `trigger` changes and the
    /// user hasn't turned 震动反馈 off. Does not fire on first appear.
    func haptic<Trigger: Equatable>(_ feedback: SensoryFeedback,
                                     trigger: Trigger) -> some View {
        modifier(HapticFeedbackModifier(feedback: feedback, trigger: trigger))
    }
}

/// Tappable card that pushes via the parent's
/// `.navigationDestination(item: $selection)`. A plain Button wrapping
/// the whole card: the full card frame is the tap target, no system
/// chevron/highlight, and the haptic fires in the action so it can
/// never block navigation. (The previous transparent-overlay
/// NavigationLink had a zero-size EmptyView label, so cards didn't
/// respond to taps at all.)
struct CardLink<Value: Hashable, Content: View>: View {
    @Binding var selection: Value?
    let value: Value
    @ViewBuilder var content: () -> Content
    @State private var tapTick = 0

    var body: some View {
        Button {
            tapTick += 1
            selection = value
        } label: {
            content()
                .contentShape(Rectangle())
        }
        .buttonStyle(.springyCard)
        .haptic(.impact(weight: .light), trigger: tapTick)
    }
}

/// Wraps an avatar/nickname in a button that pushes the user's
/// profile. Inner-button pattern (like image buttons inside cards):
/// the tap wins over any enclosing card NavigationLink/Button, and
/// the destination registers on this view so it works in lists and
/// sheets alike. Without a puid it renders the content untouched.
struct ProfileTapTarget<Content: View>: View {
    let ref: UserRef?
    @ViewBuilder var content: () -> Content
    @State private var target: UserRef?
    @State private var tapTick = 0

    var body: some View {
        if let ref {
            Button {
                tapTick += 1
                target = ref
            } label: {
                content()
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .haptic(.impact(weight: .light), trigger: tapTick)
            .navigationDestination(item: $target) { user in
                UserProfileView(ref: user)
            }
            .accessibilityLabel("查看 \(ref.nickname) 的主页")
        } else {
            content()
        }
    }
}

/// Section header with an accent icon, used above card groups.
struct CardSectionHeader: View {
    @EnvironmentObject private var theme: ThemeStore
    let title: String
    var systemImage: String? = nil
    var trailing: String? = nil

    var body: some View {
        HStack(spacing: 8) {
            if let systemImage {
                // Glass icon chip (flat tint + gloss, background
                // layer only — never wraps a button).
                Image(systemName: systemImage)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(theme.accent)
                    .frame(width: 28, height: 28)
                    .flatTint(in: RoundedRectangle(cornerRadius: 9,
                                                   style: .continuous),
                              tint: theme.accent.opacity(0.15))
            }
            Text(title)
                .font(.headline)
                .tracking(0.2)
                .foregroundStyle(.primary)
            Spacer()
            if let trailing {
                Text(trailing)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .flatTintCapsule(tint: Color.primary.opacity(0.05))
            }
        }
        .textCase(nil)
        .padding(.top, 12)
        .padding(.bottom, 4)
    }
}

/// Small capsule badge, e.g. 热帖 / 视频 / 楼主.
struct BadgeView: View {
    @EnvironmentObject private var theme: ThemeStore
    let text: String
    var systemImage: String? = nil
    /// nil follows the user's theme color.
    var color: Color? = nil

    private var resolvedColor: Color { color ?? theme.accent }

    var body: some View {
        HStack(spacing: 3) {
            if let systemImage {
                // No repeating pulse: a perpetual animation in every
                // hot row keeps the render loop busy while scrolling.
                Image(systemName: systemImage)
                    .font(.caption2.weight(.bold))
            }
            Text(text)
                .font(.caption2.weight(.semibold))
        }
        .foregroundStyle(resolvedColor)
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .flatTintCapsule(tint: resolvedColor.opacity(0.16))
    }
}

/// iOS-Settings-style colored icon tile.
struct IconTileView: View {
    @EnvironmentObject private var theme: ThemeStore
    let systemImage: String
    /// nil follows the user's theme color.
    var color: Color? = nil

    private var resolvedColor: Color { color ?? theme.accent }
    var size: CGFloat = 30

    var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: size * 0.52, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(
                LinearGradient(colors: [resolvedColor.opacity(0.85), resolvedColor],
                               startPoint: .top, endPoint: .bottom),
                in: RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
            )
    }
}

/// Initial-letter avatar with a deterministic color (thread authors have
/// no avatar URL in the model).
struct InitialAvatarView: View {
    let name: String
    var size: CGFloat = 34

    var body: some View {
        Text(String(name.prefix(1)).uppercased())
            .font(.system(size: size * 0.42, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(
                LinearGradient(colors: [Theme.color(for: name).opacity(0.8),
                                        Theme.color(for: name)],
                               startPoint: .topLeading, endPoint: .bottomTrailing),
                in: Circle()
            )
            .overlay(
                Circle().strokeBorder(
                    LinearGradient(
                        colors: [Color.white.opacity(0.65),
                                 Color.white.opacity(0.08)],
                        startPoint: .top, endPoint: .bottom),
                    lineWidth: 1)
            )
            .shadow(color: Theme.color(for: name).opacity(0.30),
                    radius: 4, x: 0, y: 2)
    }
}


// MARK: - Downsampled remote images

/// Decodes remote images at display size via ImageIO thumbnails
/// instead of full resolution. AsyncImage decodes the original
/// (often multi-megapixel) bitmap even for a 36pt avatar, which
/// hitches scrolling; this caches the downsampled result.
final class ImageDownsampler {
    static let shared = ImageDownsampler()
    private let cache = NSCache<NSString, UIImage>()

    func image(for url: URL, maxPixelSize: CGFloat) async -> UIImage? {
        let key = "\(url.absoluteString)|\(Int(maxPixelSize))" as NSString
        if let cached = cache.object(forKey: key) { return cached }
        guard let (data, _) = try? await URLSession.shared.data(from: url) else {
            return nil
        }
        let decoded = await Task.detached(priority: .userInitiated) {
            Self.decode(data: data, maxPixelSize: maxPixelSize)
        }.value
        if let decoded {
            cache.setObject(decoded, forKey: key)
        }
        return decoded
    }

    private static func decode(data: Data, maxPixelSize: CGFloat) -> UIImage? {
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, options) else {
            return UIImage(data: data)
        }
        let thumbOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(
            source, 0, thumbOptions as CFDictionary) else {
            return UIImage(data: data)
        }
        return UIImage(cgImage: cg)
    }
}

/// Remote image decoded at `maxPixelSize`, with a placeholder while
/// loading or on failure. Use everywhere in lists; the full-screen
/// preview keeps AsyncImage for full resolution.
struct RemoteImageView<Placeholder: View>: View {
    let url: URL
    var maxPixelSize: CGFloat = 800
    var contentMode: ContentMode = .fill
    /// Show a 图片加载失败 label instead of the placeholder on failure
    /// (content images; avatars/logos keep their nice placeholder).
    var showsFailureLabel: Bool = false
    /// Reports the decoded pixel size (for aspect-ratio layout when
    /// the source didn't carry dimensions).
    var onImageSize: ((CGSize) -> Void)? = nil
    @ViewBuilder var placeholder: () -> Placeholder
    @State private var image: UIImage?
    @State private var failed = false

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: contentMode)
                    .fadeInOnAppear(duration: 0.25)
            } else if failed && showsFailureLabel {
                Label("图片加载失败", systemImage: "photo")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 80)
                    .background(Theme.insetBackground)
            } else {
                placeholder()
            }
        }
        .task(id: url) {
            let loaded = await ImageDownsampler.shared.image(
                for: url, maxPixelSize: maxPixelSize)
            image = loaded
            failed = loaded == nil
            if let loaded {
                onImageSize?(loaded.size)
            }
        }
    }
}

// MARK: - Avatars & logos

struct AvatarView: View {
    @EnvironmentObject private var theme: ThemeStore
    let url: URL?
    var size: CGFloat = 36
    var maxPixelSize: CGFloat = 160

    var body: some View {
        Group {
            if let url {
                RemoteImageView(url: url, maxPixelSize: maxPixelSize) { placeholder }
            } else {
                placeholder
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay(
            Circle().strokeBorder(
                LinearGradient(
                    colors: [Color.white.opacity(0.70),
                             Color.primary.opacity(0.08)],
                    startPoint: .top, endPoint: .bottom),
                lineWidth: 1)
        )
        .shadow(color: Color.black.opacity(0.14), radius: 4, x: 0, y: 2)
    }

    private var placeholder: some View {
        ZStack {
            theme.accentGradient.opacity(0.85)
            Image(systemName: "person.fill")
                .foregroundStyle(.white)
                .font(.system(size: size * 0.45))
        }
    }
}

/// Board logo: real logo when present, otherwise a colored initial tile.
struct BoardLogoView: View {
    let board: Board
    var size: CGFloat = 46

    var body: some View {
        Group {
            if let url = board.logoURL {
                RemoteImageView(url: url, maxPixelSize: 200) { initialTile }
            } else {
                initialTile
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.3, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: size * 0.3, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.06), lineWidth: 1)
        )
    }

    private var initialTile: some View {
        ZStack {
            LinearGradient(colors: [Theme.color(for: board.name).opacity(0.8),
                                    Theme.color(for: board.name)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            Text(String(board.name.prefix(1)))
                .font(.system(size: size * 0.42, weight: .semibold))
                .foregroundStyle(.white)
        }
    }
}

struct TeamLogoView: View {
    let url: URL?
    var size: CGFloat = 34
    /// Soft circular backdrop behind the logo (off on gradient headers).
    var showsBackdrop: Bool = true

    var body: some View {
        ZStack {
            if showsBackdrop {
                Circle().fill(Theme.insetBackground)
            }
            Group {
                if let url {
                    RemoteImageView(url: url, maxPixelSize: 160,
                                    contentMode: .fit) { placeholder }
                } else {
                    placeholder
                }
            }
            .padding(size * 0.14)
        }
        .frame(width: size, height: size)
    }

    private var placeholder: some View {
        Image(systemName: "shield.fill")
            .foregroundStyle(.secondary)
            .font(.system(size: size * 0.55))
    }
}

// MARK: - Post content

/// Renders parsed post content: text paragraphs, sized images
/// (stickers small, single photos height-capped, consecutive photos
/// in a stacked-card carousel) and videos. Sizing follows
/// 我的 → 阅读 → 图片大小.
struct ContentBlocksView: View {
    let blocks: [ContentBlock]
    @EnvironmentObject private var settings: SettingsStore
    @State private var preview: ImagePreviewSelection?
    @State private var imageTapTick = 0

    /// Consecutive images are grouped: stickers flow in a row,
    /// regular photos become a stacked carousel (2+), single photos
    /// render full-width height-capped. Text/video blocks keep
    /// their order, so mixed text-image-text stays intact.
    private enum Row: Identifiable {
        case block(ContentBlock)
        case stickers([ContentImage])
        case carousel([ContentImage])
        var id: String {
            switch self {
            case .block(let b): return b.id
            case .stickers(let imgs): return "s:" + imgs.map { $0.url.absoluteString }.joined(separator: ",")
            case .carousel(let imgs): return "c:" + imgs.map { $0.url.absoluteString }.joined(separator: ",")
            }
        }
    }

    private var rows: [Row] {
        var result: [Row] = []
        var pending: [ContentImage] = []
        func flush() {
            guard !pending.isEmpty else { return }
            if pending.allSatisfy({ $0.isSticker }) {
                result.append(pending.count == 1 ? .block(.image(pending[0])) : .stickers(pending))
            } else if pending.count == 1 {
                result.append(.block(.image(pending[0])))
            } else {
                result.append(.carousel(pending))
            }
            pending = []
        }
        for block in blocks {
            if case .image(let image) = block {
                // Keep sticker runs and photo runs separate.
                if let first = pending.first, first.isSticker != image.isSticker {
                    flush()
                }
                pending.append(image)
            } else {
                flush()
                result.append(.block(block))
            }
        }
        flush()
        return result
    }

    /// Every image in this post/comment, for full-screen paging.
    private var allImageURLs: [URL] {
        blocks.compactMap { block in
            if case .image(let image) = block { return image.url }
            return nil
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(rows) { row in
                switch row {
                case .block(let block):
                    blockView(block)
                case .stickers(let images):
                    stickerRow(images)
                case .carousel(let images):
                    if settings.loadImages {
                        StackedImageCarouselView(
                            images: images,
                            sizeOption: settings.imageSize
                        ) { image in
                            openPreview(image.url)
                        }
                    } else {
                        hiddenImageLabel
                    }
                }
            }
        }
        .haptic(.impact(weight: .light), trigger: imageTapTick)
        .fullScreenCover(item: $preview) { selection in
            ImagePreviewView(urls: selection.urls, index: selection.index) {
                preview = nil
            }
        }
    }

    @ViewBuilder
    private func blockView(_ block: ContentBlock) -> some View {
        switch block {
        case .text(let text):
            Text(text)
                .font(.system(size: 16 * settings.fontScale))
                .tracking(0.15)
                .lineSpacing(5)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        case .image(let image):
            if settings.loadImages {
                ContentImageView(image: image, sizeOption: settings.imageSize) {
                    openPreview(image.url)
                }
            } else {
                hiddenImageLabel
            }
        case .video(let video):
            VideoBlockView(video: video, loadPoster: settings.loadImages)
        }
    }

    private var hiddenImageLabel: some View {
        Label("图片已隐藏", systemImage: "photo")
            .font(.footnote)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .liquidGlassCapsule()
    }

    private func openPreview(_ url: URL) {
        imageTapTick += 1
        let urls = allImageURLs
        preview = ImagePreviewSelection(
            urls: urls.isEmpty ? [url] : urls,
            index: urls.firstIndex(of: url) ?? 0)
    }

    /// Consecutive stickers flow left-to-right, wrapping by count.
    private func stickerRow(_ images: [ContentImage]) -> some View {
        let columns = [GridItem(.adaptive(minimum: settings.imageSize.stickerWidth),
                                 spacing: 8, alignment: .leading)]
        return LazyVGrid(columns: columns, alignment: .leading, spacing: 8) {
            ForEach(Array(images.enumerated()), id: \.offset) { _, image in
                if settings.loadImages {
                    ContentImageView(image: image, sizeOption: settings.imageSize) {
                        openPreview(image.url)
                    }
                } else {
                    hiddenImageLabel
                }
            }
        }
    }
}

/// Which image the full-screen viewer opens on, plus the full set
/// it can page through.
struct ImagePreviewSelection: Identifiable {
    let urls: [URL]
    let index: Int
    var id: String { "\(index):" + urls.map { $0.absoluteString }.joined(separator: ",") }
}

/// Stacked-card image carousel （酷安 style): the front photo is a
/// rounded card, the next two peek out behind it offset and
/// slightly rotated, with a glass "1/9" count badge and glass
/// prev/next arrows. Swipe or tap the arrows to flip (loops),
/// tap the front card for the full-screen viewer. Only the front
/// and next two images are in the hierarchy, decoded downsampled.
struct StackedImageCarouselView: View {
    let images: [ContentImage]
    let sizeOption: ImageSizeOption
    let onTap: (ContentImage) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var index = 0
    @State private var dragOffset: CGFloat = 0
    /// Aspects learned after load for images without dimensions.
    @State private var loadedAspects: [String: CGFloat] = [:]

    /// Room on the right/top for the peeking cards behind.
    private let peekX: CGFloat = 22
    private let peekY: CGFloat = 14

    private var count: Int { images.count }

    private func image(at offset: Int) -> ContentImage {
        images[((index + offset) % count + count) % count]
    }

    private func aspect(of image: ContentImage) -> CGFloat? {
        image.aspectRatio ?? loadedAspects[image.url.absoluteString]
    }

    /// Front-card height: natural aspect, clamped so very wide
    /// collages still read as a card and tall shots crop at the
    /// 图片大小 cap.
    private func cardHeight(cardWidth: CGFloat) -> CGFloat {
        let cap = sizeOption.imageHeightCap
        let floor = min(cap, cap * 0.48)
        guard let aspect = aspect(of: image(at: 0)), aspect > 0 else {
            return min(cap, max(floor, cardWidth * 0.72))
        }
        return min(cap, max(floor, cardWidth / aspect))
    }

    private var isFrontCropped: Bool {
        // Set in body via cardWidth; approximated from screen width
        // minus card margins/padding and the peek room.
        let cardWidth = UIScreen.main.bounds.width - 72 - peekX
        guard let aspect = aspect(of: image(at: 0)), aspect > 0 else { return false }
        let natural = cardWidth / aspect
        return natural > sizeOption.imageHeightCap + 1
            || natural < sizeOption.imageHeightCap * 0.48 - 1
    }

    var body: some View {
        GeometryReader { geo in
            let cardWidth = max(120, geo.size.width - peekX)
            let height = cardHeight(cardWidth: cardWidth)
            ZStack(alignment: .topLeading) {
                // Peeking cards, back to front.
                if count > 2 {
                    peekCard(image(at: 2), depth: 2,
                             cardWidth: cardWidth, height: height)
                }
                if count > 1 {
                    peekCard(image(at: 1), depth: 1,
                             cardWidth: cardWidth, height: height)
                }
                frontCard(cardWidth: cardWidth, height: height)
            }
            .frame(width: geo.size.width, height: height + peekY,
                   alignment: .topLeading)
            .overlay(alignment: .topTrailing) {
                Text("\(index + 1)/\(count)")
                    .font(.caption.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(.white)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .liquidGlassCapsule(tint: Color.black.opacity(0.35))
                    .padding(.top, peekY + 10)
                    .padding(.trailing, peekX + 10)
            }
            .overlay(alignment: .bottomTrailing) {
                arrowPill
                    .padding(.trailing, peekX + 10)
                    .padding(.bottom, 10)
            }
            .overlay(alignment: .bottomLeading) {
                if isFrontCropped {
                    Text("点开看全图")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(.ultraThinMaterial, in: Capsule())
                        .overlay(Capsule().fill(Color.black.opacity(0.28)))
                        .overlay(Capsule().strokeBorder(
                            Color.white.opacity(0.35), lineWidth: 1))
                        .padding(.leading, 10)
                        .padding(.bottom, 10)
                }
            }
            .animation(reduceMotion ? Motion.fade : Motion.elegant,
                       value: height)
        }
        .frame(height: carouselHeight)
        .animation(reduceMotion ? Motion.fade : Motion.elegant,
                   value: carouselHeight)
        .haptic(.selection, trigger: index)
    }

    /// GeometryReader needs an explicit height from outside; use
    /// the same estimate as the card (screen-based width), the
    /// inner layout then uses the exact measured width.
    private var carouselHeight: CGFloat {
        let cardWidth = UIScreen.main.bounds.width - 72 - peekX
        return cardHeight(cardWidth: cardWidth) + peekY
    }

    private func peekCard(_ image: ContentImage, depth: Int,
                          cardWidth: CGFloat, height: CGFloat) -> some View {
        let dragProgress = min(1, abs(dragOffset) / 90)
        let settle = depth == 1 ? dragProgress : dragProgress * 0.5
        return carouselImage(image)
            .frame(width: cardWidth, height: height)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [Color.white.opacity(0.55),
                                     Color.white.opacity(0.12)],
                            startPoint: .top, endPoint: .bottom),
                        lineWidth: 1)
            )
            .shadow(color: Color.black.opacity(0.16), radius: 8, x: 0, y: 4)
            .scaleEffect(1 - CGFloat(depth) * 0.035 + settle * 0.035,
                         anchor: .bottomLeading)
            .rotationEffect(.degrees(reduceMotion
                                     ? 0
                                     : CGFloat(depth) * 2.2 * (1 - settle)),
                            anchor: .bottomLeading)
            .offset(x: CGFloat(depth) * (peekX / 2) * (1 - settle * 0.6),
                    y: peekY - CGFloat(depth) * (peekY / 2))
            .opacity(1 - CGFloat(depth) * 0.12)
    }

    private func frontCard(cardWidth: CGFloat, height: CGFloat) -> some View {
        carouselImage(image(at: 0))
            .frame(width: cardWidth, height: height)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [Color.white.opacity(0.60),
                                     Color.primary.opacity(0.08)],
                            startPoint: .top, endPoint: .bottom),
                        lineWidth: 1)
            )
            .shadow(color: Color.black.opacity(0.20), radius: 14, x: 0, y: 6)
            .offset(x: dragOffset, y: peekY)
            .rotationEffect(.degrees(reduceMotion
                                     ? 0
                                     : dragOffset / max(cardWidth, 1) * 3),
                            anchor: .bottom)
            .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .onTapGesture { onTap(image(at: 0)) }
            // Simultaneous so vertical list scrolling starting on
            // the carousel is never blocked; we only act on
            // horizontal-dominant drags.
            .simultaneousGesture(
                DragGesture(minimumDistance: 16)
                    .onChanged { value in
                        // Horizontal intent only, so vertical list
                        // scrolling is left alone.
                        if abs(value.translation.width)
                            > abs(value.translation.height) {
                            dragOffset = value.translation.width * 0.85
                        }
                    }
                    .onEnded { value in
                        let predicted = value.predictedEndTranslation.width
                        if value.translation.width < -56 || predicted < -130 {
                            flip(by: 1)
                        } else if value.translation.width > 56 || predicted > 130 {
                            flip(by: -1)
                        } else {
                            withAnimation(reduceMotion
                                          ? Motion.fade : Motion.springy) {
                                dragOffset = 0
                            }
                        }
                    }
            )
            .accessibilityLabel("图片 \(index + 1)，共 \(count) 张，点开查看")
    }

    private func carouselImage(_ image: ContentImage) -> some View {
        // Fixed-size base + overlay + clip: a fill-mode image can
        // report a size wider than proposed, and a ZStack would
        // adopt that overflow; clipping against the fixed base
        // keeps every card strictly inside its frame.
        Color.clear
            .overlay {
                RemoteImageView(url: image.url, maxPixelSize: 1000,
                                contentMode: .fill,
                                showsFailureLabel: true,
                                onImageSize: { size in
                                    if size.height > 0 {
                                        loadedAspects[image.url.absoluteString]
                                            = size.width / size.height
                                    }
                                }) {
                    Theme.insetBackground
                }
            }
            .clipped()
    }

    private var arrowPill: some View {
        HStack(spacing: 0) {
            Button { flip(by: -1) } label: {
                Image(systemName: "chevron.left")
                    .font(.subheadline.weight(.bold))
                    .frame(width: 40, height: 34)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("上一张")
            Button { flip(by: 1) } label: {
                Image(systemName: "chevron.right")
                    .font(.subheadline.weight(.bold))
                    .frame(width: 40, height: 34)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("下一张")
        }
        .foregroundStyle(.primary)
        // Flat material, not glassEffect-in-container: interactive
        // glass inside GlassEffectContainer can swallow button taps
        // on iOS 26 (same bug that trapped the image viewer).
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(
            Color.primary.opacity(0.08), lineWidth: 1))
    }

    private func flip(by delta: Int) {
        withAnimation(reduceMotion ? Motion.fade : Motion.springy) {
            index = ((index + delta) % count + count) % count
            dragOffset = 0
        }
    }
}

/// One in-content image at native-feeling size: stickers capped
/// small and left-aligned; photos full card width with a height
/// cap (taller ones cropped with a 长图 badge, tap for full image).
struct ContentImageView: View {
    let image: ContentImage
    let sizeOption: ImageSizeOption
    let onTap: () -> Void
    /// Aspect learned after load when the source carried no dimensions.
    @State private var loadedAspect: CGFloat?

    private var aspectRatio: CGFloat? {
        image.aspectRatio ?? loadedAspect
    }

    /// Estimated card content width (screen minus card margins and
    /// padding); exact width comes from maxWidth, this only drives
    /// the height calculation.
    private var contentWidth: CGFloat {
        UIScreen.main.bounds.width - 72
    }

    var body: some View {
        Button(action: onTap) {
            if image.isSticker {
                stickerBody
            } else {
                photoBody
            }
        }
        .buttonStyle(.springyCard(scale: 0.985))
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var stickerWidth: CGFloat {
        // Near-natural size: a 160px sticker at ~120pt, tiny ones
        // not upscaled into blur, capped by the size setting.
        let natural = image.width.map { CGFloat($0) * 0.75 } ?? sizeOption.stickerWidth
        return min(sizeOption.stickerWidth, max(72, natural))
    }

    private var stickerBody: some View {
        RemoteImageView(url: image.url,
                        maxPixelSize: sizeOption.stickerWidth * 3,
                        contentMode: .fit,
                        showsFailureLabel: true,
                        onImageSize: { size in
                            if size.height > 0 { loadedAspect = size.width / size.height }
                        }) {
            Theme.insetBackground
                .frame(width: stickerWidth, height: stickerWidth)
        }
        .frame(width: stickerWidth)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [Color.white.opacity(0.55),
                                 Color.primary.opacity(0.07)],
                        startPoint: .top, endPoint: .bottom),
                    lineWidth: 1)
        )
    }

    /// Minimum height for very wide images, so a wide collage
    /// doesn't collapse into a thin strip; sides crop instead.
    private var photoMinHeight: CGFloat { sizeOption.imageHeightCap * 0.36 }

    private var photoHeight: CGFloat {
        guard let aspectRatio, aspectRatio > 0 else {
            return sizeOption.imageHeightCap * 0.66
        }
        return min(sizeOption.imageHeightCap,
                   max(photoMinHeight, contentWidth / aspectRatio))
    }

    /// "长图" when cropped vertically, "宽图" when cropped
    /// horizontally, nil when the whole image fits.
    private var cropBadge: String? {
        guard let aspectRatio, aspectRatio > 0 else { return nil }
        let natural = contentWidth / aspectRatio
        if natural > sizeOption.imageHeightCap + 1 { return "长图" }
        if natural < photoMinHeight - 1 { return "宽图" }
        return nil
    }

    private var photoBody: some View {
        // Fixed-size base + overlay + clip. The previous ZStack
        // adopted the fill-mode image's overflow width (a wide
        // collage reported wider than the card), so clipShape
        // clipped to the overflow, not the card — images spilled
        // past the card edges. Clipping against the fixed base
        // keeps the photo strictly inside the card width.
        Color.clear
            .frame(maxWidth: .infinity)
            .frame(height: photoHeight)
            .overlay {
                RemoteImageView(url: image.url, maxPixelSize: 1200,
                                contentMode: .fill,
                                showsFailureLabel: true,
                                onImageSize: { size in
                                    if size.height > 0 {
                                        loadedAspect = size.width / size.height
                                    }
                                }) {
                    Theme.insetBackground
                }
            }
            .clipped()
            .overlay(alignment: .bottomTrailing) {
                if let cropBadge {
                    Text(cropBadge)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(.ultraThinMaterial, in: Capsule())
                        .overlay(Capsule().fill(Color.black.opacity(0.28)))
                        .overlay(Capsule().strokeBorder(
                            Color.white.opacity(0.35), lineWidth: 1))
                        .padding(10)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [Color.white.opacity(0.60),
                                     Color.primary.opacity(0.08)],
                            startPoint: .top, endPoint: .bottom),
                        lineWidth: 1)
            )
            .shadow(color: Color.black.opacity(0.16), radius: 12, x: 0, y: 5)
            .animation(Motion.elegant, value: photoHeight)
    }
}

extension URL: @retroactive Identifiable {
    public var id: String { absoluteString }
}

// MARK: - Search result row

/// Thread search result card, shared by board search and the
/// search tab. `showForum` is off inside a board (redundant there).
struct SearchResultRowView: View {
    @EnvironmentObject private var theme: ThemeStore
    let item: SearchThreadItem
    var showForum: Bool = true

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                InitialAvatarView(name: item.username, size: 28)
                VStack(alignment: .leading, spacing: 1) {
                    Text(item.username)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    if !item.timeText.isEmpty {
                        Text(item.timeText)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                if item.isVideo {
                    BadgeView(text: "视频", systemImage: "play.fill", color: .blue)
                }
                if showForum, let forum = item.forumName, !forum.isEmpty {
                    BadgeView(text: forum)
                }
            }

            Text(item.title)
                .font(.body.weight(.semibold))
                .foregroundStyle(.primary)
                .lineSpacing(3)
                .lineLimit(3)
                .multilineTextAlignment(.leading)

            if let summary = item.summary, !summary.isEmpty {
                Text(summary)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineSpacing(2)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
            }

            HStack(spacing: 16) {
                CountLabel(value: item.recommendNum,
                           systemImage: item.recommendNum > 0 ? "hand.thumbsup.fill" : "hand.thumbsup",
                           color: item.recommendNum >= 100 ? theme.accent : Color.secondary)
                CountLabel(value: item.replies,
                           systemImage: "bubble.right.fill",
                           color: item.replies >= 200 ? Color.red : Color.secondary)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Color(uiColor: .tertiaryLabel))
            }
            .font(.caption.weight(.medium))
        }
        .cardStyle(padding: 14)
        .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

// MARK: - Video

/// Ensures only one inline video plays at a time across the app.
@MainActor
final class VideoPlaybackCoordinator {
    static let shared = VideoPlaybackCoordinator()
    private weak var current: AVPlayer?

    func claim(_ player: AVPlayer) {
        if let current, current !== player {
            current.pause()
        }
        current = player
    }
}

/// Inline native video: poster + play button + duration badge; tapping
/// swaps in SwiftUI's VideoPlayer (AVKit) with system controls and PiP.
/// The signed mp4 stream needs no special headers (verified
/// 2026-12-18), so a plain AVPlayerItem works.
struct VideoBlockView: View {
    @EnvironmentObject private var settings: SettingsStore
    let video: VideoInfo
    var loadPoster: Bool = true
    @State private var player: AVPlayer?
    @State private var started = false
    @State private var failed = false
    @State private var playTick = 0
    @State private var showFullscreen = false

    private var aspectRatio: CGFloat {
        if let w = video.width, let h = video.height, w > 0, h > 0 {
            return min(max(CGFloat(w) / CGFloat(h), 0.5), 16.0 / 9.0)
        }
        return 16.0 / 9.0
    }

    private var durationText: String? {
        guard let seconds = video.durationSeconds, seconds > 0 else { return nil }
        if seconds >= 3600 {
            return String(format: "%d:%02d:%02d", seconds / 3600, (seconds % 3600) / 60, seconds % 60)
        }
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }

    var body: some View {
        ZStack {
            if started, let player, !failed {
                VideoPlayer(player: player)
                    .aspectRatio(aspectRatio, contentMode: .fit)
                    .frame(maxWidth: .infinity, maxHeight: settings.imageSize.videoHeightCap)
                    .background(Color.black)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(alignment: .topTrailing) {
                        fullscreenButton
                            .padding(10)
                    }
                    .onReceive(player.currentItem!.publisher(for: \.status)) { status in
                        if status == .failed {
                            withAnimation(Motion.elegant) { failed = true }
                        }
                    }
                    .transition(.opacity.combined(with: .scale(scale: 0.98)))
            } else {
                posterButton
                    .transition(.opacity.combined(with: .scale(scale: 0.98)))
                    .overlay(alignment: .topTrailing) {
                        fullscreenButton
                            .padding(10)
                    }
            }
        }
        .fullScreenCover(isPresented: $showFullscreen, onDismiss: {
            // Back to inline: keep position, paused.
            player?.pause()
        }) {
            if let player {
                ZStack(alignment: .topLeading) {
                    FullscreenVideoView(player: player)
                        .ignoresSafeArea()
                    // Fallback close: AVPlayerViewController's own
                    // done button does not always dismiss when
                    // hosted inside a SwiftUI fullScreenCover.
                    Button {
                        showFullscreen = false
                    } label: {
                        Image(systemName: "xmark")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.white)
                            .frame(width: 34, height: 34)
                            .liquidGlass(in: Circle(),
                                         tint: Color.black.opacity(0.35),
                                         interactive: true)
                    }
                    .buttonStyle(.springyCard(scale: 0.9))
                    .padding(.leading, 16)
                    .padding(.top, 8)
                    .accessibilityLabel("退出全屏")
                }
                .background(Color.black)
            }
        }
        .animation(Motion.elegant, value: started)
        .animation(Motion.elegant, value: failed)
        .haptic(.impact(weight: .light), trigger: playTick)
        .onDisappear {
            player?.pause()
        }
    }

    private var posterButton: some View {
        Button {
            playTick += 1
            startPlayback()
        } label: {
            ZStack {
                if loadPoster, let posterURL = video.posterURL {
                    RemoteImageView(url: posterURL, maxPixelSize: 1200) {
                        Theme.insetBackground
                    }
                } else {
                    Theme.insetBackground
                }
                Color.black.opacity(0.18)
                VStack(spacing: 8) {
                    ZStack {
                        Color.clear
                            .frame(width: 64, height: 64)
                            .liquidGlass(in: Circle(), interactive: true)
                        Image(systemName: "play.fill")
                            .font(.system(size: 24, weight: .semibold))
                            .symbolEffect(.bounce, value: playTick)
                            .foregroundStyle(.white)
                            .offset(x: 2)
                    }
                    .shadow(color: Color.black.opacity(0.25), radius: 8, y: 3)
                    if failed {
                        Text("视频加载失败，点击重试")
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .liquidGlassCapsule(tint: Color.black.opacity(0.35))
                    }
                }
                if let durationText {
                    VStack {
                        Spacer()
                        HStack {
                            Spacer()
                            Text(durationText)
                                .font(.caption.monospacedDigit().weight(.semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .liquidGlassCapsule(tint: Color.black.opacity(0.35))
                        }
                    }
                    .padding(10)
                }
            }
            .aspectRatio(aspectRatio, contentMode: .fit)
            .frame(maxWidth: .infinity, maxHeight: settings.imageSize.videoHeightCap)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.05), lineWidth: 1)
            )
        }
        .buttonStyle(.springyCard(scale: 0.985))
    }

    /// Explicit fullscreen entry. SwiftUI's inline VideoPlayer does
    /// not reliably show its own fullscreen button inside a List
    /// card, so we present AVPlayerViewController ourselves with
    /// the same AVPlayer (position carries over).
    private var fullscreenButton: some View {
        Button {
            playTick += 1
            openFullscreen()
        } label: {
            Image(systemName: "arrow.up.left.and.arrow.down.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.white)
                .frame(width: 32, height: 32)
                .liquidGlass(in: Circle(), tint: Color.black.opacity(0.35),
                             interactive: true)
        }
        .buttonStyle(.springyCard(scale: 0.9))
        .accessibilityLabel("全屏播放")
    }

    private func ensurePlayer() -> AVPlayer {
        if let player, !failed { return player }
        // Sound even with the silent switch on, like the official app.
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        try? AVAudioSession.sharedInstance().setActive(true)
        let item = AVPlayerItem(url: video.url)
        let newPlayer = AVPlayer(playerItem: item)
        player = newPlayer
        failed = false
        VideoPlaybackCoordinator.shared.claim(newPlayer)
        return newPlayer
    }

    private func startPlayback() {
        let player = ensurePlayer()
        withAnimation(Motion.elegant) {
            started = true
        }
        player.play()
    }

    private func openFullscreen() {
        let player = ensurePlayer()
        started = true
        showFullscreen = true
        player.play()
    }
}

/// App-wide orientation lock. The app UI is portrait-only; the
/// fullscreen player temporarily allows landscape. Info.plist
/// lists portrait + both landscapes (a VC cannot exceed the plist
/// on iPhone), and the app delegate returns this mask, so the
/// rest of the UI never rotates.
enum OrientationLock {
    static var mask: UIInterfaceOrientationMask = .portrait

    static func allowLandscape() {
        mask = .allButUpsideDown
        requestUpdate()
    }

    static func lockPortrait() {
        mask = .portrait
        requestUpdate()
    }

    private static func requestUpdate() {
        guard let scene = UIApplication.shared.connectedScenes
            .first(where: { $0.activationState == .foregroundActive })
            as? UIWindowScene else { return }
        scene.requestGeometryUpdate(
            UIWindowScene.GeometryPreferences.iOS(interfaceOrientations: mask))
        scene.windows.first?.rootViewController?
            .setNeedsUpdateOfSupportedInterfaceOrientations()
    }
}

/// AVPlayerViewController that may rotate to landscape while the
/// rest of the app stays portrait.
final class FullscreenPlayerViewController: AVPlayerViewController {
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask {
        .allButUpsideDown
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        OrientationLock.allowLandscape()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        OrientationLock.lockPortrait()
    }
}

struct FullscreenVideoView: UIViewControllerRepresentable {
    let player: AVPlayer

    func makeUIViewController(context: Context) -> FullscreenPlayerViewController {
        let controller = FullscreenPlayerViewController()
        controller.player = player
        controller.showsPlaybackControls = true
        controller.allowsPictureInPicturePlayback = true
        controller.videoGravity = .resizeAspect
        return controller
    }

    func updateUIViewController(_ controller: FullscreenPlayerViewController,
                                context: Context) {
        if controller.player !== player {
            controller.player = player
        }
    }
}

/// Full-screen image viewer: pages through every image in the
/// post/comment, pinch/double-tap zoom per page, close and save
/// buttons, "3/9" index pill. Swipe down (when not zoomed) or
/// tap ✕ to exit.
///
/// Exit path is explicit: `onClose` resets the presenter's
/// selection binding to nil, with `dismiss()` as backup. The top
/// bar deliberately avoids GlassEffectContainer / interactive
/// glassEffect — wrapped in a glass container the buttons' taps
/// were swallowed on iOS 26 and the viewer could not be closed.
struct ImagePreviewView: View {
    let urls: [URL]
    let onClose: () -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var current: Int
    @State private var savedURL: URL?
    @State private var closeTick = 0
    /// Vertical drag offset for swipe-down-to-dismiss.
    @State private var dragOffset: CGFloat = 0
    /// Whether the current page is zoomed in (blocks swipe-down).
    @State private var isZoomed = false

    init(urls: [URL], index: Int, onClose: @escaping () -> Void) {
        self.urls = urls
        self.onClose = onClose
        _current = State(initialValue: min(max(index, 0), max(urls.count - 1, 0)))
    }

    private var currentURL: URL? {
        urls.indices.contains(current) ? urls[current] : nil
    }

    /// Background fades as the image is dragged down.
    private var backgroundOpacity: Double {
        let progress = min(max(dragOffset, 0) / 320, 1)
        return 1 - Double(progress) * 0.65
    }

    var body: some View {
        ZStack {
            Color.black
                .opacity(backgroundOpacity)
                .ignoresSafeArea()
            TabView(selection: $current) {
                ForEach(Array(urls.enumerated()), id: \.offset) { offset, url in
                    ZoomableImagePage(url: url) { zoomed in
                        if offset == current {
                            isZoomed = zoomed
                        }
                    }
                    .tag(offset)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .ignoresSafeArea()
            .offset(y: dragOffset)
            topBar
                .zIndex(1)
        }
        .simultaneousGesture(swipeDownGesture)
        .haptic(.impact(weight: .light), trigger: closeTick)
        .haptic(.selection, trigger: current)
        .haptic(.success, trigger: savedURL)
        .statusBarHidden()
        .onChange(of: current) { _, _ in
            isZoomed = false
        }
    }

    private var topBar: some View {
        VStack {
            HStack {
                Button {
                    close()
                } label: {
                    Image(systemName: "xmark")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(width: 44, height: 44)
                        .background(.ultraThinMaterial, in: Circle())
                        .overlay(Circle().strokeBorder(
                            Color.white.opacity(0.18), lineWidth: 1))
                        .contentShape(Circle())
                }
                .buttonStyle(.springyCard(scale: 0.9))
                .accessibilityLabel("关闭")
                Spacer()
                if urls.count > 1 {
                    Text("\(current + 1)/\(urls.count)")
                        .font(.subheadline.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Color.black.opacity(0.45), in: Capsule())
                        .overlay(Capsule().strokeBorder(
                            Color.white.opacity(0.15), lineWidth: 1))
                        .allowsHitTesting(false)
                }
                Spacer()
                Button {
                    saveToPhotos()
                } label: {
                    Image(systemName: savedURL == currentURL
                          ? "checkmark" : "square.and.arrow.down")
                        .font(.body.weight(.semibold))
                        .symbolEffect(.bounce, value: savedURL)
                        .contentTransition(.symbolEffect(.replace))
                        .foregroundStyle(.white)
                        .frame(width: 44, height: 44)
                        .background(.ultraThinMaterial, in: Circle())
                        .overlay(Circle().strokeBorder(
                            Color.white.opacity(0.18), lineWidth: 1))
                        .contentShape(Circle())
                }
                .buttonStyle(.springyCard(scale: 0.9))
                .accessibilityLabel("保存图片")
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            Spacer()
        }
    }

    /// Drag down to dismiss (only when not zoomed and the drag is
    /// clearly vertical, so horizontal paging is untouched).
    private var swipeDownGesture: some Gesture {
        DragGesture(minimumDistance: 24)
            .onChanged { value in
                guard !isZoomed else { return }
                let dy = value.translation.height
                let dx = value.translation.width
                if dy > 0 && dy > abs(dx) * 1.5 {
                    dragOffset = dy
                }
            }
            .onEnded { value in
                guard !isZoomed else { return }
                let dy = value.translation.height
                let dx = value.translation.width
                if dy > 110 && dy > abs(dx) * 1.5 {
                    close()
                } else if dragOffset != 0 {
                    withAnimation(reduceMotion ? Motion.fade : Motion.springy) {
                        dragOffset = 0
                    }
                }
            }
    }

    private func close() {
        closeTick += 1
        onClose()
        dismiss()
    }

    private func saveToPhotos() {
        guard let url = currentURL else { return }
        Task {
            guard let (data, _) = try? await URLSession.shared.data(from: url),
                  let image = UIImage(data: data) else { return }
            UIImageWriteToSavedPhotosAlbum(image, nil, nil, nil)
            savedURL = url
        }
    }
}

/// One zoomable page of the full-screen viewer. Zoom state is
/// per-page and resets when the page leaves the screen.
private struct ZoomableImagePage: View {
    let url: URL
    let onZoomChanged: (Bool) -> Void
    @State private var scale: CGFloat = 1
    @State private var lastScale: CGFloat = 1
    @State private var zoomTick = 0

    var body: some View {
        AsyncImage(url: url) { phase in
            switch phase {
            case .success(let image):
                image
                    .resizable()
                    .scaledToFit()
                    .fadeInOnAppear(duration: 0.35)
                    .scaleEffect(scale)
                    .gesture(
                        MagnificationGesture()
                            .onChanged { value in
                                scale = max(1, min(4, lastScale * value))
                                onZoomChanged(scale > 1.01)
                            }
                            .onEnded { _ in
                                lastScale = scale
                                onZoomChanged(scale > 1.01)
                            }
                    )
                    .onTapGesture(count: 2) {
                        zoomTick += 1
                        withAnimation(Motion.springy) {
                            scale = scale > 1 ? 1 : 2
                            lastScale = scale
                        }
                        onZoomChanged(scale > 1.01)
                    }
            case .failure:
                Label("图片加载失败", systemImage: "photo")
                    .foregroundStyle(.white)
            default:
                ProgressView().tint(.white)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .haptic(.selection, trigger: zoomTick)
        .onDisappear {
            scale = 1
            lastScale = 1
            onZoomChanged(false)
        }
    }
}

// MARK: - States

struct ErrorStateView: View {
    let message: String
    let retry: () -> Void
    @State private var appearTick = 0
    @State private var retryTick = 0

    var body: some View {
        ContentUnavailableView {
            Label("加载失败", systemImage: "wifi.exclamationmark")
        } description: {
            Text(message)
        } actions: {
            Button("重试") {
                retryTick += 1
                retry()
            }
            .prominentActionButtonStyle()
        }
        .background(AmbientBackgroundView())
        .fadeInOnAppear()
        .onAppear { appearTick += 1 }
        .haptic(.error, trigger: appearTick)
        .haptic(.impact(weight: .light), trigger: retryTick)
    }
}

struct LoadingStateView: View {
    var body: some View {
        VStack(spacing: 12) {
            ProgressView()
                .controlSize(.large)
            Text("加载中…")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(AmbientBackgroundView())
        .fadeInOnAppear()
    }
}
