import CryptoKit
import Foundation
import OneDayCore

/// 伴生探测结果（纯原生 Hermes 模式下恒定返回 .missing，保留类型以兼容调用方）
enum CompanionProbe: Sendable {
    case detected(CompanionInfo)
    case missing
    case unreadable(Int)
    case unreachable
}

/// 纯原生 Hermes 云电脑与远程主机管理客户端（零伴生桥，零 /v1/front/* 404）：
/// - 主机列表与元数据持久化于 Hermes 工作区 `oneday/computers.json`（原生 `/api/files` 读写，多端同步）
/// - 托管云电脑（Simular Box）：原生 `PUT /api/env` 写入 `MCP_BOX_API_KEY` + 原生 `POST /api/mcp/servers` 注册 `simular_box` MCP + Keychain 镜像 + `BoxBridgeClient` 直连 MCP 验活
/// - 自建 VPS / NAT / Tailscale SSH 主机：本机 CryptoKit 生成 Ed25519 OpenSSH 密钥对 + 原生 `/api/files` 落盘私钥 + 原生 `PUT /api/config` 写入 `terminal.*` SSH 后端配置
final class CompanionFrontClient: @unchecked Sendable {
    private let hermes: HermesClient
    private let boxBridge = BoxBridgeClient()

    private static let computersRelativePath = "oneday/computers.json"
    private static let defaultSimularMCPURL = "https://mcp.box.simular.ai/mcp"
    private static let boxEnvKey = "MCP_BOX_API_KEY"
    private static let boxMCPName = "simular_box"

    init(hermes: HermesClient = HermesClient()) {
        self.hermes = hermes
    }

    // MARK: - 伴生探测（纯原生模式恒为 missing）

    func probeCompanion(config: ServerConfig) async -> CompanionProbe {
        .missing
    }

    func gatewayChannels(config: ServerConfig) async -> GatewayChannelsFace {
        .faceMissing
    }

    // MARK: - 工作区 JSON 读写（oneday/computers.json）

    private func workspaceRoot(config: ServerConfig) async throws -> String {
        do {
            return try await HermesWorkspaceRoot.resolve(using: hermes, config: config)
        } catch let err as HermesError {
            throw mapError(err)
        } catch {
            throw OneDayBridgeError.failed(error.localizedDescription)
        }
    }

    private func fullPath(root: String, relative: String) -> String {
        let clean = relative.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        return root.isEmpty ? clean : "\(root)/\(clean)"
    }

    private func loadStoredConnections(config: ServerConfig) async throws -> [CompanionConnection] {
        let root = try await workspaceRoot(config: config)
        let path = fullPath(root: root, relative: Self.computersRelativePath)
        if let data = try? await hermes.fileData(config: config, path: path),
           let decoded = try? JSONDecoder().decode([CompanionConnection].self, from: data),
           !decoded.isEmpty {
            return decoded
        }
        return [defaultBoxConnection()]
    }

    private func saveStoredConnections(
        config: ServerConfig, connections: [CompanionConnection]
    ) async throws {
        let root = try await workspaceRoot(config: config)
        let path = fullPath(root: root, relative: Self.computersRelativePath)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(connections)
        let dataURL = "data:application/json;base64,\(data.base64EncodedString())"
        do {
            try await hermes.uploadFile(
                config: config,
                path: path,
                dataURL: dataURL,
                overwrite: true
            )
        } catch let err as HermesError {
            throw mapError(err)
        } catch {
            throw OneDayBridgeError.failed(error.localizedDescription)
        }
    }

    private func defaultBoxConnection() -> CompanionConnection {
        let hasLocalKey = !(KeychainStore.read(account: "box.mcp.key")?.isEmpty ?? true)
        return CompanionConnection(
            id: "box",
            kind: "cloud_computer",
            provider: "simular_box",
            name: "托管云电脑",
            configured: hasLocalKey,
            lastVerify: nil,
            effective: hasLocalKey ? "已连接" : nil,
            note: "直连 Simular Box MCP，支持实时桌面预览与全屏接管。",
            meta: .init(mcpUrl: Self.defaultSimularMCPURL)
        )
    }

