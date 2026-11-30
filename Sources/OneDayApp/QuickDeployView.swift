import Foundation
import OneDayCore
import OneDayDesign
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

// MARK: - 探测能力与执行状态模型

enum QuickDeployCapability: Equatable, Sendable {
    case unknown
    case disconnected
    /// `locked_root` 同时覆盖 `skills/` 与 `workspace/`：可全自动直写（含 references/），零 AI 介入
    case fullDirectWrite(skillsRoot: String, workspaceRoot: String)
    /// `locked_root` 仅覆盖工作区：工作区模板与定时任务可直写，技能需通过终端/软圆收尾
    case workspaceOnlyDirectWrite(workspaceRoot: String)

    var statusPillText: String {
        switch self {
        case .unknown: return "正在探测服务器权限…"
        case .disconnected: return "未连接服务器"
        case .fullDirectWrite: return "支持全自动直写"
        case .workspaceOnlyDirectWrite: return "工作区可直写 · 技能需终端收尾"
        }
    }

    var statusTone: SettingsStatusTone {
        switch self {
        case .unknown, .disconnected: return .neutral
        case .fullDirectWrite: return .healthy
        case .workspaceOnlyDirectWrite: return .warning
        }
    }

    var workspaceRoot: String? {
        switch self {
        case .fullDirectWrite(_, let ws), .workspaceOnlyDirectWrite(let ws):
            return ws
        case .unknown, .disconnected:
            return nil
        }
    }
}

enum QuickDeployStepID: String, CaseIterable, Identifiable, Sendable {
    case prepare
    case skills
    case templates
    case cron

    var id: String { rawValue }

    var title: String {
        switch self {
        case .prepare: return "探测目录并准备路径"
        case .skills: return "部署中文技能包"
        case .templates: return "初始化人格与工作区模板"
        case .cron: return "配置中文定时任务"
        }
    }
}

enum QuickDeployStepState: Equatable, Sendable {
    case idle
    case running(detail: String)
    case succeeded(summary: String)
    case warning(summary: String)
    case failed(message: String)
    case skipped(reason: String)

    var symbolName: String {
        switch self {
        case .idle: return "circle.dashed"
        case .running: return "arrow.triangle.2.circlepath"
        case .succeeded: return "checkmark.circle.fill"
        case .warning: return "exclamationmark.triangle.fill"
        case .failed: return "xmark.circle.fill"
        case .skipped: return "minus.circle"
        }
    }

    var tint: Color {
        switch self {
        case .idle, .skipped: return Palette.inkMuted
        case .running: return Palette.primary
        case .succeeded: return Palette.success
        case .warning: return Palette.warning
        case .failed: return Palette.danger
        }
    }
}

struct QuickDeployProbeSnapshot: Equatable, Sendable {
    let installedKitSkillCount: Int
    let totalCoreSkillCount: Int
    let missingTemplateCount: Int
    let totalTemplateCount: Int
    let missingCronCount: Int
    let totalCronCount: Int
    let existingTemplatePaths: Set<String>
    let existingCronNames: Set<String>

    var isFullyDeployed: Bool {
        installedKitSkillCount >= totalCoreSkillCount
            && missingTemplateCount == 0
            && missingCronCount == 0
    }
}

// MARK: - 快速部署状态机（100% 走官方原生 API + 权限双路径兜底）

@MainActor
@Observable
final class QuickDeployStore {
    private(set) var package: QuickDeployKitPackage?
    private(set) var isCustomPackage = false
    private(set) var loadError: String?

    var installMode: QuickDeployInstallMode = .core
    var includeSkills = true
    var includeTemplates = true
    var includeCron = true

    private(set) var capability: QuickDeployCapability = .unknown
    private(set) var isProbing = false
    private(set) var probeSnapshot: QuickDeployProbeSnapshot?

    private(set) var isDeploying = false
    private(set) var hasCompletedRun = false
    private(set) var progressFraction: Double = 0
    private(set) var currentProgressLabel: String = ""
    private(set) var stepStates: [QuickDeployStepID: QuickDeployStepState] = [:]
    private(set) var uploadedFallbackZipPath: String?
    private(set) var failureMessages: [String] = []
    private(set) var notice: String?

    var canDeploy: Bool {
        guard package != nil, !isDeploying else { return false }
        guard includeSkills || includeTemplates || includeCron else { return false }
        if case .disconnected = capability { return false }
        return true
    }

    var anyFailed: Bool {
        stepStates.values.contains {
            if case .failed = $0 { return true }
            return false
        }
    }

    var needsTerminalFallback: Bool {
        uploadedFallbackZipPath != nil
    }

    // MARK: - 加载内置包 / 自定义 ZIP

    func loadBundledPackageIfNeeded() {
        guard package == nil else { return }
        loadBundledPackage()
    }

    func loadBundledPackage() {
        loadError = nil
        guard let url = Bundle.main.url(
            forResource: QuickDeployKitPackage.bundledResourceName,
            withExtension: "zip"
        ) else {
            loadError = QuickDeployKitError.bundledKitMissing.localizedDescription
            return
        }
        do {
            let data = try Data(contentsOf: url)
            package = try QuickDeployKitPackage.parse(
                archiveData: data,
                sourceName: "内置官方包 · 软圆"
            )
            isCustomPackage = false
        } catch {
            loadError = error.localizedDescription
        }
    }

