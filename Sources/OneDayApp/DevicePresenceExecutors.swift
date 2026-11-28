import AVFoundation
import Foundation
import LocalAuthentication
import OneDayCore
import UIKit
import os

/// 在场交互的执行层（设备扩容批三，§114）：相机/
/// 本人确认两件。共同点是「用户在场」——取景与确
/// 认由系统界面当面完成（App 只能发起、不能代
/// 办）。授权分档与前两批严格同规：相机是真系统
/// 权限（过 DevicePermissionGate、先同步读现态、
/// 只有未决定才发那一次请求）；本人确认没有可开
/// 关的系统权限，状态恒 notApplicable、调用开关即
/// 唯一的门。（识别/翻译/端上模型三件已于 275 整
/// 批剔除，本文件不再含其引擎。）

// MARK: - 在场呈现桥（拍照）

/// 系统取景界面的呈现桥：分发器跑在非 UI 上下文，
/// 呈现统一收在这里——自当前最顶层 VC 呈现
/// （沿 presentedViewController 链走查，绕开
/// SwiftUI 呈现上下文）、coordinator 静态强持有
/// 到回调为止、回调先 dismiss 再交回。等待被取消（桥侧超
/// 时掐断）时经 cancelActive 收尾：关界面、以取消
/// 错误返回，不留悬空取景框。
enum DeviceCaptureBridge {

    private static let photoBox =
        OSAllocatedUnfairLock<PhotoCoordinator?>(initialState: nil)

    // MARK: 拍照

    static func capturePhoto() async throws -> Data {
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                Task { @MainActor in
                    // 可用性类方法是主 actor 隔离的，只能在
                    // 主 actor 上问
                    guard UIImagePickerController
                        .isSourceTypeAvailable(.camera)
                    else {
                        continuation.resume(throwing: DeviceToolError
                            .failed("这台手机现在用不了相机"))
                        return
                    }
                    guard !Task.isCancelled else {
                        continuation.resume(
                            throwing: CancellationError()
                        )
                        return
                    }
                    guard let presenter = topmostViewController()
                    else {
                        continuation.resume(throwing: DeviceToolError
                            .failed("现在没法打开相机界面"))
                        return
                    }
                    let picker = UIImagePickerController()
                    picker.sourceType = .camera
                    let coordinator = PhotoCoordinator(
                        continuation: continuation
                    )
                    picker.delegate = coordinator
                    coordinator.picker = picker
                    photoBox.withLock { $0 = coordinator }
                    presenter.present(picker, animated: true)
                }
            }
        } onCancel: {
            Task { @MainActor in
                photoBox.withLock { $0 }?.cancelFromBridge()
            }
        }
    }

    private static func releasePhoto() {
        photoBox.withLock { $0 = nil }
    }

    /// 沿 presentedViewController 链走到当前最顶层
    /// VC（命令式呈现的干净上下文走查）
    @MainActor
    private static func topmostViewController() -> UIViewController? {
        let windows = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
        let keyWindow = windows.first { $0.isKeyWindow } ?? windows.first
        var controller = keyWindow?.rootViewController
        while let presented = controller?.presentedViewController {
            controller = presented
        }
        return controller
    }

    // MARK: 协调者（delegate 弱引用，靠上面的静态盒强持有到回调）

    // 协调者的可变状态只在主 actor 的回调与锁盒存取里
    // 触碰（delegate 回调恒主线程、取消路径也走主
    // actor 任务），故显式 @unchecked Sendable 入锁盒
    private final class PhotoCoordinator: NSObject,
        UIImagePickerControllerDelegate,
        UINavigationControllerDelegate, @unchecked Sendable {
        private var continuation:
            CheckedContinuation<Data, Error>?
        weak var picker: UIImagePickerController?

        init(continuation: CheckedContinuation<Data, Error>) {
            self.continuation = continuation
        }

        func imagePickerController(
            _ picker: UIImagePickerController,
            didFinishPickingMediaWithInfo info:
                [UIImagePickerController.InfoKey: Any]
        ) {
            let data = (info[.originalImage] as? UIImage)?
                .jpegData(compressionQuality: 0.85)
            picker.dismiss(animated: true)
            DeviceCaptureBridge.releasePhoto()
            finish {
                guard let data else {
                    throw DeviceToolError.failed("照片没有取到数据")
                }
                return data
            }
        }

        func imagePickerControllerDidCancel(
            _ picker: UIImagePickerController
        ) {
            picker.dismiss(animated: true)
            DeviceCaptureBridge.releasePhoto()
            finish {
                throw DeviceToolError.failed(
                    "拍照取消了，没有拍下照片"
                )
            }
        }

        /// 等待方被取消时收尾：关界面、以取消错误返回
        @MainActor
        func cancelFromBridge() {
            picker?.dismiss(animated: true)
            DeviceCaptureBridge.releasePhoto()
            finish { throw CancellationError() }
        }

        private func finish(_ body: () throws -> Data) {
            guard let continuation else { return }
            self.continuation = nil
            continuation.resume(with: Result { try body() })
        }
    }
}

