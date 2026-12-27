import Foundation
import Security

struct DeviceProfile: Identifiable, Codable, Equatable, Hashable {
    var id: UUID = UUID()
    var name: String
    var baseURL: String
    var username: String

    var normalizedBaseURL: String {
        var trimmed = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.hasPrefix("http://") && !trimmed.hasPrefix("https://") {
            trimmed = "http://" + trimmed
        }
        while trimmed.hasSuffix("/") {
            trimmed.removeLast()
        }
        return trimmed
    }

    var displayHost: String {
        URL(string: normalizedBaseURL)?.host ?? baseURL
    }

    static let defaultAir6 = DeviceProfile(
        name: "SoftBank Air6 CPE",
        baseURL: "http://192.168.11.1",
        username: "root"
    )
}

enum KeychainHelper {
    private static let service = "com.yuqi.Air6Controller.credentials"

    static func savePassword(_ password: String, for deviceID: UUID) {
        let account = deviceID.uuidString
        let data = Data(password.utf8)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
        var attributes = query
        attributes[kSecValueData as String] = data
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(attributes as CFDictionary, nil)
    }

    static func loadPassword(for deviceID: UUID) -> String {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: deviceID.uuidString,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecSuccess, let data = result as? Data, let str = String(data: data, encoding: .utf8) {
            return str
        }
        return ""
    }

    static func deletePassword(for deviceID: UUID) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: deviceID.uuidString
        ]
        SecItemDelete(query as CFDictionary)
    }
}

enum AppAppearance: String, CaseIterable, Identifiable {
    case system = "跟随系统"
    case light = "浅色"
    case dark = "深色"
    var id: String { rawValue }
}

@MainActor
final class DeviceStore: ObservableObject {
    @Published var devices: [DeviceProfile] = []
    @Published var selectedDeviceID: UUID?
    @Published var refreshIntervalSeconds: Double = 2.0 {
        didSet { UserDefaults.standard.set(refreshIntervalSeconds, forKey: Keys.refreshInterval) }
    }
    @Published var appearance: AppAppearance = .system {
        didSet { UserDefaults.standard.set(appearance.rawValue, forKey: Keys.appearance) }
    }
    @Published var hasCompletedSetup: Bool = false {
        didSet { UserDefaults.standard.set(hasCompletedSetup, forKey: Keys.hasCompletedSetup) }
    }

    private enum Keys {
        static let devices = "air6_devices_v1"
        static let selectedID = "air6_selected_device_id_v1"
        static let refreshInterval = "air6_refresh_interval_v1"
        static let appearance = "air6_appearance_v1"
        static let hasCompletedSetup = "air6_setup_done_v1"
    }

    init() {
        if let data = UserDefaults.standard.data(forKey: Keys.devices),
           let decoded = try? JSONDecoder().decode([DeviceProfile].self, from: data),
           !decoded.isEmpty {
            devices = decoded
        } else {
            devices = [.defaultAir6]
        }

        if let idStr = UserDefaults.standard.string(forKey: Keys.selectedID),
           let uuid = UUID(uuidString: idStr),
           devices.contains(where: { $0.id == uuid }) {
            selectedDeviceID = uuid
        } else {
            selectedDeviceID = devices.first?.id
        }

        let interval = UserDefaults.standard.double(forKey: Keys.refreshInterval)
        if interval >= 1.0 { refreshIntervalSeconds = interval }

        if let rawApp = UserDefaults.standard.string(forKey: Keys.appearance),
           let app = AppAppearance(rawValue: rawApp) {
            appearance = app
        }

        hasCompletedSetup = UserDefaults.standard.bool(forKey: Keys.hasCompletedSetup)
    }

    var currentDevice: DeviceProfile {
        if let id = selectedDeviceID, let dev = devices.first(where: { $0.id == id }) {
            return dev
        }
        return devices.first ?? .defaultAir6
    }

    var currentPassword: String {
        KeychainHelper.loadPassword(for: currentDevice.id)
    }

    func saveDevice(_ profile: DeviceProfile, password: String, select: Bool = true) {
        if let idx = devices.firstIndex(where: { $0.id == profile.id }) {
            devices[idx] = profile
        } else {
            devices.append(profile)
        }
        KeychainHelper.savePassword(password, for: profile.id)
        if select {
            selectedDeviceID = profile.id
        }
        persist()
        syncWidgetConfig()
    }

    func deleteDevice(_ profile: DeviceProfile) {
        KeychainHelper.deletePassword(for: profile.id)
        devices.removeAll { $0.id == profile.id }
        if devices.isEmpty {
            devices = [.defaultAir6]
        }
        if selectedDeviceID == profile.id || !devices.contains(where: { $0.id == selectedDeviceID }) {
            selectedDeviceID = devices.first?.id
        }
        persist()
        syncWidgetConfig()
    }

    func selectDevice(_ id: UUID) {
        selectedDeviceID = id
        persist()
        syncWidgetConfig()
    }

    func syncWidgetConfig() {
        let dev = currentDevice
        Air6SharedStore.saveWidgetDeviceConfig(
            .init(
                name: dev.name,
                baseURL: dev.normalizedBaseURL,
                username: dev.username,
                password: currentPassword
            )
        )
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(devices) {
            UserDefaults.standard.set(data, forKey: Keys.devices)
        }
        if let selectedDeviceID {
            UserDefaults.standard.set(selectedDeviceID.uuidString, forKey: Keys.selectedID)
        }
    }
}
