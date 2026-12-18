import SwiftUI
import UIKit
import AVKit
import AVFoundation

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
                if reduceMotion || !EntranceRegistry.shared.claim(id) {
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
        .liquidGlassCapsule(tint: theme.accent.opacity(0.28), interactive: interactive)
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
    /// White/dark card with continuous corners, hairline and soft shadow.
    func cardStyle(padding: CGFloat = 14, cornerRadius: CGFloat = 16) -> some View {
        self
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.cardBackground,
                        in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.05), lineWidth: 1)
            )
            .shadow(color: Color.black.opacity(0.05), radius: 8, x: 0, y: 2)
    }

    /// List row chrome for card rows on a grouped background.
    func cardRow(top: CGFloat = 5, bottom: CGFloat = 5) -> some View {
        self
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: top, leading: 16, bottom: bottom, trailing: 16))
    }

    /// Warm grouped backdrop for plain lists of cards.
    func groupedList() -> some View {
        self
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(Theme.groupedBackground)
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

/// Section header with an accent icon, used above card groups.
struct CardSectionHeader: View {
    @EnvironmentObject private var theme: ThemeStore
    let title: String
    var systemImage: String? = nil
    var trailing: String? = nil

    var body: some View {
        HStack(spacing: 6) {
            if let systemImage {
                Image(systemName: systemImage)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(theme.accent)
            }
            Text(title)
                .font(.headline)
                .foregroundStyle(.primary)
            Spacer()
            if let trailing {
                Text(trailing)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .textCase(nil)
        .padding(.top, 10)
        .padding(.bottom, 2)
    }
}

/// Small capsule badge, e.g. 热帖 / 视频 / 楼主.
struct BadgeView: View {
    @EnvironmentObject private var theme: ThemeStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let text: String
    var systemImage: String? = nil
    /// nil follows the user's theme color.
    var color: Color? = nil

    private var resolvedColor: Color { color ?? theme.accent }

    var body: some View {
        HStack(spacing: 3) {
            if let systemImage {
                Image(systemName: systemImage)
                    .font(.caption2.weight(.bold))
                    .symbolEffect(.pulse,
                                  options: .repeating.speed(0.45),
                                  isActive: systemImage == "flame.fill" && !reduceMotion)
            }
            Text(text)
                .font(.caption2.weight(.semibold))
        }
        .foregroundStyle(resolvedColor)
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .liquidGlassCapsule(tint: resolvedColor.opacity(0.28))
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
    }
}

// MARK: - Avatars & logos

struct AvatarView: View {
    @EnvironmentObject private var theme: ThemeStore
    let url: URL?
    var size: CGFloat = 36

    var body: some View {
        Group {
            if let url {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let image):
                        image.resizable().scaledToFill()
                            .fadeInOnAppear(duration: 0.25)
                    default:
                        placeholder
                    }
                }
            } else {
                placeholder
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay(Circle().strokeBorder(Color.primary.opacity(0.06), lineWidth: 1))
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
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let image):
                        image.resizable().scaledToFill()
                            .fadeInOnAppear(duration: 0.25)
                    default:
                        initialTile
                    }
                }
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
                    AsyncImage(url: url) { phase in
                        switch phase {
                        case .success(let image):
                            image.resizable().scaledToFit()
                                .fadeInOnAppear(duration: 0.25)
                        default:
                            placeholder
                        }
                    }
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

/// Renders parsed post content: text paragraphs and tappable images.
struct ContentBlocksView: View {
    let blocks: [ContentBlock]
    @EnvironmentObject private var settings: SettingsStore
    @State private var previewURL: URL?
    @State private var imageTapTick = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                switch block {
                case .text(let text):
                    Text(text)
                        .font(.system(size: 16 * settings.fontScale))
                        .lineSpacing(4)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                case .image(let url):
                    if settings.loadImages {
                        Button {
                            imageTapTick += 1
                            previewURL = url
                        } label: {
                            AsyncImage(url: url) { phase in
                                switch phase {
                                case .success(let image):
                                    image.resizable().scaledToFit()
                                        .fadeInOnAppear(duration: 0.35)
                                case .failure:
                                    Label("图片加载失败", systemImage: "photo")
                                        .foregroundStyle(.secondary)
                                        .frame(maxWidth: .infinity, minHeight: 80)
                                        .background(Theme.insetBackground)
                                default:
                                    ProgressView()
                                        .frame(maxWidth: .infinity, minHeight: 80)
                                        .background(Theme.insetBackground)
                                }
                            }
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .strokeBorder(Color.primary.opacity(0.05), lineWidth: 1)
                            )
                        }
                        .buttonStyle(.springyCard(scale: 0.985))
                    } else {
                        Label("图片已隐藏", systemImage: "photo")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .liquidGlassCapsule()
                    }
                case .video(let video):
                    VideoBlockView(video: video, loadPoster: settings.loadImages)
                }
            }
        }
        .haptic(.impact(weight: .light), trigger: imageTapTick)
        .sheet(item: $previewURL) { url in
            ImagePreviewView(url: url)
        }
    }
}

