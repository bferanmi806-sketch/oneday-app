import OneDayCore
import OneDayDesign
import SwiftUI

/// 枢纽页电脑段：跟「当前可用／已选」那台云电脑，
/// 不是写死 Box。设置 → 云电脑 登记名单；本段读同一
/// 份 ConnectionsStore，切换后桌面／文件／终端都跟台。
struct HubBrowserSection: View {
    private enum Pane: String, CaseIterable, Identifiable {
        case desktop = "桌面"
        case files = "文件"
        case terminal = "终端"
        var id: String { rawValue }

        var systemImage: String {
            switch self {
            case .desktop: return "desktopcomputer"
            case .files: return "folder"
            case .terminal: return "terminal"
            }
        }
    }

    @Environment(AppState.self) private var appState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var pane: Pane = .desktop
    @State private var boxStore = BoxBridgeStore()
    @State private var connectionsStore = ConnectionsStore()
    @AppStorage(HubActiveComputer.storageKey) private var activeComputerID = ""

    private var computers: [CompanionConnection] {
        connectionsStore.cloudComputers
    }

    private var selectedComputer: CompanionConnection? {
        HubActiveComputer.resolve(
            preferredID: activeComputerID, from: computers
        )
    }

    private var selectedSupportsDesktop: Bool {
        guard let selectedComputer else { return true }
        return HubActiveComputer.supportsDesktopTakeover(selectedComputer)
    }

    var body: some View {
        VStack(spacing: 0) {
            if !computers.isEmpty {
                computerPicker
            }
            panePicker
            Group {
                switch pane {
                case .desktop:
                    if selectedSupportsDesktop {
                        BrowserFaceView(
                            store: boxStore,
                            managesLoop: true,
                            showsStatusCard: true
                        )
                    } else {
                        remoteHostDesktopPlaceholder
                    }
                case .files:
                    if selectedSupportsDesktop {
                        BoxFilesView()
                    } else {
                        remoteHostCapabilityNote(
                            title: "这台主机暂不提供桌面文件浏览",
                            detail: "托管云电脑才有桌面文件面。远程 VPS / 穿透节点请用终端或 SSH。"
                        )
                    }
                case .terminal:
                    BoxTerminalView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .id(selectedComputer?.id ?? "none")
        }
        .task {
            await refreshComputersAndCredentials()
        }
        .onChange(of: activeComputerID) { _, _ in
            Task { await refreshComputersAndCredentials() }
        }
    }

    // MARK: - 当前电脑选择（多台时露出；一台只显示名）

    private var computerPicker: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(computers) { computer in
                    let selected = computer.id == selectedComputer?.id
                    Button {
                        guard !selected else { return }
                        Haptics.selection()
                        withAnimation(
                            MotionTokens.resolved(
                                MotionTokens.selectionSpring,
                                reduceMotion: reduceMotion
                            )
                        ) {
                            activeComputerID = computer.id
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Circle()
                                .fill(
                                    computer.isActive
                                        ? Palette.success : Palette.inkMuted
                                )
                                .frame(width: 7, height: 7)
                            Text(computer.name.isEmpty
                                 ? computer.providerWording
                                 : computer.name)
                                .font(.caption.weight(selected ? .semibold : .medium))
                                .lineLimit(1)
                            if HubActiveComputer.supportsDesktopTakeover(computer) {
                                Image(systemName: "macwindow")
                                    .font(.caption2)
                                    .foregroundStyle(
                                        selected ? Palette.inkSecondary : Palette.inkMuted
                                    )
                            }
                        }
                        .foregroundStyle(selected ? Palette.ink : Palette.inkSecondary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background {
                            if selected {
                                Capsule().fill(Palette.selectionFill)
                            }
                        }
                        .overlay {
                            Capsule()
                                .strokeBorder(
                                    selected ? Palette.hairline : Palette.hairline.opacity(0.5),
                                    lineWidth: 0.75
                                )
                        }
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.odPressable)
                    .accessibilityLabel(computer.name)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            .padding(.horizontal, OneDayMetrics.hubGutter)
            .padding(.bottom, OneDayMetrics.spacingXS)
        }
    }

    private var panePicker: some View {
        HStack(spacing: OneDayMetrics.spacingXS) {
            ForEach(Pane.allCases) { item in
                let selected = pane == item
                Button {
                    guard pane != item else { return }
                    Haptics.selection()
                    withAnimation(
                        MotionTokens.resolved(
                            MotionTokens.selectionSpring,
                            reduceMotion: reduceMotion
                        )
                    ) {
                        pane = item
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: item.systemImage)
                            .font(.system(size: 13, weight: selected ? .semibold : .regular))
                        Text(item.rawValue)
                            .font(.caption.weight(selected ? .semibold : .medium))
                    }
                    .foregroundStyle(selected ? Palette.ink : Palette.inkSecondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background {
                        if selected {
                            Capsule().fill(Palette.selectionFill)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.odPressable)
                .accessibilityLabel(item.rawValue)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(3)
        .background(Palette.fieldFill, in: Capsule())
        .padding(.horizontal, OneDayMetrics.hubGutter)
        .padding(.bottom, OneDayMetrics.spacingS)
    }

    private var remoteHostDesktopPlaceholder: some View {
        remoteHostCapabilityNote(
            title: "这台是远程主机，没有实时桌面",
            detail: "桌面接管只支持托管云电脑（Box）。请在上方切换到托管云电脑，或到「设置 → 云电脑」添加一台。"
        )
    }

    private func remoteHostCapabilityNote(title: String, detail: String) -> some View {
        VStack(spacing: OneDayMetrics.spacingM) {
            Spacer(minLength: 24)
            Image(systemName: "desktopcomputer.trianglebadge.exclamationmark")
                .font(.system(size: 36, weight: .light))
                .foregroundStyle(Palette.inkMuted)
            Text(title)
                .font(.headline)
                .foregroundStyle(Palette.ink)
                .multilineTextAlignment(.center)
            Text(detail)
                .font(.footnote)
                .foregroundStyle(Palette.inkSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, OneDayMetrics.pageGutter)
            if let box = computers.first(where: {
                HubActiveComputer.supportsDesktopTakeover($0)
            }) {
                Button {
                    Haptics.selection()
                    activeComputerID = box.id
                    pane = .desktop
                } label: {
                    Text("切换到「\(box.name.isEmpty ? box.providerWording : box.name)」")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .padding(.horizontal, OneDayMetrics.pageGutter)
            }
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Palette.pageBG)
    }

    private func refreshComputersAndCredentials() async {
        await connectionsStore.load(appState: appState)
        let resolved = HubActiveComputer.resolve(
            preferredID: activeComputerID, from: computers
        )
        if let resolved, resolved.id != activeComputerID {
            activeComputerID = resolved.id
        }
        if let resolved,
           HubActiveComputer.supportsDesktopTakeover(resolved) {
            await connectionsStore.fetchBoxCredential(
                id: resolved.id, appState: appState
            )
            await boxStore.refreshStatus(appState: appState)
        }
    }
}
