# batch46 台账（2026-12-26）

本地编译通过，未 commit、未 push。IPA 41,149,266 字节（约39.2MB）`~/workspace/your_files/Swifth-batch46.ipa`。

1. 日语识别（`UnifiedTranslation.swift`）：检测器旧规则 foreign>=8 && foreign>cjk 挡掉短日文/汉字多日文。现去掉链接与 @ 串后，检测到平假名/片假名即判定需翻译；「ありがとう」「今日は良い天気ですね」均触发。正文/卡片/详情/评论共用同一检测器。
2. 评论区翻译按钮（`UnifiedComment.swift` + 检测器）：根因同上检测门槛。评论单独降门槛（外文字母>=3 且不少于汉字，假名直接触发），按钮/自动翻译均传 isComment；楼中楼/评论详情同组件；按钮 plain 无玻璃核实保留。
3. 自动翻译开关挪翻译模块（`HomePage.swift`）：设置通用区去掉自动翻译 Toggle 及对应 AppStorage，只在设置→翻译页保留，同存储键 translation.autoTranslate。
4. 调用系统翻译开关（`UnifiedTranslation.swift`）：翻译页新增，默认开（新键 translation.useSystem，无值视为开）。关时不调用系统 Translation（模型不建配置、translationTask 守卫拦截）；DeepL 没填/失败时按钮如实提示原因；开时 DeepL 失败回落系统。
5. DeepL Key（`UnifiedTranslation.swift`）：翻译页改 SecureField 填 DeepL API Key + 测试 DeepL 按钮，去掉翻译官/AI 接口误导文案与旧客户端。免费 Key（:fx 结尾）走 api-free.deepl.com/v2/translate，非 :fx 走 api.deepl.com；Authorization: DeepL-Auth-Key；POST JSON {text:[...],target_lang:"ZH-HANS"}；响应 translations[].text。优先 DeepL，失败按第4项。Key 只存本机 UserDefaults，不入代码/台账/日志。
6. @ 限定（`UnifiedMentionSplitter`）：@ 后字母串直到空格（@\S+）不翻译。送译前切段、@ 段原样保留只译其余段、译完按原序拼回（不用占位符，防引擎改坏）；DeepL 批量送段（单请求至多50段），系统翻译分段分块同理；检测排除 @ 串。
7. 我的页 RSS 订阅取消置顶（`HomePage.swift`）：删顶部独立 RSS Section，RSS 订阅行移入我的关注/我的收藏/浏览记录同一 Section 首行，顺序 RSS订阅、我的关注、我的收藏…入口不变（订阅项目页、订阅数·未读数）。
8. 搜索页底栏不收缩（`FollowSearchPages.swift`）：根因搜索页纵向 ScrollView 在横向 paging 容器内却没登记主滚动容器，系统把横向容器认作 contentScrollView，纵滚不驱动 tabBarMinimize。按 UnifiedFeedView 同方案加 ContentScrollViewProbe + ContentScrollViewRegistrar，出现与滚动时 activate 登记。未动搜索二次点按 presentation 与过滤 popover。

风险：未真机验证——假名触发与评论短外文按钮、DeepL 真实 Key 未测（需琦琦填入后点测试）、系统翻译开关关时提示、@ 串拼回、RSS 行位置、搜索页底栏收缩实际效果。构建警告两条为既有（hasCustomSplash Sendable、shortcutItem 弃用），非本批引入。
