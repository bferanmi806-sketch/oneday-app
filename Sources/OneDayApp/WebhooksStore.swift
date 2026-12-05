import Foundation
import OneDayCore

/// Webhooks 操作注入（DESIGN §390）：视图层以 AppState
/// .performAdmin＋HermesClient 五口组装；测试脚本注入
struct WebhooksOperations {
    var load: () async throws -> WebhooksPage
    var create: (WebhookCreateInput) async throws -> WebhookCreateReceipt
    var delete: (String) async throws -> Void
    var setEnabled: (String, Bool) async throws -> Void
    var enablePlatform: () async throws -> WebhooksEnableReceipt
}

/// 外部事件（Webhooks）页状态机（H11，DESIGN §390）：
/// 订阅真值在服务端 webhook 订阅存储（与 CLI 同一份），
/// 本店只是镜像。写口纪律同 §359：受理后整表回读对账
/// （建＝名单里出现、删＝消失、启停＝enabled 同值）；
/// 建订阅回的一次性密钥只存本店内存、页面展示一次，
/// 不落盘、不进日志——丢了只能删掉重建
@MainActor
@Observable
final class WebhooksStore {
    enum State {
        case idle
        case loading
        case notLoggedIn
        case failed(String)
        case ready(WebhooksPage)
    }

    private(set) var state: State = .idle
    private(set) var actingNames: Set<String> = []
    private(set) var isEnablingPlatform = false
    private(set) var note: String?
    private(set) var noteIsProblem = false
    /// 刚建成的订阅的一次性密钥（名＋密钥）：页面展示
    /// 一次，用户关掉即清；服务端此后只回 secret_set
    private(set) var oneTimeSecret: (name: String, secret: String)?

    var page: WebhooksPage? {
        if case .ready(let page) = state { return page }
        return nil
    }

/// §416 新鲜度普查豁免：config 编辑面（ops 注入）——读待编辑现值、写后回读对账（判定表见 DESIGN §416）
    private(set) var refreshError: String?

    func load(ops: WebhooksOperations) async {
        if page == nil { state = .loading }
        do {
            let fresh = try await ops.load()
            guard !Task.isCancelled else { return }
            state = .ready(fresh)
            refreshError = nil
        } catch {
            guard !Task.isCancelled else { return }
            let failure = error as? HermesError
            let message = failure?.userMessage ?? "读取外部事件失败，请稍后再试。"
            if case .sessionExpired? = failure {
                refreshError = nil
                state = .notLoggedIn
            } else if case .ready = state, failure?.isTransient ?? true {
                refreshError = message
            } else {
                refreshError = nil
                state = .failed(message)
            }
        }
    }

    /// 建订阅：本地预检先行；回执密钥存 oneTimeSecret；
    /// 回读名单出现同名才算建成
    @discardableResult
    func create(ops: WebhooksOperations, input: WebhookCreateInput) async -> Bool {
        guard page != nil else { return false }
        let problems = input.problems
        guard problems.isEmpty else {
            setNote(problems[0], problem: true)
            return false
        }
        let name = WebhookCreateInput.normalizedName(input.name)
        guard !actingNames.contains(name) else { return false }
        actingNames.insert(name)
        defer { actingNames.remove(name) }
        do {
            let receipt = try await ops.create(input)
            if let secret = receipt.secret, !secret.isEmpty {
                oneTimeSecret = (name: receipt.route.name, secret: secret)
            }
            let fresh: WebhooksPage
            do {
                fresh = try await ops.load()
            } catch {
                setNote(L10n.string("订阅已创建，暂时无法刷新名单。请下拉刷新。"), problem: true)
                return true
            }
            state = .ready(fresh)
            if fresh.subscriptions.contains(where: { $0.name == receipt.route.name }) {
                setNote(L10n.format("订阅「%@」已建好", receipt.route.name), problem: false)
            } else {
                setNote(L10n.string("服务端受理了新建，但重新读取名单里还没有它，先按服务端原样显示。"), problem: true)
            }
            return true
        } catch let error as HermesError {
            setNote(error.userMessage, problem: true)
        } catch {
            setNote(L10n.string("新建订阅失败，请稍后再试。"), problem: true)
        }
        return false
    }

    /// 删订阅：回读消失才算删掉
    func delete(ops: WebhooksOperations, name: String) async {
        guard !actingNames.contains(name) else { return }
        actingNames.insert(name)
        defer { actingNames.remove(name) }
        do {
            try await ops.delete(name)
            let fresh = try await ops.load()
            state = .ready(fresh)
            if fresh.subscriptions.contains(where: { $0.name == name }) {
                setNote(L10n.string("服务端受理了删除，但重新读取里它还在，先按服务端原样显示。"), problem: true)
            } else {
                if oneTimeSecret?.name == name { oneTimeSecret = nil }
                setNote(L10n.format("订阅「%@」已删除", name), problem: false)
            }
        } catch let error as HermesError {
            setNote(error.userMessage, problem: true)
        } catch {
            setNote(L10n.string("删除订阅失败，请稍后再试。"), problem: true)
        }
    }

    /// 启停一条：回读 enabled 同值才算生效（热生效、无需重启）
    func setEnabled(
        ops: WebhooksOperations, name: String, enabled: Bool
    ) async {
        guard !actingNames.contains(name) else { return }
        actingNames.insert(name)
        defer { actingNames.remove(name) }
        do {
            try await ops.setEnabled(name, enabled)
            let fresh = try await ops.load()
            state = .ready(fresh)
            let row = fresh.subscriptions.first { $0.name == name }
            if row?.enabled == enabled {
                setNote(
                    enabled ? "订阅「\(name)」已启用" : "订阅「\(name)」已停用",
                    problem: false
                )
            } else {
                setNote(L10n.string("服务端受理了启停，但重新读取对不上，先按服务端原样显示。"), problem: true)
            }
        } catch let error as HermesError {
            setNote(error.userMessage, problem: true)
        } catch {
            setNote(L10n.string("启停订阅失败，请稍后再试。"), problem: true)
        }
    }

    /// 开平台：服务端伴随网关重启编排——needs_restart
    /// 为真时如实交代「还没自动重启」，不报假成功
    func enablePlatform(ops: WebhooksOperations) async {
        guard !isEnablingPlatform else { return }
        isEnablingPlatform = true
        defer { isEnablingPlatform = false }
        do {
            let receipt = try await ops.enablePlatform()
            let fresh = try await ops.load()
            state = .ready(fresh)
            if receipt.needsRestart {
                setNote(L10n.string("平台开关已打开，但网关还没自动重启——重启后外部事件才开始进来。"), problem: true)
            } else if fresh.platformEnabled {
                setNote(L10n.string("外部事件已开启"), problem: false)
            } else {
                setNote(L10n.string("服务端受理了开启，但重新读取仍是关着的，先按服务端原样显示。"), problem: true)
            }
        } catch let error as HermesError {
            setNote(error.userMessage, problem: true)
        } catch {
            setNote(L10n.string("开启外部事件失败，请稍后再试。"), problem: true)
        }
    }

    func dismissOneTimeSecret() {
        oneTimeSecret = nil
    }

    private func setNote(_ text: String, problem: Bool) {
        note = text
        noteIsProblem = problem
    }
}
