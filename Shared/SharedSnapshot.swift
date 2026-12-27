import Foundation
import ActivityKit

// MARK: - Live Activity Attributes (Shared between App & Widget Extension)

public struct Air6TrafficAttributes: ActivityAttributes {
    public struct ContentState: Codable, Hashable {
        public var carrier: String
        public var rat: String
        public var bandSummary: String
        public var rsrp: Int?
        public var sinr: Int?
        public var downloadSpeedBps: Double
        public var uploadSpeedBps: Double
        public var onlineClients: Int
        public var updatedAt: Date

        public init(
            carrier: String,
            rat: String,
            bandSummary: String,
            rsrp: Int?,
            sinr: Int?,
            downloadSpeedBps: Double,
            uploadSpeedBps: Double,
            onlineClients: Int,
            updatedAt: Date = Date()
        ) {
            self.carrier = carrier
            self.rat = rat
            self.bandSummary = bandSummary
            self.rsrp = rsrp
            self.sinr = sinr
            self.downloadSpeedBps = downloadSpeedBps
            self.uploadSpeedBps = uploadSpeedBps
            self.onlineClients = onlineClients
            self.updatedAt = updatedAt
        }
    }

    public var deviceName: String
    public var host: String

    public init(deviceName: String, host: String) {
        self.deviceName = deviceName
        self.host = host
    }
}

// MARK: - Widget Snapshot (Shared between App & Widget Extension)

public struct Air6WidgetSnapshot: Codable, Equatable {
    public var deviceName: String
    public var host: String
    public var isConnected: Bool
    public var carrier: String
    public var rat: String
    public var bandSummary: String
    public var bandwidth: String
    public var rsrp: Int?
    public var rsrq: Int?
    public var sinr: Int?
    public var pci: Int?
    public var downloadSpeedBps: Double
    public var uploadSpeedBps: Double
    public var todayRxBytes: Double
    public var todayTxBytes: Double
    public var onlineClients: Int
    public var socTempC: Double?
    public var updatedAt: Date

    public static let placeholder = Air6WidgetSnapshot(
        deviceName: "SoftBank Air6",
        host: "192.168.11.1",
        isConnected: true,
        carrier: "中国联通",
        rat: "NR-SA",
        bandSummary: "n78",
        bandwidth: "100M",
        rsrp: -93,
        rsrq: -11,
        sinr: 10,
        pci: 225,
        downloadSpeedBps: 12_500_000,
        uploadSpeedBps: 2_800_000,
        todayRxBytes: 11_482_159_598,
        todayTxBytes: 2_733_340_324,
        onlineClients: 8,
        socTempC: 57.5,
        updatedAt: Date()
    )
}

public enum Air6SharedStore {
    public static let appGroupID = "group.com.yuqi.Air6Controller"
    private static let snapshotKey = "air6_widget_snapshot_v1"
    private static let widgetConfigKey = "air6_widget_device_config_v1"

    public struct WidgetDeviceConfig: Codable {
        public var name: String
        public var baseURL: String
        public var username: String
        public var password: String
    }

    private static var defaults: UserDefaults {
        UserDefaults(suiteName: appGroupID) ?? .standard
    }

    public static func saveSnapshot(_ snapshot: Air6WidgetSnapshot) {
        if let data = try? JSONEncoder().encode(snapshot) {
            defaults.set(data, forKey: snapshotKey)
            UserDefaults.standard.set(data, forKey: snapshotKey)
        }
    }

    public static func loadSnapshot() -> Air6WidgetSnapshot? {
        if let data = defaults.data(forKey: snapshotKey),
           let decoded = try? JSONDecoder().decode(Air6WidgetSnapshot.self, from: data) {
            return decoded
        }
        if let data = UserDefaults.standard.data(forKey: snapshotKey),
           let decoded = try? JSONDecoder().decode(Air6WidgetSnapshot.self, from: data) {
            return decoded
        }
        return nil
    }

    public static func saveWidgetDeviceConfig(_ config: WidgetDeviceConfig) {
        if let data = try? JSONEncoder().encode(config) {
            defaults.set(data, forKey: widgetConfigKey)
            UserDefaults.standard.set(data, forKey: widgetConfigKey)
        }
    }

    public static func loadWidgetDeviceConfig() -> WidgetDeviceConfig? {
        if let data = defaults.data(forKey: widgetConfigKey),
           let decoded = try? JSONDecoder().decode(WidgetDeviceConfig.self, from: data) {
            return decoded
        }
        if let data = UserDefaults.standard.data(forKey: widgetConfigKey),
           let decoded = try? JSONDecoder().decode(WidgetDeviceConfig.self, from: data) {
            return decoded
        }
        return nil
    }
}
