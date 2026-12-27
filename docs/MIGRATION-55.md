# MIGRATION-55

batch54 验收：1 长图没问题、4 Space 进度条/5 知乎表情/6 编辑图标生效不动。本批 4 项，未 commit 未 push。

## 1. 话题图标（微博部分缺失、知乎没有；贴吧已好、X 成功不动）

- 微博：`Modules/Weibo/Data/Model/Notice.swift` Topic.from 头像键再扩 cover/head/portrait/logo/image_url/thumb 等，钻 object.user/page/info/head 嵌套，devLog shape 保留。`UnifiedTopicClassPage` 普通话题无原生图标时首图兜底（超话不用首图/拼图，宁缺显 #），loadStats 只在有头像时写 nativeIconURL 并重取首图。
- 知乎：根因问题回答流 target 常无 thumbnail、feedInclude 未请求图字段，图只在 content HTML。`ZhihuAPI.feedInclude` 补 thumbnail/thumbnails；`ZhihuFeedTarget` thumbnail 缺失时从 content 首张 img 兜底（data-original/data-actualsrc/src）。
- 未验证：微博超话头像字段是否命中、知乎首图真机是否应用。

## 2. RSS 头像（虎扑、知乎日报色块）

- 根因：两源 feed 内无 channel image/logo 等图字段，恒首字色块；http 图还会被 ATS 拦。
- `RSSFetcher.fetch`：feed 无图时抓站点页提供的图（og:image → apple-touch-icon → icon link），不猜 favicon 路径；每次打开应用 refreshAll 刷新抓取更新。`RSSFeedRecord.iconURL` http 升 https。
- 未验证：两源真机头像（具体订阅地址未知，按通用机制修）。

## 3. 真搜索返回仍调键盘

- 根因：TextField 移除前是第一响应者，重现时系统恢复聚焦，autoFocus=false 没拦住。
- `TopBarSearchFieldCapsule` autoFocus=false 时主动 focused=false 并延迟再 resign；`HomePage` 搜索胶囊按 searchAutoFocus 换视图 id，防旧 TextField 恢复。主动点搜索图标/点框才聚焦。
- 未验证：真机返回是否还弹。

## 4. 返回按钮布局（主页+话题类页面）

- 返回不再单独占行：36pt 中性玻璃圆钮深色箭头与信息行同排垂直居中，图标/头像右移（x60 起）、名称 x136 标题框收窄 206→162，展开高 196→148，收缩态一排（返回36+图标28+胶囊230/名称+关注44）自然衔接，返回手势保留。
- 落点：`UnifiedTopicClassPage.header`、`UnifiedAuthor.AuthorCollapsingHeader`、`UnifiedTopicTitleText.width` 参数。
- 未验证：真机观感与收缩衔接。

## 构建

- 构建前代理转发已重启恢复（example.com 200），beta Xcode 组件消失后从本地 Xcode_27.3.xip slim 重装。
- IPA 与字节数见交付报告。

## 图标真根因核对（琦琦强调+网上/Gemini 对照）

- 视图 identity：`UnifiedCachedImage` @State loaded 在视图复用时是旧图，task 里 image 非 nil 直接 return，新 URL 永不加载——图标多次改字段不应用的真因之一。已修 URL 变化清旧图/失败态，话题图标与 RSS 头像视图绑 `.id(图标URL)` 强制重建。
- 知乎字段：问题回答流无 thumbnail 且 include 未请求，图只在 content HTML（证据：ZhihuFeedTarget 只读 thumbnail/thumbnails，feedInclude 无图字段）。已补 include + content 首图兜底。
- 微博字段：topicHeads object.image 是超话拼图封面（batch53 真机四宫格证据），头像键此前未命中部分超话。已扩键+嵌套，普通话题首图兜底，超话宁缺显 #；container/getIndex 路线未接（无超话 ID 来源证据，不猜）。
- ATS：http 图标升 https（话题图标、RSS 头像）。
- RSS：虎扑/知乎日报 feed 级图标不可靠，站点 og:image/apple-touch-icon/icon link → /favicon.ico 兜底，属源提供图。
- 诊断日志：UnifiedDiagLog 记 topic-icon/rss-icon 来源与 URL 域名/scheme（设置里开诊断日志可查），不记正文凭据。
