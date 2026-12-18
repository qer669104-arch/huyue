import SwiftUI
import UIKit

// MARK: - Theme

enum Theme {
    /// Hupu-ish orange accent.
    static let accent = Color(red: 1.0, green: 0.42, blue: 0.0)
    static let accentDeep = Color(red: 0.92, green: 0.30, blue: 0.02)
    static var groupedBackground: Color { Color(uiColor: .systemGroupedBackground) }
    static var cardBackground: Color { Color(uiColor: .secondarySystemGroupedBackground) }
    static var insetBackground: Color { Color(uiColor: .tertiarySystemGroupedBackground) }

    static var accentGradient: LinearGradient {
        LinearGradient(colors: [accent, accentDeep],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    /// Deterministic pleasant color for initial-letter avatars.
    static func color(for seed: String) -> Color {
        let palette: [Color] = [.orange, .blue, .green, .purple, .pink, .teal, .indigo, .red]
        var hash = 0
        for scalar in seed.unicodeScalars { hash = (hash &* 31) &+ Int(scalar.value) }
        return palette[((hash % palette.count) + palette.count) % palette.count]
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
        .buttonStyle(.plain)
        .haptic(.impact(weight: .light), trigger: tapTick)
    }
}

/// Section header with an accent icon, used above card groups.
struct CardSectionHeader: View {
    let title: String
    var systemImage: String? = nil
    var trailing: String? = nil

    var body: some View {
        HStack(spacing: 6) {
            if let systemImage {
                Image(systemName: systemImage)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.accent)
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
    let text: String
    var systemImage: String? = nil
    var color: Color = Theme.accent

    var body: some View {
        HStack(spacing: 3) {
            if let systemImage {
                Image(systemName: systemImage)
                    .font(.caption2.weight(.bold))
            }
            Text(text)
                .font(.caption2.weight(.semibold))
        }
        .foregroundStyle(color)
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(color.opacity(0.13), in: Capsule())
    }
}

/// iOS-Settings-style colored icon tile.
struct IconTileView: View {
    let systemImage: String
    var color: Color = Theme.accent
    var size: CGFloat = 30

    var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: size * 0.52, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(
                LinearGradient(colors: [color.opacity(0.85), color],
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
    let url: URL?
    var size: CGFloat = 36

    var body: some View {
        Group {
            if let url {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let image):
                        image.resizable().scaledToFill()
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
            Theme.accentGradient.opacity(0.85)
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
            ForEach(blocks) { block in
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
                        .buttonStyle(.plain)
                    } else {
                        Label("图片已隐藏", systemImage: "photo")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Theme.insetBackground, in: Capsule())
                    }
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
                                withAnimation {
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
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") {
                        closeTick += 1
                        dismiss()
                    }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        saveToPhotos()
                    } label: {
                        Image(systemName: saved ? "checkmark" : "square.and.arrow.down")
                    }
                }
            }
            .toolbarBackground(.hidden, for: .navigationBar)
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
            .buttonStyle(.borderedProminent)
        }
        .background(Theme.groupedBackground)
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
    }
}
