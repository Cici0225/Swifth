import Foundation

// batch50（反馈1）：微博/贴吧表情行内图片。
// batch54（反馈5）：补知乎表情——映射表
// emoji_mapping.json 与 56 PNG 平铺包根
// （fetch-assets 拉取），此前统一层没接知乎，
// [蹲][大哭] 一直显文字。
// 此前微博 [doge] 等代码未解析当文字、贴吧只转
// 「[滑稽]」文字。统一层唯一落点：段展开在
// RichTextView 渲染前做（旧收藏/浏览快照里的
// 纯文本代码同样生效），只替换已知表情名，
// 普通方括号不误伤；纯文本 plainText 保留
// [表情] 原文，复制全文不丢。
//
// 微博映射：官方 https://h5.sinaimg.cn/m/emoticon/
// all.json（2026-12-26 实测结构：顶层字典
// 名称->{class,source,group}，source 为协议相对
// URL，共 308 个）。拉取后缓存本机 Caches，
// 24 小时刷新一次；拉不到用内置常用表情兜底
// （地址同取自该官方表实测值）。
// 贴吧映射：名称->image_emoticonN 与
// Modules/Tieba TiebaEmoticon 同源同值，图片
// https://tb2.bdstatic.com/tb/editor/images/
// client/<imageName>.png（TiebaEmoticonURLPolicy
// 同规则）；统一层自带一份不反向依赖模块层。

final class UnifiedEmoticonStore: @unchecked Sendable {
    static let shared = UnifiedEmoticonStore()
    static let didChangeNotification = Notification.Name(
        "UnifiedEmoticonStoreDidChange")

    private let lock = NSLock()
    private var weiboRemote: [String: URL] = [:]
    private var refreshing = false
    private var lastAttempt: Date?

    private static let fetchedAtKey = "emoticon.weibo.fetchedAt"
    private static let cacheFile: URL? = FileManager.default
        .urls(for: .cachesDirectory, in: .userDomainMask).first?
        .appendingPathComponent("UnifiedEmoticon", isDirectory: true)
        .appendingPathComponent("weibo-all.json")

    private init() {
        if let file = Self.cacheFile,
           let data = try? Data(contentsOf: file) {
            weiboRemote = Self.parse(data)
        }
    }

    static func parse(_ data: Data) -> [String: URL] {
        guard let object = try? JSONSerialization
            .jsonObject(with: data) as? [String: Any]
        else { return [:] }
        var result: [String: URL] = [:]
        for (name, value) in object {
            guard let dict = value as? [String: Any],
                  var source = dict["source"] as? String,
                  !source.isEmpty else { continue }
            if source.hasPrefix("//") {
                source = "https:" + source
            }
            if let url = URL(string: source),
               url.scheme == "https" {
                result[name] = url
            }
        }
        return result
    }

    func weiboURL(name: String) -> URL? {
        lock.lock()
        let remote = weiboRemote[name]
        lock.unlock()
        if let remote { return remote }
        if let raw = Self.weiboBuiltin[name] {
            return URL(string: raw)
        }
        return nil
    }

    func tiebaURL(name: String) -> URL? {
        guard let imageName = Self.tiebaImageNames[name]
        else { return nil }
        return URL(string:
            "https://tb2.bdstatic.com/tb/editor/images/client/\(imageName).png")
    }

    /// batch54（反馈5）：知乎表情包根文件 URL。
    /// 映射键带方括号（[蹲]），文件平铺包根；
    /// PNG 未就位（本地未跑 fetch-assets）返回
    /// nil 回落文字，不假装。
    func zhihuURL(name: String) -> URL? {
        guard let file = Self.zhihuMapping["[\(name)]"]
        else { return nil }
        let base = (file as NSString).deletingPathExtension
        let ext = (file as NSString).pathExtension
        return Bundle.main.url(forResource: base,
                               withExtension: ext.isEmpty
                                   ? "png" : ext)
    }

