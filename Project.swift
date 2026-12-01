import ProjectDescription

let iOS26 = DeploymentTargets.iOS("26.0")
// Mac 端地基（拟案《OneDay macOS 客户端》棒 0/席位棒 1）：
// Core/Design 改多平台共用、新增 OneDayMac 原生目标；
// iOS 目标定义一字不动
let macOS26 = DeploymentTargets.macOS("26.0")
let corePlatforms = DeploymentTargets.multiplatform(
    iOS: "26.0", macOS: "26.0"
)

let project = Project(
    name: "OneDay",
    organizationName: "site.didichou",
    settings: .settings(base: [
        "SWIFT_VERSION": "6.0",
        "TARGETED_DEVICE_FAMILY": "1",
        "MARKETING_VERSION": "1.0.2",
        "CURRENT_PROJECT_VERSION": "293",
    ]),
    targets: []
)
