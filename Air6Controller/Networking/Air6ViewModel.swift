import Foundation
import SwiftUI
import WidgetKit
import ActivityKit

@MainActor
final class Air6ViewModel: ObservableObject {
    // Connection state
    @Published var isConnected: Bool = false
    @Published var isConnecting: Bool = false
    @Published var lastError: String?
    @Published var lastUpdated: Date?
    @Published var toastMessage: String?

    // Core telemetry
    @Published var deviceInfo: ModemDeviceInfo?
    @Published var bandInfo: BandInfoResponse?
    @Published var simQCI: SimQCIResponse?
    @Published var cellInfo: CellInfoResponse?
    @Published var caInfo: CAInfoResponse?
    @Published var caConfig: CAConfigResponse?
    @Published var bandMode: BandModeResponse?
    @Published var cellLock: CellLockResponse?
    @Published var cellLockList: CellLockListResponse?
    @Published var ratState: RATResponse?
    @Published var cfunState: CFUNResponse?
    @Published var dialAPN: DialAPNResponse?
    @Published var wanPing: WANPingResponse?
    @Published var onlineClients: Int = 0

    // Traffic & signal charts
    @Published var currentDownloadBps: Double = 0
    @Published var currentUploadBps: Double = 0
    @Published var nrThroughput: ThroughputResponse.NRInfo?
    @Published var speedHistory: [SpeedSample] = []
    @Published var signalHistory: [SignalHistoryPoint] = []
    @Published var dailyTraffic: [TrafficDailyItem] = []
    @Published var trafficStatus: TrafficStatusResponse?

    // OpenWrt system, thermal, Wi-Fi 7, clients, proxy
    @Published var boardInfo: SystemBoardInfo?
    @Published var systemInfo: SystemRuntimeInfo?
    @Published var thermals: [ThermalReading] = []
    @Published var wifiBands: [WiFiBandStatus] = []
    @Published var wifiStationsByMAC: [String: WiFiAssociatedClient] = [:]
    @Published var dhcpLeases: [DHCPLeaseItem] = []
    @Published var proxyStatus: ProxyServiceStatus = ProxyServiceStatus()

    // SMS
    @Published var smsMessages: [SMSMessageItem] = []
    @Published var smsStorage: SMSMessagesResponse.Storage?
    @Published var smsForwardConfig: SMSForwardConfig?
    @Published var isLoadingSMS: Bool = false

    // Live Activity
    @Published var isLiveActivityRunning: Bool = false
    private var liveActivity: Activity<Air6TrafficAttributes>?

    // Internal
    private(set) var client: Air6APIClient
    private var currentProfile: DeviceProfile
    private var pollingTask: Task<Void, Never>?
    private var pollTickCount: Int = 0
    private var toastDismissTask: Task<Void, Never>?

    init(device: DeviceProfile, password: String) {
        self.currentProfile = device
        self.client = Air6APIClient(baseURL: device.normalizedBaseURL, username: device.username, password: password)
        self.liveActivity = Activity<Air6TrafficAttributes>.activities.first
        self.isLiveActivityRunning = (self.liveActivity != nil)
    }

    func switchDevice(_ device: DeviceProfile, password: String) async {
        stopPolling()
        self.currentProfile = device
        self.isConnected = false
        self.lastError = nil
        self.speedHistory = []
        await client.updateCredentials(baseURL: device.normalizedBaseURL, username: device.username, password: password)
        await connectAndRefreshAll()
    }

    func testConnection(baseURL: String, username: String, password: String) async -> Result<String, Error> {
        let probe = Air6APIClient(baseURL: baseURL, username: username, password: password)
        do {
            try await probe.login()
            if let board = try? await probe.getSystemBoard() {
                return .success(board.model ?? board.hostname ?? "OpenWrt")
            }
            if let info = try? await probe.getDeviceInfo() {
                return .success(info.modemModel ?? "SoftBank Air6")
            }
            return .success("连接成功")
        } catch {
            return .failure(error)
        }
    }

