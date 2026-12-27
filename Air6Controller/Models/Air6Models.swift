import Foundation

// MARK: - Generic API Status

struct CModemBasicResponse: Codable {
    let code: Int?
    let result: String?
    let message: String?
    let output: String?
}

// MARK: - Device Info (get_device_info)

struct DeviceInfoResponse: Codable {
    let code: Int?
    let result: String?
    let deviceInfo: ModemDeviceInfo?

    enum CodingKeys: String, CodingKey {
        case code, result
        case deviceInfo = "device_info"
    }
}

struct ModemDeviceInfo: Codable, Equatable {
    let manufacturer: String?
    let model: String?
    let modemModel: String?
    let firmware: String?
    let baseband: String?
    let moduleFirmware: String?
    let moduleVoltage: String?
    let moduleVoltageMv: Int?
    let imei: String?
    let iccid: String?
    let imsi: String?
    let apn: String?
    let nwApn: String?
    let operatorName: String?
    let networkOperator: String?
    let simOperatorName: String?
    let plmn: String?
    let simPlmn: String?
    let dialMode: String?
    let `protocol`: String?

    enum CodingKeys: String, CodingKey {
        case manufacturer, model, firmware, baseband, imei, iccid, imsi, apn, plmn, `protocol`
        case modemModel = "modem_model"
        case moduleFirmware = "module_firmware"
        case moduleVoltage = "module_voltage"
        case moduleVoltageMv = "module_voltage_mv"
        case nwApn = "nw_apn"
        case operatorName = "operator_name"
        case networkOperator = "network_operator"
        case simOperatorName = "sim_operator_name"
        case simPlmn = "sim_plmn"
        case dialMode = "dial_mode"
    }

    var displayCarrier: String {
        if let op = operatorName, !op.isEmpty { return op }
        if let op = networkOperator, !op.isEmpty { return op }
        if let op = simOperatorName, !op.isEmpty { return op }
        if let p = plmn ?? simPlmn, !p.isEmpty { return "PLMN \(p)" }
        return "未知运营商"
    }
}

// MARK: - Band Info (get_bandinfo / get_bandinfo_fast)

struct BandInfoResponse: Codable, Equatable {
    let code: Int?
    let result: String?
    let nrBand: Int?
    let nrDlArfcn: Int?
    let nrUlArfcn: Int?
    let nrPointAArfcn: Int?
    let nrDlBandwidth: String?
    let nrUlBandwidth: String?
    let nrSubcarrierSpacing: Int?
    let nrCqi: Int?
    let lteBand: Int?
    let lteDlEarfcn: Int?
    let lteUlEarfcn: Int?
    let lteDlBandwidth: String?
    let lteUlBandwidth: String?
    let lteCqi: Int?
    let wcdmaBand: Int?
    let netQci: String?
    let imsQci: String?
    let netAmbrDl: String?
    let netAmbrUl: String?
    let imsAmbrDl: String?
    let imsAmbrUl: String?

    enum CodingKeys: String, CodingKey {
        case code, result
        case nrBand = "nr_band"
        case nrDlArfcn = "nr_dl_arfcn"
        case nrUlArfcn = "nr_ul_arfcn"
        case nrPointAArfcn = "nr_point_a_arfcn"
        case nrDlBandwidth = "nr_dl_bandwidth"
        case nrUlBandwidth = "nr_ul_bandwidth"
        case nrSubcarrierSpacing = "nr_subcarrier_spacing"
        case nrCqi = "nr_cqi"
        case lteBand = "lte_band"
        case lteDlEarfcn = "lte_dl_earfcn"
        case lteUlEarfcn = "lte_ul_earfcn"
        case lteDlBandwidth = "lte_dl_bandwidth"
        case lteUlBandwidth = "lte_ul_bandwidth"
        case lteCqi = "lte_cqi"
        case wcdmaBand = "wcdma_band"
        case netQci = "net_qci"
        case imsQci = "ims_qci"
        case netAmbrDl = "net_ambr_dl"
        case netAmbrUl = "net_ambr_ul"
        case imsAmbrDl = "ims_ambr_dl"
        case imsAmbrUl = "ims_ambr_ul"
    }

