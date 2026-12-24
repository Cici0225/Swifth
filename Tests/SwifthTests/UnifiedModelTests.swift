import XCTest
@testable import SwifthApp

// 批次5测试骨架：只测批次1已落地的统一模型。
// 旧 CoreLogicTests / TidemeldTests 逐条核对清单见 docs/MIGRATION-5.md。
final class UnifiedModelTests: XCTestCase {

    private func makePost(
        platform: UnifiedPlatform = .tieba,
        rawID: String = "123",
        authorID: String = "u1",
        title: String? = nil,
        body: String = "正文",
        media: [UnifiedMedia] = []
    ) -> UnifiedPost {
        UnifiedPost(
            id: UnifiedPostID(platform: platform, rawID: rawID),
            author: UnifiedAuthor(id: authorID, name: "作者"),
            title: title,
            body: RichText(plain: body),
            media: media
        )
    }

    func testPostIDKey() {
        let id = UnifiedPostID(platform: .zhihu, rawID: "42")
        XCTAssertEqual(id.key, "知乎:42")
    }

    func testPlatformOrderAndRawValues() {
        // 账号区顺序微博/贴吧/知乎/X 由页面数组保证；
        // 这里锁定 rawValue（过滤存储键与 PostID key 依赖它）。
        XCTAssertEqual(UnifiedPlatform.weibo.rawValue, "微博")
        XCTAssertEqual(UnifiedPlatform.tieba.rawValue, "贴吧")
        XCTAssertEqual(UnifiedPlatform.zhihu.rawValue, "知乎")
        XCTAssertEqual(UnifiedPlatform.x.rawValue, "X")
        XCTAssertEqual(UnifiedPlatform.allCases.count, 4)
    }

    func testRichTextPlainAndEmpty() {
        XCTAssertEqual(RichText(plain: "你好").plainText, "你好")
        XCTAssertTrue(RichText(plain: "").isEmpty)
        XCTAssertTrue(RichText(plain: "   \n").isEmpty)
        XCTAssertFalse(RichText(plain: "字").isEmpty)
    }

    func testRichTextParsing() {
        let text = RichText(parsing: "看 https://example.com/a 和 @某人 #话题# 尾")
        XCTAssertEqual(text.plainText, "看 https://example.com/a 和 @某人 #话题# 尾")
        XCTAssertTrue(text.segments.contains {
            if case .link(let t, let url) = $0 {
                return t == "https://example.com/a" && url != nil
            }
            return false
        })
        XCTAssertTrue(text.segments.contains(.mention("@某人")))
        XCTAssertTrue(text.segments.contains(.topic("#话题#")))
    }

    func testRichTextParsingEmpty() {
        XCTAssertTrue(RichText(parsing: "").segments.isEmpty)
    }

    func testMediaAspectRatioAndDisplayURL() throws {
        let url = try XCTUnwrap(URL(string: "https://example.com/full.jpg"))
        let thumb = try XCTUnwrap(URL(string: "https://example.com/thumb.jpg"))
        let media = UnifiedMedia(url: url, thumbnailURL: thumb, width: 800, height: 400)
        XCTAssertEqual(media.aspectRatio, 2.0)
        XCTAssertEqual(media.displayURL, thumb)
        XCTAssertEqual(media.id, url.absoluteString)

        let noSize = UnifiedMedia(url: url)
        XCTAssertNil(noSize.aspectRatio)
        XCTAssertEqual(noSize.displayURL, url)

        let zeroHeight = UnifiedMedia(url: url, width: 800, height: 0)
        XCTAssertNil(zeroHeight.aspectRatio)
    }

    func testPostSensitiveFlag() throws {
        let url = try XCTUnwrap(URL(string: "https://example.com/a.jpg"))
        XCTAssertFalse(makePost().isSensitive)
        let sensitive = makePost(media: [UnifiedMedia(url: url, isSensitive: true)])
        XCTAssertTrue(sensitive.isSensitive)
    }

    func testFreshPushCopyChangesOnlyPushID() {
        let post = makePost()
        let copy = post.freshPushCopy()
        XCTAssertNotNil(copy.pushID)
        XCTAssertNotEqual(copy.pushID, post.pushID)
        XCTAssertEqual(copy.id, post.id)
        XCTAssertEqual(copy.body, post.body)
    }

    func testAccountLoggedInState() {
        let loggedOut = UnifiedAccount(platform: .weibo)
        XCTAssertFalse(loggedOut.isLoggedIn)
        XCTAssertEqual(loggedOut.id, "微博")

        let loggedIn = UnifiedAccount(
            platform: .weibo,
            author: UnifiedAuthor(id: "1", name: "我")
        )
        XCTAssertTrue(loggedIn.isLoggedIn)
    }

    func testPostCodableRoundTrip() throws {
        let post = makePost(title: "标题", body: "正文 @某人")
        let data = try JSONEncoder().encode(post)
        let decoded = try JSONDecoder().decode(UnifiedPost.self, from: data)
        XCTAssertEqual(decoded, post)
    }
}