// MARK: - 相机执行器（拍照，设备扩容批三）

/// 相机是真系统权限：authorizationStatus 同步可读，
/// 先读现态过 Core 的 DevicePermissionGate，只有未
/// 决定才发那一次请求（系统授权铁律）；请求回调只
/// resume continuation，不碰引擎其他状态（回调隔离
/// 铁律）。拍照的产物统一落 OneDay 文件夹的
/// captures/ 子目录、写后回读核对才报成功；智能体
/// 只能发起，取景与快门永远在用户手里。
final class CameraEngine: @unchecked Sendable {
    private let files: SandboxFilesEngine

    init(files: SandboxFilesEngine) {
        self.files = files
    }

    static func systemState() -> DevicePermissionState {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: return .granted
        case .denied: return .denied
        case .restricted: return .restricted
        case .notDetermined: return .notDetermined
        @unknown default: return .notDetermined
        }
    }

    /// 详情页权限开关/同步口共用的请求口：过门决策
    /// ——只有 requestOnce 才真发请求，其余档只回读
    func requestAccess() async -> DevicePermissionState {
        let current = Self.systemState()
        guard OneDayCore.DevicePermissionGate.decision(for: current)
            == .requestOnce else { return current }
        _ = await withCheckedContinuation {
            (continuation: CheckedContinuation<Bool, Never>) in
            AVCaptureDevice.requestAccess(for: .video) { granted in
                continuation.resume(returning: granted)
            }
        }
        return Self.systemState()
    }

    /// 文件名印记：时刻＋四位随机后缀（同秒连拍不撞名）
    private static func stamp() -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return formatter.string(from: Date())
            + "-" + String(UUID().uuidString.prefix(4)).lowercased()
    }

    private func requireUsable() throws {
        let state = Self.systemState()
        guard state.isUsable else {
            throw DeviceToolError.permissionDenied(
                "相机的系统权限当前是「\(state.label)」，无法拍照"
            )
        }
    }

    /// 拍一张并存进 captures/（工具与详情页本地按钮
    /// 共用同一条路：取景→JPEG→落盘回读核对）
    func captureAndSave() async throws -> DeviceFileItem {
        let data = try await DeviceCaptureBridge.capturePhoto()
        return try files.saveCapture(
            data: data, fileName: "photo-\(Self.stamp()).jpg"
        )
    }

    /// camera_capture：发起拍照，用户拍完的图片存进
    /// OneDay 文件夹，回执带文件回读元数据（路径/大
    /// 小/时刻）——图片本体不塞进回执（体积口径与
    /// files_read 的 256 KB 上限同理）
    func capturePhoto(
        _ args: CameraCaptureArgs
    ) async throws -> (objectID: String, result: JSONValue) {
        try requireUsable()
        let item = try await captureAndSave()
        var result = SandboxFilesEngine.fileObject(item)
        result["saved"] = .bool(true)
        result["verified"] = .bool(true)
        result["capturedAt"] = .string(
            DeviceISO8601.format(item.modifiedAt)
        )
        result["humanSummary"] = .string(
            args.humanSummary + "，已存进 OneDay 文件夹：\(item.path)"
        )
        return (item.path, .object(result))
    }
}

