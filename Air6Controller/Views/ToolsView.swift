import SwiftUI
import Charts
import SafariServices

struct ToolsView: View {
    @EnvironmentObject private var store: DeviceStore
    @EnvironmentObject private var vm: Air6ViewModel

    @State private var safariURL: URL?

    var body: some View {
        NavigationStack {
            List {
                // Section 1: Wi-Fi 7 Tri-band & Clients
                Section("Wi-Fi 7 三频与在线终端") {
                    NavigationLink {
                        WiFi7ManagementView()
                            .environmentObject(vm)
                    } label: {
                        Label {
                            HStack {
                                Text("Wi-Fi 7 与连接设备")
                                Spacer()
                                Text("\(vm.wifiBands.count) 频段 · \(vm.dhcpLeases.count) 终端")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        } icon: {
                            Image(systemName: "wifi")
                                .foregroundStyle(.blue)
                        }
                    }
                }

                // Section 2: Traffic & Speed Test
                Section("流量与测速") {
                    NavigationLink {
                        DailyTrafficView()
                            .environmentObject(vm)
                    } label: {
                        Label {
                            HStack {
                                Text("每日流量统计")
                                Spacer()
                                if let today = vm.dailyTraffic.last {
                                    Text("今日 \(Air6Format.bytes(today.rx + today.tx))")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        } icon: {
                            Image(systemName: "chart.bar.fill")
                                .foregroundStyle(.indigo)
                        }
                    }

                    NavigationLink {
                        SpeedTestView()
                    } label: {
                        Label("网络测速", systemImage: "gauge.with.dots.needle.67percent")
                            .foregroundStyle(.primary)
                    }
                }

                // Section 3: Modem AT & Proxy Services
                Section("高级调试与分流服务") {
                    NavigationLink {
                        ATConsoleView()
                            .environmentObject(vm)
                    } label: {
                        Label("AT 指令终端", systemImage: "terminal.fill")
                    }

                    NavigationLink {
                        ProxyControlView()
                            .environmentObject(vm)
                    } label: {
                        Label {
                            HStack {
                                Text("OpenClash / PassWall 控制")
                                Spacer()
                                if vm.proxyStatus.openClashEnabled {
                                    StatusBadge(text: "Clash 运行中", color: .green)
                                } else if vm.proxyStatus.passWallEnabled {
                                    StatusBadge(text: "PassWall 运行中", color: .green)
                                }
                            }
                        } icon: {
                            Image(systemName: "globe.asia.australia.fill")
                                .foregroundStyle(.teal)
                        }
                    }

                    NavigationLink {
                        DetailedDeviceInfoView()
                            .environmentObject(vm)
                    } label: {
                        Label("模组与系统详细信息", systemImage: "info.circle.fill")
                    }
                }

                // Section 4: Web Shortcuts
                Section("网页管理入口") {
                    Button {
                        safariURL = URL(string: "\(store.currentDevice.normalizedBaseURL)/cgi-bin/luci")
                    } label: {
                        Label("打开 OpenWrt LuCI 后台", systemImage: "safari.fill")
                    }

                    Button {
                        if let host = URL(string: store.currentDevice.normalizedBaseURL)?.host {
                            safariURL = URL(string: "http://\(host):7681")
                        }
                    } label: {
                        Label("打开 TTYD 网页终端 (:7681)", systemImage: "rectangle.and.text.magnifyingglass")
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("工具箱")
            .refreshable {
                await vm.refreshToolsData()
            }
            .task {
                await vm.refreshToolsData()
            }
            .sheet(item: $safariURL) { url in
                SafariWebView(url: url)
                    .ignoresSafeArea()
            }
        }
    }
}

extension URL: @retroactive Identifiable {
    public var id: String { absoluteString }
}

struct SafariWebView: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> SFSafariViewController {
        SFSafariViewController(url: url)
    }
    func updateUIViewController(_ uiViewController: SFSafariViewController, context: Context) {}
}

// MARK: - Wi-Fi 7 & DHCP Clients View

struct WiFi7ManagementView: View {
    @EnvironmentObject private var vm: Air6ViewModel

    var body: some View {
        List {
            Section("Wi-Fi 7 射频频段 (MT7990)") {
                if vm.wifiBands.isEmpty {
                    Text("未读取到 Wi-Fi 频段状态")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(vm.wifiBands) { band in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                StatusBadge(text: band.bandName, color: bandColor(band.id))
                                Text(band.ssid)
                                    .font(.headline)
                                Spacer()
                                StatusBadge(text: band.status == "ENABLED" ? "已启用" : band.status, color: band.status == "ENABLED" ? .green : .secondary)
                            }
                            HStack(spacing: 10) {
                                Text("信道 \(band.channel)\(band.freqMHz > 0 ? " (\(band.freqMHz) MHz)" : "")")
                                Text(band.htmode)
                                if let tx = band.txPowerDbm, tx > 0 {
                                    Text("\(tx) dBm")
                                }
                                Spacer()
                                Label("\(band.clientCount)", systemImage: "iphone")
                            }
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                            HStack(spacing: 10) {
                                Text("加密 \(band.encryption)")
                                if !band.bssid.isEmpty {
                                    Text("BSSID \(band.bssid)")
                                }
                            }
                            .font(.caption2.monospaced())
                            .foregroundStyle(.tertiary)
                        }
                        .padding(.vertical, 4)
                    }
                }
            }

            Section("DHCP 局域网终端 (\(vm.dhcpLeases.count))") {
                if vm.dhcpLeases.isEmpty {
                    Text("暂无在线 DHCP 租约")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(vm.dhcpLeases) { lease in
                        let station = vm.wifiStationsByMAC[lease.macaddr.uppercased()]
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    Text(lease.displayName)
                                        .font(.subheadline.weight(.medium))
                                    if let station {
                                        StatusBadge(text: station.bandName.replacingOccurrences(of: " GHz", with: "G"), color: bandColor(station.iface))
                                    }
                                }
                                HStack(spacing: 8) {
                                    Text(lease.macaddr.uppercased())
                                        .font(.caption2.monospaced())
                                    if let sig = station?.signalDbm, sig < 0 {
                                        Text("\(sig) dBm")
                                            .font(.caption2.monospacedDigit())
                                            .foregroundStyle(sig >= -65 ? .green : (sig >= -78 ? .orange : .red))
                                    }
                                }
                                .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(lease.ipaddr)
                                .font(.subheadline.monospacedDigit())
                                .foregroundStyle(.primary)
                                .textSelection(.enabled)
                        }
                    }
                }
            }
        }
        .navigationTitle("Wi-Fi 7 与终端")
        .refreshable {
            await vm.refreshToolsData()
        }
        .task {
            await vm.refreshToolsData()
        }
    }

    private func bandColor(_ id: String) -> Color {
        switch id {
        case "ra0": return .orange
        case "rai0": return .blue
        case "rax0": return .purple
        default: return .accentColor
        }
    }
}

// MARK: - Daily Traffic View

struct DailyTrafficView: View {
    @EnvironmentObject private var vm: Air6ViewModel