extension URL: @retroactive Identifiable {
    public var id: String { absoluteString }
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
    let video: VideoInfo
    var loadPoster: Bool = true
    @State private var player: AVPlayer?
    @State private var started = false
    @State private var failed = false
    @State private var playTick = 0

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
                    .frame(maxWidth: .infinity, maxHeight: 520)
                    .background(Color.black)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .onReceive(player.currentItem!.publisher(for: \.status)) { status in
                        if status == .failed {
                            withAnimation(Motion.elegant) { failed = true }
                        }
                    }
                    .transition(.opacity.combined(with: .scale(scale: 0.98)))
            } else {
                posterButton
                    .transition(.opacity.combined(with: .scale(scale: 0.98)))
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
                    AsyncImage(url: posterURL) { phase in
                        switch phase {
                        case .success(let image):
                            image.resizable().scaledToFill()
                                .fadeInOnAppear(duration: 0.35)
                        default:
                            Theme.insetBackground
                        }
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
            .frame(maxWidth: .infinity, maxHeight: 520)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.05), lineWidth: 1)
            )
        }
        .buttonStyle(.springyCard(scale: 0.985))
    }

    private func startPlayback() {
        // Sound even with the silent switch on, like the official app.
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        try? AVAudioSession.sharedInstance().setActive(true)
        let item = AVPlayerItem(url: video.url)
        let newPlayer = AVPlayer(playerItem: item)
        player = newPlayer
        withAnimation(Motion.elegant) {
            failed = false
            started = true
        }
        VideoPlaybackCoordinator.shared.claim(newPlayer)
        newPlayer.play()
    }
}

struct ImagePreviewView: View {
    let url: URL
    @Environment(\.dismiss) private var dismiss
    @State private var scale: CGFloat = 1
    @State private var lastScale: CGFloat = 1
    @State private var saved = false
    @State private var closeTick = 0
    @State private var zoomTick = 0

    var body: some View {
        NavigationStack {
            ZStack {
                Color.black.ignoresSafeArea()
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
                                    }
                                    .onEnded { _ in lastScale = scale }
                            )
                            .onTapGesture(count: 2) {
                                zoomTick += 1
                                withAnimation(Motion.springy) {
                                    scale = scale > 1 ? 1 : 2
                                    lastScale = scale
                                }
                            }
                    case .failure:
                        Label("图片加载失败", systemImage: "photo")
                            .foregroundStyle(.white)
                    default:
                        ProgressView().tint(.white)
                    }
                }
            }
            .overlay(alignment: .top) {
                HStack {
                    Button {
                        closeTick += 1
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(.primary)
                            .frame(width: 44, height: 44)
                            .liquidGlass(in: Circle(), interactive: true)
                    }
                    .buttonStyle(.springyCard(scale: 0.9))
                    .accessibilityLabel("关闭")
                    Spacer()
                    Button {
                        saveToPhotos()
                    } label: {
                        Image(systemName: saved ? "checkmark" : "square.and.arrow.down")
                            .font(.body.weight(.semibold))
                            .symbolEffect(.bounce, value: saved)
                            .contentTransition(.symbolEffect(.replace))
                            .foregroundStyle(.primary)
                            .frame(width: 44, height: 44)
                            .liquidGlass(in: Circle(), interactive: true)
                    }
                    .buttonStyle(.springyCard(scale: 0.9))
                    .accessibilityLabel("保存图片")
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .glassGroup()
            }
            .haptic(.impact(weight: .light), trigger: closeTick)
            .haptic(.selection, trigger: zoomTick)
            .haptic(.success, trigger: saved)
        }
    }

    private func saveToPhotos() {
        Task {
            guard let (data, _) = try? await URLSession.shared.data(from: url),
                  let image = UIImage(data: data) else { return }
            UIImageWriteToSavedPhotosAlbum(image, nil, nil, nil)
            saved = true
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
        .background(Theme.groupedBackground)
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
        .background(Theme.groupedBackground)
        .fadeInOnAppear()
    }
}
