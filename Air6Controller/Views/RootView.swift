import SwiftUI

struct RootView: View {
    @EnvironmentObject private var store: DeviceStore
    @EnvironmentObject private var vm: Air6ViewModel
    @Environment(\.scenePhase) private var scenePhase

    @State private var selectedTab: Int = 0
    @State private var showSetupSheet: Bool = false

    var body: some View {
        ZStack(alignment: .top) {
            TabView(selection: $selectedTab) {
                DashboardView(
                    onOpenConnectionSetup: { showSetupSheet = true },
                    onJumpToNetworkTab: { selectedTab = 1 }
                )
                    .tabItem {
                        Label("概览", systemImage: "antenna.radiowaves.left.and.right")
                    }
                    .tag(0)

                NetworkView()
                    .tabItem {
                        Label("网络", systemImage: "waveform.path.ecg")
                    }
                    .tag(1)

                SMSView()
                    .tabItem {
                        Label("短信", systemImage: "message.fill")
                    }
                    .tag(2)

                ToolsView()
                    .tabItem {
                        Label("工具", systemImage: "wrench.and.screwdriver.fill")
                    }
                    .tag(3)

                SettingsView(onOpenConnectionSetup: { showSetupSheet = true })
                    .tabItem {
                        Label("设置", systemImage: "gearshape.fill")
                    }
                    .tag(4)
            }

            if let toast = vm.toastMessage {
                ToastBannerView(message: toast)
                    .padding(.top, 8)
                    .zIndex(99)
            }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: vm.toastMessage)
        .sheet(isPresented: $showSetupSheet) {
            ConnectionSetupSheet(editingProfile: store.currentDevice)
                .environmentObject(store)
                .environmentObject(vm)
        }
        .task {
            Air6SharedStore.clearLegacyWidgetDeviceConfig()
            if !store.hasCompletedSetup {
                // Attempt silent auto-connect first (works if password is empty or saved)
                await vm.connectAndRefreshAll()
                if vm.isConnected {
                    store.hasCompletedSetup = true
                    vm.startPolling(interval: store.refreshIntervalSeconds)
                } else {
                    showSetupSheet = true
                }
            } else {
                vm.startPolling(interval: store.refreshIntervalSeconds)
            }
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active:
                if store.hasCompletedSetup {
                    vm.startPolling(interval: store.refreshIntervalSeconds)
                }
            case .background, .inactive:
                vm.stopPolling()
            @unknown default:
                break
            }
        }
    }
}

// MARK: - Device Connection / Login Setup Sheet

struct ConnectionSetupSheet: View {
    @EnvironmentObject private var store: DeviceStore
    @EnvironmentObject private var vm: Air6ViewModel
    @Environment(\.dismiss) private var dismiss

    let editingProfile: DeviceProfile?
    var isNewDevice: Bool = false

    @State private var name: String = ""
    @State private var baseURL: String = "http://192.168.11.1"
    @State private var username: String = "root"
    @State private var password: String = ""
    @State private var isTesting: Bool = false
    @State private var testResultText: String?
    @State private var testSucceeded: Bool = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 12) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(Color.accentColor.gradient)
                                .frame(width: 44, height: 44)
                            Image(systemName: "wifi.router.fill")
                                .font(.title3)
                                .foregroundStyle(.white)
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text("连接 SoftBank Air6 CPE")
                                .font(.headline)
                            Text("输入 OpenWrt LuCI 地址与管理员密码")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 4)
                }

                Section("设备连接信息") {
                    TextField("备注名称", text: $name)
                    TextField("路由器地址 (如 http://192.168.11.1)", text: $baseURL)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("用户名", text: $username)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    SecureField("LuCI 登录密码（空密码可留空）", text: $password)
                }

                Section {
                    Button {
                        Task { await runTest() }
                    } label: {
                        HStack {
                            if isTesting {
                                ProgressView()
                                    .padding(.trailing, 4)
                            }
                            Text(isTesting ? "正在测试连接..." : "测试连接")
                        }
                    }
                    .disabled(isTesting || baseURL.trimmingCharacters(in: .whitespaces).isEmpty)

                    if let testResultText {
                        Label(testResultText, systemImage: testSucceeded ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                            .font(.footnote)
                            .foregroundStyle(testSucceeded ? .green : .orange)
                    }
                }
            }
            .navigationTitle(isNewDevice ? "添加设备" : "连接配置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存并连接") {
                        Task { await saveAndConnect() }
                    }
                    .fontWeight(.semibold)
                    .disabled(baseURL.trimmingCharacters(in: .whitespaces).isEmpty || isTesting)
                }
            }
            .onAppear {
                if let p = editingProfile, !isNewDevice {
                    name = p.name
                    baseURL = p.baseURL
                    username = p.username
                    password = KeychainHelper.loadPassword(for: p.id)
                } else {
                    name = "SoftBank Air6 CPE"
                    baseURL = "http://192.168.11.1"
                    username = "root"
                    password = ""
                }
            }
        }
    }

    private func runTest() async {
        isTesting = true
        testResultText = nil
        let result = await vm.testConnection(baseURL: baseURL, username: username, password: password)
        isTesting = false
        switch result {
        case .success(let model):
            testSucceeded = true
            testResultText = "连接成功：\(model)"
        case .failure(let err):
            testSucceeded = false
            testResultText = err.localizedDescription
        }
    }

    private func saveAndConnect() async {
        let profile = DeviceProfile(
            id: (isNewDevice ? UUID() : (editingProfile?.id ?? UUID())),
            name: name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "SoftBank Air6 CPE" : name,
            baseURL: baseURL.trimmingCharacters(in: .whitespacesAndNewlines),
            username: username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "root" : username
        )
        store.saveDevice(profile, password: password, select: true)
        store.hasCompletedSetup = true
        await vm.switchDevice(profile, password: password)
        vm.startPolling(interval: store.refreshIntervalSeconds)
        dismiss()
    }
}
