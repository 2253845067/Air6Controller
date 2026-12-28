import SwiftUI

struct SMSView: View {
    @EnvironmentObject private var vm: Air6ViewModel

    @State private var searchText: String = ""
    @State private var showComposeSheet: Bool = false
    @State private var showForwardSheet: Bool = false

    private var filteredThreads: [SMSThread] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        if q.isEmpty { return vm.smsThreads }
        return vm.smsThreads.filter { thread in
            thread.number.localizedCaseInsensitiveContains(q) ||
            thread.messages.contains { $0.displayText.localizedCaseInsensitiveContains(q) }
        }
    }

    var body: some View {
        NavigationStack {
            List {
                if let st = vm.smsStorage {
                    Section {
                        HStack {
                            Label("SIM / 模组短信存储", systemImage: "simcard.fill")
                                .font(.subheadline)
                            Spacer()
                            Text("\(st.used ?? 0) / \(st.total ?? 100)")
                                .font(.subheadline.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                if vm.isLoadingSMS && vm.smsThreads.isEmpty {
                    HStack {
                        Spacer()
                        ProgressView("正在读取短信...")
                            .padding(.vertical, 24)
                        Spacer()
                    }
                } else if filteredThreads.isEmpty {
                    ContentUnavailableView("暂无短信", systemImage: "message", description: Text("下拉刷新以读取 SIM 卡短信"))
                } else {
                    Section("会话 (\(filteredThreads.count))") {
                        ForEach(filteredThreads) { thread in
                            NavigationLink {
                                SMSConversationView(number: thread.number)
                                    .environmentObject(vm)
                            } label: {
                                SMSThreadRow(thread: thread) { code in
                                    UIPasteboard.general.string = code
                                    vm.showToast("已复制验证码 \(code)")
                                }
                            }
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .searchable(text: $searchText, prompt: "搜索号码或短信内容")
            .navigationTitle("短信")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        showForwardSheet = true
                    } label: {
                        Image(systemName: "arrowshape.turn.up.forward.circle")
                    }
                    .accessibilityLabel("短信转发设置")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    HStack(spacing: 12) {
                        Button {
                            Task { await vm.refreshSMS() }
                        } label: {
                            Image(systemName: "arrow.clockwise")
                        }
                        Button {
                            showComposeSheet = true
                        } label: {
                            Image(systemName: "square.and.pencil")
                        }
                    }
                }
            }
            .refreshable {
                await vm.refreshSMS()
            }
            .task {
                if vm.smsMessages.isEmpty {
                    await vm.refreshSMS()
                }
            }
            .sheet(isPresented: $showComposeSheet) {
                ComposeSMSSheet()
                    .environmentObject(vm)
            }
            .sheet(isPresented: $showForwardSheet) {
                SMSForwardSettingsSheet()
                    .environmentObject(vm)
            }
        }
    }
}

// MARK: - Thread Row with One-Tap OTP Extraction

private struct SMSThreadRow: View {
    let thread: SMSThread
    let onCopyOTP: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                if thread.unreadCount > 0 {
                    Circle()
                        .fill(Color.accentColor)
                        .frame(width: 8, height: 8)
                }
                Text(thread.number)
                    .font(.headline)
                Spacer()
                Text(thread.latest?.time ?? "")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            Text(thread.latest?.displayText ?? "")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(2)

            if let text = thread.latest?.displayText, let otp = Air6Format.extractOTPCode(from: text) {
                Button {
                    onCopyOTP(otp)
                } label: {
                    Label("复制验证码 \(otp)", systemImage: "doc.on.doc.fill")
                        .font(.caption.weight(.semibold))
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
                .tint(.blue)
            }
        }
        .padding(.vertical, 4)
    }
}

// MARK: - Conversation Detail View

struct SMSConversationView: View {
    @EnvironmentObject private var vm: Air6ViewModel
    let number: String

    @State private var replyText: String = ""
    @State private var isSending: Bool = false
    @State private var pendingAction: PendingConfirmAction?

    private var messages: [SMSMessageItem] {
        vm.smsMessages
            .filter { $0.displayNumber == number }
            .sorted { ($0.time ?? "") < ($1.time ?? "") }
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                LazyVStack(spacing: 12) {
                    ForEach(messages) { msg in
                        VStack(alignment: msg.isOutgoing ? .trailing : .leading, spacing: 4) {
                            Text(msg.time ?? "")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .center)

                            HStack {
                                if msg.isOutgoing { Spacer(minLength: 48) }
                                VStack(alignment: .leading, spacing: 6) {
                                    Text(msg.displayText)
                                        .font(.body)
                                        .foregroundStyle(msg.isOutgoing ? .white : .primary)
                                        .textSelection(.enabled)

                                    if !msg.isOutgoing, let otp = Air6Format.extractOTPCode(from: msg.displayText) {
                                        Button {
                                            UIPasteboard.general.string = otp
                                            vm.showToast("已复制验证码 \(otp)")
                                        } label: {
                                            Label("复制验证码 \(otp)", systemImage: "doc.on.doc")
                                                .font(.caption.weight(.semibold))
                                        }
                                        .buttonStyle(.borderedProminent)
                                        .controlSize(.mini)
                                    }
                                }
                                .padding(12)
                                .background(
                                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                                        .fill(msg.isOutgoing ? Color.accentColor : Color(uiColor: .secondarySystemGroupedBackground))
                                )
                                .contextMenu {
                                    Button {
                                        UIPasteboard.general.string = msg.displayText
                                        vm.showToast("已复制全文")
                                    } label: {
                                        Label("复制内容", systemImage: "doc.on.doc")
                                    }
                                    if !msg.allDeleteIndexes.isEmpty {
                                        Button(role: .destructive) {
                                            pendingAction = PendingConfirmAction(
                                                title: "确认删除此短信？",
                                                message: "将从 SIM 卡 / 模组存储中永久删除该短信，无法恢复。",
                                                confirmLabel: "删除",
                                                isDestructive: true
                                            ) {
                                                await vm.deleteSMS(msg)
                                            }
                                        } label: {
                                            Label("删除此短信", systemImage: "trash")
                                        }
                                    }
                                }
                                if !msg.isOutgoing { Spacer(minLength: 48) }
                            }
                        }
                        .task {
                            await vm.markSMSRead(msg)
                        }
                    }
                }
                .padding(16)
            }
            .background(Color(uiColor: .systemGroupedBackground))

            Divider()

            HStack(spacing: 10) {
                TextField("输入回复内容...", text: $replyText, axis: .vertical)
                    .lineLimit(1...4)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))

                Button {
                    let text = replyText.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !text.isEmpty else { return }
                    pendingAction = PendingConfirmAction(
                        title: "确认发送短信？",
                        message: "收件人：\(number)\n内容：\(text)",
                        confirmLabel: "发送"
                    ) {
                        isSending = true
                        if await vm.sendSMS(number: number, text: text) {
                            replyText = ""
                        }
                        isSending = false
                    }
                } label: {
                    if isSending {
                        ProgressView()
                    } else {
                        Image(systemName: "arrow.up.circle.fill")
                            .font(.title2)
                    }
                }
                .disabled(isSending || replyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(.bar)
        }
        .navigationTitle(number)
        .navigationBarTitleDisplayMode(.inline)
        .confirmPendingAction($pendingAction)
    }
}