    var primaryBandLabel: String {
        if let nr = nrBand, nr > 0 {
            if let lte = lteBand, lte > 0 {
                return "B\(lte) + n\(nr)"
            }
            return "n\(nr)"
        }
        if let lte = lteBand, lte > 0 {
            return "B\(lte)"
        }
        if let w = wcdmaBand, w > 0 {
            return "W\(w)"
        }
        return "--"
    }

    var primaryBandwidthLabel: String {
        if let bw = nrDlBandwidth, !bw.isEmpty { return bw }
        if let bw = lteDlBandwidth, !bw.isEmpty { return bw }
        return "--"
    }
}

struct SimQCIResponse: Codable, Equatable {
    struct Bearer: Codable, Equatable, Identifiable {
        let cid: String?
        let qci: String?
        let dlGbr: String?
        let ulGbr: String?
        let dlMbr: String?
        let ulMbr: String?
        let dlAmbr: String?
        let ulAmbr: String?

        var id: String { cid ?? UUID().uuidString }

        enum CodingKeys: String, CodingKey {
            case cid, qci
            case dlGbr = "dl_gbr"
            case ulGbr = "ul_gbr"
            case dlMbr = "dl_mbr"
            case ulMbr = "ul_mbr"
            case dlAmbr = "dl_ambr"
            case ulAmbr = "ul_ambr"
        }
    }

    let code: Int?
    let result: String?
    let qci: String?
    let bearers: [Bearer]?

    /// Data bearer QCI (same priority as LuCI cmodem-home.js: top-level `qci`, or highest-AMBR bearer)
    var dataQCI: String? {
        if let q = qci, !q.isEmpty { return q }
        return bearers?.first(where: { $0.qci != "5" })?.qci ?? bearers?.first?.qci
    }

    /// IMS signaling bearer QCI (typically QCI 5)
    var imsQCI: String? {
        bearers?.first(where: { $0.qci == "5" })?.qci
    }
}

extension BandInfoResponse {
    func preservingQCI(from previous: BandInfoResponse?) -> BandInfoResponse {
        guard (netQci == nil || netQci?.isEmpty == true),
              let prev = previous,
              (prev.netQci != nil || prev.imsQci != nil) else {
            return self
        }
        return BandInfoResponse(
            code: code,
            result: result,
            nrBand: nrBand,
            nrDlArfcn: nrDlArfcn,
            nrUlArfcn: nrUlArfcn,
            nrPointAArfcn: nrPointAArfcn,
            nrDlBandwidth: nrDlBandwidth,
            nrUlBandwidth: nrUlBandwidth,
            nrSubcarrierSpacing: nrSubcarrierSpacing,
            nrCqi: nrCqi,
            lteBand: lteBand,
            lteDlEarfcn: lteDlEarfcn,
            lteUlEarfcn: lteUlEarfcn,
            lteDlBandwidth: lteDlBandwidth,
            lteUlBandwidth: lteUlBandwidth,
            lteCqi: lteCqi,
            wcdmaBand: wcdmaBand,
            netQci: (netQci?.isEmpty == false) ? netQci : prev.netQci,
            imsQci: (imsQci?.isEmpty == false) ? imsQci : prev.imsQci,
            netAmbrDl: (netAmbrDl?.isEmpty == false) ? netAmbrDl : prev.netAmbrDl,
            netAmbrUl: (netAmbrUl?.isEmpty == false) ? netAmbrUl : prev.netAmbrUl,
            imsAmbrDl: (imsAmbrDl?.isEmpty == false) ? imsAmbrDl : prev.imsAmbrDl,
            imsAmbrUl: (imsAmbrUl?.isEmpty == false) ? imsAmbrUl : prev.imsAmbrUl
        )
    }
}

// MARK: - Cell Info (get_cellinfo)

struct CellInfoResponse: Codable, Equatable {
    let code: Int?
    let result: String?
    let servingRat: String?
    let cellNum: Int?
    let saInfo: [CellItem]?
    let lteInfo: [CellItem]?
    let nsaInfo: [CellItem]?

    enum CodingKeys: String, CodingKey {
        case code, result
        case servingRat = "serving_rat"
        case cellNum = "cell_num"
        case saInfo = "sa_info"
        case lteInfo = "lte_info"
        case nsaInfo = "nsa_info"
    }