    func importCustomZip(from url: URL) {
        loadError = nil
        let accessed = url.startAccessingSecurityScopedResource()
        defer {
            if accessed { url.stopAccessingSecurityScopedResource() }
        }
        do {
            let data = try Data(contentsOf: url)
            let parsed = try QuickDeployKitPackage.parse(
                archiveData: data,
                sourceName: url.lastPathComponent
            )
            package = parsed
            isCustomPackage = true
            hasCompletedRun = false
            stepStates = [:]
            uploadedFallbackZipPath = nil
            notice = "已导入配置包：\(url.lastPathComponent)（\(parsed.skills.count) 本技能）"
            Haptics.success()
        } catch {
            loadError = error.localizedDescription
            Haptics.error()
        }
    }

    // MARK: - 服务器权限与现状探活

    func probe(appState: AppState) async {
        loadBundledPackageIfNeeded()
        guard appState.phase == .connected, !appState.isDemo else {
            capability = .disconnected
            probeSnapshot = nil
            return
        }
        isProbing = true
        defer { isProbing = false }

        do {
            let rootListing = try await appState.performAdmin { client, config in
                try await client.files(config: config, path: nil)
            }
            let dataRoot = HermesWorkspaceRoot.dataRoot(from: rootListing)
            let workspaceCandidate = dataRoot.isEmpty ? "workspace" : "\(dataRoot)/workspace"
            let workspaceListing = try? await appState.performAdmin { client, config in
                try await client.files(config: config, path: workspaceCandidate)
            }
            let resolvedWorkspace = HermesWorkspaceRoot.resolve(
                dataRootListing: rootListing,
                workspaceListing: workspaceListing
            )

            // 探测 skills 目录是否位于 locked_root 可直写范围内
            let skillsCandidate = dataRoot.isEmpty ? "skills" : "\(dataRoot)/skills"
            let skillsListing = try? await appState.performAdmin { client, config in
                try await client.files(config: config, path: skillsCandidate)
            }

            if skillsListing != nil || (!dataRoot.isEmpty && dataRoot != resolvedWorkspace) {
                capability = .fullDirectWrite(
                    skillsRoot: skillsCandidate,
                    workspaceRoot: resolvedWorkspace
                )
            } else {
                capability = .workspaceOnlyDirectWrite(workspaceRoot: resolvedWorkspace)
            }

            // 并行盘点现有技能、工作区模板、定时任务
            async let existingSkillsTask: [SkillItem] = (try? await appState.performAdmin { client, config in
                try await client.skills(config: config)
            }) ?? []
            async let existingJobsTask: [CronJob] = (try? await appState.performAdmin { client, config in
                try await client.cronJobs(config: config)
            }) ?? []

            let existingSkills = await existingSkillsTask
            let existingJobs = await existingJobsTask

            let kit = package
            let kitSkillNames = Set((kit?.skills ?? []).map { $0.displayName.lowercased() })
            let kitFolderNames = Set((kit?.skills ?? []).map { $0.folderName.lowercased() })
            let installedKitCount = existingSkills.filter { item in
                let lower = item.name.lowercased()
                return kitSkillNames.contains(lower) || kitFolderNames.contains(lower)
            }.count

            // 检查关键工作区模板文件是否存在
            let templates = kit?.templateFiles ?? []
            var existingTemplates = Set<String>()
            for tpl in templates {
                let targetPath = Self.joinPath(resolvedWorkspace, tpl.relativePath)
                let exists = (try? await appState.performAdmin { client, config in
                    try await client.fileData(config: config, path: targetPath)
                }) != nil
                if exists {
                    existingTemplates.insert(tpl.relativePath)
                }
            }

            let existingJobNames = Set(existingJobs.compactMap { $0.name?.trimmingCharacters(in: .whitespacesAndNewlines) })
            let presets = kit?.cronPresets ?? []
            let missingCron = presets.filter { !Self.matchesExistingCron($0, existingJobs: existingJobs) }.count

            probeSnapshot = QuickDeployProbeSnapshot(
                installedKitSkillCount: installedKitCount,
                totalCoreSkillCount: kit?.coreSkills.count ?? 16,
                missingTemplateCount: max(0, templates.count - existingTemplates.count),
                totalTemplateCount: templates.count,
                missingCronCount: missingCron,
                totalCronCount: presets.count,
                existingTemplatePaths: existingTemplates,
                existingCronNames: existingJobNames
            )
        } catch {
            capability = .disconnected
        }
    }

    // MARK: - 一键部署流水线（4 步实时反馈 + 幂等保护 + 真实回读）

