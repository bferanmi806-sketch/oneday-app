import XCTest
@testable import OneDayCore

/// 设备调用纯逻辑闸（0.34.0 批一）：①ISO 时刻解析/
/// 格式化 ②日历窗口 14 天收敛 ③逐工具参数解析（必
/// 填/幂等键/limit 收敛）④会话状态机全生命周期（含
/// 409 重注册）⑤写键账本 24 小时窗口 ⑥错误码映射
/// ⑦调用元数据文案。
final class DeviceCallsTests: XCTestCase {

    private let t0 = Date(timeIntervalSince1970: 1_763_000_000)

    // MARK: - ISO 8601

    func testISOParseAndFormat() {
        let parsed = DeviceISO8601.parse("2026-11-10T08:30:00+08:00")
        XCTAssertNotNil(parsed)
        XCTAssertEqual(
            DeviceISO8601.parse("2026-11-10T00:30:00.500Z"),
            Date(timeIntervalSince1970: 1_794_270_600.5)
        )
        XCTAssertNil(DeviceISO8601.parse("下周三"))
        XCTAssertNil(DeviceISO8601.parse(""))
        if let date = parsed {
            XCTAssertEqual(
                DeviceISO8601.parse(DeviceISO8601.format(date)), date,
                "格式化→再解析须无损往返"
            )
        }
    }

    // MARK: - 日历窗口

    func testCalendarWindowNormal() throws {
        let window = try CalendarListWindow.parse([
            "start": .string("2026-11-10T00:00:00Z"),
            "end": .string("2026-11-12T00:00:00Z"),
        ])
        XCTAssertFalse(window.wasClamped)
        XCTAssertEqual(window.end.timeIntervalSince(window.start), 2 * 86400)
    }

    func testCalendarWindowClampedTo14Days() throws {
        let window = try CalendarListWindow.parse([
            "start": .string("2026-11-10T00:00:00Z"),
            "end": .string("2026-12-31T00:00:00Z"),
        ])
        XCTAssertTrue(window.wasClamped)
        XCTAssertEqual(
            window.end.timeIntervalSince(window.start),
            CalendarListWindow.maxWindowSeconds,
            "超 14 天的窗口在 App 侧收敛，不拖全量历史"
        )
    }

    func testCalendarWindowRejectsBadInput() {
        XCTAssertThrowsError(try CalendarListWindow.parse([
            "start": .string("2026-11-10T00:00:00Z"),
            "end": .string("2026-11-09T00:00:00Z"),
        ])) { error in
            XCTAssertEqual((error as? DeviceToolError)?.code, "invalid_arguments")
        }
        XCTAssertThrowsError(try CalendarListWindow.parse([:])) { error in
            XCTAssertEqual((error as? DeviceToolError)?.code, "invalid_arguments")
        }
    }

    // MARK: - 参数解析

    func testCalendarCreateArgs() throws {
        let args = try CalendarCreateArgs.parse([
            "title": .string("会议"),
            "start": .string("2026-11-16T13:00:00+08:00"),
            "end": .string("2026-11-16T15:00:00+08:00"),
            "allDay": .bool(false),
            "location": .string("会议室"),
            "idempotencyKey": .string("key-1"),
        ])
        XCTAssertEqual(args.title, "会议")
        XCTAssertEqual(args.idempotencyKey, "key-1")
        XCTAssertEqual(args.location, "会议室")
        XCTAssertNil(args.calendarName)
    }

    func testWriteArgsRequireIdempotencyKey() {
        XCTAssertThrowsError(try CalendarCreateArgs.parse([
            "title": .string("x"),
            "start": .string("2026-11-16T13:00:00Z"),
            "end": .string("2026-11-16T15:00:00Z"),
        ])) { error in
            XCTAssertEqual((error as? DeviceToolError)?.code, "invalid_arguments")
            XCTAssertTrue(
                (error as? DeviceToolError)?.message.contains("幂等键") ?? false
            )
        }
        XCTAssertThrowsError(try ReminderCompleteArgs.parse([
            "reminderId": .string("r1"),
        ]))
    }

