import Foundation
import OneDayCore

/// 客户端工具执行器（客户端工具协议，设计稿 §3.2）：
/// 模型经 runs 挂起门现调手机本地数据时，App 在本
/// 进程内执行、结果只经 POST /v1/runs/{id}/client-
/// tool 答复门回服务端作 tool result——绝不拼进用
/// 户正文、绝不走发送通道、绝不造伪造用户消息。
///
/// 纪律：
/// - 三工具只落活着的三源（定位/日历/提醒），旧设
///   备桥不复活；名册外工具名回 unknown_tool 不猜；
/// - 权限走注入器单一真源（系统权限＋App 内开关双
///   验）：未决定走既有 JIT 索权，已拒绝/开关关立
///   即以 permission_denied 答复，不让模型空等；
/// - 取数走共用层 ClientDeviceDataProvider，与注
///   入模式同一份实现、同一套上限；
/// - 同轮同工具（同参数）重复调用去重回缓存结果；
///   同一 requestID 重投（SSE 重放＋恢复路径双达）
///   只执行一次、答复幂等。
/// 权限门判定（纯函数，单测面）：JIT 之后以最终
/// 系统状态＋单一真源结论定放行/拒绝——系统已拒
/// 绝/受限、或系统放行但 App 内开关关，一律
/// permission_denied（对模型而言都是「用户侧不
/// 给」），不区分细节、不空等
enum ClientToolPermissionGate {
    static func allows(
        systemState: DevicePermissionState,
        singleTruthAllowed: Bool
    ) -> Bool {
        systemState.isUsable && singleTruthAllowed
    }
}

@MainActor
final class ClientToolExecutor {

    enum Outcome: Equatable {
        case result([String: JSONValue])
        case error(code: String)
    }

    /// 已完成执行的结果缓存：key＝run|工具|参数指
    /// 纹（同轮重复调用去重）；requestID 索引防同
    /// 一请求双达双跑
    private var outcomeByCallKey: [String: Outcome] = [:]
    private var outcomeByRequestID: [String: Outcome] = [:]
    /// 在飞请求（同 requestID 并发双达时后到者等
    /// 先到者的结果，不并发双跑）
    private var inFlight: [String: Task<Outcome, Never>] = [:]

    func execute(
        prompt: RunClientToolPrompt, runID: String,
        sessionController: DeviceSessionController? = nil
    ) async -> Outcome {
        if let done = outcomeByRequestID[prompt.requestID] {
            return done
        }
        if let task = inFlight[prompt.requestID] {
            return await task.value
        }
        let task = Task { @MainActor in
            await self.perform(
                prompt: prompt, runID: runID,
                sessionController: sessionController
            )
        }
        inFlight[prompt.requestID] = task
        let outcome = await task.value
        inFlight[prompt.requestID] = nil
        outcomeByRequestID[prompt.requestID] = outcome
        return outcome
    }

    private func perform(
        prompt: RunClientToolPrompt, runID: String,
        sessionController: DeviceSessionController?
    ) async -> Outcome {
        // 写外观不走设备数据源：不查 source、不索权（改的是用户自己的
        // App 设置、且由用户在对话里亲口要求）；名册外仍回 unknown_tool。
        if prompt.toolName == ClientToolName.setAppearance {
            let callKey = Self.callKey(runID: runID, prompt: prompt)
            if let cached = outcomeByCallKey[callKey] {
                return cached
            }
            let outcome = await performAppearance(prompt: prompt)
            outcomeByCallKey[callKey] = outcome
            return outcome
        }
        guard let source = ClientToolName.source(
            forToolName: prompt.toolName
        ) else {
            return .error(code: ClientToolErrorCode.unknownTool)
        }
        let callKey = Self.callKey(
            runID: runID, prompt: prompt
        )
        if let cached = outcomeByCallKey[callKey] {
            return cached
        }
        // 权限门：未决定先 JIT 索权（与注入器同一
        // 条口），落定后单一真源不放行即刻拒绝答复
        let state = await ClientDeviceContextInjector
            .requestAccessIfUndetermined(
                for: source, sessionController: sessionController
            )
        guard ClientToolPermissionGate.allows(
            systemState: state,
            singleTruthAllowed: ClientDeviceContextInjector
                .isAllowedBySingleTruth(source)
        ) else {
            return .error(code: ClientToolErrorCode.permissionDenied)
        }
        let outcome = await fetch(
            source: source, prompt: prompt
        )
        outcomeByCallKey[callKey] = outcome
        return outcome
    }

