import SwiftUI

// MARK: - Theme Presets & Persistence

struct ThemePreset: Identifiable, Equatable {
    let id: String
    let name: String
    let hex: String

    var color: Color { Color(hex: hex) ?? .blue }

    static let presets: [ThemePreset] = [
        ThemePreset(id: "blue", name: "极光蓝", hex: "#147DF5"),
        ThemePreset(id: "indigo", name: "星辰紫", hex: "#6C5CE7"),
        ThemePreset(id: "rose", name: "玫瑰粉", hex: "#D04E72"),
        ThemePreset(id: "emerald", name: "翡翠绿", hex: "#12B886"),
        ThemePreset(id: "cyan", name: "霓虹青", hex: "#00B5D8"),
        ThemePreset(id: "amber", name: "琥珀橙", hex: "#F08C00"),
        ThemePreset(id: "slate", name: "钛灰蓝", hex: "#607B9E")
    ]
}

@MainActor
final class ThemeSettings: ObservableObject {
    @Published var accentHex: String {
        didSet { UserDefaults.standard.set(accentHex, forKey: Keys.accentHex) }
    }
    @Published var auroraEnabled: Bool {
        didSet { UserDefaults.standard.set(auroraEnabled, forKey: Keys.auroraEnabled) }
    }
    @Published var auroraFollowTheme: Bool {
        didSet { UserDefaults.standard.set(auroraFollowTheme, forKey: Keys.auroraFollowTheme) }
    }
    @Published var auroraColor1Hex: String {
        didSet { UserDefaults.standard.set(auroraColor1Hex, forKey: Keys.auroraC1) }
    }
    @Published var auroraColor2Hex: String {
        didSet { UserDefaults.standard.set(auroraColor2Hex, forKey: Keys.auroraC2) }
    }
    @Published var auroraColor3Hex: String {
        didSet { UserDefaults.standard.set(auroraColor3Hex, forKey: Keys.auroraC3) }
    }
    @Published var auroraSpeed: Double {
        didSet { UserDefaults.standard.set(auroraSpeed, forKey: Keys.auroraSpeed) }
    }
    @Published var auroraIntensity: Double {
        didSet { UserDefaults.standard.set(auroraIntensity, forKey: Keys.auroraIntensity) }
    }

    private enum Keys {
        static let accentHex = "air6_theme_accent_hex_v1"
        static let auroraEnabled = "air6_aurora_enabled_v1"
        static let auroraFollowTheme = "air6_aurora_follow_v1"
        static let auroraC1 = "air6_aurora_c1_v1"
        static let auroraC2 = "air6_aurora_c2_v1"
        static let auroraC3 = "air6_aurora_c3_v1"
        static let auroraSpeed = "air6_aurora_speed_v1"
        static let auroraIntensity = "air6_aurora_intensity_v1"
    }

    init() {
        let ud = UserDefaults.standard
        self.accentHex = ud.string(forKey: Keys.accentHex) ?? "#147DF5"
        self.auroraEnabled = ud.object(forKey: Keys.auroraEnabled) as? Bool ?? true
        self.auroraFollowTheme = ud.object(forKey: Keys.auroraFollowTheme) as? Bool ?? true
        self.auroraColor1Hex = ud.string(forKey: Keys.auroraC1) ?? "#58C4FF"
        self.auroraColor2Hex = ud.string(forKey: Keys.auroraC2) ?? "#8C6BFF"
        self.auroraColor3Hex = ud.string(forKey: Keys.auroraC3) ?? "#35E0B8"
        let sp = ud.object(forKey: Keys.auroraSpeed) as? Double ?? 0.65
        self.auroraSpeed = min(max(sp, 0.0), 1.0)
        let inten = ud.object(forKey: Keys.auroraIntensity) as? Double ?? 0.72
        self.auroraIntensity = min(max(inten, 0.2), 1.0)
    }

    var accentColor: Color {
        Color(hex: accentHex) ?? Color(red: 0.08, green: 0.49, blue: 0.96)
    }

    var effectiveAuroraColors: (Color, Color, Color) {
        if auroraFollowTheme {
            let base = accentColor
            return (
                base,
                base.shiftedHue(by: 0.08, saturationBoost: 1.05, brightnessBoost: 0.92),
                base.shiftedHue(by: -0.09, saturationBoost: 0.95, brightnessBoost: 1.12)
            )
        } else {
            return (
                Color(hex: auroraColor1Hex) ?? .cyan,
                Color(hex: auroraColor2Hex) ?? .indigo,
                Color(hex: auroraColor3Hex) ?? .mint
            )
        }
    }

