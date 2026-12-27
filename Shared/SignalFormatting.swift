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

    public static func fromRSRQ(_ rsrq: Int?) -> SignalQuality {
        guard let v = rsrq, v <= 0, v > -40 else { return .unknown }
        if v >= -8 { return .excellent }
        if v >= -12 { return .good }
        if v >= -16 { return .fair }
        return .poor
    }

    public static func fromCQI(_ cqi: Int?) -> SignalQuality {
        guard let v = cqi, v > 0 else { return .unknown }
        if v >= 12 { return .excellent }
        if v >= 8 { return .good }
        if v >= 5 { return .fair }
        return .poor
    }
}

public struct NetworkScoreSummary: Equatable {
    public let score: Double          // 0.0 ... 10.0
    public let gradeLabel: String     // 优良 / 良好 / 一般 / 较弱
    public let gradeColor: Color
    public let estimatedMbps: Double  // Estimated link capacity in Mbps
    public let capacityRingFraction: Double // 0.05 ... 1.0

    public var capacityText: String {
        if estimatedMbps >= 1000 {
            return String(format: "%.1fG", estimatedMbps / 1000.0)
        } else if estimatedMbps >= 100 {
            return String(format: "%.1fG", estimatedMbps / 1000.0)
        } else if estimatedMbps > 0 {
            return String(format: "%.0fM", estimatedMbps)
        }
        return "--"
    }

    public static func compute(
        rsrp: Int?,
        rsrq: Int?,
        sinr: Int?,
        cqi: Int?,
        totalBandwidthMHz: Int,
        carrierCount: Int,
        mimoLayers: Int
    ) -> NetworkScoreSummary {
        func clamp(_ x: Double, _ lo: Double = 0, _ hi: Double = 1) -> Double {
            min(max(x, lo), hi)
        }

        // Normalize RSRP (-120..-75) -> 0..1
        let rsrpNorm = rsrp.map { clamp((Double($0) + 120.0) / 45.0) } ?? 0.45
        // Normalize SINR (-5..30) -> 0..1
        let sinrNorm = sinr.map { clamp((Double($0) + 5.0) / 35.0) } ?? 0.45
        // Normalize RSRQ (-20..-3) -> 0..1
        let rsrqNorm = rsrq.map { clamp((Double($0) + 20.0) / 17.0) } ?? 0.55
        // Bandwidth factor (20..200 MHz)
        let bw = max(totalBandwidthMHz, 20)
        let bwNorm = clamp(Double(bw) / 200.0, 0.15, 1.0)
        // CQI factor (0..15)
        let cqiNorm = cqi.flatMap { $0 > 0 ? clamp(Double($0) / 15.0) : nil } ?? sinrNorm

        let rawScore = (rsrpNorm * 0.32 + sinrNorm * 0.30 + rsrqNorm * 0.13 + bwNorm * 0.15 + cqiNorm * 0.10) * 10.0
        let score = (rawScore * 10.0).rounded() / 10.0

        let (label, color): (String, Color) = {
            if score >= 8.0 { return ("优良", .green) }
            if score >= 6.5 { return ("良好", .mint) }
            if score >= 4.5 { return ("一般", .orange) }
            return ("较弱", .red)
        }()

        // Realistic 5G NR / LTE capacity estimate: ~7.2 Mbps per MHz at 4x4 high SINR, scaled by MIMO & SINR
        let layers = max(min(mimoLayers, 4), 2)
        let effPerMHz = (layers == 4 ? 8.5 : 5.2) * (0.35 + 0.65 * sinrNorm)
        let caBonus = carrierCount >= 2 ? 1.05 : 1.0
        let estMbps = max(20, Double(bw) * effPerMHz * caBonus)
        let ringFrac = clamp(estMbps / 1500.0, 0.12, 1.0)

        return NetworkScoreSummary(
            score: min(max(score, 0), 10),
            gradeLabel: label,
            gradeColor: color,
            estimatedMbps: estMbps,
            capacityRingFraction: ringFrac
        )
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
