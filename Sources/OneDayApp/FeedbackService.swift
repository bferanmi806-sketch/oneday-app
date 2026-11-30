import Foundation
import OneDayCore
import UIKit

/// 原生意见反馈服务（方案 A：直连 Cloudflare Worker，自动压缩截图与采集脱敏诊断，
/// 并在未配置 Worker 或离线时平滑触发兜底通道）
@MainActor
enum FeedbackService {
    private struct WorkerResponse: Decodable {
        let ok: Bool?
        let ticket_id: String?
        let error: String?
    }

    /// 采集当前设备的脱敏诊断快照（严格排除服务器地址、API 密钥、密码与对话正文）
    static func collectDiagnostics(appState: AppState) -> FeedbackDiagnosticSnapshot {
        let info = Bundle.main.infoDictionary
        let shortVersion = info?["CFBundleShortVersionString"] as? String ?? "1.0.0"
        let buildNumber = info?["CFBundleVersion"] as? String ?? "0"
        let osVer = ProcessInfo.processInfo.operatingSystemVersion
        let iosVersion = "iOS \(osVer.majorVersion).\(osVer.minorVersion).\(osVer.patchVersion)"
        let deviceModel = hardwareModelIdentifier()
        let localeID = Locale.current.identifier
        let modelLabel: String = {
            if let model = appState.defaultModel, !model.isEmpty {
                return ModelDisplayNames.triggerLabel(for: model)
            }
            return "未选择"
        }()

        let crashes = CrashReportStore.shared.all()
        let crashSummaries = crashes.prefix(3).map { record -> String in
            let exc = record.exceptionType ?? record.terminationNamespace ?? record.kind.rawValue
            let code = record.terminationCode.map { " (\($0))" } ?? ""
            return "\(record.kind.rawValue): \(exc)\(code)"
        }

        let recentTraces = Array(ChatDiagTrace.snapshots.suffix(10))

        return FeedbackDiagnosticSnapshot(
            appVersion: shortVersion,
            buildNumber: buildNumber,
            iosVersion: iosVersion,
            deviceModel: deviceModel,
            localeIdentifier: localeID,
            serverConfigured: appState.config != nil,
            activeModelLabel: modelLabel,
            recentCrashCount: crashes.count,
            recentCrashSummaries: crashSummaries,
            recentTraceLines: recentTraces,
            generatedAtISO8601: SharedFormatterPool.shared.formatISO8601()
        )
    }

    /// 将用户选择的截图压缩至合适尺寸与体积（最长边 ≤ 1280pt，JPEG 0.72），避免 Worker 请求过大
    static func encodeScreenshots(_ images: [UIImage]) -> [FeedbackImageAttachment] {
        images.prefix(3).enumerated().compactMap { index, image in
            let resized = downscaleIfNeeded(image, maxEdge: 1280)
            guard let data = resized.jpegData(compressionQuality: 0.72) else { return nil }
            return FeedbackImageAttachment(
                filename: "screenshot-\(index + 1).jpg",
                mimeType: "image/jpeg",
                base64Data: data.base64EncodedString()
            )
        }
    }

    /// 组装可复制或邮件发送的纯文本反馈摘要
    static func buildPlainTextReport(
        category: FeedbackCategory,
        message: String,
        contact: String?,
        diagnostics: FeedbackDiagnosticSnapshot?
    ) -> String {
        var sections: [String] = [
            "【OneDay 反馈】\(category.title)",
            "",
            message.trimmingCharacters(in: .whitespacesAndNewlines),
        ]
        if let contact, !contact.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            sections.append("")
            sections.append("联系方式：\(contact.trimmingCharacters(in: .whitespacesAndNewlines))")
        }
        if let diagnostics {
            sections.append("")
            sections.append("—— 脱敏诊断信息 ——")
            sections.append(diagnostics.formattedPlainText)
        }
        return sections.joined(separator: "\n")
    }

    /// 提交反馈至 Cloudflare Worker；若尚未配置端点或网络异常，返回 `.fallbackRequired`
    static func submit(
        category: FeedbackCategory,
        message: String,
        contact: String?,
        includeDiagnostics: Bool,
        screenshots: [UIImage],
        appState: AppState
    ) async -> FeedbackSubmissionResult {
        let trimmedMessage = message.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedContact = contact?.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalContact = (trimmedContact?.isEmpty == false) ? trimmedContact : nil
        let diagnostics = includeDiagnostics ? collectDiagnostics(appState: appState) : nil

        guard let endpointURL = FeedbackEndpointConfig.endpointURL else {
            return .fallbackRequired(
                reason: "尚未配置云端反馈接收地址，可直接通过系统邮件或 GitHub 提交，或先复制脱敏报告。"
            )
        }

        let attachments = encodeScreenshots(screenshots)
        let payload = FeedbackSubmissionPayload(
            category: category,
            message: trimmedMessage,
            contact: finalContact,
            diagnostics: diagnostics,
            screenshots: attachments,
            submittedAt: SharedFormatterPool.shared.formatISO8601()
        )

        var request = URLRequest(url: endpointURL)
        request.httpMethod = "POST"
        request.timeoutInterval = 18
        request.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        request.setValue("OneDay-iOS", forHTTPHeaderField: "X-OneDay-Client")
        if let token = FeedbackEndpointConfig.clientHeader {
            request.setValue(token, forHTTPHeaderField: "X-OneDay-Feedback-Token")
        }

        do {
            request.httpBody = try JSONEncoder().encode(payload)
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                return .fallbackRequired(reason: "反馈服务响应异常，请改用下方备用方式提交。")
            }
            guard (200...299).contains(http.statusCode) else {
                let decoded = try? JSONDecoder().decode(WorkerResponse.self, from: data)
                let errMsg = decoded?.error ?? "服务返回状态码 \(http.statusCode)"
                return .fallbackRequired(reason: "提交未成功（\(errMsg)），你可以重试或使用下方备用方式。")
            }

            let decoded = try? JSONDecoder().decode(WorkerResponse.self, from: data)
            let ticketID = decoded?.ticket_id?.isEmpty == false
                ? decoded!.ticket_id!
                : fallbackTicketID()

            let excerpt = String(trimmedMessage.prefix(64))
            FeedbackHistoryStore.append(
                FeedbackHistoryEntry(
                    ticketID: ticketID,
                    category: category,
                    excerpt: excerpt,
                    includedDiagnostics: includeDiagnostics,
                    screenshotCount: attachments.count
                )
            )
            return .submitted(ticketID: ticketID)
        } catch {
            return .fallbackRequired(
                reason: "网络连接失败（\(error.localizedDescription)），已保留你填写的内容，可重试或使用下方备用方式。"
            )
        }
    }

    private static func fallbackTicketID() -> String {
        let suffix = String(UUID().uuidString.prefix(6)).uppercased()
        return "OD-\(suffix)"
    }

    private static func hardwareModelIdentifier() -> String {
        var sysinfo = utsname()
        uname(&sysinfo)
        return withUnsafePointer(to: &sysinfo.machine) {
            $0.withMemoryRebound(to: CChar.self, capacity: 1) {
                String(cString: $0)
            }
        }
    }

    private static func downscaleIfNeeded(_ image: UIImage, maxEdge: CGFloat) -> UIImage {
        let size = image.size
        let longest = max(size.width, size.height)
        guard longest > maxEdge, longest > 0 else { return image }
        let ratio = maxEdge / longest
        let targetSize = CGSize(width: size.width * ratio, height: size.height * ratio)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(size: targetSize, format: format)
        return renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: targetSize))
        }
    }
}