    func resetDefaults() {
        accentHex = "#147DF5"
        auroraEnabled = true
        auroraFollowTheme = true
        auroraColor1Hex = "#58C4FF"
        auroraColor2Hex = "#8C6BFF"
        auroraColor3Hex = "#35E0B8"
        auroraSpeed = 0.65
        auroraIntensity = 0.72
    }
}

// MARK: - Liquid Aurora Animated Card Background

struct LiquidAuroraBackground: View {
    @ObservedObject var theme: ThemeSettings

    var body: some View {
        let colors = theme.effectiveAuroraColors
        let intensity = theme.auroraIntensity

        ZStack {
            // Deep rich base canvas so white foreground text always pops with high contrast
            LinearGradient(
                colors: [
                    Color(red: 0.07, green: 0.11, blue: 0.20),
                    colors.0.opacity(0.42 * intensity + 0.18),
                    Color(red: 0.05, green: 0.09, blue: 0.16)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            if theme.auroraEnabled {
                if theme.auroraSpeed > 0.02 {
                    TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { timeline in
                        auroraBlobs(
                            time: timeline.date.timeIntervalSinceReferenceDate * (0.25 + theme.auroraSpeed * 0.75),
                            colors: colors,
                            intensity: intensity
                        )
                    }
                } else {
                    auroraBlobs(time: 0.8, colors: colors, intensity: intensity)
                }
            }

            // Subtle dark scrim to keep text crisp regardless of bright custom colors
            LinearGradient(
                colors: [.black.opacity(0.14), .black.opacity(0.32)],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        .clipped()
    }

    @ViewBuilder
    private func auroraBlobs(time t: Double, colors: (Color, Color, Color), intensity: Double) -> some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height

            ZStack {
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [colors.0.opacity(0.85 * intensity), colors.0.opacity(0)],
                            center: .center,
                            startRadius: 4,
                            endRadius: w * 0.58
                        )
                    )
                    .frame(width: w * 1.1, height: w * 1.1)
                    .position(
                        x: w * (0.25 + 0.22 * cos(t * 0.7)),
                        y: h * (0.22 + 0.24 * sin(t * 0.55))
                    )

                Circle()
                    .fill(
                        RadialGradient(
                            colors: [colors.1.opacity(0.75 * intensity), colors.1.opacity(0)],
                            center: .center,
                            startRadius: 4,
                            endRadius: w * 0.52
                        )
                    )
                    .frame(width: w * 1.0, height: w * 1.0)
                    .position(
                        x: w * (0.78 + 0.18 * sin(t * 0.62)),
                        y: h * (0.30 + 0.25 * cos(t * 0.48))
                    )

                Circle()
                    .fill(
                        RadialGradient(
                            colors: [colors.2.opacity(0.62 * intensity), colors.2.opacity(0)],
                            center: .center,
                            startRadius: 4,
                            endRadius: w * 0.48
                        )
                    )
                    .frame(width: w * 0.9, height: w * 0.9)
                    .position(
                        x: w * (0.50 + 0.26 * sin(t * 0.42 + 1.4)),
                        y: h * (0.85 + 0.15 * cos(t * 0.52))
                    )
            }
            .blur(radius: 18)
        }
    }
}

// MARK: - Color Hex & HSB Helpers

extension Color {
    init?(hex: String) {
        var cleaned = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.hasPrefix("#") { cleaned.removeFirst() }
        guard cleaned.count == 6, let val = UInt64(cleaned, radix: 16) else { return nil }
        let r = Double((val >> 16) & 0xFF) / 255.0
        let g = Double((val >> 8) & 0xFF) / 255.0
        let b = Double(val & 0xFF) / 255.0
        self.init(red: r, green: g, blue: b)
    }

    func toHexString() -> String {
        let ui = UIColor(self)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        ui.getRed(&r, green: &g, blue: &b, alpha: &a)
        return String(format: "#%02X%02X%02X", Int(round(r * 255)), Int(round(g * 255)), Int(round(b * 255)))
    }

    func shiftedHue(by delta: CGFloat, saturationBoost: CGFloat = 1.0, brightnessBoost: CGFloat = 1.0) -> Color {
        let ui = UIColor(self)
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        guard ui.getHue(&h, saturation: &s, brightness: &b, alpha: &a) else { return self }
        var newH = (h + delta).truncatingRemainder(dividingBy: 1.0)
        if newH < 0 { newH += 1.0 }
        let newS = min(max(s * saturationBoost, 0.15), 1.0)
        let newB = min(max(b * brightnessBoost, 0.25), 1.0)
        return Color(hue: Double(newH), saturation: Double(newS), brightness: Double(newB))
    }
}
