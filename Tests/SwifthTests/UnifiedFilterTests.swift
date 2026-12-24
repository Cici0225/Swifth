import XCTest
@testable import SwifthApp

// 批次5测试骨架：筛选类唯一实现 UnifiedFilterRules。
// 注意：hideSensitiveMedia 现仅为规则字段，allows 尚未消费它
// （敏感媒体靠卡片遮罩点显）；Core 迁入时如改语义先改这里。
final class UnifiedFilterTests: XCTestCase {

    private func makePost(
        platform: UnifiedPlatform = .weibo,
        authorID: String = "u1",
        title: String? = nil,
        body: String = "正文"
    ) -> UnifiedPost {
        UnifiedPost(
            id: UnifiedPostID(platform: platform, rawID: "1"),
            author: UnifiedAuthor(id: authorID, name: "作者"),
            title: title,
            body: RichText(plain: body)
        )
    }

    func testDefaults() {
        let rules = UnifiedFilterRules()
        XCTAssertTrue(rules.blockedKeywords.isEmpty)
        XCTAssertTrue(rules.blockedAuthorIDs.isEmpty)
        XCTAssertTrue(rules.hideSensitiveMedia)
        // 搜索默认勾选微博/贴吧/知乎，X 未勾选零请求。
        XCTAssertEqual(rules.enabledSearchPlatforms, [.weibo, .tieba, .zhihu])
        XCTAssertFalse(rules.enabledSearchPlatforms.contains(.x))
    }

    func testAllowsByDefault() {
        XCTAssertTrue(UnifiedFilterRules().allows(makePost()))
    }

    func testBlockedAuthorIsPlatformScoped() {
        var rules = UnifiedFilterRules()
        rules.blockedAuthorIDs = ["微博:u1"]
        XCTAssertFalse(rules.allows(makePost(platform: .weibo, authorID: "u1")))
        // 同 ID 不同平台不误杀（存储键带平台前缀）。
        XCTAssertTrue(rules.allows(makePost(platform: .tieba, authorID: "u1")))
        XCTAssertTrue(rules.allows(makePost(platform: .weibo, authorID: "u2")))
    }

    func testBlockedKeywordInBodyAndTitle() {
        var rules = UnifiedFilterRules()
        rules.blockedKeywords = ["广告"]
        XCTAssertFalse(rules.allows(makePost(body: "这是广告内容")))
        XCTAssertFalse(rules.allows(makePost(title: "广告标题", body: "干净")))
        XCTAssertTrue(rules.allows(makePost(body: "干净正文")))
    }

    func testEmptyKeywordDoesNotBlockEverything() {
        var rules = UnifiedFilterRules()
        rules.blockedKeywords = [""]
        XCTAssertTrue(rules.allows(makePost()))
    }

    func testApplyFiltersBatch() {
        var rules = UnifiedFilterRules()
        rules.blockedKeywords = ["广告"]
        let posts = [
            makePost(body: "好内容"),
            makePost(body: "广告"),
            makePost(body: "另一条好内容"),
        ]
        let kept = rules.apply(to: posts)
        XCTAssertEqual(kept.map(\.body.plainText), ["好内容", "另一条好内容"])
    }

    func testRulesCodableRoundTrip() throws {
        var rules = UnifiedFilterRules()
        rules.blockedKeywords = ["广告"]
        rules.blockedAuthorIDs = ["贴吧:u9"]
        rules.enabledSearchPlatforms = [.tieba]
        let data = try JSONEncoder().encode(rules)
        let decoded = try JSONDecoder().decode(UnifiedFilterRules.self, from: data)
        XCTAssertEqual(decoded, rules)
    }
}