    func connectAndRefreshAll() async {
        isConnecting = true
        lastError = nil
        do {
            try await client.login()
            isConnected = true
            isConnecting = false
            await refreshFastTelemetry()
            await refreshSecondaryTelemetry()
            await refreshNetworkDetails()
        } catch {
            isConnected = false
            isConnecting = false
            lastError = error.localizedDescription
        }
    }

    func startPolling(interval: Double) {
        stopPolling()
        let clamped = max(1.0, interval)
        pollingTask = Task { [weak self] in
            guard let self else { return }
            if !self.isConnected {
                await self.connectAndRefreshAll()
            }
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: UInt64(clamped * 1_000_000_000))
                if Task.isCancelled { break }
                if self.isConnected {
                    await self.refreshFastTelemetry()
                    self.pollTickCount += 1
                    if self.pollTickCount % 5 == 0 {
                        await self.refreshSecondaryTelemetry()
                    }
                }
            }
        }
    }

    func stopPolling() {
        pollingTask?.cancel()
        pollingTask = nil
    }

    // MARK: - Telemetry Refreshes

    func refreshFastTelemetry() async {
        async let speedTask = try? client.getTrafficSpeed()
        async let cellTask = try? client.getCellInfo()
        async let bandTask = try? client.getBandInfo(fast: true)
        async let tputTask = try? client.getThroughput()
        async let sysTask = try? client.getSystemInfo()

        let (speed, cell, band, tput, sys) = await (speedTask, cellTask, bandTask, tputTask, sysTask)

        if let speed {
            let rx = max(0, speed.speedRx ?? 0)
            let tx = max(0, speed.speedTx ?? 0)
            currentDownloadBps = rx
            currentUploadBps = tx
            speedHistory.append(SpeedSample(timestamp: Date(), downloadBps: rx, uploadBps: tx))
            if speedHistory.count > 60 {
                speedHistory.removeFirst(speedHistory.count - 60)
            }
        }
        if let cell { cellInfo = cell }
        if let band { bandInfo = band.preservingQCI(from: bandInfo) }
        if let tput { nrThroughput = tput.nrThroughputInfo }
        if let sys { systemInfo = sys }

        if speed != nil || cell != nil || band != nil || sys != nil {
            isConnected = true
            lastError = nil
            lastUpdated = Date()
            syncWidgetAndLiveActivity()
        }
    }

    func refreshSecondaryTelemetry() async {
        async let devTask = try? client.getDeviceInfo()
        async let bandFullTask = try? client.getBandInfo(fast: false)
        async let simQCITask = try? client.getSimQCI()
        async let caTask = try? client.getCAInfo()
        async let clientsTask = try? client.getClientCount()
        async let pingTask = try? client.getWANPing()
        async let histTask = try? client.getSignalHistory()
        async let dailyTask = try? client.getTrafficDaily()
        async let boardTask = try? client.getSystemBoard()
        async let thermalTask = client.getThermalReadings()
        async let proxyTask = client.getProxyStatus()
        async let ratTask = try? client.getRAT()
        async let cfunTask = try? client.getCFUN()

        let (dev, bandFull, qciRes, ca, clients, ping, hist, daily, board, temps, proxy, rat, cfun) = await (
            devTask, bandFullTask, simQCITask, caTask, clientsTask, pingTask, histTask, dailyTask, boardTask, thermalTask, proxyTask, ratTask, cfunTask
        )

        if let dev { deviceInfo = dev }
        if let bandFull { bandInfo = bandFull.preservingQCI(from: bandInfo) }
        if let qciRes { simQCI = qciRes }
        if let ca { caInfo = ca }
        if let clients { onlineClients = clients }
        if let ping { wanPing = ping }
        if let hist, !hist.isEmpty { signalHistory = hist }
        if let daily { dailyTraffic = daily }
        if let board { boardInfo = board }
        if !temps.isEmpty { thermals = temps }
        proxyStatus = proxy
        if let rat { ratState = rat }
        if let cfun { cfunState = cfun }
        syncWidgetAndLiveActivity()
    }

    func refreshNetworkDetails() async {
        async let bandFullTask = try? client.getBandInfo(fast: false)
        async let caTask = try? client.getCAInfo()
        async let caCfgTask = try? client.getCAConfig()
        async let bandModeTask = try? client.getBandMode()
        async let cellTask = try? client.getCellInfo()
        async let lockTask = try? client.getCellLock()
        async let lockListTask = try? client.getCellLockList()
        async let ratTask = try? client.getRAT()
        async let cfunTask = try? client.getCFUN()
        async let apnTask = try? client.getDialAPN()

        let (bf, ca, cacfg, bm, cell, lock, lockList, rat, cfun, apn) = await (
            bandFullTask, caTask, caCfgTask, bandModeTask, cellTask, lockTask, lockListTask, ratTask, cfunTask, apnTask
        )
        if let bf { bandInfo = bf }
        if let ca { caInfo = ca }
        if let cacfg { caConfig = cacfg }
        if let bm { bandMode = bm }
        if let cell { cellInfo = cell }
        if let lock { cellLock = lock }
        if let lockList { cellLockList = lockList }
        if let rat { ratState = rat }
        if let cfun { cfunState = cfun }
        if let apn { dialAPN = apn }
    }

    func refreshToolsData() async {
        async let wifiTask = client.getWiFiBandsAndStations()
        async let leaseTask = client.getDHCPLeases()
        async let dailyTask = try? client.getTrafficDaily()
        async let statusTask = try? client.getTrafficStatus()
        async let proxyTask = client.getProxyStatus()
        async let devTask = try? client.getDeviceInfo()
        async let boardTask = try? client.getSystemBoard()

        let (wifiResult, leases, daily, tStatus, proxy, dev, board) = await (
            wifiTask, leaseTask, dailyTask, statusTask, proxyTask, devTask, boardTask
        )
        wifiBands = wifiResult.bands
        wifiStationsByMAC = wifiResult.stations
        dhcpLeases = leases
        if let daily { dailyTraffic = daily }
        if let tStatus { trafficStatus = tStatus }
        proxyStatus = proxy
        if let dev { deviceInfo = dev }
        if let board { boardInfo = board }
    }

    // MARK: - SMS

    var smsThreads: [SMSThread] {
        let grouped = Dictionary(grouping: smsMessages) { $0.displayNumber }
        return grouped.map { number, items in
            let sorted = items.sorted { ($0.time ?? "") > ($1.time ?? "") }
            return SMSThread(number: number, messages: sorted)
        }
        .sorted { ($0.latest?.time ?? "") > ($1.latest?.time ?? "") }
    }

    func refreshSMS() async {
        isLoadingSMS = true
        defer { isLoadingSMS = false }
        async let remoteTask = try? client.getSMSMessages()
        async let localTask = try? client.getLocalSMSMessages()
        async let fwdTask = try? client.getSMSForward()

        let (remote, local, fwd) = await (remoteTask, localTask, fwdTask)
        var combined: [SMSMessageItem] = []
        var seen = Set<String>()
        for item in (remote?.messages ?? []) + (local?.messages ?? []) {
            if seen.insert(item.id).inserted {
                combined.append(item)
            }
        }
        smsMessages = combined.sorted { ($0.time ?? "") > ($1.time ?? "") }
        if let st = remote?.smsStorage {
            smsStorage = st
        }
        if let fwd {
            smsForwardConfig = fwd
        }
    }

    func sendSMS(number: String, text: String) async -> Bool {
        do {
            _ = try await client.sendSMS(number: number, text: text)
            showToast("短信已发送")
            await refreshSMS()
            return true
        } catch {
            showToast("发送失败：\(error.localizedDescription)")
            return false
        }
    }

    func deleteSMS(_ item: SMSMessageItem) async {
        let indexes = item.allDeleteIndexes
        guard !indexes.isEmpty else {
            showToast("本地存档短信无需从 SIM 删除")
            return
        }
        do {
            _ = try await client.deleteSMS(indexes: indexes)
            smsMessages.removeAll { $0.id == item.id }
            showToast("短信已删除")
        } catch {
            showToast("删除失败：\(error.localizedDescription)")
        }
    }

    func markSMSRead(_ item: SMSMessageItem) async {
        guard let key = item.readKey, !key.isEmpty, item.isRead == false else { return }
        try? await client.markSMSRead(key: key)
    }

    func saveSMSForward(_ config: SMSForwardConfig) async -> Bool {
        do {
            _ = try await client.setSMSForward(config)
            smsForwardConfig = config
            showToast("短信转发配置已保存")
            return true
        } catch {
            showToast("保存失败：\(error.localizedDescription)")
            return false
        }
    }

    // MARK: - Network & Modem Control Actions

    func applyRAT(_ rat: String) async {
        do {
            let resp = try await client.setRAT(rat)
            ratState = resp
            showToast("网络制式已切换：\(resp.label ?? rat)")
            await refreshFastTelemetry()
        } catch {
            showToast("切换制式失败：\(error.localizedDescription)")
        }
    }

    func applyCFUN(_ mode: String) async {
        do {
            let resp = try await client.setCFUN(mode)
            cfunState = resp
            showToast("射频模式已更新：\(resp.label ?? mode)")
            await refreshFastTelemetry()
        } catch {
            showToast("射频设置失败：\(error.localizedDescription)")
        }
    }

    func toggleAirplaneReset() async {
        showToast("正在重置射频搜网...")
        do {
            _ = try await client.setCFUN("4")
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            let resp = try await client.setCFUN("1")
            cfunState = resp
            showToast("射频已恢复正常")
            await refreshFastTelemetry()
        } catch {
            showToast("重置射频失败：\(error.localizedDescription)")
        }
    }

    func applyBandLock(umts: [String], lte: [String], nr: [String]) async {
        do {
            _ = try await client.setBandMode(
                umts: umts.isEmpty ? nil : umts.joined(separator: "/"),
                lte: lte.isEmpty ? nil : lte.joined(separator: "/"),
                nr: nr.isEmpty ? nil : nr.joined(separator: "/")
            )
            showToast("锁频已提交，模组正在重新驻网")
            await refreshNetworkDetails()
        } catch {
            showToast("锁频失败：\(error.localizedDescription)")
        }
    }

    func lockCell(isNR: Bool, arfcn: Int, pci: Int) async {
        do {
            _ = try await client.lockSingleCell(isNR: isNR, arfcn: arfcn, pci: pci)
            showToast("已锁定 \(isNR ? "5G" : "4G") PCI \(pci) / 频点 \(arfcn)")
            await refreshNetworkDetails()
        } catch {
            showToast("锁小区失败：\(error.localizedDescription)")
        }
    }

    func unlockAllCells() async {
        do {
            try await client.unlockAllCells()
            showToast("已取消小区锁定")
            await refreshNetworkDetails()
        } catch {
            showToast("解锁小区失败：\(error.localizedDescription)")
        }
    }

    func applyCASwitch(rat: String, enabled: Bool) async {
        do {
            _ = try await client.setCASwitch(rat: rat, enabled: enabled)
            showToast("\(rat.uppercased()) 载波聚合已\(enabled ? "开启" : "关闭")")
            caConfig = try? await client.getCAConfig()
        } catch {
            showToast("CA 设置失败：\(error.localizedDescription)")
        }
    }

    func applyCACount(direction: String, count: Int) async {
        do {
            _ = try await client.setCACount(direction: direction, count: count)
            showToast("\(direction.uppercased()) 载波数已设为 \(count)CC")
            caConfig = try? await client.getCAConfig()
        } catch {
            showToast("载波数设置失败：\(error.localizedDescription)")
        }
    }

    func applyAPN(apn: String, iptype: String, autoConf: Bool) async {
        do {
            _ = try await client.setDialAPN(apn: apn, iptype: iptype, autoConf: autoConf)
            showToast("APN 已保存并重新拨号")
            dialAPN = try? await client.getDialAPN()
        } catch {
            showToast("APN 保存失败：\(error.localizedDescription)")
        }
    }

    func runATCommand(_ cmd: String) async -> String {
        do {
            let resp = try await client.execAT(cmd)
            return resp.output ?? resp.result ?? "OK"
        } catch {
            return "ERROR: \(error.localizedDescription)"
        }
    }

    func runProxyAction(service: String, action: String) async {
        do {
            _ = try await client.proxyServiceAction(service: service, action: action)
            showToast("\(service == "openclash" ? "OpenClash" : "PassWall") 已发送 \(action) 指令")
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            proxyStatus = await client.getProxyStatus()
        } catch {
            showToast("服务操作失败：\(error.localizedDescription)")
        }
    }

    func rebootRouter() async {
        do {
            try await client.rebootRouter()
            showToast("路由器正在重启，请稍候约 45 秒")
        } catch {
            showToast("重启失败：\(error.localizedDescription)")
        }
    }

    // MARK: - Computed Telemetry Summaries (5G-A, Score, Today & Monthly Traffic)

    var effectiveTotalBandwidthMHz: Int {
        if let caBw = caInfo?.totalAggregatedDLMHz, caBw > 0 {
            return caBw
        }
        if let bwStr = bandInfo?.nrDlBandwidth ?? bandInfo?.lteDlBandwidth {
            let digits = bwStr.components(separatedBy: CharacterSet.decimalDigits.inverted).joined()
            if let v = Int(digits), v > 0 { return v }
        }
        return 100
    }

    var displayRATBadge: String {
        if let ca = caInfo, ca.is5GA {
            return "5G-A"
        }
        return cellInfo?.servingRat ?? ratState?.label ?? "--"
    }

    var networkScore: NetworkScoreSummary {
        let serving = cellInfo?.servingCell
        let cqi = bandInfo?.nrCqi ?? bandInfo?.lteCqi
        let carrierCount = max((caInfo?.totalNRCarrierCount ?? 0) + (caInfo?.totalLTECarrierCount ?? 0), 1)
        let mimo = caInfo?.maxDLMimo ?? 2
        return NetworkScoreSummary.compute(
            rsrp: serving?.rsrp,
            rsrq: serving?.rsrq,
            sinr: serving?.sinr,
            cqi: cqi,
            totalBandwidthMHz: effectiveTotalBandwidthMHz,
            carrierCount: carrierCount,
            mimoLayers: mimo
        )
    }

    private static let dayFormatter: DateFormatter = {
        let df = DateFormatter()
        df.dateFormat = "yyyyMMdd"
        return df
    }()

    private static let monthFormatter: DateFormatter = {
        let df = DateFormatter()
        df.dateFormat = "yyyyMM"
        return df
    }()

    var todayTrafficBytes: Double {
        guard let latest = dailyTraffic.last else { return 0 }
        let todayKey = Self.dayFormatter.string(from: Date())
        if let exact = dailyTraffic.first(where: { $0.date == todayKey }) {
            return exact.rx + exact.tx
        }
        return latest.rx + latest.tx
    }

    var monthlyTrafficBytes: Double {
        guard !dailyTraffic.isEmpty else { return 0 }
        let currentMonth = Self.monthFormatter.string(from: Date())
        let matched = dailyTraffic.filter { $0.date.hasPrefix(currentMonth) }
        let source = matched.isEmpty ? dailyTraffic : matched
        return source.reduce(0) { $0 + $1.rx + $1.tx }
    }

    // MARK: - Live Activity & Widget Sync

    var currentSnapshot: Air6WidgetSnapshot {
        let serving = cellInfo?.servingCell
        let today = dailyTraffic.last
        let socTemp = thermals.first(where: { $0.id == "soc" })?.tempC
        return Air6WidgetSnapshot(
            deviceName: currentProfile.name,
            host: currentProfile.displayHost,
            isConnected: isConnected,
            carrier: deviceInfo?.displayCarrier ?? wanPing?.operatorName ?? "SoftBank Air6",
            rat: cellInfo?.servingRat ?? ratState?.label ?? "--",
            bandSummary: bandInfo?.primaryBandLabel ?? "--",
            bandwidth: bandInfo?.primaryBandwidthLabel ?? "--",
            rsrp: serving?.rsrp,
            rsrq: serving?.rsrq,
            sinr: serving?.sinr,
            pci: serving?.pci,
            downloadSpeedBps: currentDownloadBps,
            uploadSpeedBps: currentUploadBps,
            todayRxBytes: today?.rx ?? 0,
            todayTxBytes: today?.tx ?? 0,
            onlineClients: onlineClients,
            socTempC: socTemp,
            updatedAt: Date()
        )
    }

    func syncWidgetAndLiveActivity() {
        let snap = currentSnapshot
        Air6SharedStore.saveSnapshot(snap)
        if pollTickCount % 10 == 0 {
            WidgetCenter.shared.reloadAllTimelines()
        }
        if let activity = liveActivity {
            let state = Air6TrafficAttributes.ContentState(
                carrier: snap.carrier,
                rat: snap.rat,
                bandSummary: snap.bandSummary,
                rsrp: snap.rsrp,
                sinr: snap.sinr,
                downloadSpeedBps: snap.downloadSpeedBps,
                uploadSpeedBps: snap.uploadSpeedBps,
                onlineClients: snap.onlineClients,
                updatedAt: Date()
            )
            Task {
                await activity.update(ActivityContent(state: state, staleDate: Date().addingTimeInterval(60)))
            }
        }
    }

    func forceReloadWidgets() {
        Air6SharedStore.saveSnapshot(currentSnapshot)
        WidgetCenter.shared.reloadAllTimelines()
        showToast("已刷新桌面小组件")
    }

    func toggleLiveActivity() {
        if let activity = liveActivity {
            Task {
                await activity.end(nil, dismissalPolicy: .immediate)
                self.liveActivity = nil
                self.isLiveActivityRunning = false
                self.showToast("已关闭灵动岛实时监控")
            }
            return
        }

        guard ActivityAuthorizationInfo().areActivitiesEnabled else {
            showToast("请在系统设置中开启实时活动权限")
            return
        }

        let snap = currentSnapshot
        let attributes = Air6TrafficAttributes(deviceName: snap.deviceName, host: snap.host)
        let state = Air6TrafficAttributes.ContentState(
            carrier: snap.carrier,
            rat: snap.rat,
            bandSummary: snap.bandSummary,
            rsrp: snap.rsrp,
            sinr: snap.sinr,
            downloadSpeedBps: snap.downloadSpeedBps,
            uploadSpeedBps: snap.uploadSpeedBps,
            onlineClients: snap.onlineClients,
            updatedAt: Date()
        )
        do {
            liveActivity = try Activity.request(
                attributes: attributes,
                content: ActivityContent(state: state, staleDate: Date().addingTimeInterval(60)),
                pushType: nil
            )
            isLiveActivityRunning = true
            showToast("灵动岛实时监控已开启")
        } catch {
            showToast("无法开启灵动岛：\(error.localizedDescription)")
        }
    }

    func showToast(_ message: String) {
        toastDismissTask?.cancel()
        toastMessage = message
        toastDismissTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_800_000_000)
            guard !Task.isCancelled else { return }
            self?.toastMessage = nil
        }
    }
}