// MARK: - Compose New SMS Sheet

struct ComposeSMSSheet: View {
    @EnvironmentObject private var vm: Air6ViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var number: String = ""
    @State private var text: String = ""
    @State private var isSending: Bool = false
    @State private var showSendConfirm: Bool = false

    var body: some View {
        NavigationStack {
            Form {
                Section("收件人") {
                    TextField("手机号码（如 10010 / 10086）", text: $number)
                        .keyboardType(.phonePad)
                }
                Section("短信内容") {
                    TextEditor(text: $text)
                        .frame(minHeight: 120)
                }
            }
            .navigationTitle("新建短信")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isSending ? "发送中..." : "发送") {
                        showSendConfirm = true
                    }
                    .disabled(isSending || number.trimmingCharacters(in: .whitespaces).isEmpty || text.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .alert("确认发送新短信？", isPresented: $showSendConfirm) {
                Button("取消", role: .cancel) {}
                Button("确认发送") {
                    Task {
                        isSending = true
                        let ok = await vm.sendSMS(
                            number: number.trimmingCharacters(in: .whitespacesAndNewlines),
                            text: text.trimmingCharacters(in: .whitespacesAndNewlines)
                        )
                        isSending = false
                        if ok { dismiss() }
                    }
                }
            } message: {
                Text("将通过路由器 SIM 卡向「\(number.trimmingCharacters(in: .whitespacesAndNewlines))」发送短信，运营商可能收取短信费。")
            }
        }
    }
}

