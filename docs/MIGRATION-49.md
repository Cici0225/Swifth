# MIGRATION-49

batch49：X 文章截断翻译再修、屏蔽去弹窗改
消失动画。本地 xtool 编译通过，未 commit、
未 push。IPA 42,715,250 字节（约 40.7MB），
`~/workspace/your_files/Swifth-batch49.ipa`。
构建前代理 127.0.0.1:18080 正常（example.com
200）、beta Xcode 组件在位（27.3 27C47）；
警告一条为既有（hasCustomSplash 并发）。

## 带数字清单

1. **X 文章依然截断翻译**：改了什么——
   parseXArticle 补读 plain_text/plainText/
   full_text/fullText 全文字段，兼容
   content_state 下划线字段 entity_map/
   entity_ranges/media_items 与 entity 数组
   {key,value} 形状；plain_text 与 blocks 取
   更完整者建正文块（plain 更长按段落建块、
   图片块保留），完整度 fullTextComplete
   透传边界模型与统一模型（可选字段保旧快照
   解码）。详情打开文章帖全文不完整时再拉：
   TweetResultByRestId 按 wrapper tweet 拉、
   仍不完整按 article id 试
   ArticleEntityResultByRestId，响应递归找
   文章对象同口径解析，取更完整者合并后
   fullText 变化自动重译；operation 缺规格
   走 query() 自愈拉 placeholder（同
   SearchTimeline）；评论分页不补拉不重复
   请求；补拉失败保留预览不拖垮详情。
   DeepL 长文按段/句分块（每块 ≤1000 字）
   逐块译拼回保段落，@ 串保护保留；单块/
   整篇译文异常短（源 >300/500 字且译文
   不足源 12%）如实失败可重试，不显半截
   冒充全文。为什么——此前只读 preview_text
   预览+部分 blocks，送译原文身截断，译文
   停在半句话；整段一次送 DeepL 长文也易
   截断。信息流卡按钮、详情底部按钮不变。
2. **屏蔽去弹窗改消失动画**：改了什么——
   详情「已屏蔽该信息，返回后不再显示」/
   「已取消屏蔽」alert 去掉，主页屏蔽冗余
   状态文字去掉，话题屏蔽本无弹窗；失败
   提示保留。信息流模型改待移除队列：feed
   在屏时立即 withAnimation 原生动画移除
   （淡出+scale 0.96+move 组合 transition，
   下方卡上移补位，动画期间放行卡片事务、
   平时仍禁隐式动画防残影）；不在屏时
   （详情/主页屏蔽）记待移除，pop 回信息流
   onAppear 后等 350ms 页面稳定再播动画；
   屏蔽人/话题多条同动画；动画后回写快照。
   不要弹窗不要 toast。为什么——弹窗多余，
   琦琦要退回信息流亲眼看到该条消失。

## 文件处置

- `Modules/Weibo/Data/API/XWebAPI.swift`：
  plain_text 解析、下划线字段、完整度、
  详情全文补拉多路兜底。
- `Modules/Weibo/WeiboModels.swift` /
  `WeiboLiveCoreService.swift`：完整度透传，
  评论分页不补拉。
- `App/Unified/UnifiedModel.swift` /
  `App/Pages/XProvider.swift`：完整度进
  统一文章引用。
- `App/Unified/UnifiedTranslation.swift`：
  DeepL 分块、译文截断校验、分块器限长参数。
- `App/Unified/UnifiedFeed.swift`：待移除
  队列、消失动画、可见性标记。
- `App/Unified/UnifiedDetailScaffold.swift`：
  去屏蔽成功弹窗。
- `App/Unified/UnifiedAuthor.swift`：去屏蔽
  状态文字。

## 未验证

全部未真机验证：英文文章全文补拉是否拿到
plain_text（TweetResultByRestId/
ArticleEntityResultByRestId 真实形状与
queryId 自愈）、全文翻译完整度、DeepL 分块
拼回段落、屏蔽退回消失动画时机与手感
（pop 后 350ms、横向双页 feed 可见性）、
屏蔽人/话题多条同动画。