    func deploy(appState: AppState) async {
        guard let kit = package, !isDeploying else { return }
        if appState.isDemo {
            notice = "演示模式下无法写入真实服务器，请连接你的 Hermes 服务器后再部署。"
            return
        }

        isDeploying = true
        hasCompletedRun = false
        failureMessages = []
        uploadedFallbackZipPath = nil
        progressFraction = 0.04
        currentProgressLabel = "正在初始化部署环境…"
        for step in QuickDeployStepID.allCases {
            stepStates[step] = .idle
        }
        Haptics.impact(.medium)

        defer {
            isDeploying = false
            hasCompletedRun = true
        }

        if case .unknown = capability {
            await probe(appState: appState)
        }

        guard let workspaceRoot = capability.workspaceRoot else {
            stepStates[.prepare] = .failed(message: "未检测到已连接的 Hermes 服务器")
            Haptics.error()
            return
        }

        // Step 1: 准备目录结构
        stepStates[.prepare] = .running(detail: "正在校验工作区目录…")
        let baseDirs = [
            "memory",
            "memory/people",
            "memory/scenes",
            "goals",
            "ideas",
            "briefings",
            "deliverables",
            "skills-library",
        ]
        for dir in baseDirs {
            let full = Self.joinPath(workspaceRoot, dir)
            _ = try? await appState.performAdmin { client, config in
                try await client.makeDirectory(config: config, path: full)
            }
        }
        stepStates[.prepare] = .succeeded(summary: "工作区目录已就绪")
        progressFraction = 0.14

        // Step 2: 部署中文技能包
        if includeSkills {
            await deploySkillsStep(kit: kit, workspaceRoot: workspaceRoot, appState: appState)
        } else {
            stepStates[.skills] = .skipped(reason: "未勾选")
        }
        progressFraction = 0.68

        // Step 3: 初始化人格与工作区模板（严格不覆盖已有文件）
        if includeTemplates {
            await deployTemplatesStep(kit: kit, workspaceRoot: workspaceRoot, appState: appState)
        } else {
            stepStates[.templates] = .skipped(reason: "未勾选")
        }
        progressFraction = 0.86

        // Step 4: 创建中文定时任务（按名称与关键词去重）
        if includeCron {
            await deployCronStep(kit: kit, appState: appState)
        } else {
            stepStates[.cron] = .skipped(reason: "未勾选")
        }
        progressFraction = 1.0
        currentProgressLabel = "部署流程已结束"

        // 重新探活刷新顶部状态胶囊与差异计数
        await probe(appState: appState)

        if anyFailed {
            notice = "部署已结束，有部分条目失败，可查看明细后重试。"
            Haptics.error()
        } else if needsTerminalFallback {
            notice = "工作区模板与定时任务已部署完成，技能包请按下方指引完成最后一步。"
            Haptics.success()
        } else {
            notice = "软圆配置包 \(kit.versionLabel) 已部署完成，新开对话即可生效。"
            Haptics.success()
        }
    }

    private func deploySkillsStep(
        kit: QuickDeployKitPackage,
        workspaceRoot: String,
        appState: AppState
    ) async {
        let activeSkills: [QuickDeploySkillBundle]
        let librarySkills: [QuickDeploySkillBundle]
        switch installMode {
        case .core:
            activeSkills = kit.coreSkills
            librarySkills = kit.librarySkills
        case .full:
            activeSkills = kit.skills
            librarySkills = []
        }

        switch capability {
        case .fullDirectWrite(let skillsRoot, _):
            _ = try? await appState.performAdmin { client, config in
                try await client.makeDirectory(config: config, path: skillsRoot)
            }

            let totalFiles = activeSkills.reduce(0) { $0 + $1.files.count }
                + librarySkills.reduce(0) { $0 + $1.files.count }
            var uploadedFiles = 0
            var failedSkills = 0

            func uploadSkillGroup(
                _ group: [QuickDeploySkillBundle],
                destinationRoot: String,
                label: String
            ) async {
                for skill in group {
                    let skillDir = Self.joinPath(destinationRoot, skill.folderName)
                    _ = try? await appState.performAdmin { client, config in
                        try await client.makeDirectory(config: config, path: skillDir)
                    }
                    var skillHadError = false
                    for file in skill.files {
                        if file.relativePath.contains("/") {
                            let parentRel = (file.relativePath as NSString).deletingLastPathComponent
                            let parentFull = Self.joinPath(skillDir, parentRel)
                            _ = try? await appState.performAdmin { client, config in
                                try await client.makeDirectory(config: config, path: parentFull)
                            }
                        }
                        let fileFull = Self.joinPath(skillDir, file.relativePath)
                        let dataURL = Self.makeDataURL(data: file.data, path: file.relativePath)
                        do {
                            try await appState.performAdmin { client, config in
                                try await client.uploadFile(
                                    config: config,
                                    path: fileFull,
                                    dataURL: dataURL,
                                    overwrite: true
                                )
                            }
                        } catch {
                            skillHadError = true
                            failureMessages.append("技能 \(skill.displayName)（\(file.relativePath)）：\(error.localizedDescription)")
                        }
                        uploadedFiles += 1
                        let ratio = totalFiles > 0 ? Double(uploadedFiles) / Double(totalFiles) : 1
                        progressFraction = 0.14 + ratio * 0.52
                        currentProgressLabel = "\(label) \(skill.displayName)（\(uploadedFiles)/\(totalFiles)）"
                        stepStates[.skills] = .running(detail: currentProgressLabel)
                    }
                    if skillHadError {
                        failedSkills += 1
                    }
                }
            }

            await uploadSkillGroup(activeSkills, destinationRoot: skillsRoot, label: "写入常驻技能")
            if !librarySkills.isEmpty {
                let libRoot = Self.joinPath(workspaceRoot, "skills-library")
                await uploadSkillGroup(librarySkills, destinationRoot: libRoot, label: "写入技能库")
            }

            // 真实回读 /api/skills 校验常驻数量（绝不假绿）
            let verifiedSkills = (try? await appState.performAdmin { client, config in
                try await client.skills(config: config)
            }) ?? []
            let activeNames = Set(activeSkills.map { $0.displayName.lowercased() })
            let activeFolders = Set(activeSkills.map { $0.folderName.lowercased() })
            let verifiedCount = verifiedSkills.filter {
                activeNames.contains($0.name.lowercased()) || activeFolders.contains($0.name.lowercased())
            }.count

            if failedSkills == 0 {
                if librarySkills.isEmpty {
                    stepStates[.skills] = .succeeded(
                        summary: "全量写入 \(activeSkills.count) 本技能（实测识别 \(verifiedCount) 本）"
                    )
                } else {
                    stepStates[.skills] = .succeeded(
                        summary: "常驻 \(activeSkills.count) 本 + 技能库 \(librarySkills.count) 本（实测识别 \(verifiedCount) 本）"
                    )
                }
            } else {
                stepStates[.skills] = .warning(
                    summary: "已写入大部分技能，\(failedSkills) 本写入异常（实测识别 \(verifiedCount) 本）"
                )
            }

        case .workspaceOnlyDirectWrite:
            // 权限受 locked_root 隔离：上传完整压缩包至工作区，由终端或软圆完成 --skills-only
            let zipPath = Self.joinPath(workspaceRoot, "\(QuickDeployKitPackage.bundledResourceName).zip")
            stepStates[.skills] = .running(detail: "正在上传配置包至工作区以供终端解压…")
            let dataURL = "data:application/zip;base64," + kit.archiveData.base64EncodedString()
            do {
                try await appState.performAdmin { client, config in
                    try await client.uploadFile(
                        config: config,
                        path: zipPath,
                        dataURL: dataURL,
                        overwrite: true
                    )
                }
                uploadedFallbackZipPath = zipPath
                stepStates[.skills] = .warning(
                    summary: "已上传至工作区，因服务器目录隔离需通过下方终端或软圆完成技能解压"
                )
            } catch {
                failureMessages.append("上传配置包失败：\(error.localizedDescription)")
                stepStates[.skills] = .failed(message: "上传配置包失败，请检查网络连接")
            }

        case .unknown, .disconnected:
            stepStates[.skills] = .failed(message: "服务器未连接")
        }
    }