    func testCalendarUpdateArgsPartial() throws {
        let args = try CalendarUpdateArgs.parse([
            "eventId": .string("e1"),
            "title": .string("改名"),
            "idempotencyKey": .string("key-2"),
        ])
        XCTAssertEqual(args.title, "改名")
        XCTAssertNil(args.start)
        XCTAssertNil(args.location)
    }

    func testReminderCreateArgsOptionalDue() throws {
        let args = try ReminderCreateArgs.parse([
            "title": .string("买喜糖"),
            "idempotencyKey": .string("key-3"),
        ])
        XCTAssertNil(args.due)
        let withDue = try ReminderCreateArgs.parse([
            "title": .string("买喜糖"),
            "due": .string("2026-11-12T09:00:00+08:00"),
            "listName": .string("生活"),
            "idempotencyKey": .string("key-4"),
        ])
        XCTAssertNotNil(withDue.due)
        XCTAssertEqual(withDue.listName, "生活")
    }


    // MARK: - 会话状态机

    func testSessionLifecycle() {
        var machine = DeviceSessionMachine()
        XCTAssertEqual(machine.phase, .offline)
        XCTAssertEqual(machine.handle(.startRequested), .register)
        XCTAssertEqual(machine.phase, .registering)
        XCTAssertEqual(machine.handle(.registered(sessionID: "s1")), .poll)
        XCTAssertEqual(machine.phase, .active(sessionID: "s1"))
        XCTAssertEqual(machine.handle(.pollReturnedEmpty), .poll)
        XCTAssertEqual(machine.handle(.pollReturnedCall(callID: "c1")), .none)
        XCTAssertEqual(
            machine.phase, .executing(sessionID: "s1", callID: "c1")
        )
        XCTAssertEqual(machine.handle(.respondFinished), .poll)
        XCTAssertEqual(machine.phase, .active(sessionID: "s1"))
        XCTAssertEqual(machine.handle(.disconnectRequested), .disconnect)
        XCTAssertEqual(machine.phase, .offline)
        XCTAssertFalse(machine.isOnline)
    }

    func testSessionUnknownTriggersReregister() {
        var machine = DeviceSessionMachine()
        machine.handle(.startRequested)
        machine.handle(.registered(sessionID: "s1"))
        XCTAssertEqual(machine.handle(.pollUnknownSession), .register)
        XCTAssertEqual(machine.phase, .registering)
        XCTAssertNil(machine.sessionID)
        machine.handle(.registered(sessionID: "s2"))
        machine.handle(.pollReturnedCall(callID: "c9"))
        XCTAssertEqual(machine.handle(.pollUnknownSession), .register)
        XCTAssertEqual(machine.handle(.registrationFailed), .none)
        XCTAssertEqual(machine.phase, .offline)
    }

    func testSessionReregisterWhileActiveMigratesAndRepolls() {
        var machine = DeviceSessionMachine()
        machine.handle(.startRequested)
        machine.handle(.registered(sessionID: "s1"))
        XCTAssertEqual(machine.phase, .active(sessionID: "s1"))
        // 在线中重注册（权限/开关变化刷新快照）：桥已
        // 顶替会话，必须迁到新 id 并重启轮询——旧行为
        // 落 default 丢弃、双环永不重启，45 秒后被桥
        // 判离线（2026-11-13 实案定因）
        XCTAssertEqual(
            machine.handle(.registered(sessionID: "s2")), .poll
        )
        XCTAssertEqual(machine.phase, .active(sessionID: "s2"))
        XCTAssertEqual(machine.sessionID, "s2")
        XCTAssertTrue(machine.isOnline)
        // 连发多次重注册同样跟随最新会话
        XCTAssertEqual(
            machine.handle(.registered(sessionID: "s3")), .poll
        )
        XCTAssertEqual(machine.phase, .active(sessionID: "s3"))
        // 新会话的轮询语义不回退
        XCTAssertEqual(machine.handle(.pollReturnedEmpty), .poll)
        XCTAssertEqual(
            machine.handle(.pollReturnedCall(callID: "c7")), .none
        )
        XCTAssertEqual(
            machine.phase, .executing(sessionID: "s3", callID: "c7")
        )
    }