// MARK: - 本人确认执行器（LocalAuthentication，设备扩容批三）

/// 本人确认（面容/指纹）：只能验「操作时在场的
/// 是不是机主本人」——系统只回过没过，生物数据永
/// 远不出系统、App 碰不到。定位是高敏操作的前置
/// 门：结果如实回 confirmed 真假，验证被拒/被取消
/// 不是工具故障、是这次确认的答案（以结果回、不
/// 以错误回）；只有「根本问不出口」（没录面容/
/// 指纹、没设锁屏密码等）才走错误。每次调用必真
/// 问一次——不走幂等账本（见 DeviceToolSpec 注记）。
final class BiometricEngine: @unchecked Sendable {

    /// 识别方式（canEvaluate 后才读得到 biometryType）
    static func biometryKind() -> String {
        let context = LAContext()
        guard context.canEvaluatePolicy(
            .deviceOwnerAuthenticationWithBiometrics, error: nil
        ) else { return "none" }
        switch context.biometryType {
        case .faceID: return "faceID"
        case .touchID: return "touchID"
        case .opticID: return "opticID"
        default: return "none"
        }
    }

    static func biometryKindText() -> String {
        switch biometryKind() {
        case "faceID": return "面容 ID"
        case "touchID": return "指纹（Touch ID）"
        case "opticID": return "虹膜（Optic ID）"
        default: return "未设置或不可用"
        }
    }

    func confirm(
        _ args: BiometricAuthArgs
    ) async throws -> JSONValue {
        let context = LAContext()
        var evaluateError: NSError?
        guard context.canEvaluatePolicy(
            .deviceOwnerAuthenticationWithBiometrics,
            error: &evaluateError
        ) else {
            throw DeviceToolError.failed(
                Self.unavailableText(evaluateError)
            )
        }
        let kind = Self.biometryKind()
        let outcome: String
        do {
            let passed = try await context.evaluatePolicy(
                .deviceOwnerAuthenticationWithBiometrics,
                localizedReason: args.reason
            )
            outcome = passed ? "confirmed" : "rejected"
        } catch {
            // evaluatePolicy 抛的是 LAError：经 NSError
            // 的 domain/code 对照（不依赖错误类型的桥
            // 接形态）——取消与验不过是「这次确认的答
            // 案」、以结果回；其余才是工具故障
            let nsError = error as NSError
            let code = nsError.domain == LAErrorDomain
                ? LAError.Code(rawValue: nsError.code)
                : nil
            switch code {
            case .userCancel, .systemCancel, .appCancel:
                outcome = "cancelled"
            case .authenticationFailed:
                outcome = "rejected"
            default:
                throw DeviceToolError.failed(
                    "本人确认没能完成：\(error.localizedDescription)"
                )
            }
        }
        return .object([
            "confirmed": .bool(outcome == "confirmed"),
            "outcome": .string(outcome),
            "biometry": .string(kind),
            "verifiedAt": .string(DeviceISO8601.format(Date())),
            "humanSummary": .string(
                args.humanSummary
                    + (outcome == "confirmed"
                        ? "——已确认是本人" : "——没有确认通过")
            ),
        ])
    }

    /// 问不出口的原因人话：没录入/不可用/没设密码逐
    /// 个说清下一步，其余归系统原文
    static func unavailableText(_ error: NSError?) -> String {
        guard let error else {
            return "这台手机现在用不了生物识别确认"
        }
        let code = error.domain == LAErrorDomain
            ? LAError.Code(rawValue: error.code)
            : nil
        switch code {
        case .biometryNotEnrolled:
            return "这台手机还没录入面容或指纹，先在系统设置里录好才能用本人确认"
        case .biometryNotAvailable:
            return "这台手机现在用不了生物识别"
        case .passcodeNotSet:
            return "这台手机还没设锁屏密码，生物识别用不了"
        default:
            return "本人确认现在用不了：\(error.localizedDescription)"
        }
    }
}
