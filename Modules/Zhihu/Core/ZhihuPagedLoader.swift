import Foundation
import Observation

// Swifth 知乎 Core 迁入（batch10）：源 Cici0225/Swift@42a7462 Modules/Zhihu/ZhihuPlusPlus，
// 逐文件核对后改写（内部类型加 Zhihu 前缀防模块内撞名、Swift 6 隔离）；发布不迁。
/// 知乎分页列表加载器，对应 Android 版 `PaginationViewModel`：
/// 第一页使用 `initialURL`，之后沿用响应中的 `paging.next`，直到 `paging.is_end`。
@MainActor
@Observable
final class ZhihuPagedLoader<Item: Identifiable & Hashable> {
    private(set) var items: [Item] = []
    private(set) var isLoading = false
    private(set) var isEnd = false
    private(set) var hasLoaded = false
    var error: ZhihuHTTPError?
    /// 最近一次加载是否因任务取消中止（不算失败，不显横幅）。
    private(set) var wasCancelled = false

    @ObservationIgnored var initialURL: @MainActor () -> String
    @ObservationIgnored private let include: String?
    /// 返回非 nil 时以官方 App 身份请求：附带这些请求头，不加网页签名和 include，
    /// 与 Android 版 `mobileHomeFeedHttpClient` 一致。
    @ObservationIgnored private let appHeaders: @MainActor () -> [String: String]?
    @ObservationIgnored private let parse: @MainActor (ZhihuJSONValue) -> [Item]
    /// 每次请求前以当前列表调用，首页用它向知乎上报已曝光的内容。
    @ObservationIgnored private let willLoad: @MainActor ([Item]) async -> Void
    @ObservationIgnored private var nextURL: String?
    @ObservationIgnored private var seen = Set<Item.ID>()
    @ObservationIgnored private var generation = 0

    init(
        include: String? = nil,
        appHeaders: @escaping @MainActor () -> [String: String]? = { nil },
        initialURL: @escaping @MainActor () -> String,
        parse: @escaping @MainActor (ZhihuJSONValue) -> [Item],
        willLoad: @escaping @MainActor ([Item]) async -> Void = { _ in }
    ) {
        self.include = include
        self.appHeaders = appHeaders
        self.initialURL = initialURL
        self.parse = parse
        self.willLoad = willLoad
    }

    func loadIfNeeded() async {
        guard !hasLoaded, !isLoading else { return }
        await load(reset: true)
    }

    func refresh() async {
        await load(reset: true)
    }

    func loadMore() async {
        guard !isLoading, !isEnd, hasLoaded else { return }
        await load(reset: false)
    }

    /// 列表滚动到接近底部时触发加载。
    func onAppear(_ item: Item) {
        guard let index = items.firstIndex(where: { $0.id == item.id }), index >= items.count - 5 else { return }
        Task { await loadMore() }
    }

    func update(_ item: Item) {
        if let index = items.firstIndex(where: { $0.id == item.id }) {
            items[index] = item
        }
    }

    func insert(_ item: Item, at index: Int = 0) {
        guard !seen.contains(item.id) else { return }
        seen.insert(item.id)
        // batch12：负 index 钳到 0（旧写法只 min 上界，负数崩）。
        items.insert(item, at: min(max(index, 0), items.count))
    }

    func remove(where predicate: (Item) -> Bool) {
        // batch12：seen 同步删（旧写法只删 items，被删条目
        // 之后再也加不回来，分页续拉也补不回）。
        let removedIDs = Set(items.filter(predicate).map(\.id))
        guard !removedIDs.isEmpty else { return }
        items.removeAll { removedIDs.contains($0.id) }
        seen.subtract(removedIDs)
    }

    /// 用预先取到的第一页数据直接填充列表（如评论预取），不再发请求。
    func seed(with json: ZhihuJSONValue) {
        generation += 1
        // batch12：在途 load 因代次变化提前 return 且不清
        // isLoading，seed 不重置会永久卡死在加载态。
        isLoading = false
        error = nil
        wasCancelled = false
        items = []
        seen = []
        apply(json, reset: true)
    }

    private func apply(_ json: ZhihuJSONValue, reset: Bool) {
        let newItems = parse(json)
        if reset {
            items = []
            seen = []
        }
        for item in newItems where !seen.contains(item.id) {
            seen.insert(item.id)
            items.append(item)
        }
        let paging = json["paging"]
        nextURL = paging["next"].nonEmptyString
        isEnd = paging["is_end"].bool ?? (nextURL == nil)
        // 部分接口在没有更多内容时仍返回 next，这里以空页兜底，
        // 避免无限请求。batch12：以 parse 结果判空，不以
        // data 是否数组判（data 非数组时旧写法误判 isEnd，
        // data 有值但全被过滤/去重时又漏判）。
        if newItems.isEmpty && !reset {
            isEnd = true
        }
        hasLoaded = true
    }

    private func load(reset: Bool) async {
        if reset {
            generation += 1
        } else if isLoading {
            return
        }
        let currentGeneration = generation
        isLoading = true
        error = nil
        wasCancelled = false
        await willLoad(items)
        let url = reset ? initialURL() : (nextURL ?? initialURL())
        do {
            let headers = appHeaders()
            let json = try await ZhihuClient.shared.json(
                .get,
                url,
                include: headers == nil ? include : nil,
                headers: headers ?? [:],
                sign: headers == nil
            )
            guard currentGeneration == generation else { return }
            apply(json, reset: reset)
        } catch is CancellationError {
            guard currentGeneration == generation else { return }
            wasCancelled = true
            error = nil
        } catch let urlError as URLError where urlError.code == .cancelled {
            guard currentGeneration == generation else { return }
            wasCancelled = true
            error = nil
        } catch let zhihuError as ZhihuHTTPError {
            guard currentGeneration == generation else { return }
            error = zhihuError
            // batch12：首拉（reset 且无条目）失败不置 hasLoaded，
            // loadIfNeeded 可重试；旧写法失败也置 true，
            // 只能手动 refresh。已有条目时保留 true 不回退。
            if !items.isEmpty { hasLoaded = true }
        } catch {
            guard currentGeneration == generation else { return }
            self.error = ZhihuHTTPError(message: error.localizedDescription)
            if !items.isEmpty { hasLoaded = true }
        }
        if currentGeneration == generation { isLoading = false }
    }
}
