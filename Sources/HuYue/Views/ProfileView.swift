import SwiftUI

struct ProfileView: View {
    @EnvironmentObject private var session: SessionStore
    @EnvironmentObject private var settings: SettingsStore
    @State private var cookieInput = ""
    @State private var showCookieHelp = false

    var body: some View {
        NavigationStack {
            List {
                Section("账号") {
                    if session.isLoggedIn {
                        Label("已保存登录 Cookie", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                        Button("退出登录", role: .destructive) {
                            session.cookie = nil
                            cookieInput = ""
                        }
                    } else {
                        Text("游客模式可浏览论坛与赛事。粘贴登录 Cookie 后，请求会带上你的登录态。")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        TextField("粘贴 Cookie", text: $cookieInput, axis: .vertical)
                            .lineLimit(3...6)
                            .font(.caption.monospaced())
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                        Button("保存 Cookie") {
                            let trimmed = cookieInput.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard !trimmed.isEmpty else { return }
                            session.cookie = trimmed
                            cookieInput = ""
                        }
                        .disabled(cookieInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        Button("Cookie 怎么获取？") { showCookieHelp = true }
                    }
                }

                Section("阅读") {
                    VStack(alignment: .leading) {
                        Text("字号 \(Int(settings.fontScale * 100))%")
                        Slider(value: $settings.fontScale, in: 0.85...1.3, step: 0.05)
                    }
                    Toggle("加载图片", isOn: $settings.loadImages)
                }

                Section("外观") {
                    Picker("外观", selection: $settings.appearance) {
                        Text("跟随系统").tag("system")
                        Text("浅色").tag("light")
                        Text("深色").tag("dark")
                    }
                    .pickerStyle(.segmented)
                }

                Section("关于") {
                    LabeledContent("应用", value: "虎阅 1.0")
                    Text("虎阅是个人使用的非官方只读客户端，与虎扑官方无关。内容来自虎扑公开页面，版权归原作者与虎扑所有。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("我的")
            .alert("获取 Cookie", isPresented: $showCookieHelp) {
                Button("知道了", role: .cancel) {}
            } message: {
                Text("在电脑浏览器登录 hupu.com 后，按 F12 打开开发者工具，在网络请求里复制 Cookie 一整行，粘贴到这里。\n\n警告：Cookie 等同于你的账号登录凭证，拿到它的人可以冒充你登录。只保存在本机钥匙串，不要发给任何人。")
            }
        }
    }
}
