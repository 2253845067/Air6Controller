import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var store: DeviceStore
    @EnvironmentObject private var vm: Air6ViewModel
    let onOpenConnectionSetup: () -> Void

    @State private var showAddDevice: Bool = false
    @State private var showRebootAlert: Bool = false

    var body: some View {
        NavigationStack {
            List {
                // Section 1: Devices
                Section("设备列表") {
                    ForEach(store.devices) { device in
                        HStack {
                            Button {
                                store.selectDevice(device.id)
                                Task {
                                    await vm.switchDevice(device, password: KeychainHelper.loadPassword(for: device.id))
                                    vm.startPolling(interval: store.refreshIntervalSeconds)
                                }
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: store.currentDevice.id == device.id ? "checkmark.circle.fill" : "circle")
                                        .foregroundStyle(store.currentDevice.id == device.id ? Color.accentColor : .secondary)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(device.name)
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(.primary)
                                        Text("\(device.username)@\(device.displayHost)")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                            Spacer()
                            if store.currentDevice.id == device.id {
                                Button("编辑") {
                                    onOpenConnectionSetup()
                                }
                                .font(.caption)
                                .buttonStyle(.bordered)
                                .controlSize(.mini)
                            }
                        }
                    }
                    .onDelete { offsets in
                        for idx in offsets {
                            store.deleteDevice(store.devices[idx])
                        }
                    }

                    Button {
                        showAddDevice = true
                    } label: {
                        Label("添加新 Air6 / OpenWrt 设备", systemImage: "plus.circle.fill")
                    }
                }

                // Section 2: Polling & Appearance
                Section("监控与外观") {
                    Picker("实时刷新频率", selection: $store.refreshIntervalSeconds) {
                        Text("1 秒（高频）").tag(1.0)
                        Text("2 秒（推荐）").tag(2.0)
                        Text("3 秒").tag(3.0)
                        Text("5 秒（省电）").tag(5.0)
                    }
                    .onChange(of: store.refreshIntervalSeconds) { _, newVal in
                        vm.startPolling(interval: newVal)
                    }

                    Picker("界面外观", selection: $store.appearance) {
                        ForEach(AppAppearance.allCases) { mode in
                            Text(mode.rawValue).tag(mode)
                        }
                    }
                }

                // Section 3: Widget & Live Activity
                Section("桌面小组件与灵动岛") {
                    Button {
                        vm.toggleLiveActivity()
                    } label: {
                        HStack {
                            Label(vm.isLiveActivityRunning ? "停止灵动岛实时活动" : "开启灵动岛实时活动", systemImage: "rectangle.inset.filled.and.person.filled")
                            Spacer()
                            StatusBadge(text: vm.isLiveActivityRunning ? "运行中" : "未开启", color: vm.isLiveActivityRunning ? .green : .secondary)
                        }
                    }

                    Button {
                        vm.forceReloadWidgets()
                    } label: {
                        Label("立即同步刷新桌面小组件", systemImage: "arrow.triangle.2.circlepath")
                    }

                    Text("在主屏幕长按空白处点击「+」，搜索「Air6 Status」即可添加小号或中号实时信号/速率小组件。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                // Section 4: System Maintenance
                Section("系统维护") {
                    Button(role: .destructive) {
                        showRebootAlert = true
                    } label: {
                        Label("重启 SoftBank Air6 路由器", systemImage: "power")
                    }
                }

                // Section 5: About
                Section("关于") {
                    InfoKVRow(key: "应用名称", value: "Air6 Controller")
                    InfoKVRow(key: "版本号", value: "1.0.5")
                    InfoKVRow(key: "适配平台", value: "SoftBank Air6 CPE (OpenWrt + CModem)")
                    InfoKVRow(key: "iOS 兼容", value: "iOS 17.0 – iOS 27+")
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("设置")
            .sheet(isPresented: $showAddDevice) {
                ConnectionSetupSheet(editingProfile: nil, isNewDevice: true)
                    .environmentObject(store)
                    .environmentObject(vm)
            }
            .alert("确认重启路由器？", isPresented: $showRebootAlert) {
                Button("重启", role: .destructive) {
                    Task { await vm.rebootRouter() }
                }
                Button("取消", role: .cancel) {}
            } message: {
                Text("重启后局域网和 5G 蜂窝网络将暂时断开约 45 秒。")
            }
        }
    }
}