    private var totalRx: Double { vm.dailyTraffic.reduce(0) { $0 + $1.rx } }
    private var totalTx: Double { vm.dailyTraffic.reduce(0) { $0 + $1.tx } }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                Air6Card(title: "统计周期汇总", systemImage: "arrow.up.arrow.down.circle.fill") {
                    Text("\(vm.dailyTraffic.count) 天")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } content: {
                    HStack(spacing: 10) {
                        MetricTile(label: "累计下行", value: Air6Format.bytes(totalRx), tint: .blue)
                        MetricTile(label: "累计上行", value: Air6Format.bytes(totalTx), tint: .green)
                    }
                }

                if !vm.dailyTraffic.isEmpty {
                    Air6Card(title: "每日流量柱状图 (GB)", systemImage: "chart.bar.fill") {
                        EmptyView()
                    } content: {
                        Chart(vm.dailyTraffic.suffix(14)) { item in
                            BarMark(
                                x: .value("日期", item.displayDate),
                                y: .value("下行", item.rx / 1_073_741_824.0)
                            )
                            .foregroundStyle(.blue)
                            .position(by: .value("类型", "下行"))

                            BarMark(
                                x: .value("日期", item.displayDate),
                                y: .value("上行", item.tx / 1_073_741_824.0)
                            )
                            .foregroundStyle(.green)
                            .position(by: .value("类型", "上行"))
                        }
                        .frame(height: 190)
                    }

                    Air6Card(title: "每日明细", systemImage: "list.bullet") {
                        EmptyView()
                    } content: {
                        VStack(spacing: 10) {
                            ForEach(vm.dailyTraffic.reversed()) { item in
                                HStack {
                                    Text(item.displayDate)
                                        .font(.subheadline.weight(.semibold).monospacedDigit())
                                    Spacer()
                                    Text("↓ \(Air6Format.bytes(item.rx))")
                                        .font(.caption.monospacedDigit())
                                        .foregroundStyle(.blue)
                                    Text("↑ \(Air6Format.bytes(item.tx))")
                                        .font(.caption.monospacedDigit())
                                        .foregroundStyle(.green)
                                }
                                Divider()
                            }
                        }
                    }
                }
            }
            .padding(16)
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .navigationTitle("流量统计")
        .refreshable {
            await vm.refreshToolsData()
        }
    }
}