    var allCells: [CellItem] {
        var list: [CellItem] = []
        if let sa = saInfo { list.append(contentsOf: sa) }
        if let nsa = nsaInfo { list.append(contentsOf: nsa) }
        if let lte = lteInfo { list.append(contentsOf: lte) }
        return list
    }

    var servingCell: CellItem? {
        saInfo?.first ?? nsaInfo?.first ?? lteInfo?.first
    }
}

struct CellItem: Codable, Equatable, Identifiable {
    let cid: Int64?
    let plmn: String?
    let tac: Int64?
    let pci: Int?
    let nrArfcn: Int?
    let earfcn: Int?
    let arfcn: Int?
    let rssi: Int?
    let rsrp: Int?
    let rsrq: Int?
    let sinr: Int?
    let ta: Int?
    let band: Int?

    enum CodingKeys: String, CodingKey {
        case cid, plmn, tac, pci, earfcn, arfcn, rssi, rsrp, rsrq, sinr, ta, band
        case nrArfcn = "nr_arfcn"
    }

    var effectiveArfcn: Int {
        nrArfcn ?? earfcn ?? arfcn ?? 0
    }

    var isNR: Bool {
        nrArfcn != nil
    }

    var id: String {
        "\(isNR ? "nr" : "lte")-\(effectiveArfcn)-\(pci ?? 0)-\(cid ?? 0)"
    }
}

// MARK: - Carrier Aggregation Info (get_cainfo & get_ca_config)

struct CAInfoResponse: Codable, Equatable {
    let code: Int?
    let result: String?
    let ltePccNum: Int?
    let lteSccNum: Int?
    let nrPccNum: Int?
    let nrSccNum: Int?
    let nrPccInfo: [NRCarrierInfo]?
    let nrSccInfo: [NRCarrierInfo]?
    let ltePccInfo: [LTECarrierInfo]?
    let lteSccInfo: [LTECarrierInfo]?

    enum CodingKeys: String, CodingKey {
        case code, result
        case ltePccNum = "lte_pcc_num"
        case lteSccNum = "lte_scc_num"
        case nrPccNum = "nr_pcc_num"
        case nrSccNum = "nr_scc_num"
        case nrPccInfo = "nr_pcc_info"
        case nrSccInfo = "nr_scc_info"
        case ltePccInfo = "lte_pcc_info"
        case lteSccInfo = "lte_scc_info"
    }

    var allNRCarriers: [NRCarrierInfo] {
        (nrPccInfo ?? []) + (nrSccInfo ?? [])
    }

    var allLTECarriers: [LTECarrierInfo] {
        (ltePccInfo ?? []) + (lteSccInfo ?? [])
    }

    var totalNRCarrierCount: Int {
        max((nrPccNum ?? 0) + (nrSccNum ?? 0), allNRCarriers.count)
    }

    var totalLTECarrierCount: Int {
        max((ltePccNum ?? 0) + (lteSccNum ?? 0), allLTECarriers.count)
    }

    var totalAggregatedDLMHz: Int {
        let nrMHz = allNRCarriers.reduce(0) { $0 + Self.nrBwCodeToMHz($1.dlBandwidth) }
        let lteMHz = allLTECarriers.reduce(0) { $0 + Self.lteBwCodeToMHz($1.dlBandwidth) }
        return nrMHz + lteMHz
    }

    var maxDLMimo: Int {
        allNRCarriers.compactMap(\.dlMimo).max() ?? allLTECarriers.compactMap(\.dlMimo).max() ?? 2
    }

    var is5GA: Bool {
        totalNRCarrierCount >= 2 || totalAggregatedDLMHz > 100
    }

    var aggregatedBandListLabel: String {
        var parts: [String] = []
        for c in allNRCarriers {
            if let b = c.band, b > 0 { parts.append("n\(b)") }
        }
        for c in allLTECarriers {
            if let b = c.band, b > 0 { parts.append("B\(b)") }
        }
        return parts.joined(separator: ", ")
    }