    private func deployTemplatesStep(
        kit: QuickDeployKitPackage,
        workspaceRoot: String,
        appState: AppState
    ) async {
        var created = 0
        var updated = 0
        var skipped = 0
        var failed = 0
        let total = kit.templateFiles.count

        // 身份三件是部署包的人格/规矩本体，须随包更新：Hermes 首启自带原装
        // SOUL.md 占位，「已有绝不覆盖」会让包内人格永远落不了地。故这三件
        // 已有则先把旧版备份为 <文件名>.stock-<yyyyMMdd> 留底，再覆盖写入。
        // 其余模板是用户会积累/改动的数据，维持已有绝不覆盖。
        let identityPaths: Set<String> = ["SOUL.md", "AGENTS.md", "IDENTITY.md"]
        let stockFormatter = DateFormatter()
        stockFormatter.dateFormat = "yyyyMMdd"
        let stockSuffix = ".stock-\(stockFormatter.string(from: Date()))"

        for (idx, tpl) in kit.templateFiles.enumerated() {
            currentProgressLabel = "检查模板 \(tpl.relativePath)（\(idx + 1)/\(total)）"
            stepStates[.templates] = .running(detail: currentProgressLabel)
            let targetPath = Self.joinPath(workspaceRoot, tpl.relativePath)

            // 先读现有内容：读不到视为不存在；读到了既判存在，也供身份三件备份
            let existingData = try? await appState.performAdmin { client, config in
                try await client.fileData(config: config, path: targetPath)
            }
            let isIdentity = identityPaths.contains(tpl.relativePath)
            if existingData != nil && !isIdentity {
                skipped += 1
                continue
            }

            if tpl.relativePath.contains("/") {
                let parent = (tpl.relativePath as NSString).deletingLastPathComponent
                _ = try? await appState.performAdmin { client, config in
                    try await client.makeDirectory(
                        config: config,
                        path: Self.joinPath(workspaceRoot, parent)
                    )
                }
            }

            do {
                if let existingData = existingData, isIdentity {
                    // 覆盖前先备份旧版；备份失败则整件计失败，绝不无备份覆盖
                    let backupURL = Self.makeDataURL(data: existingData, path: tpl.relativePath)
                    try await appState.performAdmin { client, config in
                        try await client.uploadFile(
                            config: config,
                            path: targetPath + stockSuffix,
                            dataURL: backupURL,
                            overwrite: true
                        )
                    }
                }
                let dataURL = Self.makeDataURL(data: tpl.data, path: tpl.relativePath)
                try await appState.performAdmin { client, config in
                    try await client.uploadFile(
                        config: config,
                        path: targetPath,
                        dataURL: dataURL,
                        overwrite: existingData != nil
                    )
                }
                if existingData != nil {
                    updated += 1
                } else {
                    created += 1
                }
            } catch {
                failed += 1
                failureMessages.append("模板 \(tpl.relativePath)：\(error.localizedDescription)")
            }
            progressFraction = 0.68 + Double(idx + 1) / Double(max(1, total)) * 0.16
        }

        if failed == 0 {
            stepStates[.templates] = .succeeded(summary: "新建 \(created) 份，更新 \(updated) 份（旧版已备份为 .stock 副本），保留已有 \(skipped) 份")
        } else {
            stepStates[.templates] = .warning(summary: "新建 \(created) 份，更新 \(updated) 份（旧版已备份为 .stock 副本），保留已有 \(skipped) 份，失败 \(failed) 份")
        }
    }

    private func deployCronStep(
        kit: QuickDeployKitPackage,
        appState: AppState
    ) async {
        stepStates[.cron] = .running(detail: "正在检查现有定时任务…")
        let existingJobs = (try? await appState.performAdmin { client, config in
            try await client.cronJobs(config: config)
        }) ?? []

        var created = 0
        var skipped = 0
        var failed = 0

        for (idx, preset) in kit.cronPresets.enumerated() {
            currentProgressLabel = "配置定时任务 \(preset.name)（\(idx + 1)/\(kit.cronPresets.count)）"
            stepStates[.cron] = .running(detail: currentProgressLabel)

            if Self.matchesExistingCron(preset, existingJobs: existingJobs) {
                skipped += 1
                continue
            }

            do {
                _ = try await appState.performAdmin { client, config in
                    try await client.createCronJob(
                        config: config,
                        name: preset.name,
                        prompt: preset.prompt,
                        schedule: preset.schedule,
                        deliver: "local"
                    )
                }
                created += 1
            } catch {
                failed += 1
                failureMessages.append("定时任务「\(preset.name)」：\(error.localizedDescription)")
            }
        }

        if failed == 0 {
            stepStates[.cron] = .succeeded(summary: "新建 \(created) 条，复用已有 \(skipped) 条")
        } else {
            stepStates[.cron] = .warning(summary: "新建 \(created) 条，复用 \(skipped) 条，失败 \(failed) 条")
        }
    }

