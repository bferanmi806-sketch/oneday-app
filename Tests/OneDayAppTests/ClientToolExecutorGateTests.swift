import XCTest
@testable import OneDayApp
import OneDayCore

/// 客户端工具执行器的权限门判定（纯函数面）：JIT
/// 索权落定后，系统状态＋单一真源结论定放行/拒
/// 绝。拒绝路径是本协议的安全面——已拒绝/受限/
/// 开关关一律立即 permission_denied 答复、不让模
/// 型空等（设计稿 §3.2）。真实引擎取数依赖系统框
/// 架与真机权限，不在本测试面内
final class ClientToolExecutorGateTests: XCTestCase {

    typealias Gate = ClientToolPermissionGate

    func testGrantedAndSwitchOnAllows() {
        XCTAssertTrue(
            Gate.allows(systemState: .granted, singleTruthAllowed: true)
        )
        XCTAssertTrue(
            Gate.allows(systemState: .limited, singleTruthAllowed: true)
        )
        XCTAssertTrue(
            Gate.allows(
                systemState: .notApplicable, singleTruthAllowed: true
            )
        )
    }

    func testDeniedOrRestrictedRefusesImmediately() {
        // 系统已拒绝/受限：哪怕开关开着也不放行
        XCTAssertFalse(
            Gate.allows(systemState: .denied, singleTruthAllowed: true)
        )
        XCTAssertFalse(
            Gate.allows(systemState: .restricted, singleTruthAllowed: true)
        )
    }

    func testSwitchOffRefusesEvenWhenSystemGranted() {
        // 单一真源的 App 内开关关＝用户侧不给，与
        // 系统拒绝同码答复（permission_denied）
        XCTAssertFalse(
            Gate.allows(systemState: .granted, singleTruthAllowed: false)
        )
    }

    func testUndeterminedOrWriteOnlyRefuses() {
        // JIT 后仍未决定（用户在系统框点了取消等）
        // 或只写档：不可读，按拒绝答复不空等
        XCTAssertFalse(
            Gate.allows(
                systemState: .notDetermined, singleTruthAllowed: true
            )
        )
        XCTAssertFalse(
            Gate.allows(systemState: .writeOnly, singleTruthAllowed: true)
        )
    }
}