    static func nrBwCodeToMHz(_ code: Int?) -> Int {
        guard let code else { return 0 }
        switch code {
        case 0: return 5
        case 1: return 10
        case 2: return 15
        case 3: return 20
        case 4: return 25
        case 5: return 30
        case 6: return 40
        case 7: return 50
        case 8: return 60
        case 9: return 70
        case 10: return 80
        case 11: return 100
        case 12: return 200
        case 13: return 400
        default: return code > 20 ? code : 0
        }
    }

    static func lteBwCodeToMHz(_ code: Int?) -> Int {
        guard let code else { return 0 }
        switch code {
        case 0: return 1
        case 1: return 3
        case 2: return 5
        case 3: return 10
        case 4: return 15
        case 5: return 20
        default: return code
        }
    }
}

struct NRCarrierInfo: Codable, Equatable, Identifiable {
    let type: String?
    let band: Int?
    let pci: Int?
    let arfcn: Int?
    let dlBandwidth: Int?
    let ulBandwidth: Int?
    let dlMimo: Int?
    let ulMimo: Int?
    let dlModulation: Int?
    let ulModulation: Int?
    let dlRb: Int?
    let ulRb: Int?
    let dlMcs: Int?
    let ulMcs: Int?
    let puschTxPwr: Int?
    let pucchTxPwr: Int?
    let dlTput: Int?
    let ulTput: Int?

    var id: String { "\(type ?? "NR")-\(band ?? 0)-\(pci ?? 0)-\(arfcn ?? 0)" }

    enum CodingKeys: String, CodingKey {
        case type = "nr_pcc_type"
        case band = "nr_pcc_band"
        case pci = "nr_pcc_pci"
        case arfcn = "nr_pcc_arfcn"
        case dlBandwidth = "nr_pcc_dl_bandwidth"
        case ulBandwidth = "nr_pcc_ul_bandwidth"
        case dlMimo = "nr_pcc_dl_mimo"
        case ulMimo = "nr_pcc_ul_mimo"
        case dlModulation = "nr_pcc_dl_modulation"
        case ulModulation = "nr_pcc_ul_modulation"
        case dlRb = "nr_pcc_dl_rb"
        case ulRb = "nr_pcc_ul_rb"
        case dlMcs = "nr_pcc_dl_mcs"
        case ulMcs = "nr_pcc_ul_mcs"
        case puschTxPwr = "nr_pcc_pusch_tx_pwr"
        case pucchTxPwr = "nr_pcc_pucch_tx_pwr"
        case dlTput = "nr_pcc_dl_tput"
        case ulTput = "nr_pcc_ul_tput"
    }

    init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode([String: AnyCodable].self)
        func intVal(_ suffixes: [String]) -> Int? {
            for key in suffixes {
                if let v = raw[key]?.intValue { return v }
            }
            return nil
        }
        func strVal(_ suffixes: [String]) -> String? {
            for key in suffixes {
                if let v = raw[key]?.stringValue { return v }
            }
            return nil
        }
        self.type = strVal(["nr_pcc_type", "nr_scc_type", "type"])
        self.band = intVal(["nr_pcc_band", "nr_scc_band", "band"])
        self.pci = intVal(["nr_pcc_pci", "nr_scc_pci", "pci"])
        self.arfcn = intVal(["nr_pcc_arfcn", "nr_scc_arfcn", "arfcn"])
        self.dlBandwidth = intVal(["nr_pcc_dl_bandwidth", "nr_scc_dl_bandwidth", "dl_bandwidth"])
        self.ulBandwidth = intVal(["nr_pcc_ul_bandwidth", "nr_scc_ul_bandwidth", "ul_bandwidth"])
        self.dlMimo = intVal(["nr_pcc_dl_mimo", "nr_scc_dl_mimo", "dl_mimo"])
        self.ulMimo = intVal(["nr_pcc_ul_mimo", "nr_scc_ul_mimo", "ul_mimo"])
        self.dlModulation = intVal(["nr_pcc_dl_modulation", "nr_scc_dl_modulation", "dl_modulation"])
        self.ulModulation = intVal(["nr_pcc_ul_modulation", "nr_scc_ul_modulation", "ul_modulation"])
        self.dlRb = intVal(["nr_pcc_dl_rb", "nr_scc_dl_rb", "dl_rb"])
        self.ulRb = intVal(["nr_pcc_ul_rb", "nr_scc_ul_rb", "ul_rb"])
        self.dlMcs = intVal(["nr_pcc_dl_mcs", "nr_scc_dl_mcs", "dl_mcs"])
        self.ulMcs = intVal(["nr_pcc_ul_mcs", "nr_scc_ul_mcs", "ul_mcs"])
        self.puschTxPwr = intVal(["nr_pcc_pusch_tx_pwr", "nr_scc_pusch_tx_pwr", "pusch_tx_pwr"])
        self.pucchTxPwr = intVal(["nr_pcc_pucch_tx_pwr", "nr_scc_pucch_tx_pwr", "pucch_tx_pwr"])
        self.dlTput = intVal(["nr_pcc_dl_tput", "nr_scc_dl_tput", "dl_tput"])
        self.ulTput = intVal(["nr_pcc_ul_tput", "nr_scc_ul_tput", "ul_tput"])
    }
}