    private static let zhihuMapping: [String: String] = {
        guard let url = Bundle.main.url(
            forResource: "emoji_mapping",
            withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let mapping = try? JSONDecoder().decode(
                [String: String].self, from: data)
        else { return [:] }
        return mapping
    }()

    func url(name: String,
             platform: UnifiedPlatform?) -> URL? {
        switch platform {
        case .weibo: return weiboURL(name: name)
        case .tieba: return tiebaURL(name: name)
        case .zhihu: return zhihuURL(name: name)
        default:
            // 平台未知（旧快照/通用渲染）：三边都查，
            // 微博优先（同名如「泪」多边都有图）。
            return weiboURL(name: name)
                ?? tiebaURL(name: name)
                ?? zhihuURL(name: name)
        }
    }

    func isKnown(name: String) -> Bool {
        url(name: name, platform: nil) != nil
    }

    /// 微博映射过期/缺失时后台拉官方表缓存本机；
    /// 失败保留内置兜底，不打扰用户。1 小时内
    /// 不重复尝试（防离线反复请求）。
    func refreshWeiboIfNeeded() {
        let fetchedAt = UserDefaults.standard
            .object(forKey: Self.fetchedAtKey) as? Date
        lock.lock()
        let hasRemote = !weiboRemote.isEmpty
        let recentAttempt = lastAttempt.map {
            Date().timeIntervalSince($0) < 3600
        } ?? false
        let fresh = fetchedAt.map {
            Date().timeIntervalSince($0) < 24 * 3600
        } ?? false
        guard !refreshing, !recentAttempt,
              !(hasRemote && fresh) else {
            lock.unlock()
            return
        }
        refreshing = true
        lastAttempt = Date()
        lock.unlock()
        Task.detached(priority: .utility) { [self] in
            defer { finishRefresh() }
            guard let url = URL(string:
                "https://h5.sinaimg.cn/m/emoticon/all.json"),
                  let (data, response) = try? await URLSession
                    .shared.data(from: url),
                  (response as? HTTPURLResponse)
                    .map({ (200..<300).contains($0.statusCode) })
                    ?? false
            else { return }
            let parsed = Self.parse(data)
            guard parsed.count > 50 else { return }
            storeRemote(parsed)
            if let file = Self.cacheFile {
                try? FileManager.default.createDirectory(
                    at: file.deletingLastPathComponent(),
                    withIntermediateDirectories: true)
                try? data.write(to: file, options: .atomic)
            }
            UserDefaults.standard.set(
                Date(), forKey: Self.fetchedAtKey)
            NotificationCenter.default.post(
                name: Self.didChangeNotification, object: nil)
        }
    }

    private func finishRefresh() {
        lock.lock()
        refreshing = false
        lock.unlock()
    }

    private func storeRemote(_ parsed: [String: URL]) {
        lock.lock()
        weiboRemote = parsed
        lock.unlock()
    }

    /// 段展开：plain 段里的 [名称]（贴吧另有
    /// #(名称)/(#名称)）已知表情才换 emoticon
    /// 段带图片 URL；已有 emoticon 段缺 URL 时
    /// 按名补。未知代码原样保留文字。
    func expand(_ segments: [RichTextSegment],
                platform: UnifiedPlatform?)
        -> [RichTextSegment]
    {
        if platform == .weibo || platform == nil {
            refreshWeiboIfNeeded()
        }
        var result: [RichTextSegment] = []
        for segment in segments {
            switch segment {
            case .emoticon(let text, let url):
                let name = Self.stripCode(text)
                result.append(.emoticon(
                    text: text.hasPrefix("[") ? text : "[\(name)]",
                    url: url ?? self.url(
                        name: name, platform: platform)))
            case .plain(let text):
                result.append(contentsOf:
                    expandPlain(text, platform: platform))
            default:
                result.append(segment)
            }
        }
        return result
    }

    static func stripCode(_ text: String) -> String {
        var value = text.trimmingCharacters(
            in: .whitespacesAndNewlines)
        if value.hasPrefix("#("), value.hasSuffix(")") {
            value.removeFirst(2); value.removeLast()
        } else if value.hasPrefix("(#"), value.hasSuffix(")") {
            value.removeFirst(2); value.removeLast()
        } else if value.hasPrefix("["), value.hasSuffix("]") {
            value.removeFirst(); value.removeLast()
        }
        return value
    }

    private func expandPlain(
        _ text: String, platform: UnifiedPlatform?
    ) -> [RichTextSegment] {
        guard text.contains("[") || text.contains("#(")
                || text.contains("(#")
        else { return [.plain(text)] }
        let pattern =
            #"\[([^\]\n]{1,16})\]|#\(([^)\n]{1,16})\)|\(#([^)\n]{1,16})\)"#
        guard let regex = try? NSRegularExpression(
            pattern: pattern)
        else { return [.plain(text)] }
        let ns = text as NSString
        var result: [RichTextSegment] = []
        var cursor = 0
        for match in regex.matches(
            in: text,
            range: NSRange(location: 0, length: ns.length)) {
            var name: String?
            for index in 1..<match.numberOfRanges {
                let range = match.range(at: index)
                if range.location != NSNotFound {
                    name = ns.substring(with: range)
                    break
                }
            }
            guard let name else { continue }
            guard let url = url(name: name, platform: platform)
            else {
                // batch60（反馈6）：贴吧未知表情不裸露
                // [代码]——短中文名去括号显名称本身；
                // 长/含标点疑似正文括号原样保留。
                if platform == .tieba, name.count <= 6,
                   name.allSatisfy({ $0.isLetter }) {
                    if match.range.location > cursor {
                        result.append(.plain(ns.substring(
                            with: NSRange(
                                location: cursor,
                                length: match.range.location
                                    - cursor))))
                    }
                    result.append(.plain(name))
                    cursor = match.range.location
                        + match.range.length
                }
                continue
            }
            if match.range.location > cursor {
                result.append(.plain(ns.substring(with: NSRange(
                    location: cursor,
                    length: match.range.location - cursor))))
            }
            result.append(.emoticon(text: "[\(name)]", url: url))
            cursor = match.range.location + match.range.length
        }
        guard cursor > 0 else { return [.plain(text)] }
        if cursor < ns.length {
            result.append(.plain(ns.substring(from: cursor)))
        }
        return result
    }

    // 内置常用微博表情兜底（官方 all.json 实测值，
    // 2026-12-26 核对；远程表拉到后以远程为准）。
    private static let weiboBuiltin: [String: String] = [
        "doge": "https://h5.sinaimg.cn/m/emoticon/icon/others/d_doge-be7f768d78.png",
        "泪": "https://h5.sinaimg.cn/m/emoticon/icon/default/d_lei-4cdf6ee412.png",
        "笑cry": "https://h5.sinaimg.cn/m/emoticon/icon/default/d_xiaoku-f2bd11b506.png",
        "二哈": "https://h5.sinaimg.cn/m/emoticon/icon/others/d_erha-139d0e07bd.png",
        "喵喵": "https://h5.sinaimg.cn/m/emoticon/icon/others/d_miao-c1b3d563bd.png",
        "微笑": "https://h5.sinaimg.cn/m/emoticon/icon/default/d_hehe-0be7e6251f.png",
        "嘻嘻": "https://h5.sinaimg.cn/m/emoticon/icon/default/d_xixi-643ef6e48d.png",
        "哈哈": "https://h5.sinaimg.cn/m/emoticon/icon/default/d_haha-0ec05e6dad.png",
        "可爱": "https://h5.sinaimg.cn/m/emoticon/icon/default/d_keai-9aae643ce8.png",
        "可怜": "https://h5.sinaimg.cn/m/emoticon/icon/default/d_kelian-a9df4278bf.png",
        "挖鼻": "https://h5.sinaimg.cn/m/emoticon/icon/default/d_wabishi-816c4e8890.png",
        "吃惊": "https://h5.sinaimg.cn/m/emoticon/icon/default/d_chijing-59b444adb6.png",
        "害羞": "https://h5.sinaimg.cn/m/emoticon/icon/default/d_haixiu-094a0fcce9.png",
        "闭嘴": "https://h5.sinaimg.cn/m/emoticon/icon/default/d_bizui-3381378bab.png",
        "鄙视": "https://h5.sinaimg.cn/m/emoticon/icon/default/d_bishi-f968a20e34.png",
        "爱你": "https://h5.sinaimg.cn/m/emoticon/icon/default/d_aini-09d5f3f870.png",
        "偷笑": "https://h5.sinaimg.cn/m/emoticon/icon/default/d_touxiao-0d995330b6.png",
        "亲亲": "https://h5.sinaimg.cn/m/emoticon/icon/default/d_qinqin-cc50dcd938.png",
        "生病": "https://h5.sinaimg.cn/m/emoticon/icon/default/d_shengbing-b740fa9852.png",
        "太开心": "https://h5.sinaimg.cn/m/emoticon/icon/default/d_taikaixin-b7d86de3fd.png",
        "白眼": "https://h5.sinaimg.cn/m/emoticon/icon/default/d_landelini-609e5583df.png",
        "右哼哼": "https://h5.sinaimg.cn/m/emoticon/icon/default/d_youhengheng-e4598dc598.png",
        "左哼哼": "https://h5.sinaimg.cn/m/emoticon/icon/default/d_zuohengheng-61d834426d.png",
        "嘘": "https://h5.sinaimg.cn/m/emoticon/icon/default/d_xu-517e92dc54.png",
        "衰": "https://h5.sinaimg.cn/m/emoticon/icon/default/d_shuai-285d2d97c7.png",
        "委屈": "https://h5.sinaimg.cn/m/emoticon/icon/default/d_weiqu-758386fa64.png",
        "吐": "https://h5.sinaimg.cn/m/emoticon/icon/default/d_tu-cfbe704573.png",
        "抱抱": "https://h5.sinaimg.cn/m/emoticon/icon/default/d_baobao-820d2c9a0f.png",
        "怒": "https://h5.sinaimg.cn/m/emoticon/icon/default/d_nu-0ddf642bed.png",
        "疑问": "https://h5.sinaimg.cn/m/emoticon/icon/default/d_yiwen-40c066d5c3.png",
        "馋嘴": "https://h5.sinaimg.cn/m/emoticon/icon/default/d_chanzui-fc1acc341b.png",
        "拜拜": "https://h5.sinaimg.cn/m/emoticon/icon/default/d_baibai-8bfa9c2a4f.png",
        "思考": "https://h5.sinaimg.cn/m/emoticon/icon/default/d_sikao-ff9602dd08.png",
        "汗": "https://h5.sinaimg.cn/m/emoticon/icon/default/d_han-d8ebda66d3.png",
        "困": "https://h5.sinaimg.cn/m/emoticon/icon/default/d_kun-0f87c3e1f8.png",
        "睡": "https://h5.sinaimg.cn/m/emoticon/icon/default/d_shuijiao-4cb62c7d81.png",
        "钱": "https://h5.sinaimg.cn/m/emoticon/icon/default/d_qian-0246744d75.png",
        "失望": "https://h5.sinaimg.cn/m/emoticon/icon/default/d_shiwang-b4bf17068f.png",
        "酷": "https://h5.sinaimg.cn/m/emoticon/icon/default/d_ku-774d16f5ce.png",
        "色": "https://h5.sinaimg.cn/m/emoticon/icon/default/d_huaxin-64de263dd7.png",
        "哼": "https://h5.sinaimg.cn/m/emoticon/icon/default/d_heng-3032fd08c2.png",
        "鼓掌": "https://h5.sinaimg.cn/m/emoticon/icon/default/d_guzhang-cca8b296d9.png",
        "晕": "https://h5.sinaimg.cn/m/emoticon/icon/default/d_yun-3ca5d0a5b7.png",
        "悲伤": "https://h5.sinaimg.cn/m/emoticon/icon/default/d_beishang-c95268c034.png",
        "抓狂": "https://h5.sinaimg.cn/m/emoticon/icon/default/d_zhuakuang-c007ffb7fe.png",
        "黑线": "https://h5.sinaimg.cn/m/emoticon/icon/default/d_heixian-1bcf71bba6.png",
        "阴险": "https://h5.sinaimg.cn/m/emoticon/icon/default/d_yinxian-e47eb7711d.png",
        "怒骂": "https://h5.sinaimg.cn/m/emoticon/icon/default/d_numa-462905d4fc.png",
        "心": "https://h5.sinaimg.cn/m/emoticon/icon/others/l_xin-43af9086c0.png",
        "伤心": "https://h5.sinaimg.cn/m/emoticon/icon/others/l_shangxin-49b2fe44a6.png",
        "猪头": "https://h5.sinaimg.cn/m/emoticon/icon/others/d_zhutou-b7161c9f18.png",
        "熊猫": "https://h5.sinaimg.cn/m/emoticon/icon/others/d_xiongmao-74969ad038.png",
        "兔子": "https://h5.sinaimg.cn/m/emoticon/icon/others/d_tuzi-d2b0222faa.png",
        "ok": "https://h5.sinaimg.cn/m/emoticon/icon/others/h_ok-2fdfaf8847.png",
        "耶": "https://h5.sinaimg.cn/m/emoticon/icon/others/h_ye-8d6db3a711.png",
        "good": "https://h5.sinaimg.cn/m/emoticon/icon/others/h_good-0c51afc69c.png",
        "赞": "https://h5.sinaimg.cn/m/emoticon/icon/others/h_zan-44ddc70637.png",
        "来": "https://h5.sinaimg.cn/m/emoticon/icon/others/h_lai-da75e9a8cc.png",
        "弱": "https://h5.sinaimg.cn/m/emoticon/icon/others/h_ruo-d444cceb19.png",
        "草泥马": "https://h5.sinaimg.cn/m/emoticon/icon/others/d_shenshou-d36fe1d1fd.png",
        "神马": "https://h5.sinaimg.cn/m/emoticon/icon/others/f_shenma-07750b352f.png",
        "囧": "https://h5.sinaimg.cn/m/emoticon/icon/others/f_jiong-fb5f980105.png",
        "浮云": "https://h5.sinaimg.cn/m/emoticon/icon/others/w_fuyun-61b5f0422a.png",
        "给力": "https://h5.sinaimg.cn/m/emoticon/icon/others/f_geili-78be8d9152.png",
        "围观": "https://h5.sinaimg.cn/m/emoticon/icon/others/o_weiguan-96e2adbbaa.png",
        "威武": "https://h5.sinaimg.cn/m/emoticon/icon/others/f_v5-bbd6f199c2.png",
        "奥特曼": "https://h5.sinaimg.cn/m/emoticon/icon/others/d_aoteman-7ddbc90d1c.png",
        "礼物": "https://h5.sinaimg.cn/m/emoticon/icon/others/o_liwu-f786db59ca.png",
        "钟": "https://h5.sinaimg.cn/m/emoticon/icon/others/o_zhong-cc65c7cfc8.png",
        "话筒": "https://h5.sinaimg.cn/m/emoticon/icon/others/o_huatong-0a3e80b147.png",
        "蜡烛": "https://h5.sinaimg.cn/m/emoticon/icon/others/o_lazhu-afb8e4fbdc.png",
        "蛋糕": "https://h5.sinaimg.cn/m/emoticon/icon/others/o_dangao-654ec96abd.png",
        "吃瓜": "https://h5.sinaimg.cn/m/emoticon/icon/default/d_chigua-7a95e6efc4.png",
        "允悲": "https://h5.sinaimg.cn/m/emoticon/icon/default/d_yunbei-a14a649db8.png",
        "awsl": "https://h5.sinaimg.cn/m/emoticon/icon/default/fb_a3awsl-ed1a33c1b3.png",
        "打call": "https://h5.sinaimg.cn/m/emoticon/icon/default/fb_a1dacall-1e0c4593fc.png",
        "跪了": "https://h5.sinaimg.cn/m/emoticon/icon/default/d_guile-a8a737d3a0.png",
        "笑而不语": "https://h5.sinaimg.cn/m/emoticon/icon/default/d_heiheihei-5170f2f55c.png",
        "酸": "https://h5.sinaimg.cn/m/emoticon/icon/others/h_suan-3b771f8aef.png",
        "裂开": "https://h5.sinaimg.cn/m/emoticon/icon/default/fc_liekai-9df295d44f.png",
        "小丑": "https://h5.sinaimg.cn/m/emoticon/icon/default/gs_niufa-70ff4ee111.png",
        "打脸": "https://h5.sinaimg.cn/m/emoticon/icon/default/d_dalian-306eefb12a.png",
        "摊手": "https://h5.sinaimg.cn/m/emoticon/icon/default/d_tanshou-fa05d4eacf.png",
    ]

    // 贴吧名称->图片名（与 TiebaEmoticon 同源）。
    private static let tiebaImageNames: [String: String] = [
        "呵呵": "image_emoticon1", "哈哈": "image_emoticon2",
        "吐舌": "image_emoticon3", "啊": "image_emoticon4",
        "酷": "image_emoticon5", "怒": "image_emoticon6",
        "开心": "image_emoticon7", "汗": "image_emoticon8",
        "泪": "image_emoticon9", "黑线": "image_emoticon10",
        "鄙视": "image_emoticon11", "不高兴": "image_emoticon12",
        "真棒": "image_emoticon13", "钱": "image_emoticon14",
        "疑问": "image_emoticon15", "阴险": "image_emoticon16",
        "吐": "image_emoticon17", "咦": "image_emoticon18",
        "委屈": "image_emoticon19", "花心": "image_emoticon20",
        "呼~": "image_emoticon21", "笑眼": "image_emoticon22",
        "冷": "image_emoticon23", "太开心": "image_emoticon24",
        "滑稽": "image_emoticon25", "勉强": "image_emoticon26",
        "狂汗": "image_emoticon27", "乖": "image_emoticon28",
        "睡觉": "image_emoticon29", "惊哭": "image_emoticon30",
        "生气": "image_emoticon31", "惊讶": "image_emoticon32",
        "喷": "image_emoticon33", "爱心": "image_emoticon34",
        "心碎": "image_emoticon35", "玫瑰": "image_emoticon36",
        "礼物": "image_emoticon37", "彩虹": "image_emoticon38",
        "星星月亮": "image_emoticon39", "太阳": "image_emoticon40",
        "钱币": "image_emoticon41", "灯泡": "image_emoticon42",
        "茶杯": "image_emoticon43", "蛋糕": "image_emoticon44",
        "音乐": "image_emoticon45", "haha": "image_emoticon46",
        "胜利": "image_emoticon47", "大拇指": "image_emoticon48",
        "弱": "image_emoticon49", "OK": "image_emoticon50",
        "沙发": "image_emoticon77", "手纸": "image_emoticon78",
        "香蕉": "image_emoticon79", "便便": "image_emoticon80",
        "药丸": "image_emoticon81", "红领巾": "image_emoticon82",
        "蜡烛": "image_emoticon83", "三道杠": "image_emoticon84",
        "噗": "image_emoticon89",
        "呵": "image_emoticon1", "笑": "image_emoticon2",
        "大笑": "image_emoticon2", "高兴": "image_emoticon7",
        "笑脸": "image_emoticon7", "黑头": "image_emoticon10",
        "黑脸": "image_emoticon10",
        "小滑稽": "image_emoticon25", "小呵呵": "image_emoticon1",
        "小哈哈": "image_emoticon2", "小开心": "image_emoticon7",
        // batch60（反馈6）：补全 61-137 新一批
        // （公开贴吧表情列表实测名称↔编号，
        // [小乖]=66 此前缺失裸露代码）。
        "升起": "image_emoticon61",
        "小乖": "image_emoticon66",
        "捂嘴笑": "image_emoticon67",
        "你懂的": "image_emoticon68",
        "what": "image_emoticon69",
        "酸爽": "image_emoticon70",
        "呀咩爹": "image_emoticon71",
        "笑尿": "image_emoticon72",
        "挖鼻": "image_emoticon73",
        "犀利": "image_emoticon74",
        "小红脸": "image_emoticon75",
        "懒得理": "image_emoticon76",
        "暗中观察": "image_emoticon85",
        "吃瓜": "image_emoticon86",
        "喝酒": "image_emoticon87",
        "嘿嘿嘿": "image_emoticon88",
        "困成狗": "image_emoticon90",
        "微微一笑": "image_emoticon91",
        "托腮": "image_emoticon92",
        "摊手": "image_emoticon93",
        "柯基暗中观察": "image_emoticon94",
        "欢呼": "image_emoticon95",
        "炸药": "image_emoticon96",
        "突然兴奋": "image_emoticon97",
        "紧张": "image_emoticon98",
        "黑头瞪眼": "image_emoticon99",
        "黑头高兴": "image_emoticon100",
        "奥特曼": "image_emoticon125",
        "不听": "image_emoticon126",
        "干饭": "image_emoticon127",
        "望远镜": "image_emoticon128",
        "菜狗": "image_emoticon129",
        "老虎": "image_emoticon130",
        "嗷呜": "image_emoticon131",
        "烟花": "image_emoticon132",
        "香槟": "image_emoticon133",
        "文字啊": "image_emoticon134",
        "文字对": "image_emoticon135",
        "鼠1": "image_emoticon136",
        "鼠2": "image_emoticon137",
    ]
}
