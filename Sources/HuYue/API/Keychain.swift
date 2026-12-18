import Foundation
import Security
import SwiftUI

enum KeychainStore {
    private static let service = "com.hannah.huyue"

    static func save(_ value: String, key: String) {
        let data = Data(value.utf8)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key
        ]
        SecItemDelete(query as CFDictionary)
        var add = query
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(add as CFDictionary, nil)
    }

    static func read(key: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func delete(key: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key
        ]
        SecItemDelete(query as CFDictionary)
    }
}

@MainActor
final class SessionStore: ObservableObject {
    @Published var cookie: String? {
        didSet {
            if let cookie, !cookie.isEmpty {
                KeychainStore.save(cookie, key: "hupu-cookie")
            } else {
                KeychainStore.delete(key: "hupu-cookie")
            }
        }
    }
    var isLoggedIn: Bool { !(cookie ?? "").isEmpty }

    init() {
        cookie = KeychainStore.read(key: "hupu-cookie")
    }
}

@MainActor
final class SettingsStore: ObservableObject {
    @AppStorage("fontScale") var fontScale: Double = 1.0
    @AppStorage("loadImages") var loadImages: Bool = true
    @AppStorage("appearance") var appearance: String = "system"
    @AppStorage("imageSize") var imageSizeRaw: String = ImageSizeOption.medium.rawValue
    @AppStorage("backgroundStyle") var backgroundStyleRaw: String = BackgroundStyleOption.ambient.rawValue
    @AppStorage(HistoryStore.enabledKey) var historyEnabled: Bool = true

    var backgroundStyle: BackgroundStyleOption {
        get { BackgroundStyleOption(rawValue: backgroundStyleRaw) ?? .ambient }
        set { backgroundStyleRaw = newValue.rawValue }
    }

    var imageSize: ImageSizeOption {
        get { ImageSizeOption(rawValue: imageSizeRaw) ?? .medium }
        set { imageSizeRaw = newValue.rawValue }
    }

    var colorScheme: ColorScheme? {
        switch appearance {
        case "light": return .light
        case "dark": return .dark
        default: return nil
        }
    }
}