struct LTECarrierInfo: Codable, Equatable, Identifiable {
    let type: String?
    let band: Int?
    let pci: Int?
    let earfcn: Int?
    let dlBandwidth: Int?
    let dlMimo: Int?

    var id: String { "\(type ?? "LTE")-\(band ?? 0)-\(pci ?? 0)-\(earfcn ?? 0)" }

    init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode([String: AnyCodable].self)
        func intVal(_ keys: [String]) -> Int? {
            for k in keys { if let v = raw[k]?.intValue { return v } }
            return nil
        }
        func strVal(_ keys: [String]) -> String? {
            for k in keys { if let v = raw[k]?.stringValue { return v } }
            return nil
        }
        self.type = strVal(["lte_pcc_type", "lte_scc_type", "type"])
        self.band = intVal(["lte_pcc_band", "lte_scc_band", "band"])
        self.pci = intVal(["lte_pcc_pci", "lte_scc_pci", "pci"])
        self.earfcn = intVal(["lte_pcc_earfcn", "lte_scc_earfcn", "earfcn"])
        self.dlBandwidth = intVal(["lte_pcc_dl_bandwidth", "lte_scc_dl_bandwidth", "dl_bandwidth"])
        self.dlMimo = intVal(["lte_pcc_dl_mimo", "lte_scc_dl_mimo", "dl_mimo"])
    }
}

struct CAConfigResponse: Codable, Equatable {
    struct SwitchState: Codable, Equatable {
        let enabled: Bool?
        let code: Int?
    }
    struct CountItem: Codable, Equatable {
        let direction: String?
        let count: Int?
        let minimum: Int?
        let maximum: Int?
    }
    struct Counts: Codable, Equatable {
        let dl: CountItem?
        let ul: CountItem?
    }
    let code: Int?
    let lte: SwitchState?
    let nr: SwitchState?
    let counts: Counts?
}

// MARK: - Band Lock & Cell Lock

struct BandModeResponse: Codable, Equatable {
    let code: Int?
    let result: String?
    let currentUmtsBand: String?
    let currentLteBand: String?
    let currentNrBand: String?
    let supportUmtsBand: String?
    let supportLteBand: String?
    let supportNrBand: String?

    enum CodingKeys: String, CodingKey {
        case code, result
        case currentUmtsBand = "current_umts_band"
        case currentLteBand = "current_lte_band"
        case currentNrBand = "current_nr_band"
        case supportUmtsBand = "support_umts_band"
        case supportLteBand = "support_lte_band"
        case supportNrBand = "support_nr_band"
    }

    static func parseBands(_ raw: String?) -> [String] {
        guard let raw, !raw.isEmpty else { return [] }
        return raw.split(separator: "/").map { String($0).trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }
}

struct CellLockResponse: Codable, Equatable {
    struct Info: Codable, Equatable {
        let opt: Int?
        let act: Int?
        let arfcn: Int?
        let pci: Int?
        let lockMode: Int?

        enum CodingKeys: String, CodingKey {
            case opt, act, arfcn, pci
            case lockMode = "lock_mode"
        }
    }
    let code: Int?
    let cellLockInfo: Info?

