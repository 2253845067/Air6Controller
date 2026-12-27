import SwiftUI
import Charts

struct DashboardView: View {
    @EnvironmentObject private var store: DeviceStore
    @EnvironmentObject private var vm: Air6ViewModel
    @EnvironmentObject private var theme: ThemeSettings

    let onOpenConnectionSetup: () -> Void
    let onJumpToNetworkTab: () -> Void

    @State private var pendingAction: PendingConfirmAction?
    @State private var isTrendsExpanded: Bool = false

    private var servingCell: CellItem? { vm.cellInfo?.servingCell }
    private var rsrpQuality: SignalQuality { SignalQuality.fromRSRP(servingCell?.rsrp) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    if !vm.isConnected {
                        disconnectedBanner
                    }

                    heroAuroraCard
                    networkCampingCard
                    collapsibleTrendsCard
                    trafficSummaryCard
                    quickActionsCard
                    hardwareAndThermalCard
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle(store.currentDevice.name)
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    connectionPill
                }
                ToolbarItem(placement: .topBarTrailing) {
                    HStack(spacing: 12) {
                        Button {
                            vm.toggleLiveActivity()
                        } label: {
                            Image(systemName: vm.isLiveActivityRunning ? "dot.radiowaves.left.and.right" : "rectangle.inset.filled.and.person.filled")
                                .foregroundStyle(vm.isLiveActivityRunning ? .green : theme.accentColor)
                        }
                        .accessibilityLabel("灵动岛实时活动")

                        Button {
                            Task {
                                await vm.refreshFastTelemetry()
                                await vm.refreshSecondaryTelemetry()
                            }
                        } label: {
                            Image(systemName: "arrow.clockwise")
                        }
                    }
                }
            }
            .refreshable {
                await vm.connectAndRefreshAll()
            }
            .confirmPendingAction($pendingAction)
        }
    }

    // MARK: - Connection Indicator (iOS 26/27 Liquid Glass friendly, no double capsule)

    private var connectionPill: some View {
        Menu {
            Section(store.currentDevice.displayHost) {
                ForEach(store.devices) { device in
                    Button {
                        store.selectDevice(device.id)
                        Task {
                            await vm.switchDevice(device, password: KeychainHelper.loadPassword(for: device.id))
                            vm.startPolling(interval: store.refreshIntervalSeconds)
                        }
                    } label: {
                        if store.currentDevice.id == device.id {
                            Label(device.name, systemImage: "checkmark")
                        } else {
                            Text(device.name)
                        }
                    }
                }
            }
            Divider()
            Button {
                onOpenConnectionSetup()
            } label: {
                Label("编辑连接配置...", systemImage: "slider.horizontal.3")
            }
        } label: {
            HStack(spacing: 5) {
                Circle()
                    .fill(vm.isConnected ? Color.green : (vm.isConnecting ? Color.orange : Color.red))
                    .frame(width: 7, height: 7)
                Text(vm.isConnected ? "在线" : (vm.isConnecting ? "连接中" : "未连接"))
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.primary)
            }
        }
        .tint(.primary)
    }

    private var disconnectedBanner: some View {
        Air6Card {
            HStack(spacing: 12) {
                Image(systemName: "wifi.exclamationmark")
                    .font(.title2)
                    .foregroundStyle(.orange)
                VStack(alignment: .leading, spacing: 3) {
                    Text(vm.isConnecting ? "正在连接路由器..." : "尚未连接到 SoftBank Air6")
                        .font(.subheadline.weight(.semibold))
                    Text(vm.lastError ?? "请确认手机与 Air6 在同一局域网并检查登录密码")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("配置") {
                    onOpenConnectionSetup()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }
        }
    }

    // MARK: - 1. Hero Liquid Aurora Card (Score + Capacity Gauge + Core Signals + QCI/AMBR)

    private var heroAuroraCard: some View {
        let score = vm.networkScore
        let dlText = vm.bandInfo?.netAmbrDl.flatMap { $0.isEmpty ? nil : formatAMBR($0) }
        let ulText = vm.bandInfo?.netAmbrUl.flatMap { $0.isEmpty ? nil : formatAMBR($0) }
        let activeQCI = vm.simQCI?.dataQCI ?? vm.bandInfo?.netQci
        let imsQCI = vm.simQCI?.imsQCI ?? vm.bandInfo?.imsQci

        return VStack(alignment: .leading, spacing: 14) {
            // Top bar: Carrier + 5G-A/NR-SA + Grade
            HStack(spacing: 8) {
                Circle()
                    .fill(vm.isConnected ? Color.green : Color.orange)
                    .frame(width: 7, height: 7)
                Text(vm.deviceInfo?.displayCarrier ?? vm.wanPing?.operatorName ?? "等待连接")
                    .font(.headline.weight(.bold))
                    .foregroundStyle(.white)

                Text(vm.displayRATBadge)
                    .font(.caption2.weight(.bold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(.white.opacity(0.18), in: Capsule())
                    .foregroundStyle(.white)

                Spacer()

                HStack(spacing: 5) {
                    SignalBarsView(quality: rsrpQuality, height: 13)
                    Text(score.gradeLabel)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.white)
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(.white.opacity(0.16), in: Capsule())
            }

            // Middle: Overall Score + Capacity Gauge Ring
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("综合网络评分")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.white.opacity(0.75))

                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(String(format: "%.1f", score.score))
                            .font(.system(size: 40, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.white)
                        Text("/ 10")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.white.opacity(0.72))
                    }

                    Text("综合信号、\(vm.effectiveTotalBandwidthMHz) MHz 频宽与载波评估")
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(0.68))
                        .lineLimit(1)
                }

                Spacer()

                // Capacity Circular Ring
                ZStack {
                    Circle()
                        .stroke(.white.opacity(0.20), lineWidth: 5.5)
                    Circle()
                        .trim(from: 0, to: score.capacityRingFraction)
                        .stroke(
                            AngularGradient(
                                colors: [.white.opacity(0.65), .white],
                                center: .center
                            ),
                            style: StrokeStyle(lineWidth: 5.5, lineCap: .round)
                        )
                        .rotationEffect(.degrees(-90))
                        .animation(.easeOut(duration: 0.45), value: score.capacityRingFraction)

                    VStack(spacing: 1) {
                        Text(score.capacityText)
                            .font(.system(.callout, design: .rounded).weight(.bold))
                            .monospacedDigit()
                            .foregroundStyle(.white)
                        Text("估算速率")
                            .font(.system(size: 9, weight: .medium))
                            .foregroundStyle(.white.opacity(0.70))
                    }
                }
                .frame(width: 68, height: 68)
            }

            // 4 Signal Metrics on translucent glass pills
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
                heroMetricCell(
                    label: "RSRP",
                    value: servingCell?.rsrp.map { "\($0)" } ?? "--",
                    unit: "dBm",
                    hint: "信号强度"
                )
                heroMetricCell(
                    label: "RSRQ",
                    value: servingCell?.rsrq.map { "\($0)" } ?? "--",
                    unit: "dB",
                    hint: "信号质量"
                )
                heroMetricCell(
                    label: "SINR",
                    value: servingCell?.sinr.map { "\($0)" } ?? "--",
                    unit: "dB",
                    hint: "信噪比"
                )
                heroMetricCell(
                    label: "CQI",
                    value: (vm.bandInfo?.nrCqi ?? vm.bandInfo?.lteCqi).map { "\($0)" } ?? "--",
                    unit: "/15",
                    hint: "信道质量"
                )
            }

            // Footer: Signed AMBR + QCI 6 + APN
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 8) {
                    Label("签约", systemImage: "gauge.with.dots.needle.67percent")
                    Text("↓ \(dlText ?? "--")")
                        .fontWeight(.semibold)
                    Text("↑ \(ulText ?? "--")")
                        .fontWeight(.semibold)
                    Spacer(minLength: 4)
                    if let qci = activeQCI, !qci.isEmpty {
                        Text("QCI \(qci)")
                            .font(.caption2.weight(.bold))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2.5)
                            .background(.white.opacity(0.22), in: Capsule())
                    }
                }
                HStack(spacing: 10) {
                    Label("APN: \(vm.deviceInfo?.apn ?? vm.wanPing?.apn ?? "--")", systemImage: "network")
                    if let imsQCI, !imsQCI.isEmpty {
                        Text("IMS QCI \(imsQCI)")
                    }
                    Spacer()
                    if let pci = servingCell?.pci {
                        Text("PCI \(pci)")
                    }
                }
                .foregroundStyle(.white.opacity(0.75))
            }
            .font(.caption2.monospacedDigit())
            .foregroundStyle(.white.opacity(0.92))
            .padding(.top, 2)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            LiquidAuroraBackground(theme: theme)
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(.white.opacity(0.14), lineWidth: 0.75)
        )
        .shadow(color: theme.accentColor.opacity(0.22), radius: 14, y: 6)
    }

    private func heroMetricCell(label: String, value: String, unit: String, hint: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.white.opacity(0.72))
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(value)
                    .font(.system(.headline, design: .rounded).weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                Text(unit)
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(.white.opacity(0.72))
            }
            Text(hint)
                .font(.system(size: 9))
                .foregroundStyle(.white.opacity(0.60))
                .lineLimit(1)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    // MARK: - 2. Network Camping Card (Primary/Secondary Carriers + Aggregated BW + Horizontal Neighbors)

    private var networkCampingCard: some View {
        let nrCarriers = vm.caInfo?.allNRCarriers ?? []
        let lteCarriers = vm.caInfo?.allLTECarriers ?? []
        let neighbors = Array((vm.cellInfo?.allCells ?? []).dropFirst())
        let aggBands = vm.caInfo?.aggregatedBandListLabel ?? ""
        let totalBw = vm.effectiveTotalBandwidthMHz

        return Air6Card(title: "网络驻留", systemImage: "dot.radiowaves.left.and.right") {
            Button {
                onJumpToNetworkTab()
            } label: {
                HStack(spacing: 2) {
                    Text("详情")
                    Image(systemName: "chevron.right")
                        .font(.caption2.weight(.semibold))
                }
                .font(.caption.weight(.medium))
            }
        } content: {
            VStack(alignment: .leading, spacing: 10) {
                if !nrCarriers.isEmpty {
                    ForEach(Array(nrCarriers.enumerated()), id: \.element.id) { idx, carrier in
                        campingCarrierRow(
                            icon: idx == 0 ? "antenna.radiowaves.left.and.right" : "wave.3.right",
                            bandText: "n\(carrier.band ?? vm.bandInfo?.nrBand ?? 0)",
                            roleText: idx == 0 ? "5G 主载波" : "5G 子载波 \(idx)",
                            roleColor: idx == 0 ? theme.accentColor : .purple,
                            detail: "PCI \(carrier.pci ?? 0) · ARFCN \(carrier.arfcn ?? 0) · \(Air6Format.nrBandwidthText(carrier.dlBandwidth))",
                            rightTop: idx == 0 ? (servingCell?.rsrp.map { "\($0)" } ?? "--") : "\(carrier.dlMimo ?? 0)x\(carrier.ulMimo ?? 0)",
                            rightBottom: idx == 0 ? "dBm" : "MIMO"
                        )
                    }
                } else if !lteCarriers.isEmpty {
                    ForEach(Array(lteCarriers.enumerated()), id: \.element.id) { idx, carrier in
                        campingCarrierRow(
                            icon: "antenna.radiowaves.left.and.right",
                            bandText: "B\(carrier.band ?? 0)",
                            roleText: idx == 0 ? "4G 主载波" : "4G 子载波 \(idx)",
                            roleColor: .teal,
                            detail: "PCI \(carrier.pci ?? 0) · EARFCN \(carrier.earfcn ?? 0)",
                            rightTop: idx == 0 ? (servingCell?.rsrp.map { "\($0)" } ?? "--") : "--",
                            rightBottom: "dBm"
                        )
                    }
                } else {
                    campingCarrierRow(
                        icon: "antenna.radiowaves.left.and.right",
                        bandText: vm.bandInfo?.primaryBandLabel ?? "--",
                        roleText: vm.displayRATBadge,
                        roleColor: theme.accentColor,
                        detail: "PCI \(servingCell?.pci ?? 0) · 频点 \(servingCell?.effectiveArfcn ?? 0)",
                        rightTop: servingCell?.rsrp.map { "\($0)" } ?? "--",
                        rightBottom: "dBm"
                    )
                }

                // Aggregated Carrier Bandwidth Summary Row
                HStack(spacing: 10) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(theme.accentColor.opacity(0.14))
                            .frame(width: 34, height: 34)
                        Image(systemName: "square.stack.3d.up.fill")
                            .font(.subheadline)
                            .foregroundStyle(theme.accentColor)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(aggBands.isEmpty ? (vm.bandInfo?.primaryBandLabel ?? "--") : aggBands)
                                .font(.subheadline.weight(.bold))
                            StatusBadge(
                                text: (vm.caInfo?.totalNRCarrierCount ?? 0) >= 2 ? "5G-A 载波聚合" : "载波聚合",
                                color: (vm.caInfo?.totalNRCarrierCount ?? 0) >= 2 ? .purple : .blue
                            )
                        }
                        Text("下行聚合频宽: \(totalBw) MHz")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text("\((vm.caInfo?.totalNRCarrierCount ?? 0) + (vm.caInfo?.totalLTECarrierCount ?? 0))CC")
                        .font(.caption.weight(.bold).monospacedDigit())
                        .foregroundStyle(theme.accentColor)
                }
                .padding(10)
                .background(Color(uiColor: .tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                // Horizontal Scrollable Neighbor Strip
                if !neighbors.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("邻区")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text("发现 \(neighbors.count) 个")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(neighbors.prefix(12)) { cell in
                                    let q = SignalQuality.fromRSRP(cell.rsrp)
                                    Button {
                                        onJumpToNetworkTab()
                                    } label: {
                                        VStack(alignment: .leading, spacing: 3) {
                                            HStack(spacing: 4) {
                                                Text(cell.isNR ? "NR" : "LTE")
                                                    .font(.system(size: 10, weight: .bold))
                                                    .foregroundStyle(theme.accentColor)
                                                Text("PCI \(cell.pci ?? 0)")
                                                    .font(.caption.weight(.semibold).monospacedDigit())
                                                    .foregroundStyle(.primary)
                                            }
                                            HStack(spacing: 6) {
                                                Text("\(cell.rsrp ?? 0) dBm")
                                                    .foregroundStyle(q.color)
                                                if let sinr = cell.sinr {
                                                    Text("SINR \(sinr)")
                                                        .foregroundStyle(.secondary)
                                                }
                                            }
                                            .font(.caption2.monospacedDigit())
                                        }
                                        .padding(.horizontal, 11)
                                        .padding(.vertical, 8)
                                        .background(
                                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                                .fill(Color(uiColor: .tertiarySystemGroupedBackground))
                                        )
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private func campingCarrierRow(
        icon: String,
        bandText: String,
        roleText: String,
        roleColor: Color,
        detail: String,
        rightTop: String,
        rightBottom: String
    ) -> some View {
        HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(roleColor.opacity(0.14))
                    .frame(width: 34, height: 34)
                Image(systemName: icon)
                    .font(.subheadline)
                    .foregroundStyle(roleColor)
            }
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(bandText)
                        .font(.subheadline.weight(.bold))
                    Text(roleText)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(roleColor)
                }
                Text(detail)
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 6)
            VStack(alignment: .trailing, spacing: 1) {
                Text(rightTop)
                    .font(.subheadline.weight(.bold).monospacedDigit())
                    .foregroundStyle(.primary)
                Text(rightBottom)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(10)
        .background(Color(uiColor: .tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    // MARK: - 3. Collapsible Real-Time Trends Card (Speed + Signal History)

    private var collapsibleTrendsCard: some View {
        Air6Card {
            VStack(spacing: 12) {
                Button {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                        isTrendsExpanded.toggle()
                    }
                } label: {
                    HStack(spacing: 10) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .fill(theme.accentColor.opacity(0.14))
                                .frame(width: 32, height: 32)
                            Image(systemName: "chart.xyaxis.line")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(theme.accentColor)
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text("实时趋势")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.primary)
                            Text("信号与网速曲线")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        HStack(spacing: 6) {
                            Text("\(servingCell?.rsrp.map { "\($0) dBm" } ?? "--") · ↓ \(Air6Format.speedBytesPerSec(vm.currentDownloadBps))")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                            Image(systemName: isTrendsExpanded ? "chevron.up" : "chevron.down")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .buttonStyle(.plain)

                if isTrendsExpanded {
                    Divider()

                    // Live Down/Up tiles
                    HStack(spacing: 10) {
                        MetricTile(
                            label: "实时下行",
                            value: Air6Format.speedBytesPerSec(vm.currentDownloadBps),
                            tint: .blue,
                            subtitle: Air6Format.speedMbps(vm.currentDownloadBps)
                        )
                        MetricTile(
                            label: "实时上行",
                            value: Air6Format.speedBytesPerSec(vm.currentUploadBps),
                            tint: .green,
                            subtitle: Air6Format.speedMbps(vm.currentUploadBps)
                        )
                    }

                    // Speed monotone trend chart
                    if vm.speedHistory.count >= 2 {
                        let indexed = Array(vm.speedHistory.enumerated())
                        let peakKB = max(
                            vm.speedHistory.map { max($0.downloadBps, $0.uploadBps) / 1024.0 }.max() ?? 0,
                            10.0
                        )
                        let yUpper = niceChartUpperBound(peakKB)

                        VStack(spacing: 6) {
                            Chart {
                                ForEach(indexed, id: \.element.id) { idx, sample in
                                    AreaMark(
                                        x: .value("采样", idx),
                                        yStart: .value("基准", 0),
                                        yEnd: .value("下行", sample.downloadBps / 1024.0),
                                        series: .value("方向", "下行")
                                    )
                                    .foregroundStyle(
                                        LinearGradient(
                                            colors: [.blue.opacity(0.24), .blue.opacity(0.02)],
                                            startPoint: .top,
                                            endPoint: .bottom
                                        )
                                    )
                                    .interpolationMethod(.monotone)

                                    LineMark(
                                        x: .value("采样", idx),
                                        y: .value("下行", sample.downloadBps / 1024.0),
                                        series: .value("方向", "下行")
                                    )
                                    .foregroundStyle(.blue)
                                    .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                                    .interpolationMethod(.monotone)

                                    LineMark(
                                        x: .value("采样", idx),
                                        y: .value("上行", sample.uploadBps / 1024.0),
                                        series: .value("方向", "上行")
                                    )
                                    .foregroundStyle(.green)
                                    .lineStyle(StrokeStyle(lineWidth: 1.75, lineCap: .round, lineJoin: .round))
                                    .interpolationMethod(.monotone)
                                }
                            }
                            .chartXAxis(.hidden)
                            .chartYScale(domain: 0 ... yUpper)
                            .chartYAxis {
                                AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) { value in
                                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [3, 3]))
                                    AxisValueLabel {
                                        if let kb = value.as(Double.self) {
                                            Text(formatChartSpeedKB(kb))
                                                .font(.caption2.monospacedDigit())
                                        }
                                    }
                                }
                            }
                            .frame(height: 110)

                            HStack(spacing: 14) {
                                HStack(spacing: 4) {
                                    Circle().fill(.blue).frame(width: 6, height: 6)
                                    Text("下行")
                                }
                                HStack(spacing: 4) {
                                    Circle().fill(.green).frame(width: 6, height: 6)
                                    Text("上行")
                                }
                                Spacer()
                                if let nr = vm.nrThroughput {
                                    Text("BLER \(nr.dlBler ?? 0)%/\(nr.ulBler ?? 0)% · Grant \(nr.dlGrant ?? 0)/\(nr.ulGrant ?? 0)")
                                }
                            }
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
                        }
                    }

                    // RSRP Signal History Chart
                    let recent = Array(vm.signalHistory.suffix(60))
                    if !recent.isEmpty {
                        Divider()
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text("RSRP 信号历史")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                Spacer()
                                let rsrps = recent.compactMap(\.rsrp)
                                if let lo = rsrps.min(), let hi = rsrps.max() {
                                    Text("最低 \(lo) · 最高 \(hi) dBm")
                                        .font(.caption2.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Chart(recent) { pt in
                                if let rsrp = pt.rsrp {
                                    LineMark(
                                        x: .value("时间", pt.date),
                                        y: .value("RSRP", rsrp)
                                    )
                                    .foregroundStyle(theme.accentColor)
                                    .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                                    .interpolationMethod(.monotone)
                                }
                            }
                            .chartYScale(domain: -125 ... -65)
                            .chartYAxis {
                                AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) { val in
                                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [3, 3]))
                                    AxisValueLabel {
                                        if let v = val.as(Int.self) {
                                            Text("\(v)").font(.caption2.monospacedDigit())
                                        }
                                    }
                                }
                            }
                            .frame(height: 100)
                        }
                    }
                }
            }
        }
    }

    // MARK: - 4. Today & Monthly Traffic + Quick Summary Card

    private var trafficSummaryCard: some View {
        Air6Card(title: "流量与连接概览", systemImage: "chart.bar.doc.horizontal.fill") {
            if let updated = vm.lastUpdated {
                Text("更新于 \(updated.formatted(date: .omitted, time: .standard))")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        } content: {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                MetricTile(
                    label: "今日流量",
                    value: Air6Format.bytes(vm.todayTrafficBytes),
                    tint: .blue,
                    subtitle: vm.dailyTraffic.last.map { "↓ \(Air6Format.bytes($0.rx))" }
                )
                MetricTile(
                    label: "本月累计",
                    value: Air6Format.bytes(vm.monthlyTrafficBytes),
                    tint: .indigo,
                    subtitle: "近 \(vm.dailyTraffic.count) 天记录"
                )
                MetricTile(
                    label: "实时速率",
                    value: "↓ \(Air6Format.speedBytesPerSec(vm.currentDownloadBps))",
                    tint: .primary,
                    subtitle: "↑ \(Air6Format.speedBytesPerSec(vm.currentUploadBps))"
                )
                MetricTile(
                    label: "联网设备",
                    value: "\(vm.onlineClients)",
                    unit: "台",
                    tint: .green,
                    subtitle: vm.systemInfo.map { "运行 \(Air6Format.uptime($0.uptime))" }
                )
            }
        }
    }

    // MARK: - 5. Quick Actions (All Protected by Secondary Confirmation)

    private var quickActionsCard: some View {
        Air6Card(title: "快捷控制", systemImage: "bolt.fill") {
            Text("含二次确认保护")
                .font(.caption2)
                .foregroundStyle(.secondary)
        } content: {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), spacing: 10) {
                Menu {
                    Button("5G Only (NR)") { requestRATChange("15", label: "5G Only (NR)") }
                    Button("4G + 5G") { requestRATChange("19", label: "4G + 5G") }
                    Button("4G Only (LTE)") { requestRATChange("3", label: "4G Only (LTE)") }
                    Button("AUTO 自动") { requestRATChange("21", label: "AUTO 自动") }
                } label: {
                    quickActionTile(icon: "antenna.radiowaves.left.and.right", title: vm.ratState?.label ?? "制式", tint: .blue)
                }
                .buttonStyle(.plain)

                Button {
                    pendingAction = PendingConfirmAction(
                        title: "确认重置射频搜网？",
                        message: "将短暂关闭并重新开启 5G/4G 射频（CFUN 4 → 1），期间网络会短暂断开约 5–10 秒。",
                        confirmLabel: "确认重置",
                        isDestructive: true
                    ) {
                        await vm.toggleAirplaneReset()
                    }
                } label: {
                    quickActionTile(icon: "airplane", title: "重置搜网", tint: .orange)
                }
                .buttonStyle(.plain)

                Button {
                    let willStop = vm.proxyStatus.openClashEnabled
                    let action = willStop ? "stop" : "start"
                    pendingAction = PendingConfirmAction(
                        title: willStop ? "确认停止 OpenClash？" : "确认启动 OpenClash？",
                        message: willStop ? "停止后代理分流将关闭，正在进行的代理连接会中断。" : "启动 OpenClash 代理服务可能需要数秒生效。",
                        confirmLabel: willStop ? "停止服务" : "启动服务",
                        isDestructive: willStop
                    ) {
                        await vm.runProxyAction(service: "openclash", action: action)
                    }
                } label: {
                    quickActionTile(
                        icon: "globe.asia.australia.fill",
                        title: vm.proxyStatus.openClashEnabled ? "Clash 开" : "Clash 关",
                        tint: vm.proxyStatus.openClashEnabled ? .green : .secondary
                    )
                }
                .buttonStyle(.plain)

                Button {
                    pendingAction = PendingConfirmAction(
                        title: "确认重启 SoftBank Air6？",
                        message: "路由器将立即重启，期间 Wi-Fi 与蜂窝网络会中断约 45 秒。",
                        confirmLabel: "立即重启",
                        isDestructive: true
                    ) {
                        await vm.rebootRouter()
                    }
                } label: {
                    quickActionTile(icon: "power", title: "重启设备", tint: .red)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func quickActionTile(icon: String, title: String, tint: Color) -> some View {
        VStack(spacing: 6) {
            Image(systemName: icon)
                .font(.title3.weight(.semibold))
                .foregroundStyle(tint)
            Text(title)
                .font(.caption2.weight(.medium))
                .foregroundStyle(.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color(uiColor: .tertiarySystemGroupedBackground))
        )
    }

    // MARK: - 6. Hardware, System & 5-Zone Thermals

    private var hardwareAndThermalCard: some View {
        Air6Card(title: "硬件与温控状态", systemImage: "cpu.fill") {
            if let uptime = vm.systemInfo?.uptime {
                Text("运行 \(Air6Format.uptime(uptime))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        } content: {
            VStack(spacing: 12) {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                    MetricTile(
                        label: "内存占用",
                        value: vm.systemInfo.map { String(format: "%.0f", $0.memory.usedFraction * 100) } ?? "--",
                        unit: "%",
                        tint: (vm.systemInfo?.memory.usedFraction ?? 0) > 0.85 ? .orange : .primary
                    )
                    MetricTile(
                        label: "模组电压",
                        value: vm.deviceInfo?.moduleVoltage?.replacingOccurrences(of: "V", with: "") ?? "--",
                        unit: "V"
                    )
                    MetricTile(
                        label: "系统负载",
                        value: vm.systemInfo.map { String(format: "%.2f", $0.load1m) } ?? "--",
                        unit: ""
                    )
                }

                if !vm.thermals.isEmpty {
                    Divider()
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                        ForEach(vm.thermals) { item in
                            HStack(spacing: 6) {
                                Image(systemName: "thermometer.medium")
                                    .font(.caption)
                                    .foregroundStyle(tempColor(item.tempC))
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(item.label)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                    Text(String(format: "%.1f°C", item.tempC))
                                        .font(.caption.weight(.semibold).monospacedDigit())
                                        .foregroundStyle(tempColor(item.tempC))
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(8)
                            .background(Color(uiColor: .tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                    }
                }

                if let sys = vm.systemInfo {
                    HStack {
                        Text("内存 \(Air6Format.bytes(sys.memory.usedBytes)) / \(Air6Format.bytes(sys.memory.total))")
                        Spacer()
                        Text(vm.deviceInfo?.modemModel ?? vm.boardInfo?.model ?? "")
                    }
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                }
            }
        }
    }

    // MARK: - Helpers

    private func tempColor(_ t: Double) -> Color {
        if t >= 75 { return .red }
        if t >= 62 { return .orange }
        return .green
    }

    private func requestRATChange(_ code: String, label: String) {
        pendingAction = PendingConfirmAction(
            title: "确认切换网络制式？",
            message: "将把蜂窝制式切换为「\(label)」，切换过程中网络可能短暂重连。",
            confirmLabel: "确认切换"
        ) {
            await vm.applyRAT(code)
        }
    }

    private func niceChartUpperBound(_ peakKB: Double) -> Double {
        let padded = peakKB * 1.25
        let steps: [Double] = [10, 20, 50, 100, 200, 500, 1024, 2048, 5120, 10240, 20480, 51200, 102400, 204800]
        for s in steps {
            if padded <= s { return s }
        }
        return ceil(padded / 10240.0) * 10240.0
    }

    private func formatChartSpeedKB(_ kb: Double) -> String {
        if kb <= 0.1 { return "0" }
        if kb >= 1024 {
            let mb = kb / 1024.0
            return mb >= 10 ? String(format: "%.0fM", mb) : String(format: "%.1fM", mb)
        }
        return String(format: "%.0fK", kb)
    }

    private func formatAMBR(_ raw: String) -> String {
        let digits = raw.components(separatedBy: CharacterSet.decimalDigits.inverted).joined()
        if let kbps = Double(digits), kbps >= 1000 {
            let mbps = kbps / 1000.0
            if mbps.truncatingRemainder(dividingBy: 1) == 0 {
                return String(format: "%.0f Mbps", mbps)
            }
            return String(format: "%.1f Mbps", mbps)
        }
        return raw
    }
}
