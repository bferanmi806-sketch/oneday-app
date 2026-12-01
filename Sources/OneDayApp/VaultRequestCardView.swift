import OneDayCore
import OneDayDesign
import SwiftUI

/// iOS 聊天页安全密码卡（两段式，对齐大厂「安全存储」）：
/// - 行内精简卡：盾牌锁 +「安全存储」+ 登录域名 +「添加」；
/// - 点「添加」弹出底栏「安全凭证存储库」填账号/密码；
/// - 优先消费消息行结构化块 `MessageVaultRequest`；
/// - 兼容旧存档正文 `[[vreq:...]]`（自动查
///   `GET /v1/vault/requests/{id}`）；
/// - 密文仅活在 sheet 内 `@State`，点 Enter 直传
///   `POST /v1/vault/requests/{id}/fulfill` 并立刻清
///   空内存明文，不进聊天记录，完成后原地收起为状态行。
struct VaultRequestCardView: View {
    @Environment(AppState.self) private var appState

    private let initialBlock: MessageVaultRequest?
    private let requestID: String
    private let onFulfilled: ((_ service: String, _ envKeys: [String]) -> Void)?

    @State private var resolvedBlock: MessageVaultRequest?
    @State private var phase: Phase
    @State private var showSheet = false
    @State private var fieldValues: [String: String] = [:]
    @State private var revealedFields: Set<String> = []
    @State private var saveToVault = true
    @State private var isSubmitting = false
    @State private var errorMessage: String?

    enum Phase: Equatable {
        case loading
        case pending
        case fulfilled(String)
        case rejected
        case expired
        case gone
    }

    init(
        block: MessageVaultRequest,
        onFulfilled: ((_ service: String, _ envKeys: [String]) -> Void)? = nil
    ) {
        self.initialBlock = block
        self.requestID = block.requestID
        self.onFulfilled = onFulfilled
        self._resolvedBlock = State(initialValue: block)
        self._phase = State(initialValue: Self.phaseFor(status: block.status))
    }

    init(
        requestID: String,
        onFulfilled: ((_ service: String, _ envKeys: [String]) -> Void)? = nil
    ) {
        self.initialBlock = nil
        self.requestID = requestID
        self.onFulfilled = onFulfilled
        self._resolvedBlock = State(initialValue: nil)
        self._phase = State(initialValue: .loading)
    }

