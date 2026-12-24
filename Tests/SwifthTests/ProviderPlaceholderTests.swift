import XCTest
@testable import SwifthApp

// 批次5测试骨架：占位 Provider 与聚合降级行为。
// Core 迁入后 PlaceholderProvider 删除，本文件随之改测
// 真实 Provider 的映射（清单见 docs/MIGRATION-5.md）。
final class ProviderPlaceholderTests: XCTestCase {

    func testPlaceholderFeedIsDegradedNotFabricated() async throws {
        let provider = PlaceholderProvider(platform: .tieba)
        let page = try await provider.feed(mode: .recommend, cursor: nil)
        XCTAssertTrue(page.posts.isEmpty)
        XCTAssertNil(page.nextCursor)
        XCTAssertEqual(page.degradedNote, "贴吧批次接入中")
    }

    func testPlaceholderDetailThrowsUnsupported() async {
        let provider = PlaceholderProvider(platform: .zhihu)
        do {
            _ = try await provider.detail(
                postID: UnifiedPostID(platform: .zhihu, rawID: "1")
            )
            XCTFail("占位详情应抛 unsupported")
        } catch let error as UnifiedError {
            guard case .unsupported = error else {
                return XCTFail("应为 UnifiedError.unsupported，实际 \(error)")
            }
        } catch {
            XCTFail("应为 UnifiedError，实际 \(error)")
        }
    }

    func testPlaceholderCommentsSearchAccountAreHonestlyEmpty() async throws {
        let provider = PlaceholderProvider(platform: .x)
        let id = UnifiedPostID(platform: .x, rawID: "1")
        let comments = try await provider.comments(postID: id, cursor: nil)
        XCTAssertTrue(comments.isEmpty)
        let search = try await provider.search(query: "关键词")
        XCTAssertTrue(search.posts.isEmpty)
        let account = await provider.account()
        XCTAssertEqual(account.platform, .x)
        XCTAssertFalse(account.isLoggedIn)
    }

    func testPlaceholderWriteActionsThrowUnsupported() async {
        let provider = PlaceholderProvider(platform: .weibo)
        let id = UnifiedPostID(platform: .weibo, rawID: "1")
        await assertUnsupported { try await provider.setLiked(postID: id, liked: true) }
        await assertUnsupported { try await provider.setCollected(postID: id, collected: true) }
        await assertUnsupported {
            try await provider.setFollowingAuthor(
                UnifiedAuthor(id: "u1", name: "作者"), following: true
            )
        }
    }

    func testAggregateWithNoProvidersNotesAllMissing() async {
        let page = await AggregateFeedSource().feed(mode: .recommend)
        XCTAssertTrue(page.posts.isEmpty)
        // 聚合只含微博/贴吧/知乎，X 不进聚合也不出现在降级标注。
        XCTAssertEqual(page.degradedNote, "微博未接入、贴吧未接入、知乎未接入")
    }

    func testAggregateExcludesXEvenWhenRegistered() async {
        let source = AggregateFeedSource(providers: [
            .x: PlaceholderProvider(platform: .x),
        ])
        let page = await source.feed(mode: .following)
        XCTAssertTrue(page.posts.isEmpty)
        XCTAssertEqual(page.degradedNote, "微博未接入、贴吧未接入、知乎未接入")
    }

    private func assertUnsupported(
        _ operation: () async throws -> Void,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async {
        do {
            try await operation()
            XCTFail("应抛 unsupported", file: file, line: line)
        } catch let error as UnifiedError {
            guard case .unsupported = error else {
                return XCTFail("应为 UnifiedError.unsupported，实际 \(error)",
                               file: file, line: line)
            }
        } catch {
            XCTFail("应为 UnifiedError，实际 \(error)", file: file, line: line)
        }
    }
}
