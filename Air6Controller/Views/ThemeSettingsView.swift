import SwiftUI

struct ThemeSettingsView: View {
    @EnvironmentObject private var store: DeviceStore
    @EnvironmentObject private var theme: ThemeSettings

    var body: some View {
        Form {
            // Live Aurora Hero Preview
            Section("顶部卡片实时预览") {
                livePreviewCard
                    .listRowInsets(EdgeInsets(top: 10, leading: 10, bottom: 10, trailing: 10))
                    .listRowBackground(Color.clear)
            }

            // Light / Dark Appearance
            Section("界面外观") {
                Picker("明暗模式", selection: $store.appearance) {
                    ForEach(AppAppearance.allCases) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
            }

            // Accent Color Presets + Custom Picker
            Section("主题强调色") {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 7), spacing: 12) {
                    ForEach(ThemePreset.presets) { preset in
                        let selected = theme.accentHex.caseInsensitiveCompare(preset.hex) == .orderedSame
                        Button {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                theme.accentHex = preset.hex
                            }
                        } label: {
                            ZStack {
                                Circle()
                                    .fill(preset.color)
                                    .frame(width: 32, height: 32)
                                if selected {
                                    Circle()
                                        .stroke(Color.primary, lineWidth: 2.5)
                                        .frame(width: 39, height: 39)
                                    Image(systemName: "checkmark")
                                        .font(.caption2.weight(.bold))
                                        .foregroundStyle(.white)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(preset.name)
                    }
                }
                .padding(.vertical, 6)

                ColorPicker(
                    "自定义颜色 (\(theme.accentHex))",
                    selection: Binding(
                        get: { theme.accentColor },
                        set: { theme.accentHex = $0.toHexString() }
                    ),
                    supportsOpacity: false
                )
            }

            // Liquid Aurora Effects
            Section("液态流光效果") {
                Toggle("启用液态流光", isOn: $theme.auroraEnabled)

                if theme.auroraEnabled {
                    Toggle("配色跟随主题色", isOn: $theme.auroraFollowTheme)

                    if !theme.auroraFollowTheme {
                        ColorPicker(
                            "流光主色 1",
                            selection: Binding(
                                get: { Color(hex: theme.auroraColor1Hex) ?? .cyan },
                                set: { theme.auroraColor1Hex = $0.toHexString() }
                            ),
                            supportsOpacity: false
                        )
                        ColorPicker(
                            "流光辅色 2",
                            selection: Binding(
                                get: { Color(hex: theme.auroraColor2Hex) ?? .indigo },
                                set: { theme.auroraColor2Hex = $0.toHexString() }
                            ),
                            supportsOpacity: false
                        )
                        ColorPicker(
                            "流光点缀 3",
                            selection: Binding(
                                get: { Color(hex: theme.auroraColor3Hex) ?? .mint },
                                set: { theme.auroraColor3Hex = $0.toHexString() }
                            ),
                            supportsOpacity: false
                        )
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("流动速度")
                            Spacer()
                            Text("\(Int(theme.auroraSpeed * 100))%")
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                        Slider(value: $theme.auroraSpeed, in: 0...1, step: 0.05)
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("流光亮度")
                            Spacer()
                            Text("\(Int(theme.auroraIntensity * 100))%")
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                        Slider(value: $theme.auroraIntensity, in: 0.2...1.0, step: 0.05)
                    }
                }
            }

            Section {
                Button("恢复默认主题", role: .destructive) {
                    withAnimation {
                        theme.resetDefaults()
                    }
                }
            }
        }
        .navigationTitle("主题与液态流光")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var livePreviewCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("中国联通")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.white)
                Text("5G-A")
                    .font(.caption2.weight(.bold))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2.5)
                    .background(.white.opacity(0.18), in: Capsule())
                    .foregroundStyle(.white)
                Spacer()
                Text("优良")
                    .font(.caption2.weight(.semibold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(.white.opacity(0.16), in: Capsule())
                    .foregroundStyle(.white)
            }

            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("综合网络评分")
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(0.75))
                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        Text("9.2")
                            .font(.system(size: 32, weight: .bold, design: .rounded))
                            .foregroundStyle(.white)
                        Text("/ 10")
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.75))
                    }
                }
                Spacer()
                ZStack {
                    Circle().stroke(.white.opacity(0.20), lineWidth: 5)
                    Circle()
                        .trim(from: 0, to: 0.82)
                        .stroke(.white, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    Text("1.2G")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.white)
                }
                .frame(width: 54, height: 54)
            }

            HStack(spacing: 8) {
                previewPill("RSRP", "-78 dBm")
                previewPill("RSRQ", "-10 dB")
                previewPill("SINR", "24 dB")
                previewPill("CQI", "14/15")
            }
        }
        .padding(16)
        .background(
            LiquidAuroraBackground(theme: theme)
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(.white.opacity(0.14), lineWidth: 0.75)
        )
    }

    private func previewPill(_ k: String, _ v: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(k)
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(.white.opacity(0.72))
            Text(v)
                .font(.caption2.weight(.bold).monospacedDigit())
                .foregroundStyle(.white)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}
