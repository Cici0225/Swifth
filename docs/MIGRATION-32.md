# MIGRATION-32 搜索旧布局 + 补缺口（2026-12-25）

本地编译，未 commit、未 push。原生优先、统一层。
琦琦纠正：搜索布局沿袭旧 Swift（Cici0225/Swift
`App/UnifiedFollowingSearch.swift` UnifiedSearchView），
batch31 双列格为理解错误。

## 1. 搜索页改回旧布局（FollowSearchPages.SearchContentView）

- 旧布局原样：搜索历史标签（adaptive 网格、玻璃胶囊、
  清空）+ 各平台单列排名列表：组标题 headline、排名徽标
  （前 3 橙）+ 词一行截断、热度/讨论/评论右对齐
  footnote、组间距 20、横边距 16、底留白 84。
- 热榜每组前 10（微博热搜/贴吧热门/知乎热搜/X 趋势），
  话题每组前 20（微博热门话题/贴吧热议话题/知乎热榜
  问题/X 热门标签）；顺序按琦琦定微博/贴吧/知乎/X
  （旧仓热榜序为微博/知乎/贴吧/X，本批统一新序）。
- 点行进统一搜索流并记搜索历史（平台+词，本地存 20 条）；
  历史标签点按进对应平台搜索流。顶栏热榜/话题胶囊不变。

## 2. 补缺口

- **贴吧热榜/话题**：接旧仓官方端点
  `tieba.baidu.com/hottopic/browse/topicList`（匿名可达，
  旧 TiebaEntry.hotTopics 原样，2026-12-23 实测）。
  TiebaCoreService.hotTopics + Live 实现 + Provider 转发；
  热榜贴吧段与话题贴吧段同源（讨论数右对齐）。
- **知乎关注问题**：接公开端点
  `members/{url_token}/following-questions`
  （include=data[*].created,answer_count,follower_count,author），
  未登录如实抛 notLoggedIn；关注页知乎区显真数据
  （回答/关注数）。另接 ZhihuAPI.hotSearch 既有实现到
  服务层，搜索热榜知乎段改热搜词（旧 hotSearchWords 口径），
  话题知乎段仍热榜问题。
- **微博关注话题 / X 关注标签**：平台无列表接口（微博
  trends 需 OAuth 高级权限、X 无关注标签面），按旧 Swift
  LocalTopicStore 口径本地关注：详情话题卡微博/X 加
  「关注/已关注」按钮，本地按平台存，关注页对应区读
  本地列并标注「本地关注」，不冒充平台同步。

## 编译

Xcode slim 组件本轮又消失，已重装；代理转发正常。
xcodegen + xtool-beta dev build --ipa 成功（exit 0），
IPA `xtool/Swifth.ipa` 33,922,378 字节（约 32MB）。

## 风险

- 知乎 following-questions 端点未真机验证（登录态/风控
  时关注页知乎区如实显登录提示，不假空）。
- 贴吧热议榜端点匿名可达为旧仓实测结论，本轮未真机验。
- 微博/X 本地关注与平台关注不同步，卸载即失。
