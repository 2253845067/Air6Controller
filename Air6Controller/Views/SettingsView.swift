import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var store: DeviceStore
    @EnvironmentObject private var vm: Air6ViewModel
    @EnvironmentObject private var theme: ThemeSettings
    let onOpenConnectionSetup: () -> Void

    @State private var showAddDevice: Bool = false
    @State private var showRebootAlert: Bool = false
    @State private var showRenameAlert: Bool = false
    @State private var renameText: String = ""

    var body: some View {
        NavigationStack {
            List {
                // Section 1: Today & Monthly Data Usage
                Section("流量汇总") {
                    HStack(spacing: 10) {
                        MetricTile(
                            label: "今日流量",
                            value: Air6Format.bytes(vm.todayTrafficBytes),
                            tint: .blue
                        )
                        MetricTile(
                            label: "本月累计",
                            value: Air6Format.bytes(vm.monthlyTrafficBytes),
                            tint: .indigo
                        )
                    }
                    .listRowInsets(EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12))
                }

                // Section 2: Personalization (Theme, Liquid Aurora, Custom Model Name)
                Section("个性化") {
                    NavigationLink {
                        ThemeSettingsView()
                            .environmentObject(store)
                            .environmentObject(theme)
                    } label: {
                        HStack {
                            Label("主题与液态流光", systemImage: "paintpalette.fill")
                            Spacer()
                            Circle()
                                .fill(theme.accentColor)
                                .frame(width: 16, height: 16)
                        }
                    }

                    Button {
                        renameText = store.currentDevice.name
                        showRenameAlert = true
                    } label: {
                        HStack {
                            Label("自定义机型显示名", systemImage: "pencil")
                                .foregroundStyle(.primary)
                            Spacer()
                            Text(store.currentDevice.name)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                // Section 3: Devices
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
                                        .foregroundStyle(store.currentDevice.id == device.id ? theme.accentColor : .secondary)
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

                // Section 4: Polling
                Section("实时刷新") {
                    Picker("刷新频率", selection: $store.refreshIntervalSeconds) {
                        Text("1 秒（高频）").tag(1.0)
                        Text("2 秒（推荐）").tag(2.0)
                        Text("3 秒").tag(3.0)
                        Text("5 秒（省电）").tag(5.0)
                    }
                    .onChange(of: store.refreshIntervalSeconds) { _, newVal in
                        vm.startPolling(interval: newVal)
                    }
                }

                // Section 5: Widget & Live Activity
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

                // Section 6: System Maintenance
                Section("系统维护") {
                    Button(role: .destructive) {
                        showRebootAlert = true
                    } label: {
                        Label("重启 SoftBank Air6 路由器", systemImage: "power")
                    }
                }

                // Section 7: About
                Section("关于") {
                    InfoKVRow(key: "应用名称", value: "Air6 Controller")
                    InfoKVRow(key: "版本号", value: "1.1.1")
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
            .alert("自定义机型显示名", isPresented: $showRenameAlert) {
                TextField("例如 SoftBank Air6 (A775)", text: $renameText)
                Button("取消", role: .cancel) {}
                Button("保存") {
                    let trimmed = renameText.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !trimmed.isEmpty else { return }
                    var updated = store.currentDevice
                    updated.name = trimmed
                    store.saveDevice(updated, password: store.currentPassword, select: true)
                    vm.showToast("机型名称已更新")
                }
            } message: {
                Text("仅用于本机页面与小组件展示，不会修改路由器主机名。")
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