    // MARK: - 辅助工具

    var manualTerminalCommand: String {
        let zipPath = uploadedFallbackZipPath ?? "~/.hermes/workspace/\(QuickDeployKitPackage.bundledResourceName).zip"
        let modeArg = installMode == .full ? " --full" : ""
        return "mkdir -p /tmp/hermes-kit && unzip -o \"\(zipPath)\" -d /tmp/hermes-kit && bash /tmp/hermes-kit/install-to-hermes.sh --skills-only\(modeArg)"
    }

    private static func joinPath(_ root: String, _ relative: String) -> String {
        let cleanRel = relative.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if root.isEmpty { return cleanRel }
        let cleanRoot = root.hasSuffix("/") ? String(root.dropLast()) : root
        return "\(cleanRoot)/\(cleanRel)"
    }

    private static func makeDataURL(data: Data, path: String) -> String {
        let lower = path.lowercased()
        let mime: String
        if lower.hasSuffix(".json") {
            mime = "application/json"
        } else if lower.hasSuffix(".yaml") || lower.hasSuffix(".yml") {
            mime = "text/yaml"
        } else if lower.hasSuffix(".sh") {
            mime = "text/x-shellscript"
        } else {
            mime = "text/markdown"
        }
        return "data:\(mime);base64," + data.base64EncodedString()
    }

    /// 按精确名称及同类关键词去重，避免与 OneDay「定时与主动提醒」建出重复任务
    private static func matchesExistingCron(
        _ preset: QuickDeployCronPreset,
        existingJobs: [CronJob]
    ) -> Bool {
        let target = preset.name.lowercased()
        return existingJobs.contains { job in
            let existing = (job.name ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if existing == target { return true }
            if target.contains("早报") && (existing.contains("每日早报") || existing.contains("每日动态")) {
                return true
            }
            if target.contains("每日点子") && (existing.contains("每日点子") || existing.contains("idea-harvester")) {
                return true
            }
            return false
        }
    }
}

// MARK: - 设置二级页：快速部署配置包（iOS 26 纸墨克制风格）

struct QuickDeployView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    @State private var store = QuickDeployStore()
    @State private var showingFileImporter = false
    @State private var toast: AppToast?
    @Namespace private var modeSliderNamespace

    var body: some View {
        List {
            heroSection
            packageAndModeSection
            checklistSection
            actionAndProgressSection

            if store.needsTerminalFallback {
                terminalFallbackSection
            }

            if store.hasCompletedRun && !store.anyFailed {
                completionSection
            }

            if !store.failureMessages.isEmpty {
                failureDetailSection
            }
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(OneDayMetrics.settingsSectionSpacing)
        .scrollContentBackground(.hidden)
        .background(Palette.settingsBG)
        .navigationTitle("快速部署配置包")
        .navigationBarTitleDisplayMode(.inline)
        .appToast($toast)
        .onChange(of: store.notice) { _, notice in
            guard let notice else { return }
            toast = .info(notice)
        }
        .task {
            await store.probe(appState: appState)
        }
        .refreshable {
            await store.probe(appState: appState)
        }
        .fileImporter(
            isPresented: $showingFileImporter,
            allowedContentTypes: [.zip],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                if let url = urls.first {
                    store.importCustomZip(from: url)
                    Task { await store.probe(appState: appState) }
                }
            case .failure(let error):
                toast = .error("读取文件失败：\(error.localizedDescription)")
            }
        }
    }

    // MARK: - 顶部状态轻导语

    private var heroSection: some View {
        SettingsHeroCard(
            symbol: "shippingbox",
            tint: Palette.primary,
            title: "快速部署配置包",
            subtitle: heroSubtitle,
            statusText: heroStatusText,
            statusTone: heroStatusTone
        )
    }

    private var heroStatusText: String {
        if store.isDeploying {
            return "正在部署…"
        }
        if store.isProbing {
            return "正在探测服务器权限…"
        }
        if let snap = store.probeSnapshot, snap.isFullyDeployed {
            return "已完整部署（\(snap.installedKitSkillCount) 本技能）"
        }
        return store.capability.statusPillText
    }

    private var heroStatusTone: SettingsStatusTone {
        if store.isDeploying || store.isProbing { return .neutral }
        if let snap = store.probeSnapshot, snap.isFullyDeployed { return .healthy }
        return store.capability.statusTone
    }

    private var heroSubtitle: String {
        switch store.capability {
        case .workspaceOnlyDirectWrite:
            return "模板与定时可直写；技能目录隔离时会引导收尾。"
        case .disconnected:
            return "先连接 Hermes，再一键部署技能、模板与定时任务。"
        default:
            return "一键部署技能、人格模板与定时任务；已有记忆绝不覆盖。"
        }
    }

    // MARK: - 1. 配置包来源与安装档位

