import SwiftUI
import Charts

struct DashboardView: View {
    @EnvironmentObject private var store: DeviceStore
    @EnvironmentObject private var vm: Air6ViewModel
    let onOpenConnectionSetup: () -> Void

    @State private var pendingAction: PendingConfirmAction?

    private var servingCell: CellItem? { vm.cellInfo?.servingCell }
    private var rsrpQuality: SignalQuality { SignalQuality.fromRSRP(servingCell?.rsrp) }
    private var sinrQuality: SignalQuality { SignalQuality.fromSINR(servingCell?.sinr) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    if !vm.isConnected {
                        disconnectedBanner
                    }

                    heroSignalCard
                    liveSpeedCard
                    quickActionsCard
                    signalHistoryCard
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
                                .foregroundStyle(vm.isLiveActivityRunning ? .green : .accentColor)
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

    // MARK: - Hero 5G / 4G Signal Card

    private var heroSignalCard: some View {
        Air6Card {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 8) {
                            Text(vm.deviceInfo?.displayCarrier ?? vm.wanPing?.operatorName ?? "等待数据")
                                .font(.title2.weight(.bold))
                            if let rat = vm.cellInfo?.servingRat ?? vm.ratState?.label {
                                StatusBadge(text: rat, color: rat.contains("5G") || rat.contains("NR") ? .blue : .teal)
                            }
                        }
                        HStack(spacing: 8) {
                            Text("频段 \(vm.bandInfo?.primaryBandLabel ?? "--")")
                            Text("·")
                            Text("带宽 \(vm.bandInfo?.primaryBandwidthLabel ?? "--")")
                            if let pci = servingCell?.pci {
                                Text("·")
                                Text("PCI \(pci)")
                            }
                        }
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 4) {
                        SignalBarsView(quality: rsrpQuality, height: 22)
                        Text(rsrpQuality.label)
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(rsrpQuality.color)
                    }
                }

                // 4 Signal Metrics
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
                    MetricTile(
                        label: "RSRP",
                        value: servingCell?.rsrp.map { "\($0)" } ?? "--",
                        unit: "dBm",
                        tint: rsrpQuality.color
                    )
                    MetricTile(
                        label: "SINR",
                        value: servingCell?.sinr.map { "\($0)" } ?? "--",
                        unit: "dB",
                        tint: sinrQuality.color
                    )
                    MetricTile(
                        label: "RSRQ",
                        value: servingCell?.rsrq.map { "\($0)" } ?? "--",
                        unit: "dB"
                    )
                    MetricTile(
                        label: "CQI",
                        value: (vm.bandInfo?.nrCqi ?? vm.bandInfo?.lteCqi).map { "\($0)" } ?? "--",
                        unit: "/15"
                    )
                }

                // Carrier / QoS / Signed AMBR footer bar
                VStack(alignment: .leading, spacing: 6) {
                    let dlText = vm.bandInfo?.netAmbrDl.flatMap { $0.isEmpty ? nil : formatAMBR($0) }
                    let ulText = vm.bandInfo?.netAmbrUl.flatMap { $0.isEmpty ? nil : formatAMBR($0) }
                    let activeQCI = vm.simQCI?.dataQCI ?? vm.bandInfo?.netQci
                    let imsQCI = vm.simQCI?.imsQCI ?? vm.bandInfo?.imsQci
                    HStack(spacing: 8) {
                        Label("签约", systemImage: "gauge.with.dots.needle.67percent")
                        Text("↓ \(dlText ?? "--")")
                            .foregroundStyle(.blue)
                        Text("↑ \(ulText ?? "--")")
                            .foregroundStyle(.green)
                        Spacer(minLength: 4)
                        if let qci = activeQCI, !qci.isEmpty {
                            StatusBadge(text: "QCI \(qci)", color: qciBadgeColor(qci))
                        }
                    }

                    HStack(spacing: 10) {
                        Label("APN: \(vm.deviceInfo?.apn ?? vm.wanPing?.apn ?? "--")", systemImage: "network")
                        if let imsQCI, !imsQCI.isEmpty {
                            Text("IMS QCI \(imsQCI)")
                        }
                        Spacer()
                    }
                }
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Live Speed & Throughput Card

    private var liveSpeedCard: some View {
        Air6Card(title: "实时速率与吞吐", systemImage: "speedometer") {
            if let today = vm.dailyTraffic.last {
                Text("今日 \(Air6Format.bytes(today.rx + today.tx))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        } content: {
            VStack(spacing: 12) {
                HStack(spacing: 10) {
                    MetricTile(
                        label: "下行速率",
                        value: Air6Format.speedBytesPerSec(vm.currentDownloadBps),
                        tint: .blue,
                        subtitle: Air6Format.speedMbps(vm.currentDownloadBps)
                    )
                    MetricTile(
                        label: "上行速率",
                        value: Air6Format.speedBytesPerSec(vm.currentUploadBps),
                        tint: .green,
                        subtitle: Air6Format.speedMbps(vm.currentUploadBps)
                    )
                }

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
                        .frame(height: 115)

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
                            Text("最近 \(vm.speedHistory.count) 次采样")
                        }
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    }
                }

                if let nr = vm.nrThroughput {
                    HStack {
                        Text("NR MAC DL BLER: \(nr.dlBler ?? 0)%")
                        Spacer()
                        Text("UL BLER: \(nr.ulBler ?? 0)%")
                        Spacer()
                        Text("Grant DL/UL: \(nr.dlGrant ?? 0)/\(nr.ulGrant ?? 0)")
                    }
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                }
            }
        }
    }

    // MARK: - Quick Actions

    private var quickActionsCard: some View {
        Air6Card(title: "快捷控制", systemImage: "bolt.fill") {
            EmptyView()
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

    // MARK: - RSRP / SINR Signal History Chart

    @ViewBuilder
    private var signalHistoryCard: some View {
        let recent = Array(vm.signalHistory.suffix(60))
        if !recent.isEmpty {
            Air6Card(title: "信号历史趋势", systemImage: "chart.xyaxis.line") {
                Text("近 \(recent.count) 分钟")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } content: {
                Chart(recent) { pt in
                    if let rsrp = pt.rsrp {
                        LineMark(
                            x: .value("时间", pt.date),
                            y: .value("RSRP", rsrp)
                        )
                        .foregroundStyle(.indigo)
                        .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                        .interpolationMethod(.monotone)
                    }
                }
                .chartYScale(domain: -125 ... -65)
                .chartYAxis {
                    AxisMarks(position: .trailing) { val in
                        AxisGridLine()
                        AxisValueLabel {
                            if let v = val.as(Int.self) {
                                Text("\(v)").font(.caption2)
                            }
                        }
                    }
                }
                .frame(height: 120)
            }
        }
    }

    // MARK: - Hardware, System & Thermals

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
                        label: "在线终端",
                        value: "\(vm.onlineClients)",
                        unit: "台",
                        tint: .blue
                    )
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
                        Text("负载 \(String(format: "%.2f / %.2f / %.2f", sys.load1m, sys.load5m, sys.load15m))")
                        Spacer()
                        Text(vm.deviceInfo?.modemModel ?? vm.boardInfo?.model ?? "")
                    }
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                }
            }
        }
    }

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

    private func qciBadgeColor(_ qci: String) -> Color {
        switch qci.trimmingCharacters(in: .whitespacesAndNewlines) {
        case "5", "6": return .green
        case "7": return .blue
        case "8": return .orange
        case "9": return .secondary
        default: return .indigo
        }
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
