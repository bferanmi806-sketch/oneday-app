import Foundation
import OneDayCore
import OneDayDesign
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

// MARK: - 探测能力、实时日志与执行结果模型

enum QuickDeployCapability: Equatable, Sendable {
    case unknown
    case disconnected
    /// `locked_root` 同时覆盖 `skills/` 与 `workspace/`：可全自动直写（含 references/），零 AI 介入
    case fullDirectWrite(skillsRoot: String, workspaceRoot: String)
    /// `locked_root` 仅覆盖工作区：工作区模板与定时任务可直写，技能需通过终端/天天收尾
    case workspaceOnlyDirectWrite(workspaceRoot: String)

    var statusPillText: String {
        switch self {
        case .unknown: return "正在探测服务器…"
        case .disconnected: return "未连接服务器"
        case .fullDirectWrite: return "支持全自动直写"
        case .workspaceOnlyDirectWrite: return "工作区直写 · 技能需终端收尾"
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
        case .prepare: return "目录校验"
        case .skills: return "技能包"
        case .templates: return "提示词与模板"
        case .cron: return "定时任务"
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

/// 逐条实时部署日志项（供自动滚动明细列表消费）
struct QuickDeployLogEntry: Identifiable, Equatable, Sendable {
    enum Status: Equatable, Sendable {
        case succeeded(String)
        case skipped(String)
        case failed(String)
    }

    let id = UUID()
    let category: String
    let name: String
    let status: Status

    var isFailure: Bool {
        if case .failed = status { return true }
        return false
    }
}

/// 诚实三态部署终局（绝不把失败/部分失败包装成成功）
enum QuickDeployRunOutcome: Equatable, Sendable {
    case idle
    case running
    case allSucceeded
    case partialFailure
    case allFailed
}

struct QuickDeployProbeSnapshot: Equatable, Sendable {
    /// 服务端当前已识别到的套件技能数（按全量套件匹配）
    let installedKitSkillCount: Int
    /// 服务端当前已识别到的核心技能数
    let installedCoreSkillCount: Int
    let totalCoreSkillCount: Int
    let totalAllSkillCount: Int

    /// 核心提示词与人格文件（SYSTEM_PROMPT / SOUL / AGENTS / IDENTITY）
    let installedPromptCount: Int
    let totalPromptCount: Int

    /// 其余工作区模板文件
    let installedWorkspaceTemplateCount: Int
    let totalWorkspaceTemplateCount: Int

    /// 定时任务预设
    let installedCronCount: Int
    let totalCronCount: Int

    let existingTemplatePaths: Set<String>
    let existingCronNames: Set<String>

    var missingTemplateCount: Int {
        max(0, (totalPromptCount + totalWorkspaceTemplateCount) - (installedPromptCount + installedWorkspaceTemplateCount))
    }

    var totalTemplateCount: Int {
        totalPromptCount + totalWorkspaceTemplateCount
    }

    var missingCronCount: Int {
        max(0, totalCronCount - installedCronCount)
    }

    func targetSkillCount(for mode: QuickDeployInstallMode) -> Int {
        mode == .core ? totalCoreSkillCount : totalAllSkillCount
    }

    func installedSkillCount(for mode: QuickDeployInstallMode) -> Int {
        mode == .core ? installedCoreSkillCount : installedKitSkillCount
    }

    func isFullyDeployed(for mode: QuickDeployInstallMode) -> Bool {
        installedSkillCount(for: mode) >= targetSkillCount(for: mode)
            && missingTemplateCount == 0
            && missingCronCount == 0
    }
}

// MARK: - 快速部署状态机（100% 走官方原生 API + 实时滚动日志 + 严格真实判定）

@MainActor
@Observable
final class QuickDeployStore {
    static let promptRelativePaths: Set<String> = [
        "SYSTEM_PROMPT.md", "SOUL.md", "AGENTS.md", "IDENTITY.md",
    ]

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
    private(set) var logs: [QuickDeployLogEntry] = []
    private(set) var succeededCount = 0
    private(set) var skippedCount = 0
    private(set) var failedCount = 0
    private(set) var uploadedFallbackZipPath: String?
    private(set) var notice: String?

    var canDeploy: Bool {
        guard package != nil, !isDeploying else { return false }
        guard includeSkills || includeTemplates || includeCron else { return false }
        if case .disconnected = capability { return false }
        return true
    }

    var hasAnyStepError: Bool {
        stepStates.values.contains {
            switch $0 {
            case .failed, .warning: return true
            default: return false
            }
        }
    }

    var runOutcome: QuickDeployRunOutcome {
        if isDeploying { return .running }
        guard hasCompletedRun else { return .idle }
        if failedCount == 0 && !hasAnyStepError {
            return .allSucceeded
        }
        if succeededCount > 0 || skippedCount > 0 {
            return .partialFailure
        }
        return .allFailed
    }

    var needsTerminalFallback: Bool {
        uploadedFallbackZipPath != nil
    }

    var failedLogs: [QuickDeployLogEntry] {
        logs.filter(\.isFailure)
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
                sourceName: "天天官方配置包"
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
            logs = []
            succeededCount = 0
            skippedCount = 0
            failedCount = 0
            uploadedFallbackZipPath = nil
            notice = "已导入配置包：\(url.lastPathComponent)（\(parsed.skills.count) 本技能）"
            Haptics.success()
        } catch {
            loadError = error.localizedDescription
            Haptics.error()
        }
    }

    // MARK: - 服务器权限与实时资产盘点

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

            async let existingSkillsTask: [SkillItem] = (try? await appState.performAdmin { client, config in
                try await client.skills(config: config)
            }) ?? []
            async let existingJobsTask: [CronJob] = (try? await appState.performAdmin { client, config in
                try await client.cronJobs(config: config)
            }) ?? []

            let existingSkills = await existingSkillsTask
            let existingJobs = await existingJobsTask

            let kit = package
            let allSkillNames = Set((kit?.skills ?? []).map { $0.displayName.lowercased() })
            let allFolderNames = Set((kit?.skills ?? []).map { $0.folderName.lowercased() })
            let coreSkillNames = Set((kit?.coreSkills ?? []).map { $0.displayName.lowercased() })
            let coreFolderNames = Set((kit?.coreSkills ?? []).map { $0.folderName.lowercased() })

            let installedKitCount = existingSkills.filter { item in
                let lower = item.name.lowercased()
                return allSkillNames.contains(lower) || allFolderNames.contains(lower)
            }.count
            let installedCoreCount = existingSkills.filter { item in
                let lower = item.name.lowercased()
                return coreSkillNames.contains(lower) || coreFolderNames.contains(lower)
            }.count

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

            let promptFiles = templates.filter { Self.promptRelativePaths.contains($0.relativePath) }
            let workspaceOnlyTemplates = templates.filter { !Self.promptRelativePaths.contains($0.relativePath) }
            let installedPrompts = promptFiles.filter { existingTemplates.contains($0.relativePath) }.count
            let installedWorkspaceTpl = workspaceOnlyTemplates.filter { existingTemplates.contains($0.relativePath) }.count

            let existingJobNames = Set(existingJobs.compactMap { $0.name?.trimmingCharacters(in: .whitespacesAndNewlines) })
            let presets = kit?.cronPresets ?? []
            let installedCron = presets.filter { Self.matchesExistingCron($0, existingJobs: existingJobs) }.count

            probeSnapshot = QuickDeployProbeSnapshot(
                installedKitSkillCount: installedKitCount,
                installedCoreSkillCount: installedCoreCount,
                totalCoreSkillCount: kit?.coreSkills.count ?? 16,
                totalAllSkillCount: kit?.skills.count ?? 62,
                installedPromptCount: installedPrompts,
                totalPromptCount: promptFiles.count,
                installedWorkspaceTemplateCount: installedWorkspaceTpl,
                totalWorkspaceTemplateCount: workspaceOnlyTemplates.count,
                installedCronCount: installedCron,
                totalCronCount: presets.count,
                existingTemplatePaths: existingTemplates,
                existingCronNames: existingJobNames
            )
        } catch {
            capability = .disconnected
        }
    }