// MARK: - SMS Forward Settings Sheet

struct SMSForwardSettingsSheet: View {
    @EnvironmentObject private var vm: Air6ViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var config: SMSForwardConfig = SMSForwardConfig()
    @State private var isSaving: Bool = false
    @State private var showSaveConfirm: Bool = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Server酱推送") {
                    Toggle("启用 Server酱转发", isOn: Binding(
                        get: { config.serverchanEnable ?? false },
                        set: { config.serverchanEnable = $0 }
                    ))
                    TextField("SendKey", text: Binding(
                        get: { config.serverchanSendkey ?? "" },
                        set: { config.serverchanSendkey = $0 }
                    ))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                }

                Section("短信转号") {
                    Toggle("启用短信转发至手机", isOn: Binding(
                        get: { config.forwardEnable ?? false },
                        set: { config.forwardEnable = $0 }
                    ))
                    TextField("目标手机号", text: Binding(
                        get: { config.forwardNumber ?? "" },
                        set: { config.forwardNumber = $0 }
                    ))
                    .keyboardType(.phonePad)
                }

                Section("邮件转发 (SMTP)") {
                    Toggle("启用邮件转发", isOn: Binding(
                        get: { config.emailEnable ?? false },
                        set: { config.emailEnable = $0 }
                    ))
                    TextField("SMTP 服务器（如 smtp.qq.com）", text: Binding(
                        get: { config.emailSmtpServer ?? "" },
                        set: { config.emailSmtpServer = $0 }
                    ))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()

                    HStack {
                        Text("SMTP 端口")
                        Spacer()
                        TextField("587", value: Binding(
                            get: { config.emailSmtpPort ?? 587 },
                            set: { config.emailSmtpPort = $0 }
                        ), format: .number)
                        .keyboardType(.numberPad)
                        .multilineTextAlignment(.trailing)
                        .frame(width: 90)
                    }

                    Picker("加密方式", selection: Binding(
                        get: { config.emailSmtpSecurity ?? "starttls" },
                        set: { config.emailSmtpSecurity = $0 }
                    )) {
                        Text("STARTTLS").tag("starttls")
                        Text("SSL / TLS").tag("ssl")
                        Text("无加密").tag("none")
                    }

                    TextField("SMTP 用户名", text: Binding(
                        get: { config.emailSmtpUser ?? "" },
                        set: { config.emailSmtpUser = $0 }
                    ))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()

                    SecureField("SMTP 授权码 / 密码", text: Binding(
                        get: { config.emailSmtpPassword ?? "" },
                        set: { config.emailSmtpPassword = $0 }
                    ))

                    TextField("发件箱", text: Binding(
                        get: { config.emailFrom ?? "" },
                        set: { config.emailFrom = $0 }
                    ))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()

                    TextField("收件箱", text: Binding(
                        get: { config.emailTo ?? "" },
                        set: { config.emailTo = $0 }
                    ))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()

                    TextField("邮件主题", text: Binding(
                        get: { config.emailSubject ?? "CModem SMS" },
                        set: { config.emailSubject = $0 }
                    ))
                }

                Section("SIM 存储清理策略") {
                    Stepper(
                        "触发清理阈值：\(config.cleanupThreshold ?? 90)%",
                        value: Binding(
                            get: { config.cleanupThreshold ?? 90 },
                            set: { config.cleanupThreshold = $0 }
                        ),
                        in: 50...100,
                        step: 5
                    )
                    Stepper(
                        "清理后保留条数：\(config.cleanupKeep ?? 20) 条",
                        value: Binding(
                            get: { config.cleanupKeep ?? 20 },
                            set: { config.cleanupKeep = $0 }
                        ),
                        in: 0...80,
                        step: 5
                    )
                }
            }
            .navigationTitle("短信转发设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isSaving ? "保存中..." : "保存") {
                        showSaveConfirm = true
                    }
                    .disabled(isSaving)
                }
            }
            .alert("确认保存短信转发设置？", isPresented: $showSaveConfirm) {
                Button("取消", role: .cancel) {}
                Button("确认保存") {
                    Task {
                        isSaving = true
                        if await vm.saveSMSForward(config) {
                            dismiss()
                        }
                        isSaving = false
                    }
                }
            } message: {
                Text("将把新的短信转发配置写入 SoftBank Air6 路由器。")
            }
            .onAppear {
                if let existing = vm.smsForwardConfig {
                    config = existing
                }
            }
        }
    }
}
