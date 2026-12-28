import Foundation

enum Air6APIError: LocalizedError {
    case invalidURL
    case authenticationFailed(String)
    case httpError(Int, String)
    case decodingError(String)
    case serverError(String)
    case networkError(String)

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "设备地址格式无效"
        case .authenticationFailed(let msg):
            return "登录认证失败：\(msg)"
        case .httpError(let code, let msg):
            return "请求失败 (HTTP \(code))：\(msg)"
        case .decodingError(let msg):
            return "数据解析失败：\(msg)"
        case .serverError(let msg):
            return msg
        case .networkError(let msg):
            return "网络连接异常：\(msg)"
        }
    }
}

private final class NoRedirectSessionDelegate: NSObject, URLSessionTaskDelegate, URLSessionDelegate {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }

    func urlSession(
        _ session: URLSession,
        didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        if challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
           let trust = challenge.protectionSpace.serverTrust {
            completionHandler(.useCredential, URLCredential(trust: trust))
        } else {
            completionHandler(.performDefaultHandling, nil)
        }
    }
}

actor Air6APIClient {
    private var baseURL: String
    private var username: String
    private var password: String
    private var sessionID: String?
    private var csrfToken: String?
    private var rpcCounter: Int = 1

    private let session: URLSession
    private let delegate = NoRedirectSessionDelegate()

    init(baseURL: String, username: String, password: String) {
        self.baseURL = Self.normalizeBaseURL(baseURL)
        self.username = username
        self.password = password
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 30
        config.httpCookieAcceptPolicy = .never
        config.httpShouldSetCookies = false
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        self.session = URLSession(configuration: config, delegate: delegate, delegateQueue: nil)
    }

    func updateCredentials(baseURL: String, username: String, password: String) {
        self.baseURL = Self.normalizeBaseURL(baseURL)
        self.username = username
        self.password = password
        self.sessionID = nil
        self.csrfToken = nil
    }

    private static func normalizeBaseURL(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if !s.hasPrefix("http://") && !s.hasPrefix("https://") {
            s = "http://" + s
        }
        while s.hasSuffix("/") {
            s.removeLast()
        }
        return s
    }

    // MARK: - Authentication (LuCI + UBUS unified session)

    func login() async throws {
        // Strategy 1: Standard LuCI HTML form login (grants full LuCI ACLs + generates sysauth cookie & CSRF token)
        if let sid = try await loginViaLuCIForm() {
            self.sessionID = sid
            if let tok = try? await fetchSessionTokenViaUbus(sid: sid), !tok.isEmpty {
                self.csrfToken = tok
            } else if let tok = try? await fetchSessionTokenFromHTML(sid: sid), !tok.isEmpty {
                self.csrfToken = tok
            }
            return
        }

        // Strategy 2: Direct UBUS session.login fallback
        let (sid, token) = try await loginViaUbus()
        self.sessionID = sid
        self.csrfToken = token
    }

    private func loginViaLuCIForm() async throws -> String? {
        guard let url = URL(string: "\(baseURL)/cgi-bin/luci/admin/") else {
            throw Air6APIError.invalidURL
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 10
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        let bodyStr = "luci_username=\(Self.formEncode(username))&luci_password=\(Self.formEncode(password))"
        req.httpBody = Data(bodyStr.utf8)

        let (_, response): (Data, URLResponse)
        do {
            (_, response) = try await session.data(for: req)
        } catch {
            throw Air6APIError.networkError(error.localizedDescription)
        }

        guard let httpResp = response as? HTTPURLResponse else {
            return nil
        }

        // Check Set-Cookie headers for sysauth_http or sysauth_https
        let cookieHeader = httpResp.value(forHTTPHeaderField: "Set-Cookie") ?? ""
        if let sid = Self.extractCookie(named: ["sysauth_http", "sysauth_https", "sysauth"], from: cookieHeader), !sid.isEmpty {
            return sid
        }

        // If 403 Forbidden with X-LuCI-Login-Required, credentials are wrong
        if httpResp.statusCode == 403 {
            throw Air6APIError.authenticationFailed("用户名或密码错误")
        }
        return nil
    }

    private func loginViaUbus() async throws -> (String, String?) {
        guard let url = URL(string: "\(baseURL)/ubus") else {
            throw Air6APIError.invalidURL
        }
        let payload: [String: Any] = [
            "jsonrpc": "2.0",
            "id": nextRPCID(),
            "method": "call",
            "params": [
                "00000000000000000000000000000000",
                "session",
                "login",
                [
                    "username": username,
                    "password": password,
                    "timeout": 3600
                ]
            ]
        ]
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 10
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let (data, _): (Data, URLResponse)
        do {
            (data, _) = try await session.data(for: req)
        } catch {
            throw Air6APIError.networkError(error.localizedDescription)
        }

        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let result = json["result"] as? [Any],
              result.count >= 2,
              let code = result[0] as? Int, code == 0,
              let body = result[1] as? [String: Any],
              let sid = body["ubus_rpc_session"] as? String, !sid.isEmpty else {
            throw Air6APIError.authenticationFailed("无法通过 OpenWrt UBUS 验证密码")
        }
        let dataDict = body["data"] as? [String: Any]
        let token = dataDict?["token"] as? String
        return (sid, token)
    }

    private func fetchSessionTokenViaUbus(sid: String) async throws -> String? {
        let obj = try await rawUbusCall(sid: sid, object: "session", method: "get", params: ["keys": ["token"]])
        if let values = obj?["values"] as? [String: Any], let tok = values["token"] as? String {
            return tok
        }
        return nil
    }

    private func fetchSessionTokenFromHTML(sid: String) async throws -> String? {
        guard let url = URL(string: "\(baseURL)/cgi-bin/luci/admin/status/overview") else { return nil }
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.setValue("sysauth_http=\(sid); sysauth_https=\(sid)", forHTTPHeaderField: "Cookie")
        let (data, _) = try await session.data(for: req)
        guard let html = String(data: data, encoding: .utf8) else { return nil }
        let patterns = [
            "\"token\"\\s*:\\s*\"([a-fA-F0-9]+)\"",
            "token\\s*=\\s*['\"]([a-fA-F0-9]+)['\"]"
        ]
        for pattern in patterns {
            if let regex = try? NSRegularExpression(pattern: pattern),
               let match = regex.firstMatch(in: html, range: NSRange(location: 0, length: (html as NSString).length)),
               match.numberOfRanges > 1 {
                return (html as NSString).substring(with: match.range(at: 1))
            }
        }
        return nil
    }

    private func ensureSession() async throws -> String {
        if let sid = sessionID, !sid.isEmpty {
            return sid
        }
        try await login()
        guard let sid = sessionID else {
            throw Air6APIError.authenticationFailed("未能获取会话令牌")
        }
        return sid
    }

    // MARK: - Generic CModem API Requests

    func cmodemGet<T: Decodable>(_ method: String, timeout: TimeInterval = 12, retryOnAuth: Bool = true) async throws -> T {
        let sid = try await ensureSession()
        guard let url = URL(string: "\(baseURL)/cgi-bin/luci/admin/modem/cmodem/api?method=\(Self.formEncode(method))") else {
            throw Air6APIError.invalidURL
        }
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.timeoutInterval = timeout
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("sysauth_http=\(sid); sysauth_https=\(sid)", forHTTPHeaderField: "Cookie")

        let (data, resp): (Data, URLResponse)
        do {
            (data, resp) = try await session.data(for: req)
        } catch {
            throw Air6APIError.networkError(error.localizedDescription)
        }

        if let httpResp = resp as? HTTPURLResponse {
            if (httpResp.statusCode == 401 || httpResp.statusCode == 403), retryOnAuth {
                self.sessionID = nil
                self.csrfToken = nil
                return try await cmodemGet(method, timeout: timeout, retryOnAuth: false)
            }
            if httpResp.statusCode >= 400 {
                let text = extractErrorMessage(from: data) ?? HTTPURLResponse.localizedString(forStatusCode: httpResp.statusCode)
                throw Air6APIError.httpError(httpResp.statusCode, text)
            }
        }

        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            let preview = String(data: data.prefix(200), encoding: .utf8) ?? ""
            if preview.contains("luci_username") && retryOnAuth {
                self.sessionID = nil
                self.csrfToken = nil
                return try await cmodemGet(method, timeout: timeout, retryOnAuth: false)
            }
            throw Air6APIError.decodingError("\(method): \(error.localizedDescription)")
        }
    }

    /// POST with `token=<csrf>&payload=<json>` (used by set_bandmode_str, set_celllock*, set_ca_*, set_sms_forward, etc.)
    func cmodemPostPayload<T: Decodable>(
        _ method: String,
        payload: [String: Any],
        timeout: TimeInterval = 30,
        retryOnAuth: Bool = true
    ) async throws -> T {
        let jsonData = try JSONSerialization.data(withJSONObject: payload)
        let jsonString = String(data: jsonData, encoding: .utf8) ?? "{}"
        var fields: [String: String] = ["payload": jsonString]
        if let tok = csrfToken, !tok.isEmpty {
            fields["token"] = tok
        }
        return try await cmodemPostForm(method, fields: fields, timeout: timeout, retryOnAuth: retryOnAuth)
    }

    /// POST with standard `application/x-www-form-urlencoded` fields (used by exec_at, set_rat, set_cfun, send_sms_text, delete_sms, proxy_service_action, etc.)
    func cmodemPostForm<T: Decodable>(
        _ method: String,
        fields: [String: String],
        timeout: TimeInterval = 30,
        retryOnAuth: Bool = true
    ) async throws -> T {
        let sid = try await ensureSession()
        guard let url = URL(string: "\(baseURL)/cgi-bin/luci/admin/modem/cmodem/api?method=\(Self.formEncode(method))") else {
            throw Air6APIError.invalidURL
        }

        var merged = fields
        if merged["token"] == nil, let tok = csrfToken, !tok.isEmpty {
            merged["token"] = tok
        }
        let bodyStr = merged.map { "\(Self.formEncode($0.key))=\(Self.formEncode($0.value))" }.joined(separator: "&")

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = timeout
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("sysauth_http=\(sid); sysauth_https=\(sid)", forHTTPHeaderField: "Cookie")
        req.httpBody = Data(bodyStr.utf8)

        let (data, resp): (Data, URLResponse)
        do {
            (data, resp) = try await session.data(for: req)
        } catch {
            throw Air6APIError.networkError(error.localizedDescription)
        }

        if let httpResp = resp as? HTTPURLResponse {
            if (httpResp.statusCode == 401 || httpResp.statusCode == 403), retryOnAuth {
                self.sessionID = nil
                self.csrfToken = nil
                return try await cmodemPostForm(method, fields: fields, timeout: timeout, retryOnAuth: false)
            }
            if httpResp.statusCode >= 400 {
                let msg = extractErrorMessage(from: data) ?? HTTPURLResponse.localizedString(forStatusCode: httpResp.statusCode)
                throw Air6APIError.httpError(httpResp.statusCode, msg)
            }
        }

        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            throw Air6APIError.decodingError("\(method): \(error.localizedDescription)")
        }
    }

    // MARK: - OpenWrt UBUS JSON-RPC

    private func nextRPCID() -> Int {
        rpcCounter += 1
        return rpcCounter
    }

    func ubusCall<T: Decodable>(
        object: String,
        method: String,
        params: [String: Any] = [:],
        retryOnAuth: Bool = true
    ) async throws -> T {
        let sid = try await ensureSession()
        guard let rawDict = try await rawUbusCall(sid: sid, object: object, method: method, params: params) else {
            if retryOnAuth {
                self.sessionID = nil
                return try await ubusCall(object: object, method: method, params: params, retryOnAuth: false)
            }
            throw Air6APIError.serverError("UBUS \(object).\(method) 返回空数据")
        }
        let data = try JSONSerialization.data(withJSONObject: rawDict)
        return try JSONDecoder().decode(T.self, from: data)
    }

    func rawUbusCall(
        sid: String? = nil,
        object: String,
        method: String,
        params: [String: Any] = [:]
    ) async throws -> [String: Any]? {
        let effectiveSid: String
        if let sid {
            effectiveSid = sid
        } else {
            effectiveSid = try await ensureSession()
        }

        guard let url = URL(string: "\(baseURL)/ubus") else {
            throw Air6APIError.invalidURL
        }

        let payload: [String: Any] = [
            "jsonrpc": "2.0",
            "id": nextRPCID(),
            "method": "call",
            "params": [effectiveSid, object, method, params]
        ]

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 10
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let (data, _): (Data, URLResponse)
        do {
            (data, _) = try await session.data(for: req)
        } catch {
            throw Air6APIError.networkError(error.localizedDescription)
        }

        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }

        if let err = json["error"] as? [String: Any], let code = err["code"] as? Int, code == -32002 {
            // Access denied / expired session
            return nil
        }

        guard let result = json["result"] as? [Any],
              let status = result.first as? Int, status == 0 else {
            return nil
        }

        if result.count >= 2, let dict = result[1] as? [String: Any] {
            return dict
        }
        return [:]
    }

    // MARK: - High-level CModem Endpoints

    func getDeviceInfo() async throws -> ModemDeviceInfo? {
        let resp: DeviceInfoResponse = try await cmodemGet("get_device_info", timeout: 15)
        return resp.deviceInfo
    }

    func getBandInfo(fast: Bool = true) async throws -> BandInfoResponse {
        try await cmodemGet(fast ? "get_bandinfo_fast" : "get_bandinfo", timeout: fast ? 10 : 20)
    }

    func getSimQCI() async throws -> SimQCIResponse {
        try await cmodemGet("get_sim_qci", timeout: 12)
    }

    func getCellInfo() async throws -> CellInfoResponse {
        try await cmodemGet("get_cellinfo", timeout: 10)
    }

    func getCAInfo() async throws -> CAInfoResponse {
        try await cmodemGet("get_cainfo", timeout: 10)
    }

    func getCAConfig() async throws -> CAConfigResponse {
        try await cmodemGet("get_ca_config", timeout: 20)
    }

    func setCASwitch(rat: String, enabled: Bool) async throws -> CModemBasicResponse {
        try await cmodemPostPayload("set_ca_switch", payload: ["rat": rat, "enabled": enabled], timeout: 30)
    }

    func setCACount(direction: String, count: Int) async throws -> CModemBasicResponse {
        try await cmodemPostPayload("set_ca_count", payload: ["direction": direction, "count": count], timeout: 30)
    }

    func getBandMode() async throws -> BandModeResponse {
        try await cmodemGet("get_bandmode_str", timeout: 20)
    }

    func setBandMode(umts: String?, lte: String?, nr: String?) async throws -> CModemBasicResponse {
        var payload: [String: Any] = [:]
        if let umts, !umts.isEmpty { payload["set_umts_band"] = umts }
        if let lte, !lte.isEmpty { payload["set_lte_band"] = lte }
        if let nr, !nr.isEmpty { payload["set_nr_band"] = nr }
        return try await cmodemPostPayload("set_bandmode_str", payload: payload, timeout: 45)
    }

    func getCellLock() async throws -> CellLockResponse {
        try await cmodemGet("get_celllock", timeout: 10)
    }

    func getCellLockList() async throws -> CellLockListResponse {
        try await cmodemGet("get_celllock_list", timeout: 10)
    }

    func lockSingleCell(isNR: Bool, arfcn: Int, pci: Int) async throws -> CModemBasicResponse {
        try await cmodemPostPayload("set_celllock", payload: [
            "act": isNR ? 11 : 7,
            "arfcn": arfcn,
            "pci": pci,
            "lock_mode": 3
        ], timeout: 45)
    }

    func unlockAllCells() async throws {
        let _: CModemBasicResponse? = try? await cmodemPostPayload("set_celllock_list", payload: [
            "lte_cell_count": 0,
            "nr_cell_count": 0,
            "lte_cell_list": [],
            "nr_cell_list": []
        ], timeout: 45)
        let _: CModemBasicResponse = try await cmodemPostPayload("set_celllock", payload: [
            "act": 2,
            "arfcn": 0,
            "pci": 0,
            "lock_mode": 0
        ], timeout: 45)
    }

    func getRAT() async throws -> RATResponse {
        try await cmodemGet("get_rat", timeout: 10)
    }

    func setRAT(_ rat: String) async throws -> RATResponse {
        try await cmodemPostForm("set_rat", fields: ["rat": rat], timeout: 30)
    }

    func getCFUN() async throws -> CFUNResponse {
        try await cmodemGet("get_cfun", timeout: 10)
    }

    func setCFUN(_ mode: String) async throws -> CFUNResponse {
        try await cmodemPostForm("set_cfun", fields: ["mode": mode], timeout: 30)
    }

    func getDialAPN() async throws -> DialAPNResponse {
        try await cmodemGet("get_dial_apn", timeout: 10)
    }

    func setDialAPN(apn: String, iptype: String, autoConf: Bool) async throws -> CModemBasicResponse {
        try await cmodemPostForm("set_dial_apn", fields: [
            "apn": apn,
            "iptype": iptype,
            "auto_conf": autoConf ? "1" : "0",
            "apply": "1"
        ], timeout: 30)
    }

    func getClientCount() async throws -> Int {
        let resp: ClientCountResponse = try await cmodemGet("get_client_count", timeout: 8)
        return resp.effectiveCount
    }

    func getWANPing() async throws -> WANPingResponse {
        try await cmodemGet("get_wan_ping", timeout: 8)
    }

    func getTrafficSpeed() async throws -> TrafficSpeedResponse {
        try await cmodemGet("traffic_speed", timeout: 8)
    }

    func getThroughput() async throws -> ThroughputResponse {
        try await cmodemGet("get_throughput", timeout: 8)
    }

    func getTrafficDaily() async throws -> [TrafficDailyItem] {
        try await cmodemGet("traffic_daily", timeout: 10)
    }

    func getTrafficStatus() async throws -> TrafficStatusResponse {
        try await cmodemGet("traffic_status", timeout: 10)
    }

    func getSignalHistory() async throws -> [SignalHistoryPoint] {
        let resp: SignalHistoryResponse = try await cmodemGet("signal_history", timeout: 10)
        return resp.history ?? []
    }

    // MARK: - SMS Endpoints

    func getSMSMessages() async throws -> SMSMessagesResponse {
        try await cmodemGet("get_sms_messages", timeout: 20)
    }

    func getLocalSMSMessages() async throws -> SMSMessagesResponse {
        try await cmodemGet("get_sms_local_messages", timeout: 10)
    }

    func sendSMS(number: String, text: String) async throws -> CModemBasicResponse {
        try await cmodemPostForm("send_sms_text", fields: [
            "number": number,
            "text": text
        ], timeout: 45)
    }

    func deleteSMS(indexes: [Int]) async throws -> CModemBasicResponse {
        let joined = indexes.map(String.init).joined(separator: ",")
        return try await cmodemPostForm("delete_sms", fields: [
            "indexes": joined,
            "index": joined
        ], timeout: 30)
    }

    func markSMSRead(key: String) async throws {
        let _: CModemBasicResponse = try await cmodemPostForm("mark_sms_read", fields: ["key": key], timeout: 10)
    }

    func getSMSForward() async throws -> SMSForwardConfig {
        try await cmodemGet("get_sms_forward", timeout: 10)
    }

    func setSMSForward(_ config: SMSForwardConfig) async throws -> CModemBasicResponse {
        let data = try JSONEncoder().encode(config)
        let dict = (try JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
        return try await cmodemPostPayload("set_sms_forward", payload: dict, timeout: 20)
    }

    // MARK: - AT & Proxy Services

    func execAT(_ command: String) async throws -> ATCommandResponse {
        try await cmodemPostForm("exec_at", fields: ["command": command], timeout: 20)
    }

    func proxyServiceAction(service: String, action: String) async throws -> CModemBasicResponse {
        try await cmodemPostForm("proxy_service_action", fields: [
            "service": service,
            "action": action
        ], timeout: 20)
    }

    func getProxyStatus() async -> ProxyServiceStatus {
        var status = ProxyServiceStatus()
        if let oc = try? await rawUbusCall(object: "uci", method: "get", params: ["config": "openclash", "section": "config", "option": "enable"]),
           let val = oc["value"] as? String {
            status.openClashEnabled = (val == "1")
        }
        if let pw = try? await rawUbusCall(object: "uci", method: "get", params: ["config": "passwall", "type": "global", "option": "enabled"]),
           let values = pw["values"] as? [String: Any] {
            for (_, v) in values {
                if let sec = v as? [String: Any], let en = sec["enabled"] as? String, en == "1" {
                    status.passWallEnabled = true
                }
            }
        }
        return status
    }

    // MARK: - OpenWrt System / Thermal / Wi-Fi 7 / Clients

    func getSystemBoard() async throws -> SystemBoardInfo {
        try await ubusCall(object: "system", method: "board")
    }

    func getSystemInfo() async throws -> SystemRuntimeInfo {
        try await ubusCall(object: "system", method: "info")
    }

    func rebootRouter() async throws {
        _ = try await rawUbusCall(object: "system", method: "reboot", params: [:])
    }

    func getThermalReadings() async -> [ThermalReading] {
        // Key thermal zones observed on SoftBank Air 6 MT6990:
        // zone0: soc_max, zone10: md1 (modem), zone14: nrpa_ntc, zone15: ltepa_ntc, zone18: pmic
        let zones: [(index: Int, path: String, id: String, label: String)] = [
            (0, "/sys/class/thermal/thermal_zone0/temp", "soc", "SoC 主芯片"),
            (1, "/sys/class/thermal/thermal_zone10/temp", "md", "5G 基带"),
            (2, "/sys/class/thermal/thermal_zone14/temp", "nrpa", "5G 功放"),
            (3, "/sys/class/thermal/thermal_zone15/temp", "ltepa", "4G 功放"),
            (4, "/sys/class/thermal/thermal_zone18/temp", "pmic", "电源管理")
        ]

        let collected = await withTaskGroup(of: (Int, ThermalReading?).self) { group in
            for z in zones {
                group.addTask { [self] in
                    if let res = try? await self.rawUbusCall(object: "file", method: "read", params: ["path": z.path]),
                       let dataStr = res["data"] as? String,
                       let milliC = Double(dataStr.trimmingCharacters(in: .whitespacesAndNewlines)),
                       milliC > 0 {
                        return (z.index, ThermalReading(id: z.id, label: z.label, tempC: milliC / 1000.0))
                    }
                    return (z.index, nil)
                }
            }
            var pairs: [(Int, ThermalReading)] = []
            for await (idx, reading) in group {
                if let reading {
                    pairs.append((idx, reading))
                }
            }
            return pairs
        }

        return collected.sorted { $0.0 < $1.0 }.map(\.1)
    }

    func getWiFiBandsAndStations() async -> (bands: [WiFiBandStatus], stations: [String: WiFiAssociatedClient]) {
        // Use ACL-granted `luci-rpc.getWirelessDevices` + `iwinfo.info` + `iwinfo.assoclist`
        let wirelessRaw = try? await rawUbusCall(object: "luci-rpc", method: "getWirelessDevices", params: [:])

        struct RadioMeta {
            var up: Bool
            var disabled: Bool
            var band: String
            var htmode: String
            var channel: Int
            var ssid: String
            var encryption: String
        }
        var metaByIface: [String: RadioMeta] = [:]

        if let wirelessRaw {
            for (_, radioAny) in wirelessRaw {
                guard let radio = radioAny as? [String: Any],
                      let cfg = radio["config"] as? [String: Any],
                      let ifaces = radio["interfaces"] as? [[String: Any]] else { continue }
                let up = (radio["up"] as? Bool) ?? true
                let disabled = (radio["disabled"] as? Bool) ?? false
                let band = (cfg["band"] as? String) ?? ""
                let htmode = (cfg["htmode"] as? String) ?? "Wi-Fi 7"
                let ch = Int((cfg["channel"] as? String) ?? "") ?? (cfg["channel"] as? Int) ?? 0

                for iface in ifaces {
                    guard let ifConfig = iface["config"] as? [String: Any] else { continue }
                    let ifName = (iface["ifname"] as? String) ?? (iface["section"] as? String) ?? ""
                    guard !ifName.isEmpty else { continue }
                    let ssid = (ifConfig["ssid"] as? String) ?? ifName
                    let enc = (ifConfig["encryption"] as? String) ?? ""
                    let ifaceDisabled = ((ifConfig["disabled"] as? String) == "1") || ((ifConfig["disabled"] as? Bool) == true)
                    metaByIface[ifName] = RadioMeta(
                        up: up && !disabled && !ifaceDisabled,
                        disabled: disabled || ifaceDisabled,
                        band: band,
                        htmode: htmode,
                        channel: ch,
                        ssid: ssid,
                        encryption: enc
                    )
                }
            }
        }

        let specs: [(iface: String, fallbackBand: String)] = [
            ("ra0", "2.4 GHz"),
            ("rai0", "5 GHz"),
            ("rax0", "6 GHz")
        ]

        var results: [WiFiBandStatus] = []
        var stationsByMAC: [String: WiFiAssociatedClient] = [:]

        for spec in specs {
            let meta = metaByIface[spec.iface]
            let info = try? await rawUbusCall(object: "iwinfo", method: "info", params: ["device": spec.iface])
            let assoc = try? await rawUbusCall(object: "iwinfo", method: "assoclist", params: ["device": spec.iface])

            if meta == nil && info == nil {
                continue
            }

            let bandLabel: String = {
                if let b = meta?.band, !b.isEmpty {
                    switch b.uppercased() {
                    case "2.4G", "2G": return "2.4 GHz"
                    case "5G": return "5 GHz"
                    case "6G": return "6 GHz"
                    default: return b
                    }
                }
                return spec.fallbackBand
            }()

            var clientCount = 0
            if let list = assoc?["results"] as? [[String: Any]] {
                clientCount = list.count
                for st in list {
                    if let macRaw = st["mac"] as? String {
                        let mac = macRaw.uppercased()
                        stationsByMAC[mac] = WiFiAssociatedClient(
                            mac: mac,
                            bandName: bandLabel,
                            iface: spec.iface,
                            signalDbm: st["signal"] as? Int,
                            connectedTime: st["connected_time"] as? Int
                        )
                    }
                }
            }

            let ssid = (info?["ssid"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? meta?.ssid ?? spec.iface
            let freq = (info?["frequency"] as? Int) ?? 0
            let channel = (info?["channel"] as? Int) ?? meta?.channel ?? 0
            let txPower = info?["txpower"] as? Int
            let bssid = (info?["bssid"] as? String) ?? ""
            let isUp = (meta?.up ?? true) && (info != nil || meta != nil)

            let encLabel: String = {
                if let encDict = info?["encryption"] as? [String: Any],
                   let enabled = encDict["enabled"] as? Bool {
                    if !enabled { return "开放" }
                    let wpa = (encDict["wpa"] as? [Int]) ?? []
                    if wpa.contains(2) && wpa.contains(3) { return "WPA2/WPA3" }
                    if wpa.contains(3) { return "WPA3-SAE" }
                    if wpa.contains(2) { return "WPA2-PSK" }
                }
                let raw = (meta?.encryption ?? "").lowercased()
                if raw.contains("sae-mixed") { return "WPA2/WPA3" }
                if raw.contains("sae") { return "WPA3-SAE" }
                if raw.contains("psk2") { return "WPA2-PSK" }
                if raw == "none" { return "开放" }
                return raw.isEmpty ? "--" : raw.uppercased()
            }()

            results.append(WiFiBandStatus(
                id: spec.iface,
                bandName: bandLabel,
                ssid: ssid,
                status: isUp ? "ENABLED" : "DISABLED",
                freqMHz: freq,
                channel: channel,
                clientCount: clientCount,
                htmode: meta?.htmode ?? "Wi-Fi 7",
                txPowerDbm: txPower,
                encryption: encLabel,
                bssid: bssid
            ))
        }

        return (results, stationsByMAC)
    }

    func getDHCPLeases() async -> [DHCPLeaseItem] {
        struct LeasesWrapper: Codable {
            let dhcpLeases: [DHCPLeaseItem]?
            enum CodingKeys: String, CodingKey {
                case dhcpLeases = "dhcp_leases"
            }
        }
        if let wrapped: LeasesWrapper = try? await ubusCall(object: "luci-rpc", method: "getDHCPLeases") {
            return wrapped.dhcpLeases ?? []
        }
        return []
    }

    // MARK: - Helpers

    private static func formEncode(_ string: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return string.addingPercentEncoding(withAllowedCharacters: allowed) ?? string
    }

    private static func extractCookie(named names: [String], from header: String) -> String? {
        for name in names {
            let pattern = "\(name)=([^;\\s]+)"
            if let regex = try? NSRegularExpression(pattern: pattern),
               let match = regex.firstMatch(in: header, range: NSRange(location: 0, length: (header as NSString).length)),
               match.numberOfRanges > 1 {
                return (header as NSString).substring(with: match.range(at: 1))
            }
        }
        return nil
    }

    private func extractErrorMessage(from data: Data) -> String? {
        if let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            if let r = dict["result"] as? String, !r.isEmpty { return r }
            if let m = dict["message"] as? String, !m.isEmpty { return m }
            if let e = dict["error"] as? String, !e.isEmpty { return e }
        }
        return nil
    }
}