    enum CodingKeys: String, CodingKey {
        case code
        case cellLockInfo = "cell_lock_info"
    }
}

struct CellLockListResponse: Codable, Equatable {
    struct LTEEntry: Codable, Equatable, Identifiable {
        let earfcn: Int
        let pci: Int
        var id: String { "lte-\(earfcn)-\(pci)" }
    }
    struct NREntry: Codable, Equatable, Identifiable {
        let nrArfcn: Int
        let pci: Int
        let freqBand: Int?
        var id: String { "nr-\(nrArfcn)-\(pci)" }

        enum CodingKeys: String, CodingKey {
            case nrArfcn = "nr_arfcn"
            case pci
            case freqBand = "freq_band"
        }
    }
    let code: Int?
    let lteCellCount: Int?
    let nrCellCount: Int?
    let lteCellList: [LTEEntry]?
    let nrCellList: [NREntry]?

    enum CodingKeys: String, CodingKey {
        case code
        case lteCellCount = "lte_cell_count"
        case nrCellCount = "nr_cell_count"
        case lteCellList = "lte_cell_list"
        case nrCellList = "nr_cell_list"
    }
}

// MARK: - RAT, CFUN, APN, WAN Ping, Clients

struct RATResponse: Codable, Equatable {
    let code: Int?
    let rat: String?
    let label: String?
    let result: String?
}

struct CFUNResponse: Codable, Equatable {
    let code: Int?
    let mode: String?
    let label: String?
    let result: String?
}

struct DialAPNResponse: Codable, Equatable {
    let code: Int?
    let ifname: String?
    let apn: String?
    let activeApn: String?
    let runtimeApn: String?
    let iptype: String?
    let autoConf: String?
    let up: Bool?

    enum CodingKeys: String, CodingKey {
        case code, ifname, apn, iptype, up
        case activeApn = "active_apn"
        case runtimeApn = "runtime_apn"
        case autoConf = "auto_conf"
    }
}

struct ClientCountResponse: Codable, Equatable {
    let code: Int?
    let clientCount: Int?
    let onlineDevices: Int?
    let count: Int?

    enum CodingKeys: String, CodingKey {
        case code, count
        case clientCount = "client_count"
        case onlineDevices = "online_devices"
    }

    var effectiveCount: Int {
        onlineDevices ?? clientCount ?? count ?? 0
    }
}

struct WANPingResponse: Codable, Equatable {
    let code: Int?
    let connected: Bool?
    let operatorName: String?
    let ifname: String?
    let apn: String?
    let plmn: String?

    enum CodingKeys: String, CodingKey {
        case code, connected, ifname, apn, plmn
        case operatorName = "operator_name"
    }
}

// MARK: - Traffic & Throughput & Signal History

struct TrafficSpeedResponse: Codable, Equatable {
    let wanIface: String?
    let speedRx: Double?
    let speedTx: Double?

    enum CodingKeys: String, CodingKey {
        case wanIface = "wan_iface"
        case speedRx = "speed_rx"
        case speedTx = "speed_tx"
    }
}

struct ThroughputResponse: Codable, Equatable {
    struct NRInfo: Codable, Equatable {
        let macThroughputDl: Double?
        let macThroughputUl: Double?
        let dlBler: Int?
        let ulBler: Int?
        let dlGrant: Int?
        let ulGrant: Int?

        enum CodingKeys: String, CodingKey {
            case macThroughputDl = "mac_throughput_dl"
            case macThroughputUl = "mac_throughput_ul"
            case dlBler = "dl_bler"
            case ulBler = "ul_bler"
            case dlGrant = "dl_grant"
            case ulGrant = "ul_grant"
        }
    }
    let code: Int?
    let nrThroughputInfo: NRInfo?

    enum CodingKeys: String, CodingKey {
        case code
        case nrThroughputInfo = "nr_throughput_info"
    }
}

struct TrafficDailyItem: Codable, Equatable, Identifiable {
    let date: String
    let rx: Double
    let tx: Double

    var id: String { date }

