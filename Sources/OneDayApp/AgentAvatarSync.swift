import Foundation
import OneDayCore

/// 头像仓镜像同步：Hermes `/api/identity-bridge` 当前
/// 指针 → 本机 `IdentityAvatarCache`。仓在则跟；仓不
/// 在（纯原生未装身份桥）静默保本地——用户仍可改本
/// 机形象，AI 在仓上换头像时下次触发会跟上。
@MainActor
enum AgentAvatarSync {
    /// 纯原生 Hermes 负缓存：首次探测确认无 `/api/identity-bridge`（404）后，
    /// 当前服务器会话内不再于每次切前台/开抽屉/对话落定时重复打 404 探测；
    /// 切换服务器时经 `resetForServerSwitch()` 清空。
    private static var bridgeAbsentForServers: Set<String> = []

    static func resetForServerSwitch() {
        bridgeAbsentForServers.removeAll()
    }

    static func run(config: ServerConfig, store: AgentProfileStore) async {
        let serverKey = ServerStorageScope.serverHash(for: config.baseString)
        guard !bridgeAbsentForServers.contains(serverKey) else { return }
        let client = IdentityBridgeClient()

        // 待推先行：本机胜出值先写穿再谈同步
        if store.avatarPushPending, let pending = store.avatarCache {
            do {
                switch pending.selection {
                case .preset(let id):
                    // 一日伴衣橱是客户端资产；Hermes 头像
                    // 目录无 yiriban-*，写穿只会刷
                    //「presetId 不在目录」噪声——本机已
                    // 生效即记已推，不打仓。
                    if AgentAvatarPreset.resolve(id: id)
                        .isYiribanOutfit {
                        store.markAvatarPushed()
                    } else {
                        try await client.addAvatarPreset(
                            config: config, presetID: id
                        )
                        store.markAvatarPushed()
                    }
                case .image:
                    guard let data = store.cachedAvatarImageData()
                    else { return }
                    try await client.addAvatarImage(
                        config: config, imageData: data
                    )
                    store.markAvatarPushed()
                }
            } catch IdentityBridgeError.bridgeMissing {
                bridgeAbsentForServers.insert(serverKey)
                return
            } catch {
                return
            }
        }

        let state: IdentityAvatarState
        do {
            state = try await client.avatarState(config: config)
        } catch IdentityBridgeError.bridgeMissing {
            bridgeAbsentForServers.insert(serverKey)
            return
        } catch {
            return
        }
        guard let current = state.currentItem else {
            store.applyAvatarFromSync(cache: nil, imageData: nil)
            return
        }
        let updatedAt = state.currentUpdatedAtDate
        switch current.kind {
        case "preset":
            guard let presetID = current.presetId else { return }
            store.applyAvatarFromSync(
                cache: IdentityAvatarCache(
                    selection: .preset(
                        id: AgentAvatarPreset.resolve(id: presetID).id
                    ),
                    itemID: current.id,
                    serverUpdatedAt: updatedAt,
                    cachedAt: Date()
                ),
                imageData: nil
            )
        case "image":
            let cache = IdentityAvatarCache(
                selection: .image(itemID: current.id),
                itemID: current.id,
                serverUpdatedAt: updatedAt,
                cachedAt: Date()
            )
            // 免重下载须同真：同条目＋图在盘＋仓指针时
            // 刻未变。旧口径只认条目 id——服务端同条目
            // 换图（覆盖 avatars/<id>.jpg 并推进指针时
            // 刻）时 App 永远拿本机旧图、聊天页不更新
            //（2026-12-02 用户实报方向 B 断点）。指针
            // 时刻是写仓契约字段（App 写仓恒带 current-
            // UpdatedAt）；两边同为 nil 视为未变、沿旧
            // 口径免下载
            let pointerUnchanged = updatedAt
                == store.avatarCache?.serverUpdatedAt
            if store.avatarCache?.itemID == current.id,
               pointerUnchanged,
               store.hasCachedAvatarImage {
                store.applyAvatarFromSync(cache: cache, imageData: nil)
                return
            }
            guard let data = try? await client.avatarImage(
                config: config, id: current.id
            ) else { return }
            store.applyAvatarFromSync(cache: cache, imageData: data)
        default:
            return
        }
    }
}