    var body: some View {
        Group {
            switch phase {
            case .loading:
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("正在读取安全凭证请求…")
                        .font(.footnote)
                        .foregroundStyle(Palette.inkSecondary)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Palette.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(Palette.hairline, lineWidth: 0.5)
                }

            case .gone:
                statusCard(
                    symbol: "lock.slash",
                    color: Palette.inkSecondary,
                    title: goneStatusTitle
                )

            case .fulfilled(let ref):
                statusCard(
                    symbol: "checkmark.shield.fill",
                    color: Palette.success,
                    title: ref.isEmpty ? "凭据已安全提供" : "凭据已安全提供（\(ref)）"
                )

            case .rejected:
                statusCard(
                    symbol: "xmark.circle.fill",
                    color: Palette.inkSecondary,
                    title: "已拒绝提供凭据"
                )

            case .expired:
                statusCard(
                    symbol: "clock.fill",
                    color: Palette.warning,
                    title: "凭据请求已过期"
                )

            case .pending:
                if let block = resolvedBlock {
                    pendingTeaser(block)
                } else {
                    // 无元数据时不许留空气隙——回落加载态
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text("正在读取安全凭证请求…")
                            .font(.footnote)
                            .foregroundStyle(Palette.inkSecondary)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Palette.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(Palette.hairline, lineWidth: 0.5)
                    }
                }
            }
        }
        .task(id: requestID) {
            if let block = initialBlock {
                VaultRequestStatusStore.shared.record(
                    id: requestID, .loaded(block)
                )
            } else {
                await fetchRequestStatus()
            }
        }
        .sheet(isPresented: $showSheet) {
            if let block = resolvedBlock {
                VaultCredentialSheet(
                    request: block,
                    fieldValues: $fieldValues,
                    revealedFields: $revealedFields,
                    saveToVault: $saveToVault,
                    isSubmitting: isSubmitting,
                    errorMessage: errorMessage,
                    onCancel: {
                        errorMessage = nil
                        showSheet = false
                    },
                    onEnter: {
                        Task {
                            await submit(request: block, decision: "fulfill")
                            if case .fulfilled = phase {
                                showSheet = false
                            }
                        }
                    }
                )
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
            }
        }
        .onChange(of: showSheet) { _, open in
            if open {
                seedDefaultFields()
                errorMessage = nil
            }
        }
    }

    // MARK: - 行内呈现

    /// 硬闸文案：404＝号不存在（常见于模型瞎写标记）；
    /// 其他失败＝通用已处理/过期
    private var goneStatusTitle: String {
        switch VaultRequestStatusStore.shared.result(for: requestID) {
        case .missing:
            return "找不到该凭据请求"
        case .failed:
            return "凭据请求暂时无法读取"
        default:
            return "凭据请求已处理或已过期"
        }
    }

    private func statusCard(symbol: String, color: Color, title: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(color)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Palette.ink)
                if let block = resolvedBlock {
                    Text(Self.loginSubtitle(for: block))
                        .font(.caption)
                        .foregroundStyle(Palette.inkSecondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 4)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Palette.hairline, lineWidth: 0.5)
        }
    }

    /// 精简预览卡：点「添加」再开底栏填密
    private func pendingTeaser(_ request: MessageVaultRequest) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color.white.opacity(0.18))
                    Image(systemName: "lock.shield.fill")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(.white)
                }
                .frame(width: 40, height: 40)

                VStack(alignment: .leading, spacing: 3) {
                    Text("安全存储")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.white)
                    Text(Self.loginSubtitle(for: request))
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.78))
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
            }

            Button {
                Haptics.selection()
                showSheet = true
            } label: {
                Text("添加")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Palette.ink)
                    .frame(maxWidth: .infinity)
                    .frame(height: 44)
                    .background(.white, in: Capsule())
            }
            .buttonStyle(.plain)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            Color(red: 0.12, green: 0.38, blue: 0.34),
                            Color(red: 0.08, green: 0.28, blue: 0.26),
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
        )
    }

    // MARK: - 字段与提交

    private func seedDefaultFields() {
        guard let request = resolvedBlock else { return }
        for field in request.fields where fieldValues[field] == nil {
            fieldValues[field] = ""
        }
    }

    private func canFulfill(_ request: MessageVaultRequest) -> Bool {
        request.fields.allSatisfy { field in
            !(fieldValues[field]?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
        }
    }

    static func loginSubtitle(for request: MessageVaultRequest) -> String {
        let host = displayHost(for: request)
        if host.isEmpty {
            return request.service.isEmpty ? "请求安全凭证" : "登录 \(request.service)"
        }
        return "登录 \(host)"
    }

    static func displayHost(for request: MessageVaultRequest) -> String {
        let raw = request.domain.trimmingCharacters(in: .whitespacesAndNewlines)
        if !raw.isEmpty { return stripScheme(raw) }
        let service = request.service.trimmingCharacters(in: .whitespacesAndNewlines)
        if service.contains(".") { return stripScheme(service) }
        return service
    }

    static func displayURL(for request: MessageVaultRequest) -> String {
        let host = displayHost(for: request)
        guard !host.isEmpty else { return "" }
        if host.hasPrefix("http://") || host.hasPrefix("https://") {
            return host
        }
        return "https://\(host)"
    }

    private static func stripScheme(_ value: String) -> String {
        var s = value
        for prefix in ["https://", "http://"] {
            if s.lowercased().hasPrefix(prefix) {
                s = String(s.dropFirst(prefix.count))
            }
        }
        return s.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    }

    static func isSecretField(_ field: String) -> Bool {
        let lower = field.lowercased()
        if ["username", "user", "email", "account", "host", "url", "domain", "endpoint", "client_id"].contains(lower) {
            return false
        }
        return true
    }

    static func placeholder(for field: String) -> String {
        switch field.lowercased() {
        case "password", "pass", "pwd": return "密码"
        case "username", "user", "account": return "账号或邮箱"
        case "email": return "账号或邮箱"
        case "api_key", "apikey": return "API Key"
        case "token", "access_token": return "访问令牌"
        case "secret", "api_secret", "client_secret": return "密钥"
        case "client_id": return "Client ID"
        case "otp", "totp", "code": return "验证码"
        default: return field
        }
    }

    private static func phaseFor(status: String) -> Phase {
        switch status.lowercased() {
        case "pending": return .pending
        case "fulfilled", "submitted": return .fulfilled("")
        case "rejected", "denied": return .rejected
        case "expired": return .expired
        default: return .gone
        }
    }

    /// 凭据提交成功通知（仅含环境变量名，绝不携带明文密码）
    static let vaultFulfilledNotification = Notification.Name("OneDayVaultCredentialFulfilled")

    private static func fulfilledDefaultsKey(for id: String) -> String {
        "native.vreq.fulfilled.\(id)"
    }

    private static func envPrefix(for request: MessageVaultRequest) -> String {
        let raw = !request.service.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? request.service
            : request.domain
        let cleaned = raw
            .uppercased()
            .map { ($0.isLetter || $0.isNumber) ? $0 : Character("_") }
        let collapsed = String(cleaned)
            .split(separator: "_", omittingEmptySubsequences: true)
            .joined(separator: "_")
        return collapsed.isEmpty ? "ONEDAY_SECRET" : collapsed
    }

    private static func envKey(prefix: String, field: String) -> String {
        let f = field
            .uppercased()
            .map { ($0.isLetter || $0.isNumber) ? $0 : Character("_") }
        let cleanField = String(f)
            .split(separator: "_", omittingEmptySubsequences: true)
            .joined(separator: "_")
        if cleanField.isEmpty { return prefix }
        if prefix.hasSuffix("_\(cleanField)") || prefix == cleanField {
            return prefix
        }
        return "\(prefix)_\(cleanField)"
    }

    /// 纯原生解析凭据请求：零 `/v1/vault/requests/*` 404 调用
    private func fetchRequestStatus() async {
        // 1. 优先解析纯原生自包含 JSON 标记 `[[vreq:{...}]]`
        if let inline = VaultRequestMarker.parseInlinePayload(requestID) {
            let effectiveID = inline.id ?? requestID
            let fields = (inline.fields?.isEmpty == false)
                ? inline.fields!
                : ["username", "password"]
            let block = MessageVaultRequest(
                requestID: effectiveID,
                service: inline.service.isEmpty ? "安全凭证" : inline.service,
                domain: inline.domain ?? "",
                reason: inline.reason ?? "",
                fields: fields,
                status: "pending"
            )
            resolvedBlock = block
            if let savedRef = UserDefaults.standard.string(
                forKey: Self.fulfilledDefaultsKey(for: effectiveID)
            ), !savedRef.isEmpty {
                phase = .fulfilled(savedRef)
            } else {
                phase = .pending
            }
            VaultRequestStatusStore.shared.record(id: requestID, .loaded(block))
            return
        }

        // 2. 兼容历史消息中的旧标记 `[[vreq:vreq_...]]`：本地状态回读或直接开放安全录入
        if let savedRef = UserDefaults.standard.string(
            forKey: Self.fulfilledDefaultsKey(for: requestID)
        ), !savedRef.isEmpty {
            let block = MessageVaultRequest(
                requestID: requestID,
                service: "安全凭证",
                domain: "",
                reason: "",
                fields: ["username", "password"],
                status: "fulfilled"
            )
            resolvedBlock = block
            phase = .fulfilled(savedRef)
            VaultRequestStatusStore.shared.record(id: requestID, .loaded(block))
            return
        }

        let fallbackBlock = MessageVaultRequest(
            requestID: requestID,
            service: "安全凭证",
            domain: "",
            reason: "通过 Hermes 原生环境变量安全写入",
            fields: ["username", "password"],
            status: "pending"
        )
        resolvedBlock = fallbackBlock
        phase = .pending
        VaultRequestStatusStore.shared.record(id: requestID, .loaded(fallbackBlock))
    }

    /// 纯原生提交：直接写入 Hermes 原生 `PUT /api/env`（~/.hermes/.env），可选镜像至 iOS Keychain，
    /// 立刻清空内存明文，绝不把任何明文密码写入聊天记录。
    private func submit(request: MessageVaultRequest, decision: String) async {
        guard decision != "fulfill" || canFulfill(request) else {
            errorMessage = "请填写完整凭证。"
            return
        }
        guard appState.config != nil else {
            errorMessage = "当前未连接到 Hermes 服务器。"
            return
        }
        isSubmitting = true
        errorMessage = nil
        defer { isSubmitting = false }

        if decision != "fulfill" {
            fieldValues = [:]
            revealedFields = []
            phase = .rejected
            return
        }

        let trimmedValues = fieldValues.mapValues {
            $0.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let inlinePrefix = VaultRequestMarker.parseInlinePayload(requestID)?.envPrefix?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let prefix = (inlinePrefix?.isEmpty == false)
            ? inlinePrefix!.uppercased()
            : Self.envPrefix(for: request)

        var writtenKeys: [String] = []
        do {
            for field in request.fields {
                guard let val = trimmedValues[field], !val.isEmpty else { continue }
                let envKey = Self.envKey(prefix: prefix, field: field)
                try await appState.performAdmin { client, config in
                    try await client.setEnvVar(config: config, key: envKey, value: val)
                }
                if saveToVault {
                    KeychainStore.save(val, account: "vault.\(envKey)")
                }
                writtenKeys.append(envKey)
            }
            // 立刻清空内存明文
            fieldValues = [:]
            revealedFields = []
            let ref = writtenKeys.joined(separator: ", ")
            UserDefaults.standard.set(
                ref, forKey: Self.fulfilledDefaultsKey(for: request.requestID)
            )
            phase = .fulfilled(ref)
            Haptics.success()
            NotificationCenter.default.post(
                name: Self.vaultFulfilledNotification,
                object: nil,
                userInfo: [
                    "requestID": request.requestID,
                    "service": request.service,
                    "envKeys": writtenKeys,
                ]
            )
            if !writtenKeys.isEmpty {
                onFulfilled?(request.service, writtenKeys)
            }
        } catch {
            errorMessage = (error as? HermesError)?.userMessage
                ?? "写入 Hermes 环境变量失败，请检查网络连接后重试。"
        }
    }
}

// MARK: - 底栏「安全凭证存储库」

private struct VaultCredentialSheet: View {
    let request: MessageVaultRequest
    @Binding var fieldValues: [String: String]
    @Binding var revealedFields: Set<String>
    @Binding var saveToVault: Bool
    let isSubmitting: Bool
    let errorMessage: String?
    let onCancel: () -> Void
    let onEnter: () -> Void

    private var urlText: String {
        VaultRequestCardView.displayURL(for: request)
    }

    private var canEnter: Bool {
        request.fields.allSatisfy { field in
            !(fieldValues[field]?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    VStack(spacing: 8) {
                        Image(systemName: "lock.shield.fill")
                            .font(.system(size: 36, weight: .semibold))
                            .foregroundStyle(Palette.primary)
                        Text("安全凭证存储库")
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(Palette.ink)
                        Text("请输入密码")
                            .font(.subheadline)
                            .foregroundStyle(Palette.inkSecondary)
                    }
                    .padding(.top, 8)

                    VStack(spacing: 10) {
                        if !urlText.isEmpty {
                            readOnlyField(urlText)
                        }

                        ForEach(request.fields, id: \.self) { field in
                            editableField(field)
                        }
                    }

                    Button {
                        saveToVault.toggle()
                        Haptics.selection()
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: saveToVault
                                  ? "checkmark.square.fill" : "square")
                                .font(.system(size: 20, weight: .medium))
                                .foregroundStyle(
                                    saveToVault ? Palette.primary : Palette.inkMuted
                                )
                            Text("保存到安全凭证存储库")
                                .font(.subheadline)
                                .foregroundStyle(Palette.ink)
                            Spacer(minLength: 0)
                        }
                    }
                    .buttonStyle(.plain)

                    if let errorMessage {
                        Text(errorMessage)
                            .font(.caption)
                            .foregroundStyle(Palette.danger)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    Button {
                        Haptics.selection()
                        onEnter()
                    } label: {
                        HStack(spacing: 8) {
                            if isSubmitting {
                                ProgressView()
                                    .tint(.white)
                                    .controlSize(.small)
                            }
                            Text(isSubmitting ? "提交中…" : "Enter")
                                .font(.body.weight(.semibold))
                                .foregroundStyle(.white)
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: 50)
                        .background(
                            (canEnter && !isSubmitting)
                                ? Palette.primary : Palette.inkMuted,
                            in: RoundedRectangle(
                                cornerRadius: 14, style: .continuous
                            )
                        )
                    }
                    .buttonStyle(.plain)
                    .disabled(!canEnter || isSubmitting)

                    Button("取消", action: onCancel)
                        .font(.body)
                        .foregroundStyle(Palette.inkSecondary)
                        .disabled(isSubmitting)
                        .padding(.bottom, 8)
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 12)
            }
            .background(Palette.surface)
            .toolbar(.hidden, for: .navigationBar)
        }
        .interactiveDismissDisabled(isSubmitting)
    }

    private func readOnlyField(_ text: String) -> some View {
        Text(text)
            .font(.subheadline)
            .foregroundStyle(Palette.ink)
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 14)
            .frame(height: 48)
            .background(
                Palette.settingsBG,
                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
            )
    }

    private func editableField(_ field: String) -> some View {
        let isSecret = VaultRequestCardView.isSecretField(field)
        let isRevealed = revealedFields.contains(field)
        return HStack(spacing: 8) {
            Group {
                if isSecret && !isRevealed {
                    SecureField(
                        VaultRequestCardView.placeholder(for: field),
                        text: binding(for: field)
                    )
                } else {
                    TextField(
                        VaultRequestCardView.placeholder(for: field),
                        text: binding(for: field)
                    )
                }
            }
            .font(.subheadline)
            .foregroundStyle(Palette.ink)
            .autocorrectionDisabled()
            .textInputAutocapitalization(.never)
            .textContentType(isSecret ? .password : .username)

            if isSecret {
                Button {
                    if isRevealed {
                        revealedFields.remove(field)
                    } else {
                        revealedFields.insert(field)
                    }
                } label: {
                    Image(systemName: isRevealed ? "eye.slash" : "eye")
                        .font(.caption)
                        .foregroundStyle(Palette.inkMuted)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 48)
        .background(
            Palette.settingsBG,
            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
        )
    }

    private func binding(for field: String) -> Binding<String> {
        Binding(
            get: { fieldValues[field] ?? "" },
            set: { fieldValues[field] = $0 }
        )
    }
}