    var displayDate: String {
        guard date.count == 8 else { return date }
        let m = date.dropFirst(4).prefix(2)
        let d = date.dropFirst(6).prefix(2)
        return "\(m)/\(d)"
    }
}

struct TrafficStatusResponse: Codable, Equatable {
    struct LimitInfo: Codable, Equatable {
        let enabled: Bool?
        let value: Double?
        let unit: String?
        let used: Double?
        let bytes: Double?
        let remaining: Double?
        let message: String?
    }
    let code: Int?
    let wanIface: String?
    let totalRx: Double?
    let totalTx: Double?
    let disabled: Bool?
    let limit: LimitInfo?

    enum CodingKeys: String, CodingKey {
        case code, disabled, limit
        case wanIface = "wan_iface"
        case totalRx = "total_rx"
        case totalTx = "total_tx"
    }
}

struct SignalHistoryResponse: Codable, Equatable {
    let code: Int?
    let interval: Int?
    let window: Int?
    let history: [SignalHistoryPoint]?
}

struct SignalHistoryPoint: Codable, Equatable, Identifiable {
    let t: Double
    let rsrp: Int?
    let sinr: Int?
    let rat: String?

    var id: Double { t }
    var date: Date { Date(timeIntervalSince1970: t / 1000.0) }
}

struct SpeedSample: Identifiable, Equatable {
    let id = UUID()
    let timestamp: Date
    let downloadBps: Double
    let uploadBps: Double
}

// MARK: - SMS Models

struct SMSMessagesResponse: Codable {
    struct Storage: Codable, Equatable {
        let used: Int?
        let total: Int?
        let free: Int?
    }
    let code: Int?
    let result: String?
    let source: String?
    let pduCount: Int?
    let smsStorage: Storage?
    let messages: [SMSMessageItem]?

    enum CodingKeys: String, CodingKey {
        case code, result, source, messages
        case pduCount = "pdu_count"
        case smsStorage = "sms_storage"
    }
}

struct SMSMessageItem: Codable, Equatable, Identifiable {
    let number: String?
    let sender: String?
    let receiver: String?
    let text: String?
    let content: String?
    let time: String?
    let type: String?
    let readKey: String?
    let isRead: Bool?
    let messageIndex: Int?
    let indexes: [Int]?
    let messageIndexes: [Int]?
    let localMessage: Bool?

    enum CodingKeys: String, CodingKey {
        case number, sender, receiver, text, content, time, type, indexes
        case readKey = "read_key"
        case isRead = "is_read"
        case messageIndex = "message_index"
        case messageIndexes = "message_indexes"
        case localMessage = "local_message"
    }

    var id: String {
        if let rk = readKey, !rk.isEmpty { return rk }
        return "\(displayNumber)-\(time ?? "")-\(messageIndex ?? 0)-\(displayText.prefix(16))"
    }

    var displayNumber: String {
        for candidate in [number, sender, receiver] {
            if let s = candidate, !s.isEmpty { return s }
        }
        return "未知号码"
    }

    var displayText: String {
        text ?? content ?? ""
    }

    var isOutgoing: Bool {
        type == "sent"
    }

    var allDeleteIndexes: [Int] {
        if let list = indexes, !list.isEmpty { return list }
        if let list = messageIndexes, !list.isEmpty { return list }
        if let idx = messageIndex { return [idx] }
        return []
    }
}

struct SMSThread: Identifiable, Equatable {
    let number: String
    let messages: [SMSMessageItem]
    var id: String { number }
    var latest: SMSMessageItem? { messages.first }
    var unreadCount: Int { messages.filter { $0.isRead == false }.count }
}

struct SMSForwardConfig: Codable, Equatable {
    var forwardEnable: Bool?
    var forwardNumber: String?
    var serverchanEnable: Bool?
    var serverchanSendkey: String?
    var emailEnable: Bool?
    var emailSmtpServer: String?
    var emailSmtpPort: Int?
    var emailSmtpSecurity: String?
    var emailSmtpUser: String?
    var emailSmtpPassword: String?
    var emailFrom: String?
    var emailTo: String?
    var emailSubject: String?
    var deleteRule: String?
    var cleanupThreshold: Int?
    var cleanupKeep: Int?