    // MARK: - 一键部署流水线（逐项实时滚动日志 + 诚实三态校验）

    func deploy(appState: AppState) async {
        guard let kit = package, !isDeploying else { return }
        if appState.isDemo {
            notice = "演示模式下无法写入真实服务器，请连接你的 Hermes 服务器后再部署。"
            return
        }

        isDeploying = true
        hasCompletedRun = false
        logs = []
        succeededCount = 0
        skippedCount = 0
        failedCount = 0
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
            recordLog(category: "环境", name: "连接状态校验", status: .failed("服务器未连接"))
            Haptics.error()
            return
        }

        // Step 1: 准备目录结构
        stepStates[.prepare] = .running(detail: "正在校验工作区目录…")
        let baseDirs = [
            "memory", "memory/people", "memory/scenes",
            "goals", "ideas", "briefings", "deliverables", "skills-library",
        ]
        for dir in baseDirs {
            let full = Self.joinPath(workspaceRoot, dir)
            _ = try? await appState.performAdmin { client, config in
                try await client.makeDirectory(config: config, path: full)
            }
        }
        stepStates[.prepare] = .succeeded(summary: "工作区目录已就绪")
        recordLog(category: "目录", name: "工作区基础目录（8 个）", status: .succeeded("就绪"))
        progressFraction = 0.12