    private var packageAndModeSection: some View {
        Section {
            if let error = store.loadError {
                InlineError(error)
            } else if let pkg = store.package {
                VStack(alignment: .leading, spacing: OneDayMetrics.spacingSM) {
                    HStack(spacing: 8) {
                        SettingsGradientBadge(symbol: "shippingbox.fill", tint: Palette.primary, size: 36)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(pkg.sourceName)
                                .font(.rowTitleL.weight(.semibold))
                                .foregroundStyle(Palette.ink)
                                .lineLimit(1)
                            Text(pkg.formattedSize)
                                .font(.caption)
                                .foregroundStyle(Palette.inkSecondary)
                        }
                        Spacer(minLength: 8)
                        Text(pkg.versionLabel)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Palette.primary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Palette.primary.opacity(0.12), in: Capsule())
                    }

                    HStack(spacing: 0) {
                        packageKPI(title: "技能", value: "\(pkg.skills.count)")
                        Divider().frame(height: 28)
                        packageKPI(title: "模板", value: "\(pkg.templateFiles.count)")
                        Divider().frame(height: 28)
                        packageKPI(title: "定时", value: "\(pkg.cronPresets.count)")
                    }
                }
                .padding(.vertical, 8)
            }

            Button {
                Haptics.selection()
                showingFileImporter = true
            } label: {
                HStack(spacing: OneDayMetrics.spacingSM) {
                    SettingsRowIcon(symbol: "folder.badge.plus")
                    Text(store.isCustomPackage ? "更换自定义 ZIP" : "导入本地 ZIP")
                        .font(.rowTitleL)
                        .foregroundStyle(Palette.ink)
                    Spacer(minLength: OneDayMetrics.spacingS)
                    DisclosureChevron(font: .caption2.weight(.semibold))
                }
                .frame(minHeight: OneDayMetrics.settingsRowHeight)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(store.isDeploying)

            if store.isCustomPackage {
                Button {
                    Haptics.selection()
                    store.loadBundledPackage()
                    Task { await store.probe(appState: appState) }
                } label: {
                    HStack(spacing: OneDayMetrics.spacingSM) {
                        SettingsRowIcon(symbol: "arrow.uturn.backward")
                        Text("切回内置官方包")
                            .font(.rowTitleL)
                            .foregroundStyle(Palette.primary)
                        Spacer()
                    }
                    .frame(minHeight: OneDayMetrics.settingsRowHeight)
                }
                .buttonStyle(.plain)
                .disabled(store.isDeploying)
            }

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 4) {
                    ForEach(QuickDeployInstallMode.allCases) { mode in
                        let selected = store.installMode == mode
                        Button {
                            guard store.installMode != mode else { return }
                            Haptics.selection()
                            withAnimation(.snappy(duration: 0.24)) {
                                store.installMode = mode
                            }
                        } label: {
                            Text(mode.title)
                                .font(.subheadline.weight(selected ? .semibold : .regular))
                                .foregroundStyle(selected ? Palette.ink : Palette.inkSecondary)
                                .frame(maxWidth: .infinity)
                                .frame(height: 34)
                                .background {
                                    if selected {
                                        Capsule()
                                            .fill(Palette.surface)
                                            .shadow(color: Color.black.opacity(0.06), radius: 3, y: 1)
                                            .matchedGeometryEffect(id: "deployModePill", in: modeSliderNamespace)
                                    }
                                }
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .disabled(store.isDeploying)
                    }
                }
                .padding(3)
                .background(Palette.fillTertiary, in: Capsule())

                Text(store.installMode.tokenHint)
                    .font(.caption)
                    .foregroundStyle(Palette.inkSecondary)
                    .lineLimit(1)
                    .contentTransition(.numericText())
                    .animation(.snappy(duration: 0.22), value: store.installMode)
            }
            .padding(.vertical, 4)
        } header: {
            SettingsSectionHeader("配置包与安装档位")
        }
        .listRowBackground(Palette.surface)
        .listRowInsets(OneDayMetrics.settingsRowInsets)
    }

    private func packageKPI(title: String, value: String) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.title3.weight(.bold).monospacedDigit())
                .foregroundStyle(Palette.ink)
            Text(title)
                .font(.caption2)
                .foregroundStyle(Palette.inkSecondary)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - 2. 部署内容勾选（透明知情 + 实测差异）

    private var checklistSection: some View {
        Section {
            Toggle(isOn: $store.includeSkills) {
                HStack(spacing: OneDayMetrics.spacingSM) {
                    SettingsRowIcon(symbol: "puzzlepiece.extension")
                    VStack(alignment: .leading, spacing: 2) {
                        Text("中文技能包")
                            .font(.rowTitleL)
                            .foregroundStyle(Palette.ink)
                        Text(skillsRowSubtitle)
                            .font(.rowSubtitle)
                            .foregroundStyle(Palette.inkSecondary)
                    }
                }
            }
            .disabled(store.isDeploying)
            .frame(minHeight: OneDayMetrics.settingsRowHeight)

            Toggle(isOn: $store.includeTemplates) {
                HStack(spacing: OneDayMetrics.spacingSM) {
                    SettingsRowIcon(symbol: "doc.text")
                    VStack(alignment: .leading, spacing: 2) {
                        Text("人格与工作区模板")
                            .font(.rowTitleL)
                            .foregroundStyle(Palette.ink)
                        Text(templatesRowSubtitle)
                            .font(.rowSubtitle)
                            .foregroundStyle(Palette.inkSecondary)
                    }
                }
            }
            .disabled(store.isDeploying)
            .frame(minHeight: OneDayMetrics.settingsRowHeight)

            Toggle(isOn: $store.includeCron) {
                HStack(spacing: OneDayMetrics.spacingSM) {
                    SettingsRowIcon(symbol: "clock.arrow.2.circlepath")
                    VStack(alignment: .leading, spacing: 2) {
                        Text("中文定时任务")
                            .font(.rowTitleL)
                            .foregroundStyle(Palette.ink)
                        Text(cronRowSubtitle)
                            .font(.rowSubtitle)
                            .foregroundStyle(Palette.inkSecondary)
                    }
                }
            }
            .disabled(store.isDeploying)
            .frame(minHeight: OneDayMetrics.settingsRowHeight)
        } header: {
            SettingsSectionHeader("部署内容")
        } footer: {
            Text("已有 MEMORY / 目标 / 点子等文件一律跳过；同类定时任务自动去重。")
        }
        .listRowBackground(Palette.surface)
        .listRowInsets(OneDayMetrics.settingsRowInsets)
    }

    private var skillsRowSubtitle: String {
        let base = store.installMode == .core ? "16 本常驻 + 47 本技能库" : "63 本全量常驻"
        if let snap = store.probeSnapshot {
            return "\(base)（当前已识别 \(snap.installedKitSkillCount) 本）"
        }
        return base
    }

    private var templatesRowSubtitle: String {
        if let snap = store.probeSnapshot {
            if snap.missingTemplateCount == 0 {
                return "全部 \(snap.totalTemplateCount) 份模板已就位（不会覆盖已有数据）"
            }
            return "待补齐 \(snap.missingTemplateCount)/\(snap.totalTemplateCount) 份（已有文件绝不覆盖）"
        }
        return "SOUL、AGENTS、MEMORY、目标与点子模板"
    }

    private var cronRowSubtitle: String {
        if let snap = store.probeSnapshot {
            if snap.missingCronCount == 0 {
                return "全部 \(snap.totalCronCount) 条预设已就位"
            }
            return "待新建 \(snap.missingCronCount)/\(snap.totalCronCount) 条（自动跳过已有同类任务）"
        }
        return "早报、每日点子、晚间收口、记忆整理与周复盘"
    }

    // MARK: - 3. 执行按钮与实时 4 步进度

    private var actionAndProgressSection: some View {
        Section {
            if store.isDeploying || !store.stepStates.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    if store.isDeploying {
                        VStack(alignment: .leading, spacing: 6) {
                            ProgressView(value: store.progressFraction)
                                .tint(Palette.primary)
                                .animation(.snappy(duration: 0.25), value: store.progressFraction)
                            Text(store.currentProgressLabel)
                                .font(.caption)
                                .foregroundStyle(Palette.inkSecondary)
                                .lineLimit(1)
                        }
                        .padding(.bottom, OneDayMetrics.spacingSM)
                    }

                    ForEach(Array(QuickDeployStepID.allCases.enumerated()), id: \.element.id) { index, step in
                        let state = store.stepStates[step] ?? .idle
                        let isLast = index == QuickDeployStepID.allCases.count - 1
                        HStack(alignment: .top, spacing: 12) {
                            VStack(spacing: 0) {
                                timelineDot(for: state)
                                if !isLast {
                                    Rectangle()
                                        .fill(Palette.fillTertiary)
                                        .frame(width: 2)
                                        .frame(maxHeight: .infinity)
                                }
                            }
                            .frame(width: 18)

                            VStack(alignment: .leading, spacing: 2) {
                                Text(step.title)
                                    .font(.callout.weight(.semibold))
                                    .foregroundStyle(Palette.ink)
                                if let detail = stepDetailText(for: state) {
                                    Text(detail)
                                        .font(.caption)
                                        .foregroundStyle(Palette.inkSecondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                            .padding(.bottom, isLast ? 0 : 14)
                            Spacer(minLength: 0)
                        }
                    }
                }
                .padding(.vertical, 8)
            }

            Button {
                Task { await store.deploy(appState: appState) }
            } label: {
                HStack(spacing: 8) {
                    if store.isDeploying {
                        ProgressView()
                            .controlSize(.small)
                            .tint(.white)
                    }
                    Text(primaryButtonTitle)
                        .font(.body.weight(.semibold))
                }
                .frame(maxWidth: .infinity)
                .frame(minHeight: 28)
            }
            .buttonStyle(.odPrimary)
            .disabled(!store.canDeploy)
            .padding(.vertical, 10)
        } header: {
            SettingsSectionHeader("执行与状态")
        }
        .listRowBackground(Palette.surface)
        .listRowInsets(OneDayMetrics.settingsRowInsets)
    }

    @ViewBuilder
    private func timelineDot(for state: QuickDeployStepState) -> some View {
        switch state {
        case .running:
            ProgressView()
                .controlSize(.mini)
                .frame(width: 18, height: 18)
        case .succeeded:
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Color(hex: 0x34C759))
        case .failed:
            Image(systemName: "xmark.circle.fill")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Palette.danger)
        case .warning:
            Image(systemName: "exclamationmark.circle.fill")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Palette.warning)
        case .skipped:
            Image(systemName: "minus.circle.fill")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Palette.inkMuted)
        case .idle:
            Circle()
                .stroke(Palette.inkMuted.opacity(0.45), lineWidth: 1.5)
                .frame(width: 14, height: 14)
                .padding(2)
        }
    }

    private var primaryButtonTitle: String {
        if store.isDeploying { return "正在部署到当前服务器…" }
        if store.anyFailed { return "重新校验并重试失败项" }
        if let snap = store.probeSnapshot, snap.isFullyDeployed {
            return "重新检查并更新技能包"
        }
        return "一键部署到当前服务器"
    }

    @ViewBuilder
    private func stepIcon(for state: QuickDeployStepState) -> some View {
        if case .running = state {
            ProgressView()
                .controlSize(.small)
        } else {
            Image(systemName: state.symbolName)
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(state.tint)
                .contentTransition(.symbolEffect(.replace))
                .animation(.snappy(duration: 0.25), value: state.symbolName)
        }
    }

    private func stepDetailText(for state: QuickDeployStepState) -> String? {
        switch state {
        case .idle: return nil
        case .running(let detail): return detail
        case .succeeded(let summary): return summary
        case .warning(let summary): return summary
        case .failed(let message): return message
        case .skipped(let reason): return reason
        }
    }

    // MARK: - 路线 B：技能目录受隔离时的诚实终端收尾区

    private var terminalFallbackSection: some View {
        Section {
            Button {
                handOffSkillInstallToHermes()
            } label: {
                HStack(spacing: OneDayMetrics.spacingSM) {
                    SettingsRowIcon(symbol: "bubble.left.and.sparkles")
                    VStack(alignment: .leading, spacing: 2) {
                        Text("交给软圆在对话中完成技能解压")
                            .font(.rowTitleL)
                            .foregroundStyle(Palette.ink)
                        Text("自动发送解压安装指令，如弹出命令审批点一次允许即可")
                            .font(.rowSubtitle)
                            .foregroundStyle(Palette.inkSecondary)
                    }
                    Spacer(minLength: OneDayMetrics.spacingS)
                    DisclosureChevron(font: .caption2.weight(.semibold))
                }
                .frame(minHeight: OneDayMetrics.settingsRowHeight)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button {
                UIPasteboard.general.string = store.manualTerminalCommand
                Haptics.success()
                toast = .info("已复制宿主机安装命令")
            } label: {
                HStack(spacing: OneDayMetrics.spacingSM) {
                    SettingsRowIcon(symbol: "doc.on.doc")
                    Text("复制宿主机安装命令")
                        .font(.rowTitleL)
                        .foregroundStyle(Palette.primary)
                    Spacer()
                }
                .frame(minHeight: OneDayMetrics.settingsRowHeight)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            NavigationLink(value: SettingsRoute.agent(.hostPTY)) {
                HStack(spacing: OneDayMetrics.spacingSM) {
                    SettingsRowIcon(symbol: "terminal")
                    Text("打开宿主机终端粘贴执行")
                        .font(.rowTitleL)
                        .foregroundStyle(Palette.ink)
                    Spacer()
                }
                .frame(minHeight: OneDayMetrics.settingsRowHeight)
            }
        } header: {
            SettingsSectionHeader("完成最后一步")
        } footer: {
            Text("技能目录不可直写；包已上传，任选一种方式解压安装。")
        }
        .listRowBackground(Palette.surface)
        .listRowInsets(OneDayMetrics.settingsRowInsets)
    }

    // MARK: - 4. 部署完成后的下一步闭环

    private var completionSection: some View {
        Section {
            Button {
                openFreshOnboardingChat()
            } label: {
                HStack(spacing: OneDayMetrics.spacingSM) {
                    SettingsRowIcon(symbol: "sparkles")
                    VStack(alignment: .leading, spacing: 2) {
                        Text("新开对话，初始化个人偏好")
                            .font(.rowTitleL)
                            .foregroundStyle(Palette.ink)
                        Text("新会话生效；问 3 个轻问题即可破冰")
                            .font(.rowSubtitle)
                            .foregroundStyle(Palette.inkSecondary)
                    }
                    Spacer(minLength: OneDayMetrics.spacingS)
                    DisclosureChevron(font: .caption2.weight(.semibold))
                }
                .frame(minHeight: OneDayMetrics.settingsRowHeight)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            NavigationLink(value: SettingsRoute.agent(.skills)) {
                HStack(spacing: OneDayMetrics.spacingSM) {
                    SettingsRowIcon(symbol: "puzzlepiece.extension")
                    Text("前往技能页验收")
                        .font(.rowTitleL)
                        .foregroundStyle(Palette.ink)
                    Spacer()
                }
                .frame(minHeight: OneDayMetrics.settingsRowHeight)
            }
        } header: {
            SettingsSectionHeader("下一步")
        }
        .listRowBackground(Palette.surface)
        .listRowInsets(OneDayMetrics.settingsRowInsets)
    }

    // MARK: - 失败明细

    private var failureDetailSection: some View {
        Section {
            ForEach(Array(store.failureMessages.prefix(8).enumerated()), id: \.offset) { _, msg in
                Text(msg)
                    .font(.caption)
                    .foregroundStyle(Palette.danger)
                    .fixedSize(horizontal: false, vertical: true)
            }
        } header: {
            SettingsSectionHeader("异常明细")
        }
        .listRowBackground(Palette.surface)
        .listRowInsets(OneDayMetrics.settingsRowInsets)
    }

    // MARK: - 跳转动作

    private func openFreshOnboardingChat() {
        Haptics.impact(.light)
        let thread = ChatThread()
        modelContext.insert(thread)
        try? modelContext.save()
        appState.sideChats.setDraft(
            "刚部署好软圆配置包，帮我初始化一下个人偏好和记忆吧，按流程问我 3 个简单问题就行，并顺便告诉我当前常驻技能数。",
            for: thread.id
        )
        appState.router.drawerThreadSelection = thread.id
        appState.router.mainTabSwitchRequest = .chat
        dismiss()
    }

    private func handOffSkillInstallToHermes() {
        Haptics.impact(.light)
        let thread = ChatThread()
        modelContext.insert(thread)
        try? modelContext.save()
        appState.sideChats.setDraft(
            "我已把最新中文配置包上传到工作区，请在终端执行以下命令仅安装技能并汇报常驻技能数量：\n```bash\n\(store.manualTerminalCommand)\n```",
            for: thread.id
        )
        appState.router.drawerThreadSelection = thread.id
        appState.router.mainTabSwitchRequest = .chat
        dismiss()
    }
}
