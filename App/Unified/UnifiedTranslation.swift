import SwiftUI
import Translation
import NaturalLanguage

// batch43（反馈7）：翻译都失败修。根因目标语言
// 写死 zh-Hans、非 LanguageAvailability.
// supportedLanguages 的值（官方口径 zh_CN/en_US
// 形式，不支持的配对每次都报错）；改从系统支持
// 列表解析目标/源语言（源用 NLLanguageRecognizer
// 识别后匹配支持列表），长文分块逐段译、单段
// 失败保留原文不整篇失败，失败按钮显具体原因。
// batch42（反馈2/7）：自动翻译 + 翻译按钮。
// 系统 Translation 框架（原生，无第三方）：检测到
// 非中文正文时，卡片/详情出「翻译」按钮，点按译成
// 简体中文、再点「显示原文」切回；设置「自动翻译」
// 开时外文正文自动译。译文为纯文本（链接/@ 不再
// 可点，原文切回即恢复）。

enum UnifiedTranslationSettings {
    static let autoTranslateKey = "translation.autoTranslate"
    /// batch46（反馈4）：调用系统翻译开关，默认开
    /// （保持此前行为）；关时只走 DeepL，不调用
    /// 系统 Translation 框架。
    static let useSystemTranslationKey =
        "translation.useSystem"
    /// batch46（反馈5）：DeepL API Key，只存本机
    /// UserDefaults，不入代码/日志。
    static let deepLKeyKey = "translation.deepLKey"
    static var autoTranslate: Bool {
        UserDefaults.standard.bool(forKey: autoTranslateKey)
    }
    static var useSystemTranslation: Bool {
        if UserDefaults.standard.object(
            forKey: useSystemTranslationKey) == nil {
            return true
        }
        return UserDefaults.standard.bool(
            forKey: useSystemTranslationKey)
    }
    static var deepLKey: String {
        (UserDefaults.standard.string(forKey: deepLKeyKey) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// batch46（反馈6）：@ 串保护。@ 后面接的字母串
/// 直到出现空格都不翻译：送译前按 @\S+ 切段，
/// @ 段原样保留、只译其余段，译完按原序拼回，
/// 不用占位符（占位符可能被翻译引擎改坏）。
/// 语言检测同样排除 @ 串，英文用户名不误判外文。
enum UnifiedMentionSplitter {
    struct Segment {
        let text: String
        let isMention: Bool
    }

    static func segments(_ text: String) -> [Segment] {
        // batch50（反馈1）：已知表情代码 [doge]
        // 同 @ 串保护不送译，译完原样拼回；
        // 普通方括号不是已知表情照常送译。
        guard let regex = try? NSRegularExpression(
            pattern: #"@\S+|\[([^\]\n]{1,16})\]"#) else {
            return [Segment(text: text, isMention: false)]
        }
        let ns = text as NSString
        var result: [Segment] = []
        var cursor = 0
        for match in regex.matches(
            in: text,
            range: NSRange(location: 0, length: ns.length)) {
            if match.numberOfRanges > 1,
               match.range(at: 1).location != NSNotFound,
               !UnifiedEmoticonStore.shared.isKnown(
                   name: ns.substring(
                       with: match.range(at: 1))) {
                continue
            }
            if match.range.location > cursor {
                result.append(Segment(
                    text: ns.substring(with: NSRange(
                        location: cursor,
                        length: match.range.location - cursor)),
                    isMention: false))
            }
            result.append(Segment(
                text: ns.substring(with: match.range),
                isMention: true))
            cursor = match.range.location + match.range.length
        }
        if cursor < ns.length {
            result.append(Segment(
                text: ns.substring(from: cursor),
                isMention: false))
        }
        return result.isEmpty
            ? [Segment(text: text, isMention: false)] : result
    }

    /// 检测用清洗：去掉链接、@ 串与已知表情
    /// 代码（batch50，[doge] 不误判外文）。
    static func cleanedForDetection(_ text: String) -> String {
        var cleaned = text
        if let regex = try? NSRegularExpression(
            pattern: #"https?://\S+|@\S+"#) {
            cleaned = regex.stringByReplacingMatches(
                in: cleaned,
                range: NSRange(cleaned.startIndex...,
                               in: cleaned),
                withTemplate: " ")
        }
        if let regex = try? NSRegularExpression(
            pattern: #"\[([^\]\n]{1,16})\]"#) {
            let ns = cleaned as NSString
            var result = ""
            var cursor = 0
            for match in regex.matches(
                in: cleaned,
                range: NSRange(location: 0, length: ns.length))
            where UnifiedEmoticonStore.shared.isKnown(
                name: ns.substring(with: match.range(at: 1))) {
                result += ns.substring(with: NSRange(
                    location: cursor,
                    length: match.range.location - cursor))
                result += " "
                cursor = match.range.location
                    + match.range.length
            }
            result += ns.substring(from: cursor)
            cleaned = result
        }
        return cleaned
    }
}

enum UnifiedTranslationDetector {
    /// 是否值得翻译。batch46（反馈1/2）：旧规则
    /// foreign>=8 && foreign>cjk 把短日文与汉字多
    /// 的日文全挡掉（「ありがとう」假名 6 个、
    /// 「今日は良い天気ですね」假名 5 个，都不出
    /// 按钮），评论区等于没翻译。现规则：去掉链接
    /// 与 @ 串后，检测到平假名/片假名即判定日语
    /// 需翻译，不与汉字比数量；评论单独降门槛
    /// （外文字母 >=3 且不少于汉字，短外文评论
    /// 也出按钮）；正文其余语言保持 >=8 且多于
    /// 汉字，纯中文/中文为主不译。
    /// batch47（反馈4）：补世界常用文字范围——此前
    /// 只认拉丁/假名/谚文/西里尔，印地语（天城文）
    /// 等整帖无翻译按钮。现希腊/希伯来/阿拉伯/
    /// 天城文及南亚各文字/泰文/老挝/藏文/缅甸/
    /// 格鲁吉亚/亚美尼亚/高棉/蒙古等常用脚本都计
    /// 外文字母，阈值同上防中文帖误判；DeepL/系统
    /// 不支持的语种翻译失败时按钮如实提示。
    static func needsTranslation(
        _ text: String, isComment: Bool = false
    ) -> Bool {
        let cleaned = UnifiedMentionSplitter
            .cleanedForDetection(text)
        var cjk = 0
        var foreign = 0
        var kana = 0
        for scalar in cleaned.unicodeScalars {
            switch scalar.value {
            case 0x4E00...0x9FFF, 0x3400...0x4DBF:
                cjk += 1
            case 0x3040...0x30FF, 0x31F0...0x31FF,
                 0xFF66...0xFF9D:
                kana += 1
                foreign += 1
            case 0xAC00...0xD7AF, 0x1100...0x11FF,
                 0x0041...0x005A, 0x0061...0x007A,
                 0x00C0...0x024F, 0x1E00...0x1EFF,
                 0x0370...0x03FF, 0x0400...0x052F,
                 0x0530...0x058F, 0x0590...0x05FF,
                 0x0600...0x06FF, 0x0700...0x074F,
                 0x0750...0x077F, 0x0780...0x07BF,
                 0x08A0...0x08FF, 0x0900...0x097F,
                 0x0980...0x09FF, 0x0A00...0x0A7F,
                 0x0A80...0x0AFF, 0x0B00...0x0B7F,
                 0x0B80...0x0BFF, 0x0C00...0x0C7F,
                 0x0C80...0x0CFF, 0x0D00...0x0D7F,
                 0x0D80...0x0DFF, 0x0E00...0x0E7F,
                 0x0E80...0x0EFF, 0x0F00...0x0FFF,
                 0x1000...0x109F, 0x10A0...0x10FF,
                 0x1200...0x137F, 0x13A0...0x13FF,
                 0x1780...0x17FF, 0x1800...0x18AF,
                 0x1A20...0x1AAF, 0x2C60...0x2C7F,
                 0xA720...0xA7FF, 0xFB50...0xFDFF,
                 0xFE70...0xFEFF:
                foreign += 1
            default:
                break
            }
        }
        if kana > 0 { return true }
        if isComment {
            return foreign >= 3 && foreign >= cjk
        }
        return foreign >= 8 && foreign > cjk
    }
}

/// 翻译状态机（卡片与详情共用）：配置驱动系统
/// translationTask，译文缓存本视图生命周期内，
/// 原文/译文来回切不重译。
@MainActor
@Observable
final class UnifiedTranslationModel {
    private(set) var translatedText: String?
    /// batch48（反馈1）：译文对应的源文本。源变化
    /// （详情摘要→全文到达）时旧译文失效重译，
    /// 不再拿摘要译文冒充全文译文。
    private(set) var translatedSourceText: String?
    private var pendingSourceText: String?
    private(set) var isTranslating = false
    private(set) var failed = false
    private(set) var failureMessage: String?
    var showingTranslated = false
    var configuration: TranslationSession.Configuration?

    func toggle(sourceText: String,
                isComment: Bool = false) {
        if translatedText != nil,
           translatedSourceText == sourceText {
            showingTranslated.toggle()
            return
        }
        start(sourceText: sourceText, isComment: isComment)
    }

    func start(sourceText: String,
               isComment: Bool = false) {
        guard UnifiedTranslationDetector.needsTranslation(
                sourceText, isComment: isComment)
        else { return }
        if isTranslating, pendingSourceText == sourceText {
            return
        }
        // 源已变化：清旧译文（正文先显原文全文），
        // 旧任务回结果时按源校验丢弃不覆盖。
        if translatedSourceText != sourceText {
            translatedText = nil
            translatedSourceText = nil
        }
        pendingSourceText = sourceText
        isTranslating = true
        failed = false
        failureMessage = nil
        showingTranslated = true
        Task { @MainActor in
            // batch46（反馈4/5）：填了 DeepL Key 优先
            // DeepL；失败时按「调用系统翻译」开关决定
            // 是否回落系统，关时如实提示不静默失败。
            // 没填 Key 且系统翻译关，同样如实提示。
            if !UnifiedTranslationSettings.deepLKey.isEmpty {
                let result = await UnifiedDeepLTranslator
                    .translate(sourceText)
                switch result {
                case .success(let text):
                    finish(translated: text, sourceText: sourceText); return
                case .failure(let message):
                    if !UnifiedTranslationSettings
                        .useSystemTranslation {
                        finish(
                            translated: nil,
                            sourceText: sourceText,
                            failureMessage:
                                "DeepL 翻译失败（\(message)），系统翻译已关闭")
                        return
                    }
                }
            } else if !UnifiedTranslationSettings
                .useSystemTranslation {
                finish(
                    translated: nil,
                    sourceText: sourceText,
                    failureMessage:
                        "未填 DeepL Key，且系统翻译已关闭")
                return
            }
            let resolved = await Self.resolveConfiguration(
                sourceText: sourceText)
            if configuration == resolved {
                configuration?.invalidate()
            } else {
                configuration = resolved
            }
        }
    }

    /// 从系统支持语言列表解析配对：目标简体中文
    /// （zh_CN 形式），源语言识别后匹配支持列表；
    /// 配对不支持时源置 nil 交系统识别兜底。
    private nonisolated static func resolveConfiguration(
        sourceText: String
    ) async -> TranslationSession.Configuration {
        let availability = LanguageAvailability()
        let supported = await availability.supportedLanguages
        let target = supported.first {
            $0.languageCode?.identifier == "zh"
                && ($0.script?.identifier == "Hans"
                    || $0.region?.identifier == "CN")
        } ?? supported.first {
            $0.languageCode?.identifier == "zh"
        } ?? Locale.Language(identifier: "zh_CN")
        var source: Locale.Language?
        // batch44：识别前去掉链接/@/话题标签——X 帖
        // 这类噪声多，整段识别易误判源语言致配对
        // 不支持全失败。
        var cleaned = sourceText
        if let regex = try? NSRegularExpression(
            pattern: #"https?://\S+|@\S+|#\S+"#) {
            cleaned = regex.stringByReplacingMatches(
                in: cleaned,
                range: NSRange(cleaned.startIndex...,
                               in: cleaned),
                withTemplate: " ")
        }
        if let dominant = NLLanguageRecognizer
            .dominantLanguage(for: cleaned),
           dominant != .simplifiedChinese,
           dominant != .traditionalChinese {
            let code = dominant.rawValue
                .split(separator: "-").first.map(String.init)
                ?? dominant.rawValue
            let candidates = supported.filter {
                $0.languageCode?.identifier == code
            }
            source = candidates.first {
                $0.region?.identifier == "US"
            } ?? candidates.first
        }
        if let source {
            let status = await availability.status(
                from: source, to: target)
            if status == .unsupported {
                return TranslationSession.Configuration(
                    source: nil, target: target)
            }
        }
        return TranslationSession.Configuration(
            source: source, target: target)
    }

    func autoStartIfNeeded(sourceText: String,
                           isComment: Bool = false) {
        guard UnifiedTranslationSettings.autoTranslate,
              translatedSourceText != sourceText else { return }
        start(sourceText: sourceText, isComment: isComment)
    }

    func finish(translated: String?,
                sourceText: String? = nil,
                failureMessage: String? = nil) {
        // 过期任务（源已换成全文）结果丢弃，不覆盖。
        if let sourceText, let pendingSourceText,
           pendingSourceText != sourceText {
            return
        }
        if let translated {
            // batch49（反馈1）：译文截断校验——源长
            // 而译文异常短（不足源 12%）如实失败可
            // 重试，不显半截冒充全文。中文译文正常
            // 约源文 3-5 成，12% 只拦真截断。
            let source = sourceText ?? pendingSourceText ?? ""
            let sourceCount = source.filter {
                !$0.isWhitespace
            }.count
            let translatedCount = translated.filter {
                !$0.isWhitespace
            }.count
            if sourceCount > 500,
               translatedCount * 100 < sourceCount * 12 {
                failed = true
                self.failureMessage =
                    "译文不完整，已拦截半截译文"
                showingTranslated = false
                pendingSourceText = nil
                isTranslating = false
                return
            }
            translatedText = translated
            translatedSourceText = sourceText ?? pendingSourceText
            failed = false
            self.failureMessage = nil
        } else {
            failed = true
            self.failureMessage = failureMessage
            showingTranslated = false
        }
        pendingSourceText = nil
        isTranslating = false
    }

    nonisolated static func message(for error: Error) -> String {
        switch error {
        case TranslationError.unsupportedSourceLanguage:
            return "不支持该源语言"
        case TranslationError.unsupportedTargetLanguage:
            return "不支持目标语言"
        case TranslationError.unsupportedLanguagePairing:
            return "该语言配对不支持"
        case TranslationError.unableToIdentifyLanguage:
            return "无法识别语言"
        case TranslationError.nothingToTranslate:
            return "无可翻译文本"
        case TranslationError.notInstalled:
            return "语言包未下载"
        default:
            return error.localizedDescription
        }
    }

    var buttonLabel: String {
        if isTranslating { return "翻译中…" }
        if showingTranslated, translatedText != nil {
            return "显示原文"
        }
        if failed {
            return failureMessage.map {
                "翻译失败（\($0)），点按重试"
            } ?? "翻译失败，点按重试"
        }
        return "翻译"
    }
}

/// batch44（反馈7）：翻译全局串行门。自动翻译开时
/// 信息流多张外文卡同时起 TranslationSession 并
/// prepareTranslation（语言包下载确认只有一个系统
/// 界面），互相冲突整批失败——语言包已下载仍全失败
/// 的实际代码原因之一。所有翻译排队逐个跑。
actor UnifiedTranslationGate {
    static let shared = UnifiedTranslationGate()
    private var busy = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func acquire() async {
        if !busy {
            busy = true
            return
        }
        await withCheckedContinuation { waiters.append($0) }
    }

    func release() {
        if waiters.isEmpty {
            busy = false
        } else {
            waiters.removeFirst().resume()
        }
    }
}

extension View {
    /// 把翻译任务挂到宿主视图（卡片/详情）。
    func unifiedTranslationTask(
        model: UnifiedTranslationModel,
        sourceText: String
    ) -> some View {
        // session 非 Sendable，只在任务闭包内用，
        // 结果回主线程写模型（Swift 6 严格并发）。
        translationTask(model.configuration) { @Sendable session in
            // batch46（反馈4）：系统翻译开关关时不调用
            // 系统 Translation（配置残留也不跑）。
            guard UnifiedTranslationSettings
                .useSystemTranslation else { return }
            // batch44：串行排队，防多卡同时 prepare
            // 冲突整批失败。
            await UnifiedTranslationGate.shared.acquire()
            defer {
                Task { await UnifiedTranslationGate.shared.release() }
            }
            // 语言包未下载时 prepare 弹系统下载确认；
            // 失败不直接判死，继续试译拿真错误。
            do {
                try await session.prepareTranslation()
            } catch {
                UnifiedDiagLog.log(
                    "translation",
                    "prepare failed: \(error)")
            }
            // batch46（反馈6）：@ 串原样保留不送译，
            // 只译其余段，译完按原序拼回。
            var translated: [String] = []
            var firstError: Error?
            var anySuccess = false
            for segment in UnifiedMentionSplitter
                .segments(sourceText) {
                if segment.isMention
                    || !segment.text.contains(
                        where: { $0.isLetter }) {
                    translated.append(segment.text)
                    continue
                }
                var segmentParts: [String] = []
                for chunk in UnifiedTranslationChunker
                    .chunks(segment.text) {
                    if !chunk.contains(where: { $0.isLetter }) {
                        segmentParts.append(chunk)
                        continue
                    }
                    do {
                        let response = try await session
                            .translate(chunk)
                        segmentParts.append(response.targetText)
                        anySuccess = true
                    } catch {
                        if firstError == nil {
                            firstError = error
                        }
                        segmentParts.append(chunk)
                    }
                }
                translated.append(
                    segmentParts.joined(separator: "\n"))
            }
            if anySuccess {
                await model.finish(
                    translated: translated.joined(),
                    sourceText: sourceText)
            } else {
                // batch44：失败记诊断日志（错误原文+
                // 源/目标语言），真机仍失败可发日志定位，
                // 不再只显「翻译失败」无从查。
                if let firstError {
                    UnifiedDiagLog.log(
                        "translation",
                        "failed: \(firstError) source="
                        + "\(String(describing: session.sourceLanguage)) "
                        + "target="
                        + "\(String(describing: session.targetLanguage))")
                }
                await model.finish(
                    translated: nil,
                    sourceText: sourceText,
                    failureMessage: firstError.map {
                        UnifiedTranslationModel.message(for: $0)
                    })
            }
        }
    }
}

/// 长文分块：按段落切，超长段按句读再切，
/// 每块 ≤600 字，避免整篇一次翻译失败。
enum UnifiedTranslationChunker {
    static func chunks(_ text: String,
                       limit: Int = 600) -> [String] {
        var result: [String] = []
        for paragraph in text.split(
            separator: "\n", omittingEmptySubsequences: false) {
            var rest = String(paragraph)
            if rest.isEmpty {
                result.append("")
                continue
            }
            while rest.count > limit {
                let limitIndex = rest.index(
                    rest.startIndex, offsetBy: limit)
                let head = rest[..<limitIndex]
                let cut = head.lastIndex(where: {
                    "。！？.!?；;".contains($0)
                }) ?? head.index(before: limitIndex)
                result.append(String(rest[...cut]))
                rest = String(rest[rest.index(after: cut)...])
            }
            if !rest.isEmpty { result.append(rest) }
        }
        return result.isEmpty ? [text] : result
    }
}

/// 卡片标题+正文翻译区：原文走富文本（链接/@可点），
/// 译文纯文本；外文才出翻译按钮。
struct UnifiedTranslatableCardText: View {
    var title: String?
    let richText: RichText
    var bodyLineLimit: Int? = 6
    var mentionPlatform: UnifiedPlatform? = nil
    var onMention: ((UnifiedMentionRoute) -> Void)? = nil

    init(title: String?, body: RichText,
         bodyLineLimit: Int? = 6,
         mentionPlatform: UnifiedPlatform? = nil,
         onMention: ((UnifiedMentionRoute) -> Void)? = nil) {
        self.title = title
        self.richText = body
        self.bodyLineLimit = bodyLineLimit
        self.mentionPlatform = mentionPlatform
        self.onMention = onMention
    }
    @State private var translation = UnifiedTranslationModel()
    @AppStorage(UnifiedTranslationSettings.autoTranslateKey)
    private var autoTranslate = false

    private var sourceText: String {
        [title, richText.plainText]
            .compactMap { $0 }
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if translation.showingTranslated,
               let translated = translation.translatedText {
                Text(translated)
                    .font(.body)
                    .lineLimit(bodyLineLimit)
                    .frame(maxWidth: .infinity,
                           alignment: .leading)
            } else {
                if let title, !title.isEmpty {
                    Text(title).font(.headline)
                }
                if !richText.isEmpty {
                    RichTextView(richText: richText,
                                 lineLimit: bodyLineLimit,
                                 mentionPlatform: mentionPlatform,
                                 onMention: onMention)
                        .font(.body)
                }
            }
            if UnifiedTranslationDetector
                .needsTranslation(sourceText) {
                Button {
                    translation.toggle(sourceText: sourceText)
                } label: {
                    Label(translation.buttonLabel,
                          systemImage: "character.bubble")
                        .font(.caption)
                }
                .buttonStyle(.plain)
                .foregroundStyle(Color.unifiedAccent)
                .disabled(translation.isTranslating)
            }
        }
        .unifiedTranslationTask(model: translation,
                                sourceText: sourceText)
        .task(id: "\(autoTranslate)|\(sourceText)") {
            translation.autoStartIfNeeded(
                sourceText: sourceText)
        }
    }
}

// batch46（反馈5）：DeepL 翻译客户端。免费 Key
// 以 :fx 结尾走 api-free.deepl.com，非 :fx 走
// api.deepl.com；Authorization: DeepL-Auth-Key；
// POST JSON {text:[...],target_lang:"ZH-HANS"}，
// 响应 translations[].text。@ 串切段不送译
// （反馈6），其余段批量送（单请求至多 50 段）。
// Key 只读本机设置，不写日志。
enum UnifiedDeepLTranslator {
    enum Result {
        case success(String)
        case failure(String)
    }

    static func translate(_ text: String) async -> Result {
        let key = UnifiedTranslationSettings.deepLKey
        guard !key.isEmpty else {
            return .failure("未填 DeepL Key")
        }
        let segments = UnifiedMentionSplitter.segments(text)
        // batch49（反馈1）：长文按段/句分块（每块
        // ≤1000 字）逐块送译拼回保段落，此前整段
        // 一次送、长文易截断。@ 段原样保留不送。
        struct Piece {
            let segmentIndex: Int
            let text: String
        }
        var pieces: [Piece] = []
        for (index, segment) in segments.enumerated()
        where !segment.isMention
            && segment.text.contains(where: { $0.isLetter }) {
            for chunk in UnifiedTranslationChunker
                .chunks(segment.text, limit: 1000)
            where chunk.contains(where: { $0.isLetter }) {
                pieces.append(Piece(
                    segmentIndex: index, text: chunk))
            }
        }
        if pieces.isEmpty { return .success(text) }
        var translatedPieces: [String] = []
        var cursor = 0
        while cursor < pieces.count {
            let batch = Array(
                pieces[cursor..<min(
                    cursor + 50, pieces.count)])
            switch await translateBatch(
                batch.map(\.text), key: key) {
            case .success(let texts):
                guard texts.count == batch.count else {
                    return .failure("DeepL 返回段数不符")
                }
                // 单块译文异常短=截断，整篇失败重试，
                // 不拼半截。
                for (piece, translated) in zip(batch, texts) {
                    let sourceCount = piece.text.filter {
                        !$0.isWhitespace
                    }.count
                    let translatedCount = translated.filter {
                        !$0.isWhitespace
                    }.count
                    if sourceCount > 300,
                       translatedCount * 100
                           < sourceCount * 12 {
                        return .failure(
                            "DeepL 译文不完整，请重试")
                    }
                }
                translatedPieces += texts
            case .failure(let message):
                return .failure(message)
            }
            cursor += batch.count
        }
        var bySegment: [Int: [String]] = [:]
        for (piece, translated) in zip(
            pieces, translatedPieces) {
            bySegment[piece.segmentIndex, default: []]
                .append(translated)
        }
        let joined = segments.enumerated().map {
            index, segment in
            bySegment[index].map {
                $0.joined(separator: "\n")
            } ?? segment.text
        }.joined()
        return .success(joined)
    }

    private enum BatchResult {
        case success([String])
        case failure(String)
    }

    private static func translateBatch(
        _ texts: [String], key: String
    ) async -> BatchResult {
        let host = key.hasSuffix(":fx")
            ? "api-free.deepl.com" : "api.deepl.com"
        guard let url = URL(
            string: "https://\(host)/v2/translate")
        else { return .failure("DeepL 地址无效") }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json",
                     forHTTPHeaderField: "Content-Type")
        req.setValue("DeepL-Auth-Key \(key)",
                     forHTTPHeaderField: "Authorization")
        req.timeoutInterval = 30
        req.httpBody = try? JSONSerialization.data(
            withJSONObject: [
                "text": texts,
                "target_lang": "ZH-HANS",
            ])
        do {
            let (data, resp) = try await URLSession.shared
                .data(for: req)
            let status = (resp as? HTTPURLResponse)?
                .statusCode ?? 0
            let obj = try? JSONSerialization.jsonObject(
                with: data) as? [String: Any]
            guard (200..<300).contains(status) else {
                let message = obj?["message"] as? String
                return .failure(
                    message ?? "DeepL 请求失败（HTTP \(status)）")
            }
            guard let translations = obj?["translations"]
                    as? [[String: Any]] else {
                return .failure("DeepL 返回格式不符")
            }
            let texts = translations.compactMap {
                $0["text"] as? String
            }
            guard texts.count == translations.count else {
                return .failure("DeepL 返回格式不符")
            }
            return .success(texts)
        } catch {
            return .failure(error.localizedDescription)
        }
    }
}

/// 设置/翻译页：自动翻译 + 调用系统翻译开关 +
/// DeepL API Key（batch46 反馈3/4/5，自动翻译
/// 只在此处，设置通用区不再重复）。
struct TranslationSettingsPage: View {
    @AppStorage(UnifiedTranslationSettings.autoTranslateKey)
    private var autoTranslate = false
    @AppStorage(UnifiedTranslationSettings
        .useSystemTranslationKey)
    private var useSystemTranslation = true
    @AppStorage(UnifiedTranslationSettings.deepLKeyKey)
    private var deepLKey = ""
    @State private var testResult: String?
    @State private var testing = false
    var body: some View {
        Form {
            Section {
                Toggle("自动翻译", isOn: $autoTranslate)
                Toggle("调用系统翻译",
                       isOn: $useSystemTranslation)
            } header: {
                Text("翻译")
            } footer: {
                Text("自动翻译开时外文正文与评论自动译成简体中文。调用系统翻译关时只用 DeepL，不调用系统翻译；开时 DeepL 失败自动回落系统翻译。")
            }
            Section {
                SecureField("DeepL API Key", text: $deepLKey)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled(true)
                Button(testing ? "测试中…" : "测试 DeepL") {
                    testing = true
                    Task {
                        let result = await UnifiedDeepLTranslator
                            .translate("こんにちは、世界")
                        switch result {
                        case .success(let text):
                            testResult = "成功：\(text)"
                        case .failure(let message):
                            testResult = "失败：\(message)"
                        }
                        testing = false
                    }
                }.disabled(testing
                           || deepLKey.trimmingCharacters(
                               in: .whitespacesAndNewlines)
                               .isEmpty)
                if let testResult {
                    Text(testResult).font(.footnote)
                }
            } header: {
                Text("DeepL")
            } footer: {
                Text("在 DeepL 账号的 API Keys 页面复制 Key 填入，只存本机。免费 Key 以 :fx 结尾，自动走免费接口；填了优先 DeepL 翻译，留空只用系统翻译（需上方开关打开）。")
            }
        }
        .navigationTitle("翻译")
        .navigationBarTitleDisplayMode(.inline)
    }
}