    func testSessionReregisterWhileExecutingKeepsRespondPath() {
        var machine = DeviceSessionMachine()
        machine.handle(.startRequested)
        machine.handle(.registered(sessionID: "s1"))
        machine.handle(.pollReturnedCall(callID: "c1"))
        XCTAssertEqual(
            machine.phase, .executing(sessionID: "s1", callID: "c1")
        )
        // 执行期重注册：迁到新会话并按新 id 重启双环，
        // 在途调用不被状态机吞掉
        XCTAssertEqual(
            machine.handle(.registered(sessionID: "s2")), .poll
        )
        XCTAssertEqual(
            machine.phase, .executing(sessionID: "s2", callID: "c1"),
            "回执仍在途：callID 保留、会话 id 跟随新注册"
        )
        // 回执完成落回新会话的 active 并继续轮询——回
        // 执路径不断、机器不卡死在 executing
        XCTAssertEqual(machine.handle(.respondFinished), .poll)
        XCTAssertEqual(machine.phase, .active(sessionID: "s2"))
        XCTAssertEqual(machine.sessionID, "s2")
        XCTAssertTrue(machine.isOnline)
    }

    func testSessionNoiseEventsIgnored() {
        var machine = DeviceSessionMachine()
        XCTAssertEqual(machine.handle(.pollReturnedEmpty), .none)
        XCTAssertEqual(machine.handle(.disconnectRequested), .none)
        machine.handle(.startRequested)
        XCTAssertEqual(
            machine.handle(.startRequested), .none,
            "注册中重复 start 是时序噪声，不重复发注册"
        )
        XCTAssertEqual(machine.phase, .registering)
    }

    // MARK: - 写键账本

    func testWriteKeyLedgerWindow() {
        var records: [WriteKeyRecord] = []
        records = WriteKeyLedger.recording(
            records, key: "k1", tool: "reminders_create",
            objectID: "r1", now: t0
        )
        XCTAssertEqual(
            WriteKeyLedger.lookup(records, key: "k1", now: t0.addingTimeInterval(3600))?.objectID,
            "r1"
        )
        XCTAssertNil(
            WriteKeyLedger.lookup(
                records, key: "k1",
                now: t0.addingTimeInterval(WriteKeyLedger.windowSeconds + 1)
            ),
            "24 小时窗口外视为未执行"
        )
        XCTAssertNil(WriteKeyLedger.lookup(records, key: "other", now: t0))
    }

    func testWriteKeyLedgerRecordingPrunesAndReplaces() {
        var records = WriteKeyLedger.recording(
            [], key: "old", tool: "reminders_create",
            objectID: "x", now: t0
        )
        records = WriteKeyLedger.recording(
            records, key: "new", tool: "reminders_create",
            objectID: "y", now: t0.addingTimeInterval(25 * 3600)
        )
        XCTAssertEqual(records.map(\.key), ["new"], "过期记录记账时清掉")
        records = WriteKeyLedger.recording(
            records, key: "new", tool: "reminders_create",
            objectID: "y2", now: t0.addingTimeInterval(26 * 3600)
        )
        XCTAssertEqual(records.count, 1)
        XCTAssertEqual(records.first?.objectID, "y2", "同 key 覆盖旧记录")
    }

    // MARK: - 错误码与元数据文案

    func testErrorCodes() {
        XCTAssertEqual(DeviceToolError.permissionDenied("x").code, "permission_denied")
        XCTAssertEqual(DeviceToolError.toolUnavailable("x").code, "tool_unavailable")
        XCTAssertEqual(DeviceToolError.invalidArguments("x").code, "invalid_arguments")
        XCTAssertEqual(DeviceToolError.updateNotAllowed("x").code, "update_not_allowed")
        XCTAssertEqual(DeviceToolError.failed("x").code, "device_error")
    }

