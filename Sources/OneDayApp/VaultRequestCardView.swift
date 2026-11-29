import OneDayCore
import OneDayDesign
import SwiftUI

/// iOS 聊天页安全密码卡（对齐 MacVaultRequestCard 与大厂原生交互）：
/// - 优先消费消息行结构化块 `MessageVaultRequest`（零二次请求同步直出）；
/// - 兼容旧存档正文 `[[vreq:...]]` 标记（自动查 `GET /v1/vault/requests/{id}`）；
/// - 密文仅活在卡内 `@State`，点击「安全提交」直传 `POST /v1/vault/requests/{id}/fulfill`
///   并立刻清空内存明文，不进聊天记录，完成后原地收起为状态行。
struct VaultRequestCardView: View {
    @Environment(AppState.self) private var appState

    private let initialBlock: MessageVaultRequest?
    private let requestID: String

    @State private var resolvedBlock: MessageVaultRequest?
    @State private var phase: Phase
    @State private var fieldValues: [String: String] = [:]
    @State private var revealedFields: Set<String> = []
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

    init(block: MessageVaultRequest) {
        self.initialBlock = block
        self.requestID = block.requestID
        self._resolvedBlock = State(initialValue: block)
        self._phase = State(initialValue: Self.phaseFor(status: block.status))
    }