        // Step 2: 部署中文技能包
        if includeSkills {
            await deploySkillsStep(kit: kit, workspaceRoot: workspaceRoot, appState: appState)
        } else {
            stepStates[.skills] = .skipped(reason: "未勾选")
        }
        progressFraction = 0.68

        // Step 3: 初始化系统提示词、人格与工作区模板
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
        currentProgressLabel = "正在回读服务器最新资产数…"

        await probe(appState: appState)
        currentProgressLabel = "校验完成"

        switch runOutcome {
        case .allSucceeded:
            notice = "部署完成：成功 \(succeededCount) 项，跳过 \(skippedCount) 项，0 失败。"
            Haptics.success()
        case .partialFailure:
            notice = "部署部分完成：成功 \(succeededCount) 项，失败 \(failedCount) 项，请查看下方日志明细。"
            Haptics.error()
        case .allFailed:
            notice = "部署失败：共 \(failedCount) 项写入失败，请检查服务器权限与网络。"
            Haptics.error()
        default:
            break
        }
    }

    private func recordLog(
        category: String,
        name: String,
        status: QuickDeployLogEntry.Status
    ) {
        switch status {
        case .succeeded: succeededCount += 1
        case .skipped: skippedCount += 1
        case .failed: failedCount += 1
        }
        logs.append(QuickDeployLogEntry(category: category, name: name, status: status))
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

            let totalSkills = activeSkills.count + librarySkills.count
            var processedSkills = 0
            var succeededSkills = 0
            var failedSkills = 0

            func uploadSkillGroup(
                _ group: [QuickDeploySkillBundle],
                destinationRoot: String,
                tag: String
            ) async {
                for skill in group {
                    let skillDir = Self.joinPath(destinationRoot, skill.folderName)
                    _ = try? await appState.performAdmin { client, config in
                        try await client.makeDirectory(config: config, path: skillDir)
                    }
                    var firstError: String?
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
                            if firstError == nil {
                                firstError = (error as? HermesError)?.userMessage ?? error.localizedDescription
                            }
                        }
                    }

                    processedSkills += 1
                    let ratio = totalSkills > 0 ? Double(processedSkills) / Double(totalSkills) : 1
                    progressFraction = 0.12 + ratio * 0.54
                    currentProgressLabel = "\(tag) \(skill.displayName)（\(processedSkills)/\(totalSkills)）"
                    stepStates[.skills] = .running(detail: currentProgressLabel)

                    if let err = firstError {
                        failedSkills += 1
                        recordLog(category: tag, name: skill.displayName, status: .failed(err))
                    } else {
                        succeededSkills += 1
                        recordLog(category: tag, name: skill.displayName, status: .succeeded("\(skill.files.count) 文件"))
                    }
                }
            }

            await uploadSkillGroup(activeSkills, destinationRoot: skillsRoot, tag: "常驻技能")
            if !librarySkills.isEmpty {
                let libRoot = Self.joinPath(workspaceRoot, "skills-library")
                await uploadSkillGroup(librarySkills, destinationRoot: libRoot, tag: "技能库")
            }

            let verifiedSkills = (try? await appState.performAdmin { client, config in
                try await client.skills(config: config)
            }) ?? []
            let activeNames = Set(activeSkills.map { $0.displayName.lowercased() })
            let activeFolders = Set(activeSkills.map { $0.folderName.lowercased() })
            let verifiedCount = verifiedSkills.filter {
                activeNames.contains($0.name.lowercased()) || activeFolders.contains($0.name.lowercased())
            }.count

            if failedSkills == 0 {
                stepStates[.skills] = .succeeded(
                    summary: "成功 \(succeededSkills) 本（服务端实测识别 \(verifiedCount) 本）"
                )
            } else if succeededSkills == 0 {
                stepStates[.skills] = .failed(
                    message: "全部 \(failedSkills) 本技能写入失败"
                )
            } else {
                stepStates[.skills] = .warning(
                    summary: "成功 \(succeededSkills) 本，失败 \(failedSkills) 本（实测识别 \(verifiedCount) 本）"
                )
            }

        case .workspaceOnlyDirectWrite:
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
                    summary: "已上传至工作区，因目录隔离需通过下方终端或天天完成技能解压"
                )
                recordLog(category: "技能包", name: "压缩包已上传至工作区", status: .skipped("待终端解压"))
            } catch {
                let msg = (error as? HermesError)?.userMessage ?? error.localizedDescription
                stepStates[.skills] = .failed(message: "上传配置包失败：\(msg)")
                recordLog(category: "技能包", name: "上传配置包", status: .failed(msg))
            }

        case .unknown, .disconnected:
            stepStates[.skills] = .failed(message: "服务器未连接")
            recordLog(category: "技能包", name: "技能部署", status: .failed("服务器未连接"))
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

        let hermesHomeRoot: String? = {
            if case .fullDirectWrite(let skillsRoot, _) = capability {
                let parent = (skillsRoot as NSString).deletingLastPathComponent
                return parent == "." ? "" : parent
            }
            return nil
        }()
        let stockFormatter = DateFormatter()
        stockFormatter.dateFormat = "yyyyMMdd"
        let stockSuffix = ".stock-\(stockFormatter.string(from: Date()))"

        for (idx, tpl) in kit.templateFiles.enumerated() {
            let isPrompt = Self.promptRelativePaths.contains(tpl.relativePath)
            let categoryTag = isPrompt ? "提示词" : "模板"
            currentProgressLabel = "写入\(categoryTag) \(tpl.relativePath)（\(idx + 1)/\(total)）"
            stepStates[.templates] = .running(detail: currentProgressLabel)
            let targetPath = Self.joinPath(workspaceRoot, tpl.relativePath)

            let existingData = try? await appState.performAdmin { client, config in
                try await client.fileData(config: config, path: targetPath)
            }
            if existingData != nil && !isPrompt {
                skipped += 1
                recordLog(category: categoryTag, name: tpl.relativePath, status: .skipped("保留已有"))
                progressFraction = 0.68 + Double(idx + 1) / Double(max(1, total)) * 0.16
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
                if let existingData = existingData, isPrompt {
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
                if let homeRoot = hermesHomeRoot,
                   (tpl.relativePath == "SOUL.md" || tpl.relativePath == "SYSTEM_PROMPT.md") {
                    let homeTarget = Self.joinPath(homeRoot, tpl.relativePath)
                    if homeTarget != targetPath {
                        if let homeOld = try? await appState.performAdmin({ client, config in
                            try await client.fileData(config: config, path: homeTarget)
                        }) {
                            let homeBackup = Self.makeDataURL(data: homeOld, path: tpl.relativePath)
                            try? await appState.performAdmin { client, config in
                                try await client.uploadFile(
                                    config: config,
                                    path: homeTarget + stockSuffix,
                                    dataURL: homeBackup,
                                    overwrite: true
                                )
                            }
                        }
                        try? await appState.performAdmin { client, config in
                            try await client.uploadFile(
                                config: config,
                                path: homeTarget,
                                dataURL: dataURL,
                                overwrite: true
                            )
                        }
                    }
                }
                if existingData != nil {
                    updated += 1
                    recordLog(category: categoryTag, name: tpl.relativePath, status: .succeeded("已更新（旧版已备份）"))
                } else {
                    created += 1
                    recordLog(category: categoryTag, name: tpl.relativePath, status: .succeeded("新建"))
                }
            } catch {
                failed += 1
                let msg = (error as? HermesError)?.userMessage ?? error.localizedDescription
                recordLog(category: categoryTag, name: tpl.relativePath, status: .failed(msg))
            }
            progressFraction = 0.68 + Double(idx + 1) / Double(max(1, total)) * 0.16
        }

        if failed == 0 {
            stepStates[.templates] = .succeeded(summary: "新建 \(created) · 更新 \(updated) · 保留 \(skipped)")
        } else if created + updated + skipped == 0 {
            stepStates[.templates] = .failed(message: "全部 \(failed) 份文件写入失败")
        } else {
            stepStates[.templates] = .warning(summary: "成功 \(created + updated) · 保留 \(skipped) · 失败 \(failed)")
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
                recordLog(category: "定时", name: preset.name, status: .skipped("已存在"))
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
                recordLog(category: "定时", name: preset.name, status: .succeeded("已创建"))
            } catch {
                failed += 1
                let msg = (error as? HermesError)?.userMessage ?? error.localizedDescription
                recordLog(category: "定时", name: preset.name, status: .failed(msg))
            }
        }

        if failed == 0 {
            stepStates[.cron] = .succeeded(summary: "新建 \(created) · 复用 \(skipped)")
        } else if created + skipped == 0 {
            stepStates[.cron] = .failed(message: "全部 \(failed) 条定时任务创建失败")
        } else {
            stepStates[.cron] = .warning(summary: "新建 \(created) · 复用 \(skipped) · 失败 \(failed)")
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

// MARK: - 设置二级页：快速部署配置包（大厂级资产看板 + 档位联动数字 + 实时滚动部署日志 + 诚实三态结果）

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
            liveInventoryDashboardSection
            modeAndSourceSection
            checklistSection
            deployActionAndLiveLogSection

            if store.needsTerminalFallback {
                terminalFallbackSection
            }

            if store.runOutcome == .allSucceeded {
                completionSection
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
            if store.runOutcome == .allFailed || store.runOutcome == .partialFailure {
                toast = .error(notice)
            } else {
                toast = .info(notice)
            }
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

    // MARK: - 顶部 Hero 状态头卡

    private var heroSection: some View {
        SettingsHeroCard(
            symbol: "shippingbox",
            tint: Palette.primary,
            title: store.package?.sourceName ?? "快速部署配置包",
            subtitle: heroSubtitle,
            statusText: heroStatusText,
            statusTone: heroStatusTone
        )
    }

    private var heroStatusText: String {
        switch store.runOutcome {
        case .running:
            return "正在部署…"
        case .allSucceeded:
            return "部署完成"
        case .partialFailure:
            return "部分失败（\(store.failedCount)）"
        case .allFailed:
            return "部署失败"
        case .idle:
            if store.isProbing { return "盘点中…" }
            if let snap = store.probeSnapshot, snap.isFullyDeployed(for: store.installMode) {
                return "已就绪"
            }
            return store.capability.statusPillText
        }
    }

    private var heroStatusTone: SettingsStatusTone {
        switch store.runOutcome {
        case .running: return .neutral
        case .allSucceeded: return .healthy
        case .partialFailure: return .warning
        case .allFailed: return .error
        case .idle:
            if store.isProbing { return .neutral }
            if let snap = store.probeSnapshot, snap.isFullyDeployed(for: store.installMode) {
                return .healthy
            }
            return store.capability.statusTone
        }
    }

    private var heroSubtitle: String {
        switch store.capability {
        case .workspaceOnlyDirectWrite:
            return "提示词、模板与定时可直写；技能目录受隔离时会引导一步解压。"
        case .disconnected:
            return "请先连接 Hermes 服务器，再一键部署技能、系统提示词与定时任务。"
        default:
            let ver = store.package?.versionLabel ?? "v4.0"
            return "当前套件 \(ver) · 已有记忆与个人记录自动跳过，绝不覆盖。"
        }
    }

    // MARK: - 1. 服务端实时资产看板（精简 / 全量切换即时联动数字！）

    private var liveInventoryDashboardSection: some View {
        let pkg = store.package
        let snap = store.probeSnapshot
        let targetSkills = store.installMode == .core
            ? (pkg?.coreSkills.count ?? 16)
            : (pkg?.skills.count ?? 62)
        let installedSkills = snap?.installedSkillCount(for: store.installMode)

        let totalPrompts = snap?.totalPromptCount
            ?? (pkg?.templateFiles.filter { QuickDeployStore.promptRelativePaths.contains($0.relativePath) }.count ?? 4)
        let installedPrompts = snap?.installedPromptCount

        let totalTemplates = snap?.totalWorkspaceTemplateCount
            ?? (pkg?.templateFiles.filter { !QuickDeployStore.promptRelativePaths.contains($0.relativePath) }.count ?? 0)
        let installedTemplates = snap?.installedWorkspaceTemplateCount

        let totalCron = snap?.totalCronCount ?? (pkg?.cronPresets.count ?? 0)
        let installedCron = snap?.installedCronCount

        return Section {
            HStack(spacing: 0) {
                inventoryTile(
                    title: store.installMode == .core ? "核心技能" : "全量技能",
                    installed: installedSkills,
                    target: targetSkills
                )
                Divider().frame(height: 36)
                inventoryTile(
                    title: "提示词",
                    installed: installedPrompts,
                    target: totalPrompts
                )
                Divider().frame(height: 36)
                inventoryTile(
                    title: "模板",
                    installed: installedTemplates,
                    target: totalTemplates
                )
                Divider().frame(height: 36)
                inventoryTile(
                    title: "定时任务",
                    installed: installedCron,
                    target: totalCron
                )
            }
            .padding(.vertical, 8)
            .animation(.snappy(duration: 0.24), value: store.installMode)
        } header: {
            HStack {
                SettingsSectionHeader("服务器当前资产 / 本次目标")
                Spacer()
                if store.isProbing {
                    ProgressView().controlSize(.mini)
                }
            }
        } footer: {
            Text("上方分子为当前服务器已装数量，分母为所选档位（\(store.installMode.title)）的目标数量；切换精简/全量即时联动。")
                .font(.footnote)
        }
        .listRowBackground(Palette.surface)
        .listRowInsets(OneDayMetrics.settingsRowInsets)
    }

    private func inventoryTile(title: String, installed: Int?, target: Int) -> some View {
        let ready = (installed ?? 0) >= target && target > 0
        return VStack(spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(installed.map(String.init) ?? "–")
                    .font(.title3.weight(.bold).monospacedDigit())
                    .foregroundStyle(ready ? Palette.successText : Palette.ink)
                    .contentTransition(.numericText())
                Text("/\(target)")
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .foregroundStyle(Palette.inkSecondary)
                    .contentTransition(.numericText())
            }
            Text(title)
                .font(.caption2)
                .foregroundStyle(Palette.inkSecondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - 2. 安装档位与配置包来源

    private var modeAndSourceSection: some View {
        Section {
            if let error = store.loadError {
                InlineError(error)
            }

            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 4) {
                    ForEach(QuickDeployInstallMode.allCases) { mode in
                        let selected = store.installMode == mode
                        let count = mode == .core
                            ? (store.package?.coreSkills.count ?? 16)
                            : (store.package?.skills.count ?? 62)
                        Button {
                            guard store.installMode != mode else { return }
                            Haptics.selection()
                            withAnimation(.snappy(duration: 0.24)) {
                                store.installMode = mode
                            }
                        } label: {
                            Text("\(mode.title)（\(count)）")
                                .font(.subheadline.weight(selected ? .semibold : .regular))
                                .foregroundStyle(selected ? Palette.primary : Palette.inkSecondary)
                                .frame(maxWidth: .infinity)
                                .frame(height: 36)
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
                    .contentTransition(.opacity)
            }
            .padding(.vertical, 6)

            Button {
                Haptics.selection()
                showingFileImporter = true
            } label: {
                HStack(spacing: OneDayMetrics.spacingSM) {
                    SettingsRowIcon(symbol: "folder.badge.plus")
                    VStack(alignment: .leading, spacing: 2) {
                        Text(store.isCustomPackage ? "更换本地配置包 ZIP" : "导入本地自定义 ZIP")
                            .font(.rowTitleL)
                            .foregroundStyle(Palette.ink)
                        if let pkg = store.package {
                            Text("当前：\(pkg.versionLabel) · \(pkg.formattedSize)")
                                .font(.caption)
                                .foregroundStyle(Palette.inkSecondary)
                        }
                    }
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
        } header: {
            SettingsSectionHeader("安装档位与来源")
        }
        .listRowBackground(Palette.surface)
        .listRowInsets(OneDayMetrics.settingsRowInsets)
    }

    // MARK: - 3. 部署内容勾选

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
                            .contentTransition(.numericText())
                    }
                }
            }
            .tint(Palette.primary)
            .disabled(store.isDeploying)
            .frame(minHeight: OneDayMetrics.settingsRowHeight)

            Toggle(isOn: $store.includeTemplates) {
                HStack(spacing: OneDayMetrics.spacingSM) {
                    SettingsRowIcon(symbol: "doc.text")
                    VStack(alignment: .leading, spacing: 2) {
                        Text("系统提示词与工作区模板")
                            .font(.rowTitleL)
                            .foregroundStyle(Palette.ink)
                        Text(templatesRowSubtitle)
                            .font(.rowSubtitle)
                            .foregroundStyle(Palette.inkSecondary)
                    }
                }
            }
            .tint(Palette.primary)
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
            .tint(Palette.primary)
            .disabled(store.isDeploying)
            .frame(minHeight: OneDayMetrics.settingsRowHeight)
        } header: {
            SettingsSectionHeader("部署范围")
        }
        .listRowBackground(Palette.surface)
        .listRowInsets(OneDayMetrics.settingsRowInsets)
    }

    private var skillsRowSubtitle: String {
        let coreCount = store.package?.coreSkills.count ?? 16
        let libraryCount = store.package?.librarySkills.count ?? 46
        let totalCount = store.package?.skills.count ?? (coreCount + libraryCount)
        return store.installMode == .core
            ? "常驻 \(coreCount) 本 + 技能库 \(libraryCount) 本"
            : "全部 \(totalCount) 本直接常驻"
    }

    private var templatesRowSubtitle: String {
        if let snap = store.probeSnapshot {
            return "提示词 \(snap.installedPromptCount)/\(snap.totalPromptCount) · 工作区模板 \(snap.installedWorkspaceTemplateCount)/\(snap.totalWorkspaceTemplateCount)"
        }
        return "SYSTEM_PROMPT、SOUL、AGENTS 与工作区模板"
    }

    private var cronRowSubtitle: String {
        if let snap = store.probeSnapshot {
            if snap.missingCronCount == 0 {
                return "全部 \(snap.totalCronCount) 条已就位"
            }
            return "待新建 \(snap.missingCronCount)/\(snap.totalCronCount) 条（已有同类自动去重）"
        }
        return "早报、每日点子、晚间收口、记忆整理与周复盘"
    }

    // MARK: - 4. 一键部署按钮 + 实时自动滚动日志 + 诚实三态结果摘要

    private var deployActionAndLiveLogSection: some View {
        Section {
            // 诚实结果总览横幅（仅在结束后展示，绝不混淆成功/部分失败/失败）
            if store.hasCompletedRun {
                outcomeSummaryBanner
                    .padding(.vertical, 6)
            }

            // 进度条 + 当前阶段提示
            if store.isDeploying {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(store.currentProgressLabel)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(Palette.ink)
                            .lineLimit(1)
                        Spacer()
                        Text("\(Int(store.progressFraction * 100))%")
                            .font(.caption.monospacedDigit().weight(.semibold))
                            .foregroundStyle(Palette.primary)
                    }
                    ProgressView(value: store.progressFraction)
                        .tint(Palette.primary)
                        .animation(.snappy(duration: 0.2), value: store.progressFraction)
                }
                .padding(.vertical, 6)
            }

            // 实时自动滚动导入明细日志（每一项成功/跳过/失败清清楚楚）
            if !store.logs.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 12) {
                        Text("实时导入日志")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Palette.inkSecondary)
                        Spacer()
                        Label("\(store.succeededCount)", systemImage: "checkmark.circle.fill")
                            .font(.caption2.monospacedDigit().weight(.semibold))
                            .foregroundStyle(Palette.successText)
                        Label("\(store.skippedCount)", systemImage: "minus.circle.fill")
                            .font(.caption2.monospacedDigit().weight(.semibold))
                            .foregroundStyle(Palette.inkSecondary)
                        if store.failedCount > 0 {
                            Label("\(store.failedCount)", systemImage: "xmark.circle.fill")
                                .font(.caption2.monospacedDigit().weight(.semibold))
                                .foregroundStyle(Palette.danger)
                        }
                    }

                    ScrollViewReader { proxy in
                        ScrollView(.vertical, showsIndicators: true) {
                            LazyVStack(alignment: .leading, spacing: 6) {
                                ForEach(store.logs) { entry in
                                    logRow(entry)
                                        .id(entry.id)
                                }
                            }
                            .padding(10)
                        }
                        .frame(height: 196)
                        .background(
                            Palette.settingsBG,
                            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                        )
                        .onChange(of: store.logs.count) { _, _ in
                            if let last = store.logs.last {
                                withAnimation(.easeOut(duration: 0.18)) {
                                    proxy.scrollTo(last.id, anchor: .bottom)
                                }
                            }
                        }
                    }
                }
                .padding(.vertical, 6)
            }

            // 腾讯蓝渐变主按钮
            Button {
                Task { await store.deploy(appState: appState) }
            } label: {
                HStack(spacing: 8) {
                    if store.isDeploying {
                        ProgressView()
                            .controlSize(.small)
                            .tint(.white)
                    } else {
                        Image(systemName: store.runOutcome == .allFailed || store.runOutcome == .partialFailure ? "arrow.clockwise" : "arrow.down.circle.fill")
                            .font(.system(size: 16, weight: .semibold))
                    }
                    Text(primaryButtonTitle)
                        .font(.body.weight(.semibold))
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .frame(height: 50)
                .background(
                    LinearGradient(
                        colors: store.canDeploy
                            ? [Color(hex: 0x1677FF), Color(hex: 0x0052D9)]
                            : [Palette.inkMuted.opacity(0.65), Palette.inkMuted.opacity(0.65)],
                        startPoint: .leading,
                        endPoint: .trailing
                    ),
                    in: Capsule()
                )
            }
            .buttonStyle(.plain)
            .disabled(!store.canDeploy)
            .padding(.vertical, 10)
        } header: {
            SettingsSectionHeader("执行部署与实时日志")
        }
        .listRowBackground(Palette.surface)
        .listRowInsets(OneDayMetrics.settingsRowInsets)
    }

    @ViewBuilder
    private var outcomeSummaryBanner: some View {
        switch store.runOutcome {
        case .allSucceeded:
            SettingsInlineBanner(
                symbol: "checkmark.seal.fill",
                message: "全部部署成功：写入 \(store.succeededCount) 项，跳过已有 \(store.skippedCount) 项，0 失败。",
                tone: .healthy
            )
        case .partialFailure:
            SettingsInlineBanner(
                symbol: "exclamationmark.triangle.fill",
                message: "部分完成：成功 \(store.succeededCount) 项，跳过 \(store.skippedCount) 项，失败 \(store.failedCount) 项。上方日志已标红具体原因。",
                tone: .warning
            )
        case .allFailed:
            SettingsInlineBanner(
                symbol: "xmark.octagon.fill",
                message: "部署失败：\(store.failedCount) 项均未成功写入。请检查服务器连接、文件写权限或查看上方标红日志。",
                tone: .error
            )
        default:
            EmptyView()
        }
    }

    private func logRow(_ entry: QuickDeployLogEntry) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Group {
                switch entry.status {
                case .succeeded:
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(Palette.success)
                case .skipped:
                    Image(systemName: "minus.circle.fill")
                        .foregroundStyle(Palette.inkMuted)
                case .failed:
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(Palette.danger)
                }
            }
            .font(.system(size: 13))
            .padding(.top, 1)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(entry.category)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(Palette.primary)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Palette.primaryTint, in: RoundedRectangle(cornerRadius: 4))
                    Text(entry.name)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(entry.isFailure ? Palette.danger : Palette.ink)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Text(logStatusTail(entry.status))
                        .font(.caption2)
                        .foregroundStyle(entry.isFailure ? Palette.danger : Palette.inkSecondary)
                        .lineLimit(1)
                }
                if case .failed(let reason) = entry.status, !reason.isEmpty {
                    Text(reason)
                        .font(.caption2)
                        .foregroundStyle(Palette.danger)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func logStatusTail(_ status: QuickDeployLogEntry.Status) -> String {
        switch status {
        case .succeeded(let detail): return detail
        case .skipped(let reason): return reason
        case .failed: return "失败"
        }
    }

    private var primaryButtonTitle: String {
        if store.isDeploying { return "正在部署到服务器…" }
        switch store.runOutcome {
        case .allFailed, .partialFailure:
            return "重新部署并重试失败项"
        case .allSucceeded:
            return "再次校验并同步最新包"
        default:
            if let snap = store.probeSnapshot, snap.isFullyDeployed(for: store.installMode) {
                return "重新校验并更新配置包"
            }
            return "一键部署（\(store.installMode.title)）"
        }
    }

    // MARK: - 路线 B：技能目录受隔离时的终端收尾区

    private var terminalFallbackSection: some View {
        Section {
            Button {
                handOffSkillInstallToHermes()
            } label: {
                HStack(spacing: OneDayMetrics.spacingSM) {
                    SettingsRowIcon(symbol: "bubble.left.and.sparkles")
                    VStack(alignment: .leading, spacing: 2) {
                        Text("交给天天在对话中完成技能解压")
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
            SettingsSectionHeader("完成技能目录收尾")
        } footer: {
            Text("技能目录受服务器隔离，压缩包已上传至工作区，任选一种方式完成解压。")
        }
        .listRowBackground(Palette.surface)
        .listRowInsets(OneDayMetrics.settingsRowInsets)
    }

    // MARK: - 5. 全部成功后的下一步闭环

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
                        Text("新会话生效，问 3 个轻问题即可完成冷启动")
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

    // MARK: - 跳转动作

    private func openFreshOnboardingChat() {
        Haptics.impact(.light)
        let thread = ChatThread()
        modelContext.insert(thread)
        try? modelContext.save()
        appState.sideChats.setDraft(
            "刚部署好天天配置包，帮我初始化一下个人偏好和记忆吧，按流程问我 3 个简单问题就行，并顺便告诉我当前常驻技能数。",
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