    /// 执行 `set_appearance`：模式／主题／强调色三者至少给一个；
    /// 非法值回 execution_failed（不猜）；主题整包生效时清掉全部
    /// 单项覆盖（与外观页点选主题同口径），强调色随后写覆盖。
    private func performAppearance(
        prompt: RunClientToolPrompt
    ) async -> Outcome {
        let modeRaw = prompt.stringArgument("mode")
        let themeID = prompt.stringArgument("theme")
        let accentHex = prompt.intArgument("accent_hex")
        guard modeRaw != nil || themeID != nil || accentHex != nil else {
            return .error(code: ClientToolErrorCode.executionFailed)
        }
        if let modeRaw, AppearanceMode(rawValue: modeRaw) == nil {
            return .error(code: ClientToolErrorCode.executionFailed)
        }
        if let themeID, !ChatThemes.all.contains(where: { $0.id == themeID }) {
            return .error(code: ClientToolErrorCode.executionFailed)
        }
        if let accentHex, !(0...0xFFFFFF).contains(accentHex) {
            return .error(code: ClientToolErrorCode.executionFailed)
        }
        if let themeID {
            AppearancePreferences.setChatTheme(id: themeID)
            AppearancePreferences.setAccentOverride(nil)
            AppearancePreferences.setAIBubbleOverride(nil)
            AppearancePreferences.setUserBubbleOverride(nil)
            AppearancePreferences.setBackgroundColorOverride(nil)
            AppearancePreferences.setTextColorOverride(nil)
            AppearancePreferences.setAITextColorOverride(nil)
            AppearancePreferences.setMessageColorMode(nil)
        }
        if let accentHex {
            AppearancePreferences.setAccentOverride(UInt32(accentHex))
        }
        var result: [String: JSONValue] = [:]
        if let modeRaw {
            AppearancePreferences.setAppearanceMode(modeRaw)
            AppearanceWindowStyle.apply(modeRaw)
            result["mode"] = .string(modeRaw)
        }
        if let themeID {
            result["theme"] = .string(themeID)
        }
        if let accentHex {
            result["accent_hex"] = .number(Double(accentHex))
        }
        return .result(result)
    }

    private func fetch(
        source: DeviceSourceID, prompt: RunClientToolPrompt
    ) async -> Outcome {
        switch source {
        case .location:
            let fresh = prompt.boolArgument("fresh") ?? false
            var data = await ClientDeviceDataProvider.locationData(
                fresh: fresh
            )
            if data?.latitude == nil || data?.longitude == nil {
                // 缓存条目可能只有地名没坐标：现读补
                // 一次，仍缺按执行失败如实回
                data = await ClientDeviceDataProvider.locationData(
                    fresh: true
                )
            }
            guard let data, let lat = data.latitude,
                  let lon = data.longitude else {
                return .error(code: ClientToolErrorCode.executionFailed)
            }
            var object: [String: JSONValue] = [
                "label": .string(data.label),
                "latitude": .number(lat),
                "longitude": .number(lon),
                "fetched_at": .string(
                    DeviceISO8601.format(data.fetchedAt)
                ),
            ]
            if let accuracy = data.accuracyM {
                object["accuracy_m"] = .number(accuracy)
            }
            return .result(object)
        case .calendar:
            let days = min(
                max(prompt.intArgument("days_ahead") ?? 4, 1), 7
            )
            let limit = min(
                max(prompt.intArgument("limit") ?? 8, 1), 20
            )
            let events = ClientDeviceDataProvider.calendarEvents(
                daysAhead: days, limit: limit
            )
            let items: [JSONValue] = events.map { event in
                var object: [String: JSONValue] = [
                    "title": .string(event.title),
                    "start": .string(
                        DeviceISO8601.format(event.start)
                    ),
                    "end": .string(
                        DeviceISO8601.format(event.end)
                    ),
                    "all_day": .bool(event.isAllDay),
                ]
                if let location = event.location,
                   !location.isEmpty {
                    object["location"] = .string(location)
                }
                return .object(object)
            }
            return .result(["events": .array(items)])
        case .reminders:
            let includeCompleted = prompt.boolArgument(
                "include_completed"
            ) ?? false
            let limit = min(
                max(prompt.intArgument("limit") ?? 8, 1), 20
            )
            let items = await ClientDeviceDataProvider.reminders(
                includeCompleted: includeCompleted, limit: limit
            )
            let values: [JSONValue] = items.map { item in
                var object: [String: JSONValue] = [
                    "title": .string(item.title),
                    "overdue": .bool(item.isOverdue),
                ]
                if let due = item.due {
                    object["due"] = .string(
                        DeviceISO8601.format(due)
                    )
                }
                return .object(object)
            }
            return .result(["items": .array(values)])
        }
    }

    /// 参数指纹：JSONValue 是 Codable——按键排序
    /// 编码成串作指纹（同轮同工具同参数才算重复）
    private static func callKey(
        runID: String, prompt: RunClientToolPrompt
    ) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let args = (try? encoder.encode(
            JSONValue.object(prompt.arguments)
        )).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
        return "\(runID)|\(prompt.toolName)|\(args)"
    }
}