    private func mapError(_ error: HermesError) -> OneDayBridgeError {
        switch error {
        case .apiKeyRejected, .sessionExpired:
            return .unauthorized
        default:
            return .failed(error.userMessage)
        }
    }

    // MARK: - 连接记录（纯原生列表 + 自动发现原生 MCP / SSH 配置）

    func connections(config: ServerConfig) async throws -> [CompanionConnection] {
        var list = try await loadStoredConnections(config: config)
        if !list.contains(where: { $0.id == "box" || $0.provider == "simular_box" }) {
            list.insert(defaultBoxConnection(), at: 0)
        }

        // 若服务端已注册 simular_box MCP 或环境变量已有 MCP_BOX_API_KEY，自动回填 configured 状态
        let mcpList = (try? await hermes.mcpServers(config: config)) ?? []
        let hasSimularMCP = mcpList.contains { $0.name == Self.boxMCPName && $0.enabled }
        let hasLocalKey = !(KeychainStore.read(account: "box.mcp.key")?.isEmpty ?? true)
        if let idx = list.firstIndex(where: { $0.provider == "simular_box" }) {
            if hasSimularMCP || hasLocalKey {
                list[idx].configured = true
                if list[idx].effective == nil {
                    list[idx].effective = "已连接"
                }
            }
        }
        return list
    }

    @discardableResult
    func createConnection(
        config: ServerConfig, provider: String, name: String, osType: String? = nil
    ) async throws -> (connection: CompanionConnection, pairing: ReverseNodePairing?) {
        var list = try await loadStoredConnections(config: config)
        let normalizedProvider = provider == "reverse_node" ? "vps_ssh" : provider
        let id = "\(normalizedProvider)-\(Int(Date().timeIntervalSince1970))"
        let note: String? = provider == "reverse_node"
            ? "内网主机请先在目标机安装 Tailscale 获取 100.x 内网地址，再通过标准 SSH 接入。"
            : nil
        let created = CompanionConnection(
            id: id,
            kind: "cloud_computer",
            provider: normalizedProvider,
            name: name,
            configured: false,
            lastVerify: nil,
            effective: nil,
            note: note,
            meta: .init(
                port: 22,
                username: osType == "windows" ? "Administrator" : "root",
                osType: osType ?? "linux",
                authType: "ssh_key",
                mcpUrl: normalizedProvider == "simular_box" ? Self.defaultSimularMCPURL : nil
            )
        )
        list.append(created)
        try await saveStoredConnections(config: config, connections: list)
        return (created, nil)
    }

    // MARK: - 凭据回读（原生 POST /api/env/reveal + Keychain 兜底）