    enum CodingKeys: String, CodingKey {
        case forwardEnable = "forward_enable"
        case forwardNumber = "forward_number"
        case serverchanEnable = "serverchan_enable"
        case serverchanSendkey = "serverchan_sendkey"
        case emailEnable = "email_enable"
        case emailSmtpServer = "email_smtp_server"
        case emailSmtpPort = "email_smtp_port"
        case emailSmtpSecurity = "email_smtp_security"
        case emailSmtpUser = "email_smtp_user"
        case emailSmtpPassword = "email_smtp_password"
        case emailFrom = "email_from"
        case emailTo = "email_to"
        case emailSubject = "email_subject"
        case deleteRule = "delete_rule"
        case cleanupThreshold = "cleanup_threshold"
        case cleanupKeep = "cleanup_keep"
    }
}

// MARK: - OpenWrt UBUS System / Wi-Fi / Clients / Thermal Models

struct SystemBoardInfo: Codable, Equatable {
    struct Release: Codable, Equatable {
        let distribution: String?
        let version: String?
        let revision: String?
        let target: String?
        let description: String?
    }
    let kernel: String?
    let hostname: String?
    let system: String?
    let model: String?
    let boardName: String?
    let release: Release?

    enum CodingKeys: String, CodingKey {
        case kernel, hostname, system, model, release
        case boardName = "board_name"
    }
}

struct SystemRuntimeInfo: Codable, Equatable {
    struct Memory: Codable, Equatable {
        let total: Double
        let free: Double
        let shared: Double?
        let buffered: Double?
        let available: Double?
        let cached: Double?

        var usedBytes: Double {
            if let available {
                return max(0, total - available)
            }
            return max(0, total - free - (buffered ?? 0) - (cached ?? 0))
        }

        var usedFraction: Double {
            total > 0 ? usedBytes / total : 0
        }
    }
    let localtime: Int?
    let uptime: Int
    let load: [Int]?
    let memory: Memory

    var load1m: Double { Double(load?.first ?? 0) / 65536.0 }
    var load5m: Double { Double(load?.dropFirst().first ?? 0) / 65536.0 }
    var load15m: Double { Double(load?.dropFirst(2).first ?? 0) / 65536.0 }
}

struct ThermalReading: Identifiable, Equatable {
    let id: String
    let label: String
    let tempC: Double
}

struct WiFiBandStatus: Identifiable, Equatable {
    let id: String      // ra0 / rai0 / rax0
    let bandName: String // 2.4 GHz / 5 GHz / 6 GHz
    let ssid: String
    let status: String
    let freqMHz: Int
    let channel: Int
    let clientCount: Int
    let htmode: String
    let txPowerDbm: Int?
    let encryption: String
    let bssid: String
}

struct WiFiAssociatedClient: Equatable {
    let mac: String
    let bandName: String
    let iface: String
    let signalDbm: Int?
    let connectedTime: Int?
}

struct DHCPLeaseItem: Codable, Equatable, Identifiable {
    let expires: Int?
    let hostname: String?
    let macaddr: String
    let ipaddr: String

    var id: String { macaddr }
    var displayName: String {
        if let h = hostname, !h.isEmpty { return h }
        return macaddr
    }
}

struct ATCommandResponse: Codable {
    let code: Int?
    let result: String?
    let command: String?
    let source: String?
    let output: String?
}

struct ProxyServiceStatus: Equatable {
    var openClashEnabled: Bool = false
    var passWallEnabled: Bool = false
}

// MARK: - Helper AnyCodable for flexible JSON decoding

struct AnyCodable: Codable {
    let value: Any

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let v = try? c.decode(Int.self) { value = v }
        else if let v = try? c.decode(Double.self) { value = v }
        else if let v = try? c.decode(Bool.self) { value = v }
        else if let v = try? c.decode(String.self) { value = v }
        else { value = NSNull() }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        if let v = value as? Int { try c.encode(v) }
        else if let v = value as? Double { try c.encode(v) }
        else if let v = value as? Bool { try c.encode(v) }
        else if let v = value as? String { try c.encode(v) }
        else { try c.encodeNil() }
    }

    var intValue: Int? {
        if let i = value as? Int { return i }
        if let d = value as? Double { return Int(d) }
        if let s = value as? String { return Int(s) }
        return nil
    }

    var stringValue: String? {
        if let s = value as? String { return s }
        if let i = value as? Int { return String(i) }
        return nil
    }
}
