import SwiftUI

public enum SignalQuality {
    case excellent
    case good
    case fair
    case poor
    case unknown

    public var color: Color {
        switch self {
        case .excellent: return .green
        case .good: return .mint
        case .fair: return .orange
        case .poor: return .red
        case .unknown: return .secondary
        }
    }

    public var label: String {
        switch self {
        case .excellent: return "极佳"
        case .good: return "良好"
        case .fair: return "一般"
        case .poor: return "较弱"
        case .unknown: return "未知"
        }
    }

    public var bars: Int {
        switch self {
        case .excellent: return 4
        case .good: return 3
        case .fair: return 2
        case .poor: return 1
        case .unknown: return 0
        }
    }

    public static func fromRSRP(_ rsrp: Int?) -> SignalQuality {
        guard let v = rsrp, v < 0, v > -150 else { return .unknown }
        if v >= -85 { return .excellent }
        if v >= -98 { return .good }
        if v >= -110 { return .fair }
        return .poor
    }

    public static func fromSINR(_ sinr: Int?) -> SignalQuality {
        guard let v = sinr, v > -40, v < 60 else { return .unknown }
        if v >= 20 { return .excellent }
        if v >= 10 { return .good }
        if v >= 0 { return .fair }
        return .poor
    }
}

public enum Air6Format {
    /// Formats bytes/sec (from OpenWrt traffic_speed) into human readable B/s, KB/s, MB/s
    public static func speedBytesPerSec(_ bytesPerSec: Double) -> String {
        let v = max(0, bytesPerSec)
        if v < 1024 {
            return String(format: "%.0f B/s", v)
        } else if v < 1024 * 1024 {
            return String(format: "%.1f KB/s", v / 1024)
        } else if v < 1024 * 1024 * 1024 {
            return String(format: "%.2f MB/s", v / (1024 * 1024))
        } else {
            return String(format: "%.2f GB/s", v / (1024 * 1024 * 1024))
        }
    }

    /// Formats Mbps from bytes/sec
    public static func speedMbps(_ bytesPerSec: Double) -> String {
        let mbps = max(0, bytesPerSec) * 8.0 / 1_000_000.0
        if mbps < 1 {
            return String(format: "%.0f Kbps", max(0, bytesPerSec) * 8.0 / 1_000.0)
        }
        return String(format: "%.1f Mbps", mbps)
    }

    public static func bytes(_ bytes: Double) -> String {
        let v = max(0, bytes)
        if v < 1024 {
            return String(format: "%.0f B", v)
        } else if v < 1024 * 1024 {
            return String(format: "%.1f KB", v / 1024)
        } else if v < 1024 * 1024 * 1024 {
            return String(format: "%.1f MB", v / (1024 * 1024))
        } else if v < 1024 * 1024 * 1024 * 1024 {
            return String(format: "%.2f GB", v / (1024 * 1024 * 1024))
        } else {
            return String(format: "%.2f TB", v / (1024 * 1024 * 1024 * 1024))
        }
    }

    public static func uptime(_ seconds: Int) -> String {
        let d = seconds / 86400
        let h = (seconds % 86400) / 3600
        let m = (seconds % 3600) / 60
        if d > 0 {
            return "\(d)天 \(h)时 \(m)分"
        } else if h > 0 {
            return "\(h)小时 \(m)分"
        } else {
            return "\(m)分钟"
        }
    }

    /// NR bandwidth enum (MediaTek / Quectel cainfo numeric mapping)
    public static func nrBandwidthText(_ code: Int?) -> String {
        guard let code else { return "--" }
        switch code {
        case 0: return "5M"
        case 1: return "10M"
        case 2: return "15M"
        case 3: return "20M"
        case 4: return "25M"
        case 5: return "30M"
        case 6: return "40M"
        case 7: return "50M"
        case 8: return "60M"
        case 9: return "70M"
        case 10: return "80M"
        case 11: return "100M"
        case 12: return "200M"
        case 13: return "400M"
        default: return "\(code)M"
        }
    }

    public static func modulationText(_ code: Int?) -> String {
        guard let code else { return "--" }
        switch code {
        case 0: return "BPSK"
        case 1: return "QPSK"
        case 2: return "16QAM"
        case 3: return "64QAM"
        case 4: return "256QAM"
        case 5: return "1024QAM"
        default: return "M\(code)"
        }
    }

    /// Extracts a likely 4-8 digit OTP verification code from Chinese/English SMS text
    public static func extractOTPCode(from text: String) -> String? {
        let keywords = ["验证码", "校验码", "动态码", "确认码", "安全码", "code", "OTP", "verification"]
        let lower = text.lowercased()
        guard keywords.contains(where: { lower.contains($0.lowercased()) }) else { return nil }
        let pattern = "(?<![0-9])[0-9]{4,8}(?![0-9])"
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let ns = text as NSString
        let matches = regex.matches(in: text, range: NSRange(location: 0, length: ns.length))
        for match in matches {
            let candidate = ns.substring(with: match.range)
            // Avoid matching years like 2025/2026 or phone numbers
            if candidate == "2025" || candidate == "2026" || candidate == "2027" { continue }
            return candidate
        }
        return nil
    }
}
