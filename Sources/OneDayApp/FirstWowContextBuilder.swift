import CoreLocation
import Foundation
import OneDayCore

/// 首聊惊艳引擎（First-Wow Context Synthesizer）：
/// 仅在本地轻量采集用户**已实际授权**的本机信息，绝不触发新权限弹窗、绝不编造未授权维度。
/// 生成一段自然、清晰的首轮引导消息，送入自动新建的「初次见面」旁聊，
/// 让软圆在进入产品的第一分钟就展现“真的懂你”的 Aha Moment。
enum FirstWowContextBuilder {

    struct Snapshot: Sendable {
        let grantedSources: [String]
        let calendarLines: [String]
        let reminderLines: [String]
        let overdueReminderCount: Int
        let locationLine: String?
        let photoSummaryLine: String?
    }

    /// 采集已授权的轻量本机上下文（严格有界超时，避免阻塞首聊进入）
    static func collectAuthorizedSnapshot() async -> Snapshot {
        var granted: [String] = []
        var calendarLines: [String] = []
        var reminderLines: [String] = []
        var overdueCount = 0
        var photoSummaryLine: String?

        let now = Date()
        let cal = Calendar.current

        // 1. 日历（今天 + 未来 3 天，最多 6 条）
        if DevicePermissions.calendarState().isUsable {
            granted.append("日历")
            let start = cal.startOfDay(for: now)
            let end = cal.date(byAdding: .day, value: 4, to: start) ?? now
            let engine = EventKitEngine()
            let events = engine.events(from: start, to: end)
            let fmt = DateFormatter()
            fmt.locale = Locale(identifier: "zh_CN")
            fmt.dateFormat = "M月d日 HH:mm"
            for event in events.prefix(6) {
                let timeStr = event.isAllDay ? "全天" : fmt.string(from: event.start)
                if let loc = event.location, !loc.isEmpty {
                    calendarLines.append("• \(timeStr) \(event.title)（\(loc)）")
                } else {
                    calendarLines.append("• \(timeStr) \(event.title)")
                }
            }
        }

        // 2. 提醒事项 / 待办（未完成项，最多 5 条）
        if DevicePermissions.remindersState().isUsable {
            granted.append("待办提醒")
            let engine = EventKitEngine()
            let items = await engine.reminderItems()
            let incomplete = items.filter { !$0.isCompleted }
            overdueCount = incomplete.filter(\.isOverdue).count
            let sorted = incomplete.sorted {
                ($0.due ?? .distantFuture) < ($1.due ?? .distantFuture)
            }
            for item in sorted.prefix(5) {
                if item.isOverdue {
                    reminderLines.append("• [已过期] \(item.title)")
                } else {
                    reminderLines.append("• \(item.title)")
                }
            }
        }

        // 3. 照片（仅轻量统计元数据，绝不读取原图字节）
        if DevicePermissions.photosState().isUsable {
            granted.append("照片")
            let summary = PhotosEngine().localSummary()
            if summary.total > 0 {
                photoSummaryLine = "相册共有 \(summary.photos) 张照片、\(summary.videos) 段视频"
            }
        }

        // 4. 位置（已授权时做一次 3.5 秒有界逆地理，查不到安静跳过）
        var locationLine: String?
        if LocationEngine.systemState().isUsable {
            granted.append("位置")
            locationLine = await quickCityLabel()
        }

        // 5. 通知
        if await NotificationPermissionGate.currentState().isUsable {
            granted.append("通知")
        }

        return Snapshot(
            grantedSources: granted,
            calendarLines: calendarLines,
            reminderLines: reminderLines,
            overdueReminderCount: overdueCount,
            locationLine: locationLine,
            photoSummaryLine: photoSummaryLine
        )
    }

    /// 构造首轮「初次见面」引导提示词（纯函数，方便单元测试验证结构）
    static func composePrompt(
        agentName: String,
        snapshot: Snapshot,
        now: Date = Date()
    ) -> String {
        let cleanName = agentName.trimmingCharacters(in: .whitespacesAndNewlines)
        let displayName = cleanName.isEmpty ? "软圆" : cleanName

        let dateFormatter = DateFormatter()
        dateFormatter.locale = Locale(identifier: "zh_CN")
        dateFormatter.dateFormat = "yyyy年M月d日 EEEE HH:mm"
        let nowText = dateFormatter.string(from: now)

        var contextSections: [String] = []
        if let location = snapshot.locationLine, !location.isEmpty {
            contextSections.append("当前所在位置：\(location)")
        }
        if !snapshot.calendarLines.isEmpty {
            contextSections.append("最近几天日历安排：\n" + snapshot.calendarLines.joined(separator: "\n"))
        } else if snapshot.grantedSources.contains("日历") {
            contextSections.append("最近几天日历安排：目前空着，没有已排定的日程。")
        }
        if !snapshot.reminderLines.isEmpty {
            var header = "未完成的待办提醒："
            if snapshot.overdueReminderCount > 0 {
                header = "未完成的待办提醒（其中 \(snapshot.overdueReminderCount) 项已过期）："
            }
            contextSections.append(header + "\n" + snapshot.reminderLines.joined(separator: "\n"))
        } else if snapshot.grantedSources.contains("待办提醒") {
            contextSections.append("未完成的待办提醒：目前全部清空。")
        }
        if let photoSummary = snapshot.photoSummaryLine, !photoSummary.isEmpty {
            contextSections.append("相册概况：\(photoSummary)")
        }

        let contextBlock: String
        if contextSections.isEmpty {
            contextBlock = "（这次还没开启手机数据权限，直接轻松打招呼就好，不用猜测我的日程或位置。）"
        } else {
            contextBlock = contextSections.joined(separator: "\n\n")
        }

        return """
        嗨，初次见面！（现在是 \(nowText)）

        这是我刚才允许你了解的一点近况：
        \(contextBlock)

        用自然、轻松、像老朋友一样的口吻跟我打个招呼吧：先聊聊我最近的安排或提醒（没提供的信息不用猜），再告诉我你的名字「\(displayName)」并问我希望怎么称呼你、你怎么叫我，最后顺带提一句想要更完整的一键体验可以去「设置 → 快速部署配置包（懒人部署）」开启就好。
        """
    }

    static func buildPrompt(agentName: String) async -> String {
        let snapshot = await collectAuthorizedSnapshot()
        return composePrompt(agentName: agentName, snapshot: snapshot)
    }

    /// 3.5 秒有界城市级定位读取（仅在已授权时调用，超时或失败静默返回 nil）
    private static func quickCityLabel() async -> String? {
        await withTaskGroup(of: String?.self) { group in
            group.addTask {
                let engine = LocationEngine()
                guard let result = try? await engine.currentResult(
                    LocationCurrentArgs(humanSummary: "初次见面城市定位")
                ),
                case .object(let dict) = result else {
                    return nil
                }
                if let address = dict["address"]?.stringValue, !address.isEmpty {
                    return address
                }
                if let place = dict["placeName"]?.stringValue, !place.isEmpty {
                    return place
                }
                return nil
            }
            group.addTask {
                try? await Task.sleep(for: .milliseconds(3500))
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
    }
}
