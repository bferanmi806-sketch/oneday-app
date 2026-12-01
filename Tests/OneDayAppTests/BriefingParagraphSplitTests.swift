import OneDayCore
import XCTest
@testable import OneDayApp

/// 简报段落式拆分钉测（2026-12-02 真机实证）：部署
/// 包每日简报技能产出的简报是「大节内多条、无编号、
/// 空行分段」（每条＝标题行＋正文段＋原始链接行），
/// 旧拆分器只认 ## 小节／编号条／--- 三种格式，新
/// 格式整节塌成一张卡。本测钉死第四种格式的切分
/// 口径：切出 ≥2 块且每块至少标题＋正文两行才逐块
/// 成帖，任一条件不满足整节保留（防碎卡）；既有三
/// 种格式行为不变（编号与 ## 一帖一节各一条回归）。
final class BriefingParagraphSplitTests: XCTestCase {

    private func split(
        _ markdown: String
    ) -> [NativeWorkspaceBridgeClient.BriefingItem] {
        NativeWorkspaceBridgeClient.splitBriefingItems(
            markdown: markdown, fallbackTitle: "每日简报"
        )
    }

    // MARK: - 段落式（第四种格式）

    /// 段落式三段结构实样：今日节两条逐条成帖（节名
    /// 不成帖）、跟进节编号一行话整节一条、备注节走
    /// 元信息过滤不成帖
    func testParagraphItemsSplitIntoPosts() {
        let items = split("""
# 2026-12-01 每日简报

## 今日 3 条最值得关注

标题一
正文一（可多行）。
原始链接：https://example.com/a

标题二
正文二。
原始链接：https://example.com/b

## 跟进中事项提醒

1. 提醒一（一行）
2. 提醒二（一行）

## 备注
- 备注内容
""")
        XCTAssertEqual(
            items.map(\.title),
            ["标题一", "标题二", "跟进中事项提醒"]
        )
        // 帖一：正文完整、原始链接行已剥离、链接已提取
        XCTAssertEqual(items[0].body, "正文一（可多行）。")
        XCTAssertEqual(
            items[0].links.map(\.url), ["https://example.com/a"]
        )
        // 帖二同口径
        XCTAssertEqual(items[1].body, "正文二。")
        XCTAssertEqual(
            items[1].links.map(\.url), ["https://example.com/b"]
        )
        // 跟进节整节一条：编号行留作正文
        XCTAssertTrue(items[2].body.contains("1. 提醒一（一行）"))
        XCTAssertTrue(items[2].body.contains("2. 提醒二（一行）"))
    }

    /// 段落式只有一块的大节：不拆，整节一条（节名作
    /// 标题、正文整段保留）
    func testParagraphSingleBlockStaysWholeSection() {
        let items = split("""
## 今日焦点

唯一标题
唯一正文。

## 另一节

另一正文。
""")
        XCTAssertEqual(items.map(\.title), ["今日焦点", "另一节"])
        XCTAssertEqual(items[0].body, "唯一标题\n唯一正文。")
        XCTAssertEqual(items[1].body, "另一正文。")
    }

    /// 整篇只一个大节、节内只有一块：仍是一条（节头
    /// 混在大块里也不成帖）
    func testParagraphSingleSectionSingleBlockStaysOnePost() {
        let items = split("""
# 2026-12-01 每日简报

## 今日焦点

唯一标题
唯一正文。
""")
        XCTAssertEqual(items.count, 1)
        XCTAssertTrue(items[0].body.contains("唯一标题"))
        XCTAssertTrue(items[0].body.contains("唯一正文。"))
    }

    /// 混排：某块只有标题一行（无正文）→ 整节保留，
    /// 不拆（防只有标题的碎卡）
    func testParagraphMixedBareTitleBlockStaysWholeSection() {
        let items = split("""
## 今日 3 条最值得关注

标题一
正文一。

只有标题的一条

## 跟进中事项提醒

1. 提醒一（一行）
""")
        XCTAssertEqual(
            items.map(\.title),
            ["今日 3 条最值得关注", "跟进中事项提醒"]
        )
        XCTAssertTrue(items[0].body.contains("标题一"))
        XCTAssertTrue(items[0].body.contains("正文一。"))
        XCTAssertTrue(items[0].body.contains("只有标题的一条"))
    }

    // MARK: - 既有格式回归

    /// 编号格式（旧格式②）：每条除首行外有正文才逐
    /// 条拆，标题剥编号、正文不拼回标题
    func testNumberedItemsStillSplit() {
        let items = split("""
## 旧格式简报

1. 旧题一
旧正文一。
2. 旧题二
旧正文二。
""")
        XCTAssertEqual(items.map(\.title), ["旧题一", "旧题二"])
        XCTAssertEqual(items[0].body, "旧正文一。")
        XCTAssertEqual(items[1].body, "旧正文二。")
    }

    /// ## 一帖一节格式（格式①）：一节一帖、节名作标
    /// 题，节内多行正文整段保留、不被段落式切分误拆
    func testSectionPerPostStillHolds() {
        let items = split("""
## 甲节

甲标题行
甲正文。

## 乙节

乙正文一段。
乙正文二段。
""")
        XCTAssertEqual(items.map(\.title), ["甲节", "乙节"])
        XCTAssertEqual(items[0].body, "甲标题行\n甲正文。")
        XCTAssertEqual(items[1].body, "乙正文一段。\n乙正文二段。")
    }
}