    func fetchCredential(
        config: ServerConfig, id: String
    ) async throws -> BoxCredentialPayload {
        let list = (try? await loadStoredConnections(config: config)) ?? []
        let savedMcpUrl = list.first(where: { $0.id == id })?.meta?.mcpUrl
            ?? UserDefaults.standard.string(forKey: "box.mcp.url")
            ?? Self.defaultSimularMCPURL

        if let revealed = try? await hermes.revealEnvVar(config: config, key: Self.boxEnvKey),
           !revealed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return BoxCredentialPayload(
                apiKey: revealed.trimmingCharacters(in: .whitespacesAndNewlines),
                mcpUrl: savedMcpUrl
            )
        }
        if let localKey = KeychainStore.read(account: "box.mcp.key"),
           !localKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return BoxCredentialPayload(
                apiKey: localKey.trimmingCharacters(in: .whitespacesAndNewlines),
                mcpUrl: savedMcpUrl
            )
        }
        throw OneDayBridgeError.recordGone
    }

    // MARK: - 提交凭据（Simular Box → MCP + Env + Keychain；SSH → 私钥落盘 + PUT /api/config）

    func submitCredential(
        config: ServerConfig, id: String, body: [String: JSONValue]
    ) async throws -> (ok: Bool, detail: String, connection: CompanionConnection?, pairing: ReverseNodePairing?) {
        var list = try await loadStoredConnections(config: config)
        guard let idx = list.firstIndex(where: { $0.id == id }) else {
            throw OneDayBridgeError.recordGone
        }
        var conn = list[idx]
        let nowISO = SharedFormatterPool.shared.formatISO8601()

        if conn.provider == "simular_box" {
            let apiKey = body["apiKey"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !apiKey.isEmpty else {
                return (false, "请填写有效的 Simular Box API 密钥。", conn, nil)
            }
            let rawMCP = body["mcpUrl"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines)
            let mcpUrl = (rawMCP?.isEmpty == false) ? rawMCP! : Self.defaultSimularMCPURL

            // 1. 写入 Hermes 原生环境变量
            try? await hermes.setEnvVar(config: config, key: Self.boxEnvKey, value: apiKey)

            // 2. 在 Hermes 原生 MCP 注册表挂载 simular_box（先删旧再建，确保最新凭据生效）
            try? await hermes.deleteMCPServer(config: config, name: Self.boxMCPName)
            do {
                try await hermes.addMCPServer(
                    config: config,
                    name: Self.boxMCPName,
                    url: mcpUrl,
                    command: nil,
                    args: [],
                    env: [:],
                    auth: "bearer",
                    bearerToken: apiKey
                )
            } catch {
                // MCP 已存在或 Dashboard 会话暂未预热时不阻断本机直连
                ChatDiagTrace.record("simular_box MCP 注册提示：\(error.localizedDescription)")
            }

            // 3. 写入本机 Keychain 并刷新 MCP 客户端单例
            KeychainStore.save(apiKey, account: "box.mcp.key")
            UserDefaults.standard.set(mcpUrl, forKey: "box.mcp.url")
            await BoxMCPClientFactory.reset()

            // 4. 直连 Simular Box MCP 实测验活
            var meta = conn.meta ?? .init()
            meta.mcpUrl = mcpUrl
            conn.meta = meta
            do {
                let status = try await boxBridge.status(config: config)
                let stateText = status.isRunning ? "云电脑运行中" : "云电脑就绪（休眠待唤醒）"
                conn.configured = true
                conn.effective = "已连接"
                conn.lastVerify = .init(at: nowISO, ok: true, detail: stateText)
                list[idx] = conn
                try? await saveStoredConnections(config: config, connections: list)
                return (true, stateText, conn, nil)
            } catch let boxErr as BoxBridgeError {
                let detail: String
                switch boxErr {
                case .noKey: detail = "未找到 API 密钥。"
                case .unauthorized: detail = "API 密钥被 Simular Box 拒绝，请检查是否有效。"
                case .failed(let msg): detail = msg
                }
                conn.configured = true
                conn.effective = "待修正"
                conn.lastVerify = .init(at: nowISO, ok: false, detail: detail)
                list[idx] = conn
                try? await saveStoredConnections(config: config, connections: list)
                return (false, detail, conn, nil)
            }
        } else {
            // VPS / NAT / Tailscale SSH 主机
            let host = body["host"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let port = body["port"]?.intValue ?? 22
            let username = body["username"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "root"
            let osType = body["osType"]?.stringValue ?? conn.meta?.osType ?? "linux"
            let authType = body["authType"]?.stringValue ?? "ssh_key"
            let privateKey = body["privateKey"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines)
            let password = body["password"]?.stringValue

            guard !host.isEmpty, !username.isEmpty else {
                return (false, "请填写完整的主机地址与用户名。", conn, nil)
            }

            let root = try await workspaceRoot(config: config)
            let keyRelPath = "ssh/oneday_\(id)_ed25519"
            let keyFullPath = fullPath(root: root, relative: keyRelPath)

            if authType == "ssh_key", let privateKey, !privateKey.isEmpty {
                let normalized = privateKey.hasSuffix("\n") ? privateKey : privateKey + "\n"
                let dataURL = "data:text/plain;base64,\(Data(normalized.utf8).base64EncodedString())"
                try await hermes.uploadFile(
                    config: config,
                    path: keyFullPath,
                    dataURL: dataURL,
                    overwrite: true
                )
            } else if authType == "password", let password, !password.isEmpty {
                let envKey = Self.sshPasswordEnvKey(for: id)
                try? await hermes.setEnvVar(config: config, key: envKey, value: password)
            }

            // 同步写入 Hermes 原生 terminal.backend = "ssh" 配置
            try await applySSHTerminalConfig(
                config: config,
                host: host,
                port: port,
                username: username,
                keyPath: authType == "ssh_key" ? keyFullPath : nil
            )

            var meta = conn.meta ?? .init()
            meta.host = host
            meta.port = port
            meta.username = username
            meta.osType = osType
            meta.authType = authType
            conn.meta = meta
            conn.configured = true
            conn.effective = "已连接"
            let detail = "已同步至 Hermes 原生 SSH 终端后端（\(username)@\(host):\(port)）。"
            conn.lastVerify = .init(at: nowISO, ok: true, detail: detail)
            list[idx] = conn
            try await saveStoredConnections(config: config, connections: list)
            return (true, detail, conn, nil)
        }
    }

    /// 切换指定 SSH 主机为 Hermes 原生终端后端
    func activateSSHHost(config: ServerConfig, connection: CompanionConnection) async throws {
        guard let meta = connection.meta, let host = meta.host, !host.isEmpty else { return }
        let root = try await workspaceRoot(config: config)
        let keyFullPath = fullPath(root: root, relative: "ssh/oneday_\(connection.id)_ed25519")
        try await applySSHTerminalConfig(
            config: config,
            host: host,
            port: meta.port ?? 22,
            username: meta.username ?? "root",
            keyPath: meta.authType == "ssh_key" ? keyFullPath : nil
        )
    }

    private func applySSHTerminalConfig(
        config: ServerConfig, host: String, port: Int, username: String, keyPath: String?
    ) async throws {
        do {
            var raw = try await hermes.rawConfig(config: config)
            var term = raw["terminal"]?.objectValue ?? [:]
            term["backend"] = .string("ssh")
            term["ssh_host"] = .string(host)
            term["ssh_port"] = .number(Double(port))
            term["ssh_user"] = .string(username)
            if let keyPath, !keyPath.isEmpty {
                term["ssh_key"] = .string(keyPath)
            }
            raw["terminal"] = .object(term)
            try await hermes.updateConfig(config: config, newConfig: raw)
        } catch let err as HermesError {
            throw mapError(err)
        }
    }

    // MARK: - 本机 CryptoKit 生成 Ed25519 OpenSSH 密钥对（私钥上传 Hermes 工作区）

    func generateSSHKeypair(
        config: ServerConfig, id: String
    ) async throws -> SSHKeygenReceipt {
        let pair = Self.generateOpenSSHEd25519Keypair(comment: "oneday-\(id)@hermes")
        let root = try await workspaceRoot(config: config)
        let keyRelPath = "ssh/oneday_\(id)_ed25519"
        let keyFullPath = fullPath(root: root, relative: keyRelPath)
        let dataURL = "data:text/plain;base64,\(Data(pair.privateKeyPEM.utf8).base64EncodedString())"
        do {
            try await hermes.uploadFile(
                config: config,
                path: keyFullPath,
                dataURL: dataURL,
                overwrite: true
            )
        } catch let err as HermesError {
            throw mapError(err)
        }

        var list = try await loadStoredConnections(config: config)
        var updatedConn: CompanionConnection?
        if let idx = list.firstIndex(where: { $0.id == id }) {
            var meta = list[idx].meta ?? .init()
            meta.publicKey = pair.publicKeyLine
            meta.authType = "ssh_key"
            list[idx].meta = meta
            updatedConn = list[idx]
            try? await saveStoredConnections(config: config, connections: list)
        }

        let installCmd = "mkdir -p ~/.ssh && chmod 700 ~/.ssh && echo '\(pair.publicKeyLine)' >> ~/.ssh/authorized_keys && chmod 600 ~/.ssh/authorized_keys"
        return SSHKeygenReceipt(
            publicKey: pair.publicKeyLine,
            installCommand: installCmd,
            connection: updatedConn
        )
    }

    // MARK: - 验活 / 断开 / 删除

    func verify(
        config: ServerConfig, id: String
    ) async throws -> (ok: Bool, detail: String, connection: CompanionConnection?) {
        var list = try await loadStoredConnections(config: config)
        guard let idx = list.firstIndex(where: { $0.id == id }) else {
            throw OneDayBridgeError.recordGone
        }
        var conn = list[idx]
        let nowISO = SharedFormatterPool.shared.formatISO8601()

        if conn.provider == "simular_box" {
            do {
                let status = try await boxBridge.status(config: config)
                let detail = status.isRunning ? "Simular Box 运行中，桌面流与控制通道正常。" : "Simular Box 已连通（当前休眠，点接管自动唤醒）。"
                conn.configured = true
                conn.effective = "已连接"
                conn.lastVerify = .init(at: nowISO, ok: true, detail: detail)
                list[idx] = conn
                try? await saveStoredConnections(config: config, connections: list)
                return (true, detail, conn)
            } catch let boxErr as BoxBridgeError {
                let detail: String
                switch boxErr {
                case .noKey: detail = "本机尚未保存云电脑 API 密钥，请先填写凭据。"
                case .unauthorized: detail = "API 密钥无效或已过期，请更换凭据。"
                case .failed(let msg): detail = msg
                }
                conn.lastVerify = .init(at: nowISO, ok: false, detail: detail)
                list[idx] = conn
                try? await saveStoredConnections(config: config, connections: list)
                return (false, detail, conn)
            }
        } else {
            // 校验 Hermes 原生 /api/config 中 SSH 配置是否生效
            do {
                let raw = try await hermes.rawConfig(config: config)
                let term = raw["terminal"]?.objectValue
                let backend = term?["backend"]?.stringValue ?? "local"
                let sshHost = term?["ssh_host"]?.stringValue ?? ""
                let targetHost = conn.meta?.host ?? ""
                let ok = !targetHost.isEmpty
                let detail = (backend == "ssh" && sshHost == targetHost)
                    ? "Hermes 原生 SSH 终端已指向 \(sshHost)。"
                    : "主机参数已就绪（点击「设为中枢电脑」可将 Hermes 终端切换至此主机）。"
                conn.lastVerify = .init(at: nowISO, ok: ok, detail: detail)
                list[idx] = conn
                try? await saveStoredConnections(config: config, connections: list)
                return (ok, detail, conn)
            } catch let err as HermesError {
                throw mapError(err)
            }
        }
    }

    func disconnect(
        config: ServerConfig, id: String
    ) async throws -> CompanionConnection? {
        var list = try await loadStoredConnections(config: config)
        guard let idx = list.firstIndex(where: { $0.id == id }) else {
            throw OneDayBridgeError.recordGone
        }
        var conn = list[idx]
        let nowISO = SharedFormatterPool.shared.formatISO8601()

        if conn.provider == "simular_box" {
            try? await hermes.deleteEnvVar(config: config, key: Self.boxEnvKey)
            try? await hermes.deleteMCPServer(config: config, name: Self.boxMCPName)
            KeychainStore.delete(account: "box.mcp.key")
            await BoxMCPClientFactory.reset()
        } else {
            try? await hermes.deleteEnvVar(config: config, key: Self.sshPasswordEnvKey(for: id))
            // 若当前 Hermes terminal 正指向这台主机，切回 local
            if let host = conn.meta?.host,
               var raw = try? await hermes.rawConfig(config: config),
               var term = raw["terminal"]?.objectValue,
               term["backend"]?.stringValue == "ssh",
               term["ssh_host"]?.stringValue == host {
                term["backend"] = .string("local")
                raw["terminal"] = .object(term)
                try? await hermes.updateConfig(config: config, newConfig: raw)
            }
        }

        conn.configured = false
        conn.effective = nil
        conn.lastVerify = .init(at: nowISO, ok: false, detail: "已断开")
        list[idx] = conn
        try await saveStoredConnections(config: config, connections: list)
        return conn
    }

    func deleteConnection(config: ServerConfig, id: String) async throws {
        _ = try? await disconnect(config: config, id: id)
        var list = try await loadStoredConnections(config: config)
        list.removeAll { $0.id == id }
        try await saveStoredConnections(config: config, connections: list)
    }

    private static func sshPasswordEnvKey(for id: String) -> String {
        let safe = id.uppercased().map { ($0.isLetter || $0.isNumber) ? $0 : "_" }
        return "ONEDAY_SSH_PASS_\(String(safe))"
    }

    // MARK: - OpenSSH Ed25519 密钥对编码器（纯本地 CryptoKit）

    private static func generateOpenSSHEd25519Keypair(
        comment: String
    ) -> (publicKeyLine: String, privateKeyPEM: String) {
        let privateKey = Curve25519.Signing.PrivateKey()
        let pubRaw = Data(privateKey.publicKey.rawRepresentation) // 32 bytes
        let seedRaw = Data(privateKey.rawRepresentation)          // 32 bytes
        let keyType = Data("ssh-ed25519".utf8)

        func sshString(_ d: Data) -> Data {
            var out = Data()
            var len = UInt32(d.count).bigEndian
            out.append(Data(bytes: &len, count: 4))
            out.append(d)
            return out
        }

        // OpenSSH public key blob
        var pubBlob = Data()
        pubBlob.append(sshString(keyType))
        pubBlob.append(sshString(pubRaw))
        let publicKeyLine = "ssh-ed25519 \(pubBlob.base64EncodedString()) \(comment)"

        // OpenSSH private key (openssh-key-v1, cipher=none, kdf=none)
        let checkInt = UInt32.random(in: 1...UInt32.max)
        var privBlock = Data()
        var checkBE = checkInt.bigEndian
        privBlock.append(Data(bytes: &checkBE, count: 4))
        privBlock.append(Data(bytes: &checkBE, count: 4))
        privBlock.append(sshString(keyType))
        privBlock.append(sshString(pubRaw))
        var combined = Data()
        combined.append(seedRaw)
        combined.append(pubRaw)
        privBlock.append(sshString(combined))
        privBlock.append(sshString(Data(comment.utf8)))
        var pad: UInt8 = 1
        while privBlock.count % 8 != 0 {
            privBlock.append(pad)
            pad &+= 1
        }

        var full = Data("openssh-key-v1\0".utf8)
        full.append(sshString(Data("none".utf8))) // ciphername
        full.append(sshString(Data("none".utf8))) // kdfname
        full.append(sshString(Data()))            // kdfoptions
        var numKeys = UInt32(1).bigEndian
        full.append(Data(bytes: &numKeys, count: 4))
        full.append(sshString(pubBlob))
        full.append(sshString(privBlock))

        let b64 = full.base64EncodedString()
        var pemLines = ["-----BEGIN OPENSSH PRIVATE KEY-----"]
        var idx = b64.startIndex
        while idx < b64.endIndex {
            let next = b64.index(idx, offsetBy: 70, limitedBy: b64.endIndex) ?? b64.endIndex
            pemLines.append(String(b64[idx..<next]))
            idx = next
        }
        pemLines.append("-----END OPENSSH PRIVATE KEY-----")
        let pem = pemLines.joined(separator: "\n") + "\n"
        return (publicKeyLine, pem)
    }
}
