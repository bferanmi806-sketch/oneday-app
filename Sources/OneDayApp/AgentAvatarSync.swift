import Foundation
import OneDayCore

/// 头像仓镜像同步：Hermes `/api/identity-bridge` 当前
/// 指针 → 本机 `IdentityAvatarCache`。仓在则跟；仓不
/// 在（纯原生未装身份桥）静默保本地——用户仍可改本
/// 机形象，AI 在仓上换头像时下次触发会跟上。
@MainActor
enum AgentAvatarSync {
    static func run(config: ServerConfig, store: AgentProfileStore) async {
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
            } catch {
                return
            }
        }

        guard let state = try? await client.avatarState(config: config)
        else { return }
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
            if store.avatarCache?.itemID == current.id,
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