// MARK: - AT Command Console

struct ATConsoleView: View {
    @EnvironmentObject private var vm: Air6ViewModel

    @State private var command: String = "ATI"
    @State private var logs: [(cmd: String, out: String)] = []
    @State private var isRunning: Bool = false
    @State private var pendingAction: PendingConfirmAction?

    private let presets = [
        "ATI",
        "AT+CGMR",
        "AT+CSQ",
        "AT+CFUN?",
        "AT+COPS?",
        "AT+CGCONTRDP",
        "AT+QENG=\"servingcell\""
    ]

    var body: some View {
        VStack(spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(presets, id: \.self) { preset in
                        Button(preset) {
                            command = preset
                            requestExecute()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .font(.caption.monospaced())
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
            }

            Divider()

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    if logs.isEmpty {
                        Text("输入以 AT 开头的指令并发送，或点击上方快捷指令。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .padding()
                    }
                    ForEach(Array(logs.enumerated()), id: \.offset) { _, entry in
                        VStack(alignment: .leading, spacing: 4) {
                            Text("> \(entry.cmd)")
                                .font(.caption.weight(.bold).monospaced())
                                .foregroundStyle(.blue)
                            Text(entry.out)
                                .font(.caption.monospaced())
                                .foregroundStyle(.primary)
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(12)
                        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                }
                .padding(16)
            }
            .background(Color(uiColor: .systemGroupedBackground))

            Divider()

            HStack(spacing: 8) {
                TextField("AT 指令（如 AT+CSQ）", text: $command)
                    .font(.body.monospaced())
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { requestExecute() }

                Button {
                    requestExecute()
                } label: {
                    if isRunning {
                        ProgressView()
                    } else {
                        Text("发送")
                            .fontWeight(.semibold)
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(isRunning || command.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .padding(12)
            .background(.bar)
        }
        .navigationTitle("AT 指令终端")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("清空") { logs.removeAll() }
                    .disabled(logs.isEmpty)
            }
        }
        .confirmPendingAction($pendingAction)
    }

    private func isReadOnlyAT(_ cmd: String) -> Bool {
        let upper = cmd.uppercased()
        let safeExact: Set<String> = [
            "AT", "ATI", "AT+CGMR", "AT+QGMR", "AT+CGMI", "AT+CGMM",
            "AT+CSQ", "AT+CIMI", "AT+CGCONTRDP", "AT+QENG=\"SERVINGCELL\""
        ]
        if safeExact.contains(upper) { return true }
        if upper.hasSuffix("?") { return true }
        return false
    }

    private func requestExecute() {
        let trimmed = command.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if isReadOnlyAT(trimmed) {
            Task { await execute(trimmed) }
        } else {
            pendingAction = PendingConfirmAction(
                title: "确认发送写入类 AT 指令？",
                message: "指令「\(trimmed)」可能会修改模组射频或网络状态，请确认无误后执行。",
                confirmLabel: "确认发送",
                isDestructive: true
            ) {
                await execute(trimmed)
            }
        }
    }

    private func execute(_ cmdOverride: String? = nil) async {
        let trimmed = (cmdOverride ?? command).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        isRunning = true
        let output = await vm.runATCommand(trimmed)
        logs.insert((trimmed, output), at: 0)
        isRunning = false
    }
}

// MARK: - OpenClash / PassWall Control

struct ProxyControlView: View {
    @EnvironmentObject private var vm: Air6ViewModel
    @State private var pendingAction: PendingConfirmAction?

    var body: some View {
        List {
            Section("OpenClash") {
                HStack {
                    Text("当前配置状态")
                    Spacer()
                    StatusBadge(
                        text: vm.proxyStatus.openClashEnabled ? "已启用" : "已停用",
                        color: vm.proxyStatus.openClashEnabled ? .green : .secondary
                    )
                }
                HStack(spacing: 10) {
                    Button("启动") { confirmProxy(service: "openclash", label: "OpenClash", action: "start", actionLabel: "启动", destructive: false) }
                        .buttonStyle(.borderedProminent)
                    Button("重启") { confirmProxy(service: "openclash", label: "OpenClash", action: "restart", actionLabel: "重启", destructive: false) }
                        .buttonStyle(.bordered)
                    Button("停止", role: .destructive) { confirmProxy(service: "openclash", label: "OpenClash", action: "stop", actionLabel: "停止", destructive: true) }
                        .buttonStyle(.bordered)
                }
            }

            Section("PassWall") {
                HStack {
                    Text("当前配置状态")
                    Spacer()
                    StatusBadge(
                        text: vm.proxyStatus.passWallEnabled ? "已启用" : "已停用",
                        color: vm.proxyStatus.passWallEnabled ? .green : .secondary
                    )
                }
                HStack(spacing: 10) {
                    Button("启动") { confirmProxy(service: "passwall", label: "PassWall", action: "start", actionLabel: "启动", destructive: false) }
                        .buttonStyle(.borderedProminent)
                    Button("重启") { confirmProxy(service: "passwall", label: "PassWall", action: "restart", actionLabel: "重启", destructive: false) }
                        .buttonStyle(.bordered)
                    Button("停止", role: .destructive) { confirmProxy(service: "passwall", label: "PassWall", action: "stop", actionLabel: "停止", destructive: true) }
                        .buttonStyle(.bordered)
                }
            }
        }
        .navigationTitle("代理服务控制")
        .refreshable {
            await vm.refreshToolsData()
        }
        .confirmPendingAction($pendingAction)
    }

    private func confirmProxy(service: String, label: String, action: String, actionLabel: String, destructive: Bool) {
        pendingAction = PendingConfirmAction(
            title: "确认\(actionLabel) \(label)？",
            message: "将对路由器上的 \(label) 服务执行「\(actionLabel)」操作，期间代理连接可能会短暂中断。",
            confirmLabel: "确认\(actionLabel)",
            isDestructive: destructive
        ) {
            await vm.runProxyAction(service: service, action: action)
        }
    }
}

// MARK: - Detailed Device Info View

struct DetailedDeviceInfoView: View {
    @EnvironmentObject private var vm: Air6ViewModel

    var body: some View {
        List {
            Section("5G 模组与 SIM 信息（点击可复制）") {
                InfoKVRow(key: "模组型号", value: vm.deviceInfo?.modemModel ?? "--", copyable: true)
                InfoKVRow(key: "基带版本", value: vm.deviceInfo?.baseband ?? "--", copyable: true)
                InfoKVRow(key: "模组固件", value: vm.deviceInfo?.moduleFirmware ?? "--", copyable: true)
                InfoKVRow(key: "IMEI", value: vm.deviceInfo?.imei ?? "--", copyable: true)
                InfoKVRow(key: "IMSI", value: vm.deviceInfo?.imsi ?? "--", copyable: true)
                InfoKVRow(key: "ICCID", value: vm.deviceInfo?.iccid ?? "--", copyable: true)
                InfoKVRow(key: "运营商 / PLMN", value: "\(vm.deviceInfo?.displayCarrier ?? "--") (\(vm.deviceInfo?.plmn ?? "--"))", copyable: true)
                InfoKVRow(key: "拨号协议 / APN", value: "\(vm.deviceInfo?.dialMode ?? "MIPC") / \(vm.deviceInfo?.apn ?? "--")")
                InfoKVRow(key: "供电电压", value: vm.deviceInfo?.moduleVoltage ?? "--")
            }

            Section("OpenWrt 系统硬件") {
                InfoKVRow(key: "设备型号", value: vm.boardInfo?.model ?? "--")
                InfoKVRow(key: "主板代号", value: vm.boardInfo?.boardName ?? "--")
                InfoKVRow(key: "Linux 内核", value: vm.boardInfo?.kernel ?? "--")
                InfoKVRow(key: "系统版本", value: vm.boardInfo?.release?.description ?? "--")
                if let sys = vm.systemInfo {
                    InfoKVRow(key: "总内存", value: Air6Format.bytes(sys.memory.total))
                    InfoKVRow(key: "可用内存", value: Air6Format.bytes(sys.memory.available ?? sys.memory.free))
                    InfoKVRow(key: "运行时长", value: Air6Format.uptime(sys.uptime))
                }
            }
        }
        .navigationTitle("设备详细信息")
    }
}

// MARK: - Built-in Chunked Speed Test (Zero-Copy URLSessionDataDelegate)

private final class ChunkedSpeedTestModel: NSObject, ObservableObject, URLSessionDataDelegate {
    @Published var isTesting: Bool = false
    @Published var currentMbps: Double = 0
    @Published var peakMbps: Double = 0
    @Published var latencyMs: Int?
    @Published var progress: Double = 0
    @Published var downloadedBytes: Int64 = 0
    @Published var statusText: String = "点击下方按钮开始流式下载测速（纯内存计数，不写盘）"

    private var session: URLSession?
    private var dataTask: URLSessionDataTask?
    private var requestStart: Date = Date()
    private var downloadStart: Date?
    private var lastUIReport: Date = Date()
    private var targetBytes: Int64 = 25_000_000
    private var receivedBytes: Int64 = 0
    private var peakObserved: Double = 0

    func start(megabytes: Int) {
        cancel(silent: true)
        let bytesCount = Int64(megabytes) * 1_000_000
        guard let url = URL(string: "https://speed.cloudflare.com/__down?bytes=\(bytesCount)") else { return }

        targetBytes = bytesCount
        receivedBytes = 0
        peakObserved = 0
        requestStart = Date()
        downloadStart = nil
        lastUIReport = requestStart

        DispatchQueue.main.async {
            self.isTesting = true
            self.currentMbps = 0
            self.peakMbps = 0
            self.latencyMs = nil
            self.progress = 0
            self.downloadedBytes = 0
            self.statusText = "正在连接 Cloudflare 测速节点..."
        }

        let config = URLSessionConfiguration.ephemeral
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.urlCache = nil
        config.timeoutIntervalForRequest = 20
        config.timeoutIntervalForResource = 90

        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 1
        let newSession = URLSession(configuration: config, delegate: self, delegateQueue: queue)
        self.session = newSession
        let task = newSession.dataTask(with: url)
        self.dataTask = task
        task.resume()
    }

    func cancel(silent: Bool = false) {
        dataTask?.cancel()
        dataTask = nil
        session?.invalidateAndCancel()
        session = nil
        if !silent {
            DispatchQueue.main.async {
                self.isTesting = false
                self.statusText = "测速已取消"
            }
        }
    }

    func urlSession(
        _ session: URLSession,
        dataTask: URLSessionDataTask,
        didReceive response: URLResponse,
        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
    ) {
        let now = Date()
        let ttfb = Int(now.timeIntervalSince(requestStart) * 1000)
        downloadStart = now
        lastUIReport = now
        DispatchQueue.main.async {
            self.latencyMs = ttfb
            self.statusText = "测速进行中..."
        }
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        receivedBytes += Int64(data.count)
        let now = Date()
        guard now.timeIntervalSince(lastUIReport) >= 0.15 else { return }
        lastUIReport = now

        let start = downloadStart ?? requestStart
        let elapsed = max(0.05, now.timeIntervalSince(start))
        let mbps = (Double(receivedBytes) * 8.0) / elapsed / 1_000_000.0
        peakObserved = max(peakObserved, mbps)
        let prog = min(Double(receivedBytes) / Double(max(targetBytes, 1)), 1.0)
        let totalNow = receivedBytes
        let peakNow = peakObserved

        DispatchQueue.main.async {
            self.currentMbps = mbps
            self.peakMbps = peakNow
            self.progress = prog
            self.downloadedBytes = totalNow
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        let now = Date()
        let start = downloadStart ?? requestStart
        let elapsed = max(0.05, now.timeIntervalSince(start))
        let finalMbps = (Double(receivedBytes) * 8.0) / elapsed / 1_000_000.0
        peakObserved = max(peakObserved, finalMbps)
        let totalFinal = receivedBytes
        let peakFinal = peakObserved

        session.finishTasksAndInvalidate()

        if let err = error as NSError?, err.code == NSURLErrorCancelled {
            return
        }

        DispatchQueue.main.async {
            self.isTesting = false
            if let error {
                self.statusText = "测速中断：\(error.localizedDescription)"
            } else {
                self.currentMbps = finalMbps
                self.peakMbps = peakFinal
                self.progress = 1.0
                self.downloadedBytes = totalFinal
                self.statusText = "测速完成（下载 \(Air6Format.bytes(Double(totalFinal)))，耗时 \(String(format: "%.1f", elapsed)) 秒）"
            }
        }
    }
}

struct SpeedTestView: View {
    @StateObject private var runner = ChunkedSpeedTestModel()
    @State private var selectedMB: Int = 25

    var body: some View {
        VStack(spacing: 22) {
            Picker("测试数据量", selection: $selectedMB) {
                Text("25 MB").tag(25)
                Text("50 MB").tag(50)
                Text("100 MB").tag(100)
            }
            .pickerStyle(.segmented)
            .disabled(runner.isTesting)
            .padding(.horizontal, 24)
            .padding(.top, 16)

            Spacer()

            VStack(spacing: 8) {
                Text(String(format: "%.1f", runner.currentMbps))
                    .font(.system(size: 64, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.blue)
                Text("Mbps")
                    .font(.title3.weight(.medium))
                    .foregroundStyle(.secondary)
            }

            if runner.isTesting || runner.progress > 0 {
                ProgressView(value: runner.progress)
                    .padding(.horizontal, 32)
            }

            HStack(spacing: 16) {
                MetricTile(label: "峰值速率", value: String(format: "%.1f", runner.peakMbps), unit: "Mbps", tint: .green)
                MetricTile(label: "HTTP 延迟", value: runner.latencyMs.map { "\($0)" } ?? "--", unit: "ms", tint: .orange)
            }
            .padding(.horizontal, 24)

            Text(runner.statusText)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)

            Button {
                if runner.isTesting {
                    runner.cancel()
                } else {
                    runner.start(megabytes: selectedMB)
                }
            } label: {
                Text(runner.isTesting ? "停止测速" : "开始测速 (\(selectedMB) MB)")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
            .tint(runner.isTesting ? .red : .blue)
            .padding(.horizontal, 24)

            Spacer()
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .navigationTitle("网络测速")
        .onDisappear { runner.cancel(silent: true) }
    }
}
