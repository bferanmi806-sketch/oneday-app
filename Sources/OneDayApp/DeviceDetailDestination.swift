import OneDayCore
import SwiftUI

/// 设备详情分发（台账 198 收敛 S1）：DeviceSourceID
/// → 详情页的唯一映射——此前连接器页（sheet 呈现、
/// 五件传 inSheet）与设备与权限页（导航呈现）各持
/// 一份同构 switch，详情页增减时两处要同步改、漏
/// 一处即一面点不进。自此单源：呈现形态只差 inSheet
/// 一参（五件带标记的详情页在 sheet 里下拉手势归
/// 关闭、不被下拉刷新截走；导航呈现恒 false）。
/// （识别/翻译/端上智能/健康/家庭五源已于 275 整批
/// 剔除；其余 14 源已于 2026-12-02 整批删除，名册
/// 只剩日历/提醒/定位三件，本映射同步摘净。）
struct DeviceDetailDestination: View {
    let source: DeviceSourceID
    var inSheet = false

    var body: some View {
        switch source {
        case .calendar: CalendarDetailView(inSheet: inSheet)
        case .reminders: RemindersDetailView(inSheet: inSheet)
        case .location: LocationDetailView()
        }
    }
}
