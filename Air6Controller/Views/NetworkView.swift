import SwiftUI

struct NetworkView: View {
    @EnvironmentObject private var vm: Air6ViewModel

    @State private var selectedNRBands: Set<String> = []
    @State private var selectedLTEBands: Set<String> = []
    @State private var selectedUMTSBands: Set<String> = []
    @State private var hasSyncedBands: Bool = false

    @State private var lockIsNR: Bool = true
    @State private var lockARFCN: String = ""
    @State private var lockPCI: String = ""

    @State private var apnInput: String = ""
    @State private var apnIPType: String = "IPV4V6"
    @State private var apnAutoConf: Bool = false
    @State private var showAPNSheet: Bool = false

    @State private var isSubmitting: Bool = false
    @State private var pendingAction: PendingConfirmAction?
    @State private var pendingAPNSave: Bool = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    signalScaleGrid
                    servingCellDetailCard
                    caPanoramaCard
                    neighborCellsCard
                    ratAndRFCard
                    bandLockCard
                    cellLockCard
                    apnSummaryCard
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("网络与基带")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Task {
                            await vm.refreshNetworkDetails()
                            syncBandSelections(force: true)
                        }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                }
            }
            .refreshable {
                await vm.refreshNetworkDetails()
                syncBandSelections(force: true)
            }
            .task {
                await vm.refreshNetworkDetails()
                syncBandSelections(force: false)
            }
            .onChange(of: vm.bandMode) { _, _ in
                syncBandSelections(force: false)
            }
            .sheet(isPresented: $showAPNSheet) {
                apnEditorSheet
            }
            .confirmPendingAction($pendingAction)
        }
    }

    // MARK: - 2x2 Signal Scale Cards (RSRP / RSRQ / SINR / CQI)

    private var signalScaleGrid: some View {
        let cell = vm.cellInfo?.servingCell
        let rsrp = cell?.rsrp
        let rsrq = cell?.rsrq
        let sinr = cell?.sinr
        let cqi = vm.bandInfo?.nrCqi ?? vm.bandInfo?.lteCqi

        func norm(_ v: Int?, min lo: Double, max hi: Double) -> Double {
            guard let v else { return 0.1 }
            return min(max((Double(v) - lo) / (hi - lo), 0.04), 1.0)
        }

        return LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
            SignalScaleCard(
                title: "RSRP",
                valueText: rsrp.map { "\($0)" } ?? "--",
                unit: "dBm",
                quality: SignalQuality.fromRSRP(rsrp),
                progress: norm(rsrp, min: -120, max: -75),
                minLabel: "弱 -120",
                maxLabel: "-75 强"
            )
            SignalScaleCard(
                title: "RSRQ",
                valueText: rsrq.map { "\($0)" } ?? "--",
                unit: "dB",
                quality: SignalQuality.fromRSRQ(rsrq),
                progress: norm(rsrq, min: -20, max: -3),
                minLabel: "弱 -20",
                maxLabel: "-3 优"
            )
            SignalScaleCard(
                title: "SINR",
                valueText: sinr.map { "\($0)" } ?? "--",
                unit: "dB",
                quality: SignalQuality.fromSINR(sinr),
                progress: norm(sinr, min: -5, max: 30),
                minLabel: "弱 -5",
                maxLabel: "30 优"
            )
            SignalScaleCard(
                title: "CQI",
                valueText: cqi.map { "\($0)" } ?? "--",
                unit: "/15",
                quality: SignalQuality.fromCQI(cqi),
                progress: norm(cqi, min: 0, max: 15),
                minLabel: "0 低",
                maxLabel: "15 满"
            )
        }
    }

    // MARK: - Current Serving Cell Detail Card

    private var servingCellDetailCard: some View {
        let cell = vm.cellInfo?.servingCell
        return Air6Card(title: "当前服务小区", systemImage: "antenna.radiowaves.left.and.right") {
            StatusBadge(text: vm.displayRATBadge, color: vm.displayRATBadge == "5G-A" ? .purple : .blue)
        } content: {
            VStack(spacing: 10) {
                HStack(spacing: 8) {
                    Text(vm.bandInfo?.primaryBandLabel ?? "--")
                        .font(.title3.weight(.bold))
                    Text("· \(vm.effectiveTotalBandwidthMHz) MHz")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Spacer()
                    StatusBadge(text: "已驻留", color: .green)
                }

                LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                    MetricTile(label: "PCI", value: cell?.pci.map { "\($0)" } ?? "--")
                    MetricTile(label: "ARFCN", value: (cell?.effectiveArfcn ?? 0) > 0 ? "\(cell?.effectiveArfcn ?? 0)" : "--")
                    MetricTile(label: "CELL ID", value: (cell?.cid ?? 0) > 0 ? String(cell?.cid ?? 0, radix: 16).uppercased() : "--")
                    MetricTile(label: "TAC", value: (cell?.tac ?? 0) > 0 && cell?.tac != 268435455 ? String(cell?.tac ?? 0, radix: 16).uppercased() : "--")
                }

                if let cell, let pci = cell.pci, cell.effectiveArfcn > 0 {
                    Button {
                        let ratText = cell.isNR ? "5G NR" : "4G LTE"
                        pendingAction = PendingConfirmAction(
                            title: "确认锁定当前主小区？",
                            message: "将锁定 \(ratText) · PCI \(pci) · 频点 \(cell.effectiveArfcn)。提交后模组会重新搜网并短暂断网。",
                            confirmLabel: "确认锁定",
                            isDestructive: true
                        ) {
                            await vm.lockCell(isNR: cell.isNR, arfcn: cell.effectiveArfcn, pci: pci)
                        }
                    } label: {
                        Label("锁定当前主小区", systemImage: "lock.fill")
                            .font(.caption.weight(.semibold))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }
        }
    }

    // MARK: - RAT & RF Mode

    private var ratAndRFCard: some View {
        Air6Card(title: "网络制式与射频", systemImage: "antenna.radiowaves.left.and.right") {
            StatusBadge(text: vm.cfunState?.mode == "1" ? "射频正常" : (vm.cfunState?.label ?? "--"), color: vm.cfunState?.mode == "1" ? .green : .orange)
        } content: {
            VStack(spacing: 10) {
                let options: [(code: String, label: String)] = [
                    ("15", "5G Only"),
                    ("19", "4G+5G"),
                    ("3", "4G Only"),
                    ("21", "AUTO")
                ]
                HStack(spacing: 8) {
                    ForEach(options, id: \.code) { opt in
                        let active = vm.ratState?.rat == opt.code
                        Button {
                            pendingAction = PendingConfirmAction(
                                title: "确认切换网络制式？",
                                message: "将切换为「\(opt.label)」，切换时模组可能短暂重新注网。",
                                confirmLabel: "确认切换"
                            ) {
                                await vm.applyRAT(opt.code)
                            }
                        } label: {
                            Text(opt.label)
                                .font(.caption.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 9)
                                .background(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .fill(active ? Color.accentColor : Color(uiColor: .tertiarySystemGroupedBackground))
                                )
                                .foregroundStyle(active ? .white : .primary)
                        }
                        .buttonStyle(.plain)
                    }
                }

                HStack(spacing: 8) {
                    Button {
                        pendingAction = PendingConfirmAction(
                            title: "确认飞行重置搜网？",
                            message: "将执行 CFUN 4 → 1 重置射频，蜂窝网络会短暂断开约 5–10 秒。",
                            confirmLabel: "确认重置",
                            isDestructive: true
                        ) {
                            await vm.toggleAirplaneReset()
                        }
                    } label: {
                        Label("飞行重置搜网", systemImage: "airplane")
                            .font(.caption.weight(.medium))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Button {
                        let isTurningOff = vm.cfunState?.mode == "1"
                        let nextMode = isTurningOff ? "4" : "1"
                        pendingAction = PendingConfirmAction(
                            title: isTurningOff ? "确认关闭射频 (CFUN=4)？" : "确认开启射频 (CFUN=1)？",
                            message: isTurningOff ? "关闭射频后 5G/4G 上网和短信将完全断开，需手动重新开启。" : "将恢复全功能射频并重新搜索蜂窝网络。",
                            confirmLabel: isTurningOff ? "关闭射频" : "开启射频",
                            isDestructive: isTurningOff
                        ) {
                            await vm.applyCFUN(nextMode)
                        }
                    } label: {
                        Label(vm.cfunState?.mode == "1" ? "关闭射频 (CFUN=4)" : "开启射频 (CFUN=1)", systemImage: "dot.radiowaves.right")
                            .font(.caption.weight(.medium))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }
        }
    }

    // MARK: - Carrier Aggregation Panorama & Controls

    private var caPanoramaCard: some View {
        Air6Card(title: "载波聚合 (CA) 与 MIMO", systemImage: "square.stack.3d.up.fill") {
            let totalNR = (vm.caInfo?.nrPccNum ?? 0) + (vm.caInfo?.nrSccNum ?? 0)
            let totalLTE = (vm.caInfo?.ltePccNum ?? 0) + (vm.caInfo?.lteSccNum ?? 0)
            StatusBadge(text: "NR \(totalNR)CC · LTE \(totalLTE)CC", color: .blue)
        } content: {
            VStack(alignment: .leading, spacing: 10) {
                let nrCarriers = (vm.caInfo?.nrPccInfo ?? []) + (vm.caInfo?.nrSccInfo ?? [])
                let lteCarriers = (vm.caInfo?.ltePccInfo ?? []) + (vm.caInfo?.lteSccInfo ?? [])

                if nrCarriers.isEmpty && lteCarriers.isEmpty {
                    Text("暂无活跃载波信息")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(nrCarriers) { c in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                StatusBadge(text: c.type ?? "NR", color: .blue)
                                Text("n\(c.band ?? 0)")
                                    .font(.headline)
                                Text("· \(Air6Format.nrBandwidthText(c.dlBandwidth))")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Text("PCI \(c.pci ?? 0)")
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                            HStack(spacing: 12) {
                                Text("ARFCN \(c.arfcn ?? 0)")
                                Text("MIMO \(c.dlMimo ?? 0)x\(c.ulMimo ?? 0)")
                                Text("调制 \(Air6Format.modulationText(c.dlModulation))/\(Air6Format.modulationText(c.ulModulation))")
                            }
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
                            HStack(spacing: 12) {
                                Text("MCS DL \(c.dlMcs ?? 0) / UL \(c.ulMcs ?? 0)")
                                Text("RB \(c.dlRb ?? 0)/\(c.ulRb ?? 0)")
                                if let pwr = c.puschTxPwr {
                                    Text("TX \(pwr) dBm")
                                }
                            }
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
                        }
                        .padding(12)
                        .background(Color(uiColor: .tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }

                    ForEach(lteCarriers) { c in
                        HStack {
                            StatusBadge(text: c.type ?? "LTE", color: .teal)
                            Text("B\(c.band ?? 0)")
                                .font(.subheadline.weight(.semibold))
                            Text("PCI \(c.pci ?? 0) · EARFCN \(c.earfcn ?? 0)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Spacer()
                        }
                        .padding(10)
                        .background(Color(uiColor: .tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                }

                if let cfg = vm.caConfig {
                    Divider()
                    HStack(spacing: 14) {
                        Toggle("NR CA", isOn: Binding(
                            get: { cfg.nr?.enabled ?? true },
                            set: { val in
                                pendingAction = PendingConfirmAction(
                                    title: val ? "确认开启 5G NR 载波聚合？" : "确认关闭 5G NR 载波聚合？",
                                    message: "更改载波聚合开关后模组可能重新协商网络。",
                                    confirmLabel: "确认修改",
                                    isDestructive: !val
                                ) {
                                    await vm.applyCASwitch(rat: "nr", enabled: val)
                                }
                            }
                        ))
                        .toggleStyle(.switch)
                        .font(.caption.weight(.medium))

                        Toggle("LTE CA", isOn: Binding(
                            get: { cfg.lte?.enabled ?? true },
                            set: { val in
                                pendingAction = PendingConfirmAction(
                                    title: val ? "确认开启 4G LTE 载波聚合？" : "确认关闭 4G LTE 载波聚合？",
                                    message: "更改载波聚合开关后模组可能重新协商网络。",
                                    confirmLabel: "确认修改",
                                    isDestructive: !val
                                ) {
                                    await vm.applyCASwitch(rat: "lte", enabled: val)
                                }
                            }
                        ))
                        .toggleStyle(.switch)
                        .font(.caption.weight(.medium))
                    }

                    if let dl = cfg.counts?.dl, let ul = cfg.counts?.ul {
                        HStack {
                            Menu {
                                ForEach((dl.minimum ?? 1)...(dl.maximum ?? 4), id: \.self) { count in
                                    Button("\(count)CC") {
                                        pendingAction = PendingConfirmAction(
                                            title: "确认修改下行载波数？",
                                            message: "将把下行 CA 载波数设为 \(count)CC。",
                                            confirmLabel: "确认修改"
                                        ) {
                                            await vm.applyCACount(direction: "dl", count: count)
                                        }
                                    }
                                }
                            } label: {
                                Label("下行载波数: \(dl.count ?? 4)CC", systemImage: "arrow.down.circle")
                                    .font(.caption)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)

                            Spacer()

                            Menu {
                                ForEach((ul.minimum ?? 1)...(ul.maximum ?? 2), id: \.self) { count in
                                    Button("\(count)CC") {
                                        pendingAction = PendingConfirmAction(
                                            title: "确认修改上行载波数？",
                                            message: "将把上行 CA 载波数设为 \(count)CC。",
                                            confirmLabel: "确认修改"
                                        ) {
                                            await vm.applyCACount(direction: "ul", count: count)
                                        }
                                    }
                                }
                            } label: {
                                Label("上行载波数: \(ul.count ?? 2)CC", systemImage: "arrow.up.circle")
                                    .font(.caption)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                    }
                }
            }
        }
    }

    // MARK: - Neighbor Cells Scan + One-Tap Lock

    private var neighborCellsCard: some View {
        Air6Card(title: "服务与邻区基站", systemImage: "dot.radiowaves.left.and.right") {
            Text("\(vm.cellInfo?.allCells.count ?? 0) 个小区")
                .font(.caption)
                .foregroundStyle(.secondary)
        } content: {
            let cells = vm.cellInfo?.allCells ?? []
            if cells.isEmpty {
                Text("暂无基站扫描信息")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                VStack(spacing: 8) {
                    ForEach(Array(cells.enumerated()), id: \.element.id) { idx, cell in
                        let q = SignalQuality.fromRSRP(cell.rsrp)
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    StatusBadge(text: idx == 0 ? "主服务" : "邻区 \(idx)", color: idx == 0 ? .green : .secondary)
                                    Text("PCI \(cell.pci ?? 0)")
                                        .font(.subheadline.weight(.semibold).monospacedDigit())
                                    Text("频点 \(cell.effectiveArfcn)")
                                        .font(.caption.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                }
                                HStack(spacing: 10) {
                                    Text("RSRP \(cell.rsrp ?? 0)")
                                        .foregroundStyle(q.color)
                                    Text("SINR \(cell.sinr ?? 0)")
                                    Text("RSRQ \(cell.rsrq ?? 0)")
                                    if let cid = cell.cid, cid > 0, cid != 268435455 {
                                        Text("CID \(cid)")
                                    }
                                }
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("锁此区") {
                                guard let pci = cell.pci, cell.effectiveArfcn > 0 else { return }
                                let ratText = cell.isNR ? "5G NR" : "4G LTE"
                                pendingAction = PendingConfirmAction(
                                    title: "确认锁定该小区？",
                                    message: "将锁定 \(ratText) · PCI \(pci) · 频点 \(cell.effectiveArfcn)。提交后模组会重新搜网并短暂断网。",
                                    confirmLabel: "确认锁定",
                                    isDestructive: true
                                ) {
                                    await vm.lockCell(isNR: cell.isNR, arfcn: cell.effectiveArfcn, pci: pci)
                                }
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.mini)
                        }
                        .padding(10)
                        .background(Color(uiColor: .tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                }
            }
        }
    }

    // MARK: - Band Lock Card

    private var bandLockCard: some View {
        let nrSupported = BandModeResponse.parseBands(vm.bandMode?.supportNrBand)
        let lteSupported = BandModeResponse.parseBands(vm.bandMode?.supportLteBand)
        let umtsSupported = BandModeResponse.parseBands(vm.bandMode?.supportUmtsBand)

        return Air6Card(title: "频段锁定 (Band Lock)", systemImage: "slider.horizontal.3") {
            Button("全选恢复") {
                selectedNRBands = Set(nrSupported)
                selectedLTEBands = Set(lteSupported)
                selectedUMTSBands = Set(umtsSupported)
            }
            .font(.caption)
        } content: {
            VStack(alignment: .leading, spacing: 12) {
                if nrSupported.isEmpty && lteSupported.isEmpty {
                    Text("正在读取支持的频段列表...")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    if !nrSupported.isEmpty {
                        bandChipSection(title: "5G NR 频段", prefix: "n", bands: nrSupported, selection: $selectedNRBands, tint: .blue)
                    }
                    if !lteSupported.isEmpty {
                        bandChipSection(title: "4G LTE 频段", prefix: "B", bands: lteSupported, selection: $selectedLTEBands, tint: .teal)
                    }
                    if !umtsSupported.isEmpty {
                        bandChipSection(title: "3G UMTS 频段", prefix: "W", bands: umtsSupported, selection: $selectedUMTSBands, tint: .orange)
                    }

                    Button {
                        let umts = umtsSupported.filter { selectedUMTSBands.contains($0) }
                        let lte = lteSupported.filter { selectedLTEBands.contains($0) }
                        let nr = nrSupported.filter { selectedNRBands.contains($0) }
                        let summary = "5G NR: \(nr.isEmpty ? "无" : nr.map { "n\($0)" }.joined(separator: ","))\n4G LTE: \(lte.isEmpty ? "无" : lte.map { "B\($0)" }.joined(separator: ","))"
                        pendingAction = PendingConfirmAction(
                            title: "确认应用频段锁定？",
                            message: "\(summary)\n\n提交后模组将重新驻网，网络可能短暂中断。",
                            confirmLabel: "应用锁频",
                            isDestructive: true
                        ) {
                            isSubmitting = true
                            await vm.applyBandLock(umts: umts, lte: lte, nr: nr)
                            isSubmitting = false
                        }
                    } label: {
                        HStack {
                            if isSubmitting { ProgressView().tint(.white) }
                            Text("应用频段锁定")
                                .fontWeight(.semibold)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(isSubmitting || (selectedNRBands.isEmpty && selectedLTEBands.isEmpty))
                }
            }
        }
    }

    private func bandChipSection(title: String, prefix: String, bands: [String], selection: Binding<Set<String>>, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Text("已选 \(selection.wrappedValue.count)/\(bands.count)")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 54), spacing: 6)], spacing: 6) {
                ForEach(bands, id: \.self) { band in
                    let isSelected = selection.wrappedValue.contains(band)
                    Button {
                        if isSelected {
                            selection.wrappedValue.remove(band)
                        } else {
                            selection.wrappedValue.insert(band)
                        }
                    } label: {
                        Text("\(prefix)\(band)")
                            .font(.caption.weight(.semibold).monospacedDigit())
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 7)
                            .background(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(isSelected ? tint : Color(uiColor: .tertiarySystemGroupedBackground))
                            )
                            .foregroundStyle(isSelected ? .white : .primary)
                    }
                }
            }
        }
    }

    // MARK: - Cell Lock Manual Card

    private var cellLockCard: some View {
        let singleInfo = vm.cellLock?.cellLockInfo
        let isSingleLocked = (singleInfo?.lockMode ?? 0) != 0 && (singleInfo?.arfcn ?? 0) > 0
        let nrCount = vm.cellLockList?.nrCellCount ?? 0
        let lteCount = vm.cellLockList?.lteCellCount ?? 0
        let anyLocked = isSingleLocked || nrCount > 0 || lteCount > 0

        return Air6Card(title: "小区锁定 (PCI / ARFCN)", systemImage: "lock.fill") {
            StatusBadge(text: anyLocked ? "已锁定" : "未锁定", color: anyLocked ? .orange : .green)
        } content: {
            VStack(alignment: .leading, spacing: 10) {
                if isSingleLocked, let info = singleInfo {
                    Text("当前单小区锁定：ARFCN \(info.arfcn ?? 0) · PCI \(info.pci ?? 0)")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
                if nrCount > 0 || lteCount > 0 {
                    Text("当前多小区列表：5G \(nrCount) 个 · 4G \(lteCount) 个")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }

                Picker("制式", selection: $lockIsNR) {
                    Text("5G NR").tag(true)
                    Text("4G LTE").tag(false)
                }
                .pickerStyle(.segmented)

                HStack(spacing: 8) {
                    TextField(lockIsNR ? "NR ARFCN (如 627264)" : "LTE EARFCN", text: $lockARFCN)
                        .keyboardType(.numberPad)
                        .textFieldStyle(.roundedBorder)
                    TextField("PCI (如 225)", text: $lockPCI)
                        .keyboardType(.numberPad)
                        .textFieldStyle(.roundedBorder)
                }

                HStack(spacing: 10) {
                    Button {
                        guard let arfcn = Int(lockARFCN), let pci = Int(lockPCI) else {
                            vm.showToast("请输入有效的整数频点与 PCI")
                            return
                        }
                        let isNR = lockIsNR
                        pendingAction = PendingConfirmAction(
                            title: "确认手动锁定小区？",
                            message: "将锁定 \(isNR ? "5G NR" : "4G LTE") · 频点 \(arfcn) · PCI \(pci)，模组会重新搜网。",
                            confirmLabel: "确认锁定",
                            isDestructive: true
                        ) {
                            await vm.lockCell(isNR: isNR, arfcn: arfcn, pci: pci)
                        }
                    } label: {
                        Text("锁定小区")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)

                    Button(role: .destructive) {
                        pendingAction = PendingConfirmAction(
                            title: "确认解除全部小区锁定？",
                            message: "将清空单小区和多小区锁定列表，模组会重新自动搜网。",
                            confirmLabel: "确认解除",
                            isDestructive: true
                        ) {
                            await vm.unlockAllCells()
                        }
                    } label: {
                        Text("解除全部锁定")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                }
            }
        }
    }

    // MARK: - APN Summary & Sheet

    private var apnSummaryCard: some View {
        Air6Card(title: "拨号 APN 配置", systemImage: "network.badge.shield.half.filled") {
            Button("编辑") {
                apnInput = vm.dialAPN?.activeApn ?? vm.dialAPN?.apn ?? ""
                apnIPType = (vm.dialAPN?.iptype?.isEmpty == false) ? (vm.dialAPN?.iptype ?? "IPV4V6") : "IPV4V6"
                apnAutoConf = vm.dialAPN?.autoConf == "1"
                showAPNSheet = true
            }
            .font(.caption)
        } content: {
            VStack(spacing: 8) {
                InfoKVRow(key: "当前生效 APN", value: vm.dialAPN?.activeApn ?? vm.dialAPN?.apn ?? "--")
                InfoKVRow(key: "拨号接口", value: vm.dialAPN?.ifname ?? "--")
                InfoKVRow(key: "拨号状态", value: (vm.dialAPN?.up ?? false) ? "已拨号在线" : "未连接")
            }
        }
    }

    private var apnEditorSheet: some View {
        NavigationStack {
            Form {
                Section("APN 设置") {
                    TextField("APN 名称（如 3gnet / cmnet / ctnet）", text: $apnInput)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Picker("IP 协议类型", selection: $apnIPType) {
                        Text("IPv4 + IPv6").tag("IPV4V6")
                        Text("仅 IPv4").tag("IPV4")
                        Text("仅 IPv6").tag("IPV6")
                    }
                    Toggle("自动匹配运营商配置", isOn: $apnAutoConf)
                }
            }
            .navigationTitle("修改拨号 APN")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { showAPNSheet = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存并重拨") {
                        pendingAPNSave = true
                    }
                    .disabled(apnInput.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .alert("确认修改 APN 并重新拨号？", isPresented: $pendingAPNSave) {
                Button("取消", role: .cancel) {}
                Button("确认保存", role: .destructive) {
                    Task {
                        await vm.applyAPN(apn: apnInput.trimmingCharacters(in: .whitespaces), iptype: apnIPType, autoConf: apnAutoConf)
                        showAPNSheet = false
                    }
                }
            } message: {
                Text("将把拨号 APN 改为「\(apnInput.trimmingCharacters(in: .whitespaces))」（\(apnIPType)）并重启 WAN 拨号，期间网络会短暂中断。")
            }
        }
    }

    private func syncBandSelections(force: Bool) {
        guard let bm = vm.bandMode, (force || !hasSyncedBands) else { return }
        selectedNRBands = Set(BandModeResponse.parseBands(bm.currentNrBand))
        selectedLTEBands = Set(BandModeResponse.parseBands(bm.currentLteBand))
        selectedUMTSBands = Set(BandModeResponse.parseBands(bm.currentUmtsBand))
        hasSyncedBands = true
    }
}
