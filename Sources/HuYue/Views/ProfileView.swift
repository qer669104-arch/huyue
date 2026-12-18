import SwiftUI

struct ProfileView: View {
    @EnvironmentObject private var theme: ThemeStore
    @EnvironmentObject private var session: SessionStore
    @EnvironmentObject private var settings: SettingsStore
    @EnvironmentObject private var history: HistoryStore
    @State private var cookieInput = ""
    @State private var showCookieHelp = false
    @AppStorage(Haptics.storageKey) private var hapticFeedbackEnabled = true
    @AppStorage(HighRefreshRate.storageKey) private var force120Hz = true
    @State private var sliderTick = 0
    @State private var saveCookieTick = 0
    @State private var logoutTick = 0

    var body: some View {
        NavigationStack {
            List {
                Section {
                    headerCard
                        .staggeredEntrance(id: "profile-header", index: 0)
                        .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 6, trailing: 16))
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }

                Section {
                    if session.isLoggedIn {
                        HStack(spacing: 12) {
                            IconTileView(systemImage: "checkmark.seal.fill", color: .green)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("已登录")
                                    .font(.body.weight(.medium))
                                Text("Cookie 已保存在本机钥匙串")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Button(role: .destructive) {
                            logoutTick += 1
                            session.cookie = nil
                            cookieInput = ""
                        } label: {
                            HStack(spacing: 12) {
                                IconTileView(systemImage: "rectangle.portrait.and.arrow.right", color: .red)
                                Text("退出登录")
                            }
                        }
                    } else {
                        HStack(alignment: .top, spacing: 12) {
                            IconTileView(systemImage: "person.crop.circle.badge.questionmark", color: .gray)
                            Text("游客模式可浏览论坛与赛事。粘贴登录 Cookie 后，请求会带上你的登录态。")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        TextField("粘贴 Cookie", text: $cookieInput, axis: .vertical)
                            .lineLimit(3...6)
                            .font(.caption.monospaced())
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                        Button {
                            let trimmed = cookieInput.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard !trimmed.isEmpty else { return }
                            saveCookieTick += 1
                            session.cookie = trimmed
                            cookieInput = ""
                        } label: {
                            HStack(spacing: 12) {
                                IconTileView(systemImage: "key.fill", color: theme.accent)
                                Text("保存 Cookie")
                                    .foregroundStyle(.primary)
                            }
                        }
                        .disabled(cookieInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        Button {
                            showCookieHelp = true
                        } label: {
                            HStack(spacing: 12) {
                                IconTileView(systemImage: "questionmark.circle.fill", color: .blue)
                                Text("Cookie 怎么获取？")
                                    .foregroundStyle(.primary)
                            }
                        }
                    }
                } header: {
                    Text("账号")
                }

                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 12) {
                            IconTileView(systemImage: "textformat.size", color: .blue)
                            Text("字号")
                            Spacer()
                            Text("\(Int(settings.fontScale * 100))%")
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                                .contentTransition(.numericText())
                                .animation(Motion.snappy, value: settings.fontScale)
                        }
                        Slider(value: $settings.fontScale, in: 0.85...1.3, step: 0.05) { editing in
                            if !editing { sliderTick += 1 }
                        }
                    }
                    Toggle(isOn: $settings.loadImages) {
                        HStack(spacing: 12) {
                            IconTileView(systemImage: "photo.fill", color: .green)
                            Text("加载图片")
                        }
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 12) {
                            IconTileView(systemImage: "photo.on.rectangle.angled", color: .indigo)
                            Text("图片大小")
                            Spacer()
                            Text(settings.imageSize.title)
                                .foregroundStyle(.secondary)
                        }
                        Picker("图片大小", selection: $settings.imageSizeRaw) {
                            ForEach(ImageSizeOption.allCases) { option in
                                Text(option.title).tag(option.rawValue)
                            }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                    }
                    Toggle(isOn: $hapticFeedbackEnabled) {
                        HStack(spacing: 12) {
                            IconTileView(systemImage: "waveform", color: .pink)
                            Text("震动反馈")
                        }
                    }
                    Toggle(isOn: $force120Hz) {
                        HStack(spacing: 12) {
                            IconTileView(systemImage: "gauge.with.dots.needle.100percent", color: .orange)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("强制 120Hz 高刷")
                                Text("解除动画 60Hz 上限并请求高刷新率，实际帧率仍受系统调度")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                } header: {
                    Text("阅读")
                }

                Section {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 12) {
                            IconTileView(systemImage: "circle.lefthalf.filled", color: .purple)
                            Text("外观")
                        }
                        Picker("外观", selection: $settings.appearance) {
                            Text("跟随系统").tag("system")
                            Text("浅色").tag("light")
                            Text("深色").tag("dark")
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                    }
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 12) {
                            IconTileView(systemImage: "rectangle.stack.fill", color: .indigo)
                            Text("背景风格")
                            Spacer()
                            backgroundPreview
                        }
                        Picker("背景风格", selection: $settings.backgroundStyleRaw) {
                            ForEach(BackgroundStyleOption.allCases) { option in
                                Text(option.title).tag(option.rawValue)
                            }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                    }
                    NavigationLink {
                        ThemeColorPickerView()
                    } label: {
                        HStack(spacing: 12) {
                            IconTileView(systemImage: "paintpalette.fill", color: theme.accent)
                            Text("主题色")
                            Spacer()
                            Circle()
                                .fill(theme.accent)
                                .frame(width: 22, height: 22)
                                .overlay(Circle().strokeBorder(Color.primary.opacity(0.08), lineWidth: 1))
                            Text(theme.currentPresetName ?? "自定义")
                                .foregroundStyle(.secondary)
                        }
                    }
                } header: {
                    Text("外观")
                }

                Section {
                    NavigationLink {
                        HistoryView()
                    } label: {
                        HStack(spacing: 12) {
                            IconTileView(systemImage: "clock.arrow.circlepath", color: .teal)
                            Text("历史记录")
                            Spacer()
                            if !history.entries.isEmpty {
                                Text("\(history.entries.count) 条")
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    Toggle(isOn: $settings.historyEnabled) {
                        HStack(spacing: 12) {
                            IconTileView(systemImage: "clock.fill", color: .gray)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("记录浏览历史")
                                Text("看过的帖子和比赛保存在本机，最多 200 条")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                } header: {
                    Text("历史")
                }

                Section {
                    HStack(spacing: 12) {
                        IconTileView(systemImage: "basketball.fill", color: theme.accent)
                        Text("应用")
                        Spacer()
                        Text("虎阅 1.0")
                            .foregroundStyle(.secondary)
                    }
                    HStack(alignment: .top, spacing: 12) {
                        IconTileView(systemImage: "info.circle.fill", color: .gray)
                        Text("虎阅是个人使用的非官方只读客户端，与虎扑官方无关。内容来自虎扑公开页面，版权归原作者与虎扑所有。")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    Text("关于")
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(AmbientBackgroundView())
            .navigationTitle("我的")
            .haptic(.selection, trigger: settings.appearance)
            .haptic(.selection, trigger: settings.loadImages)
            .haptic(.selection, trigger: settings.imageSizeRaw)
            .haptic(.selection, trigger: settings.backgroundStyleRaw)
            .haptic(.selection, trigger: hapticFeedbackEnabled)
            .haptic(.selection, trigger: force120Hz)
            .haptic(.selection, trigger: settings.historyEnabled)
            .onChange(of: force120Hz) { _, enabled in
                HighRefreshRate.apply(enabled: enabled)
            }
            .haptic(.selection, trigger: sliderTick)
            .haptic(.success, trigger: saveCookieTick)
            .haptic(.impact(weight: .light), trigger: logoutTick)
            .alert("获取 Cookie", isPresented: $showCookieHelp) {
                Button("知道了", role: .cancel) {}
            } message: {
                Text("在电脑浏览器登录 hupu.com 后，按 F12 打开开发者工具，在网络请求里复制 Cookie 一整行，粘贴到这里。\n\n警告：Cookie 等同于你的账号登录凭证，拿到它的人可以冒充你登录。只保存在本机钥匙串，不要发给任何人。")
            }
        }
    }

    /// Mini preview of the chosen background style, tinted live
    /// with the current theme color.
    private var backgroundPreview: some View {
        let colors: [Color]
        switch settings.backgroundStyle {
        case .pure:
            colors = [Theme.groupedBackground, Theme.groupedBackground]
        case .ambient:
            colors = [theme.accent.opacity(0.35),
                      Theme.groupedBackground]
        case .deep:
            colors = [theme.accent.opacity(0.55),
                      theme.accentDeep.opacity(0.35)]
        }
        return RoundedRectangle(cornerRadius: 7, style: .continuous)
            .fill(LinearGradient(colors: colors,
                                 startPoint: .top, endPoint: .bottom))
            .frame(width: 44, height: 28)
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
            )
            .animation(Motion.elegant, value: settings.backgroundStyleRaw)
            .animation(Motion.elegant, value: theme.themeColorHex)
    }

    private var headerCard: some View {
        HStack(spacing: 14) {
            Image(systemName: session.isLoggedIn ? "person.crop.circle.fill" : "person.crop.circle")
                .font(.system(size: 44))
                .foregroundStyle(.white)
                .frame(width: 64, height: 64)
                .liquidGlass(in: Circle(), tint: Color.white.opacity(0.18))
            VStack(alignment: .leading, spacing: 4) {
                Text(session.isLoggedIn ? "已登录" : "游客模式")
                    .font(.title3.bold())
                    .foregroundStyle(.white)
                Text(session.isLoggedIn ? "请求会带上你的登录态" : "浏览论坛与赛事无需登录")
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.85))
            }
            Spacer()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.accentGradient,
                    in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .shadow(color: theme.accent.opacity(0.35), radius: 12, x: 0, y: 6)
    }
}

/// Native theme-color picker: preset swatches plus a system ColorPicker
/// for a fully custom color. Applies live via ThemeStore.
struct ThemeColorPickerView: View {
    @EnvironmentObject private var theme: ThemeStore
    @State private var customColor: Color = Color(hex: ThemeStore.defaultHex)!
    @State private var pickTick = 0

    private let columns = [GridItem(.adaptive(minimum: 64), spacing: 16)]

    var body: some View {
        List {
            Section {
                LazyVGrid(columns: columns, spacing: 18) {
                    ForEach(ThemeStore.presets) { preset in
                        Button {
                            pickTick += 1
                            withAnimation(Motion.elegant) {
                                theme.themeColorHex = preset.hex
                            }
                            customColor = preset.color
                        } label: {
                            VStack(spacing: 6) {
                                ZStack {
                                    Circle()
                                        .fill(preset.color)
                                        .frame(width: 46, height: 46)
                                    if isSelected(preset.hex) {
                                        Color.clear
                                            .frame(width: 46, height: 46)
                                            .liquidGlass(in: Circle())
                                    }
                                    if isSelected(preset.hex) {
                                        Image(systemName: "checkmark")
                                            .font(.headline.weight(.bold))
                                            .foregroundStyle(.white)
                                            .transition(.scale(scale: 0.4).combined(with: .opacity))
                                    }
                                }
                                .scaleEffect(isSelected(preset.hex) ? 1.1 : 1)
                                .animation(Motion.springy, value: isSelected(preset.hex))
                                .overlay(
                                    Circle().strokeBorder(
                                        isSelected(preset.hex) ? preset.color.opacity(0.45) : Color.primary.opacity(0.06),
                                        lineWidth: isSelected(preset.hex) ? 3 : 1)
                                    .padding(-4)
                                )
                                Text(preset.name)
                                    .font(.caption)
                                    .foregroundStyle(.primary)
                            }
                        }
                        .buttonStyle(.springyCard(scale: 0.9))
                        .accessibilityLabel(preset.name)
                    }
                }
                .padding(.vertical, 6)
            } header: {
                Text("预设颜色")
            }

            Section {
                ColorPicker("自定义颜色", selection: $customColor, supportsOpacity: false)
                    .onChange(of: customColor) { _, newValue in
                        let hex = newValue.hexString
                        if hex.caseInsensitiveCompare(theme.themeColorHex) != .orderedSame {
                            withAnimation(Motion.snappy) {
                                theme.themeColorHex = hex
                            }
                        }
                    }
                if theme.currentPresetName == nil {
                    HStack(spacing: 12) {
                        Circle()
                            .fill(theme.accent)
                            .frame(width: 22, height: 22)
                        Text("当前为自定义颜色 #\(theme.themeColorHex)")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
            } header: {
                Text("自定义")
            } footer: {
                Text("主题色会立即应用到标签栏、按钮、横幅和徽章；直播、热帖等提示色保持不变。")
            }

            if theme.themeColorHex.caseInsensitiveCompare(ThemeStore.defaultHex) != .orderedSame {
                Section {
                    Button("恢复默认虎扑橙") {
                        pickTick += 1
                        withAnimation(Motion.elegant) {
                            theme.themeColorHex = ThemeStore.defaultHex
                        }
                        customColor = Color(hex: ThemeStore.defaultHex)!
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(AmbientBackgroundView())
        .navigationTitle("主题色")
        .navigationBarTitleDisplayMode(.inline)
        .haptic(.selection, trigger: pickTick)
        .onAppear { customColor = theme.accent }
    }

    private func isSelected(_ hex: String) -> Bool {
        hex.caseInsensitiveCompare(theme.themeColorHex) == .orderedSame
    }
}