    init(requestID: String) {
        self.initialBlock = nil
        self.requestID = requestID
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
                    title: "凭据请求已处理或已过期"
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
                    pendingCard(block)
                }
            }
        }
        .task(id: requestID) {
            if initialBlock == nil {
                await fetchRequestStatus()
            }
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
                    Text(block.domain.isEmpty ? block.service : "\(block.service) · \(block.domain)")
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

    private func pendingCard(_ request: MessageVaultRequest) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            // 卡片头：钥匙图标 + 标题 + 服务与域名
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Palette.primaryTint)
                    Image(systemName: "key.fill")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Palette.primary)
                }
                .frame(width: 36, height: 36)

                VStack(alignment: .leading, spacing: 2) {
                    Text("请求安全凭证")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Palette.ink)
                    Text(request.domain.isEmpty ? request.service : "\(request.service) · \(request.domain)")
                        .font(.caption)
                        .foregroundStyle(Palette.inkSecondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
            }

            if !request.reason.isEmpty {
                Text(request.reason)
                    .font(.footnote)
                    .foregroundStyle(Palette.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            // 逐字段输入（密文字段默认 SecureField + 显隐切换）
            VStack(alignment: .leading, spacing: 10) {
                ForEach(request.fields, id: \.self) { field in
                    let isSecret = Self.isSecretField(field)
                    let isRevealed = revealedFields.contains(field)
                    VStack(alignment: .leading, spacing: 5) {
                        Text(Self.displayName(for: field))
                            .font(.caption.weight(.medium))
                            .foregroundStyle(Palette.inkSecondary)

                        HStack(spacing: 8) {
                            Group {
                                if isSecret && !isRevealed {
                                    SecureField("输入\(Self.displayName(for: field))", text: binding(for: field))
                                } else {
                                    TextField("输入\(Self.displayName(for: field))", text: binding(for: field))
                                }
                            }
                            .font(.subheadline)
                            .foregroundStyle(Palette.ink)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)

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
                        .padding(.horizontal, 12)
                        .frame(height: 42)
                        .background(Palette.settingsBG, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                    }
                }
            }

            if let errorMessage {
                Text(errorMessage)
                    .font(.caption)
                    .foregroundStyle(Palette.danger)
            }

            // 底部按钮：安全提交 + 拒绝
            HStack(spacing: 10) {
                Button {
                    Haptics.selection()
                    Task { await submit(request: request, decision: "fulfill") }
                } label: {
                    HStack(spacing: 6) {
                        if isSubmitting {
                            ProgressView()
                                .tint(.white)
                                .controlSize(.small)
                        }
                        Text(isSubmitting ? "提交中…" : "安全提交")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 42)
                    .background(
                        canFulfill(request) ? Palette.primary : Palette.inkMuted,
                        in: Capsule()
                    )
                }
                .buttonStyle(.plain)
                .disabled(!canFulfill(request) || isSubmitting)

                Button {
                    Haptics.selection()
                    Task { await submit(request: request, decision: "reject") }
                } label: {
                    Text("拒绝")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Palette.inkSecondary)
                        .frame(width: 72, height: 42)
                        .background(Palette.settingsBG, in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(isSubmitting)
            }

            HStack(spacing: 4) {
                Image(systemName: "lock.shield")
                    .font(.caption2)
                Text("密文直传你的 Hermes 安全凭证库，不写入聊天记录")
                    .font(.caption2)
            }
            .foregroundStyle(Palette.inkMuted)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(Palette.hairline, lineWidth: 0.5)
        }
        .shadow(color: Palette.shadowBase.opacity(0.05), radius: 6, y: 2)
    }

    // MARK: - 字段映射与提交

    private func binding(for field: String) -> Binding<String> {
        Binding(
            get: { fieldValues[field] ?? "" },
            set: { fieldValues[field] = $0 }
        )
    }

    private func canFulfill(_ request: MessageVaultRequest) -> Bool {
        request.fields.allSatisfy { field in
            !(fieldValues[field]?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
        }
    }

    private static func isSecretField(_ field: String) -> Bool {
        let lower = field.lowercased()
        if ["username", "user", "email", "account", "host", "url", "domain", "endpoint", "client_id"].contains(lower) {
            return false
        }
        return true
    }

    private static func displayName(for field: String) -> String {
        switch field.lowercased() {
        case "password", "pass", "pwd": return "密码"
        case "username", "user": return "用户名"
        case "email": return "邮箱"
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

    private struct VaultStatusResponse: Decodable {
        let id: String?
        let requestID: String?
        let service: String?
        let domain: String?
        let reason: String?
        let fields: [String]?
        let status: String?

        enum CodingKeys: String, CodingKey {
            case id, service, domain, reason, fields, status
            case requestID = "request_id"
        }
    }

    private struct VaultFulfillBody: Encodable {
        let decision: String
        let values: [String: String]?
        let username: String?
    }

    private struct VaultFulfillResponse: Decodable {
        let credentialRef: String?
        enum CodingKeys: String, CodingKey {
            case credentialRef = "credential_ref"
        }
    }

    private func fetchRequestStatus() async {
        guard let config = appState.config, let apiKey = appState.apiKey else {
            phase = .gone
            return
        }
        var req = URLRequest(url: config.endpoint("/v1/vault/requests/\(requestID)"))
        req.httpMethod = "GET"
        req.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        do {
            let (data, response) = try await URLSession.shared.data(for: req)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                phase = .gone
                return
            }
            let decoded = try JSONDecoder().decode(VaultStatusResponse.self, from: data)
            let status = decoded.status ?? ""
            let nextPhase = Self.phaseFor(status: status)
            if let service = decoded.service, !service.isEmpty {
                resolvedBlock = MessageVaultRequest(
                    requestID: decoded.requestID ?? decoded.id ?? requestID,
                    service: service,
                    domain: decoded.domain ?? "",
                    reason: decoded.reason ?? "",
                    fields: decoded.fields ?? ["password"],
                    status: status
                )
            }
            phase = nextPhase
        } catch {
            phase = .gone
        }
    }

    private func submit(request: MessageVaultRequest, decision: String) async {
        guard let config = appState.config, let apiKey = appState.apiKey else {
            errorMessage = "当前未连接到 Hermes 服务器。"
            return
        }
        isSubmitting = true
        errorMessage = nil
        defer { isSubmitting = false }

        var req = URLRequest(url: config.endpoint("/v1/vault/requests/\(request.requestID)/fulfill"))
        req.httpMethod = "POST"
        req.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let trimmedValues = fieldValues.mapValues { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        let body = VaultFulfillBody(
            decision: decision,
            values: decision == "fulfill" ? trimmedValues : nil,
            username: decision == "fulfill" ? (trimmedValues["username"] ?? trimmedValues["email"]) : nil
        )

        do {
            req.httpBody = try JSONEncoder().encode(body)
            let (data, response) = try await URLSession.shared.data(for: req)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                errorMessage = "提交失败，请检查网络或确认请求尚未过期。"
                return
            }
            // 提交成功即刻清空内存明文
            fieldValues = [:]
            revealedFields = []
            if decision == "fulfill" {
                let decoded = try? JSONDecoder().decode(VaultFulfillResponse.self, from: data)
                phase = .fulfilled(decoded?.credentialRef ?? "")
                Haptics.success()
            } else {
                phase = .rejected
            }
        } catch {
            errorMessage = "提交没能发出，请稍后重试。"
        }
    }
}
