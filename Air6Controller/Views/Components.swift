import SwiftUI

// MARK: - Signal Bars Indicator

struct SignalBarsView: View {
    let quality: SignalQuality
    var height: CGFloat = 18

    var body: some View {
        HStack(alignment: .bottom, spacing: 2.5) {
            ForEach(1...4, id: \.self) { index in
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(index <= quality.bars ? quality.color : Color.secondary.opacity(0.25))
                    .frame(width: 4, height: height * CGFloat(index) / 4.0)
            }
        }
        .frame(height: height)
    }
}

// MARK: - Section Card Container

struct Air6Card<Content: View>: View {
    let title: String?
    let systemImage: String?
    let trailing: AnyView?
    @ViewBuilder let content: () -> Content

    init(
        title: String? = nil,
        systemImage: String? = nil,
        @ViewBuilder trailing: () -> some View = { EmptyView() },
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.title = title
        self.systemImage = systemImage
        self.trailing = AnyView(trailing())
        self.content = content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let title {
                HStack(spacing: 8) {
                    if let systemImage {
                        Image(systemName: systemImage)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.tint)
                    }
                    Text(title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                    Spacer()
                    trailing
                }
            }
            content()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Color(uiColor: .secondarySystemGroupedBackground))
        )
    }
}

// MARK: - Compact Metric Tile

struct MetricTile: View {
    let label: String
    let value: String
    var unit: String = ""
    var tint: Color = .primary
    var subtitle: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(value)
                    .font(.system(.title3, design: .rounded).weight(.bold))
                    .foregroundStyle(tint)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                if !unit.isEmpty {
                    Text(unit)
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.secondary)
                }
            }
            if let subtitle, !subtitle.isEmpty {
                Text(subtitle)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color(uiColor: .tertiarySystemGroupedBackground))
        )
    }
}

// MARK: - Status Pill Badge

struct StatusBadge: View {
    let text: String
    var color: Color = .accentColor

    var body: some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(color.opacity(0.15), in: Capsule())
            .foregroundStyle(color)
    }
}

// MARK: - Toast Overlay

struct ToastBannerView: View {
    let message: String

    var body: some View {
        Text(message)
            .font(.subheadline.weight(.medium))
            .foregroundStyle(.primary)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(.ultraThinMaterial, in: Capsule())
            .overlay(
                Capsule()
                    .stroke(Color.primary.opacity(0.08), lineWidth: 0.5)
            )
            .shadow(color: .black.opacity(0.12), radius: 12, y: 4)
            .padding(.horizontal, 20)
            .transition(.move(edge: .top).combined(with: .opacity))
    }
}

// MARK: - Key-Value Row

struct InfoKVRow: View {
    let key: String
    let value: String
    var copyable: Bool = false

    var body: some View {
        HStack {
            Text(key)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Spacer(minLength: 12)
            Text(value.isEmpty ? "--" : value)
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(.primary)
                .multilineTextAlignment(.trailing)
                .textSelection(.enabled)
        }
        .contentShape(Rectangle())
        .onTapGesture {
            if copyable && !value.isEmpty {
                UIPasteboard.general.string = value
            }
        }
    }
}

// MARK: - Unified Secondary Confirmation Action

struct PendingConfirmAction: Identifiable {
    let id = UUID()
    let title: String
    let message: String
    let confirmLabel: String
    let isDestructive: Bool
    let action: () async -> Void

    init(
        title: String,
        message: String,
        confirmLabel: String = "确认执行",
        isDestructive: Bool = false,
        action: @escaping () async -> Void
    ) {
        self.title = title
        self.message = message
        self.confirmLabel = confirmLabel
        self.isDestructive = isDestructive
        self.action = action
    }
}

extension View {
    func confirmPendingAction(_ pending: Binding<PendingConfirmAction?>) -> some View {
        self.alert(
            pending.wrappedValue?.title ?? "",
            isPresented: Binding(
                get: { pending.wrappedValue != nil },
                set: { if !$0 { pending.wrappedValue = nil } }
            ),
            presenting: pending.wrappedValue
        ) { item in
            Button("取消", role: .cancel) {
                pending.wrappedValue = nil
            }
            Button(item.confirmLabel, role: item.isDestructive ? .destructive : nil) {
                let run = item.action
                pending.wrappedValue = nil
                Task { await run() }
            }
        } message: { item in
            Text(item.message)
        }
    }
}