    func testCallLogSummary() {
        let ok = DeviceCallLogEntry(
            tool: "reminders_list", source: .reminders, at: 0,
            succeeded: true, errorCode: nil
        )
        XCTAssertEqual(ok.summaryLine, "最近调用：成功")
        let bad = DeviceCallLogEntry(
            tool: "calendar_list_events", source: .calendar, at: 0,
            succeeded: false, errorCode: "permission_denied"
        )
        XCTAssertEqual(bad.summaryLine, "最近调用：失败（permission_denied）")
    }


    // MARK: - 批二·授权状态机（系统授权铁律）

    /// 授权门全档钉：可用三档直达、只有未决定才发那
    /// 一次请求、已拒绝/受限/只写一律降级——引擎的
    /// 请求函数只认这张表，不许各自发挥
    func testPermissionGateDecisions() {
        XCTAssertEqual(
            DevicePermissionGate.decision(for: .granted), .proceed
        )
        XCTAssertEqual(
            DevicePermissionGate.decision(for: .limited), .proceed
        )
        XCTAssertEqual(
            DevicePermissionGate.decision(for: .notApplicable),
            .proceed
        )
        XCTAssertEqual(
            DevicePermissionGate.decision(for: .notDetermined),
            .requestOnce
        )
        XCTAssertEqual(
            DevicePermissionGate.decision(for: .denied), .degrade
        )
        XCTAssertEqual(
            DevicePermissionGate.decision(for: .restricted),
            .degrade
        )
        XCTAssertEqual(
            DevicePermissionGate.decision(for: .writeOnly),
            .degrade
        )
    }


    /// 定位参数：地点检索条数收敛；地址坐标换算恰
    /// 给其一（同给/同缺/坐标半对/越界都在解析层拒）
    func testLocationArgsValidation() throws {
        let search = try LocationSearchPlacesArgs.parse([
            "query": .string("药店"),
            "limit": .number(99),
        ])
        XCTAssertEqual(search.limit, 20, "条数收敛到上限 20")
        let defaults = try LocationSearchPlacesArgs.parse([
            "query": .string("药店"),
        ])
        XCTAssertEqual(defaults.limit, 10)
        XCTAssertThrowsError(try LocationSearchPlacesArgs.parse([:])) { error in
            XCTAssertEqual(
                (error as? DeviceToolError)?.code,
                "invalid_arguments"
            )
        }
        let forward = try LocationGeocodeArgs.parse([
            "address": .string("西安市高陵区"),
        ])
        XCTAssertEqual(forward.address, "西安市高陵区")
        XCTAssertNil(forward.latitude)
        let reverse = try LocationGeocodeArgs.parse([
            "latitude": .number(34.5),
            "longitude": .number(109.0),
        ])
        XCTAssertEqual(reverse.latitude, 34.5)
        XCTAssertThrowsError(try LocationGeocodeArgs.parse([
            "address": .string("西安"),
            "latitude": .number(34.5),
            "longitude": .number(109.0),
        ])) { error in
            XCTAssertEqual(
                (error as? DeviceToolError)?.code,
                "invalid_arguments",
                "地址与坐标同给必有歧义，解析层拒"
            )
        }
        XCTAssertThrowsError(try LocationGeocodeArgs.parse([
            "latitude": .number(34.5),
        ])) { error in
            XCTAssertEqual(
                (error as? DeviceToolError)?.code,
                "invalid_arguments",
                "坐标必须成对给"
            )
        }
        XCTAssertThrowsError(try LocationGeocodeArgs.parse([
            "latitude": .number(91),
            "longitude": .number(109.0),
        ])) { error in
            XCTAssertEqual(
                (error as? DeviceToolError)?.code,
                "invalid_arguments"
            )
        }
        XCTAssertThrowsError(try LocationGeocodeArgs.parse([:])) { error in
            XCTAssertEqual(
                (error as? DeviceToolError)?.code,
                "invalid_arguments"
            )
        }
    }


}
