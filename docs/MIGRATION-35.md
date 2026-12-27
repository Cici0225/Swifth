# MIGRATION-35（batch35 整批修 3 项 + 同步核实表）

本地编译出 IPA，未 commit、未 push。原生优先、统一层。
真机反馈：日志无 [xtag]、进吧比例截图卡片放大裁切、
话题卡只显示第一个。

## 逐项根因/改动

1. **X 标签未生效**：真根因在富文本正则——
   `RichText(parsing:)` 的 pattern 是 Swift raw string，
   里面写 `\\p{L}` 是双反斜杠，ICU 读成字面反斜杠+p，
   `#tag` 永远匹配不上（微博 `#话题#` 靠前一分支才
   正常）。entities 链（XWebAPI parseXHashtags →
   XPost.hashtags → WeiboProjection → XPostSummary →
   XProvider.unifiedPost topics → 卡片胶囊）逐段核对
   贯通无断点，但正文兜底被正则废掉，entities 为空
   的帖整帖无标签。改：pattern 改单反斜杠 `\p{L}\p{N}`；
   标签全量进 topics（此前只取前 3、其余拼副标题）；
   卡片胶囊 topics 为空时从正文话题段兜底（旧快照帖
   也显）；诊断日志每页必记一条 `[xtag] page
   posts=/withTags=/entities=/textHash=` 汇总（此前只在
   有标签或正文有 # 却 0 标签时记，整段日志无 xtag
   无从判断）。
2. **贴吧进帖/吧页比例错乱（卡片放大裁切）**：贴吧
   摘要只有 imageURLs，统一层媒体无宽高，单图网格与
   详情顶部图一律按 4:3 锁框 fill 裁切，宽图/竖图
   被放大裁边（截图原神武器图、视频文字图左右被裁）。
   内部 ContentBlock 本有真宽高，映射层此前丢弃。
   改：新增 `TiebaThreadImage`（url/缩略图/宽/高），
   映射层透传，TiebaProvider 媒体带尺寸，单图按原
   比例锁框；详情初始比例是 4:3 猜测值时真比例到达
   后校正一次再锁死（初始即真比例不跳）；单图仍无
   尺寸时改 fit 全图显示不裁切（框高恒定）。
3. **多话题只显示第一个**：三处只取 first——微博
   Provider 话题只取正文首个、详情 topics 计算属性
   被单值 topicStats 整表替换为 `[stats]`、X 只取
   前 3。改：微博/X 话题全量映射；详情统计按名
   合并（topicStatsByName）全量保留顺序个数，全部
   话题逐个拉统计、曝光预取全部；详情合并取话题
   并集不丢；topics 为空时微博/X 从正文兜底重建。
   渲染层多话题横滑改原生横向分页 ScrollView
   （scrollTargetBehavior .paging + containerRelativeFrame
   锁页宽 + 圆点随 scrollPosition 同步），替代嵌在
   纵向 ScrollView 里横滑易被吞的 TabView .page。
   正文超话点进核实：RichTextView 话题段带
   `swifth-topic://平台/编码名` 链接，详情 onOpenURL
   拦截 push 话题流，链路完整；正则修复后单 #话题
   段也能成链（此前只有 #话题# 形式成段）。

## 同步核实表（点赞/收藏/关注/屏蔽）

口径：设置「同步」四开关默认开=同步账号；关=只存
本机不发平台写请求。逐项核代码（Provider → Live
Service 真接口 / 本地存储），未真机验证的接口如实标注。

| 操作 | 微博 | 贴吧 | 知乎 | X |
|---|---|---|---|---|
| 点赞 | 真同步（service.setLiked） | 真同步（setThreadLiked） | 真同步（赞同 setVote） | 真同步（service.setLiked） |
| 收藏 | 本地（无真接口，UnifiedLocalFavorites） | 真同步（setThreadCollected） | 真同步（收藏夹 favoriteFolders 切换，无夹抛错） | 本地（无真接口，UnifiedLocalFavorites） |
| 关注作者 | 真同步（setFollowing uid） | 真同步（setFollowingAuthor portrait） | 真同步（setFollowingAuthor url_token） | 真同步（setFollowing authorID） |
| 关注话题/吧/问题 | 本地（UnifiedLocalTopicStore，无列表接口） | 真同步（吧关注 like/unfavolike，未真机验证） | 真同步（关注问题，有 questionID 时；无则本地） | 本地（UnifiedLocalTopicStore） |
| 屏蔽作者 | 本地过滤（blockedAuthorIDs） | 本地过滤 | 本地过滤 + 真同步平台屏蔽（blockAuthor/unblockAuthor） | 本地过滤 |
| 屏蔽话题/吧/问题 | 本地过滤（blockedTopics） | 本地过滤 | 本地过滤 | 本地过滤 |

开关关（留本地）时：
- 点赞：四平台只写 UnifiedLocalLikes，不登录不发请求；
  batch35 补回显（此前只写不读，刷新后点赞态消失，
  现 UnifiedActionModel 初始化按本地集回显）。
- 收藏：四平台只写 UnifiedLocalFavorites；回显同上补齐
  （微博/X 映射层本已读回）。
- 屏蔽：不向账号同步（知乎也不发），只本地过滤。
- 浏览：关同步只显本机历史不读平台历史（无法阻止
  平台服务端记录）。
- 关注无同步开关，恒按上表（真接口或本地话题）。

## 编译

代理转发与 Xcode slim 组件本轮又消失，已恢复
（proxy-forward 重启、Xcode_27.3.xip 本地重装）后
xcodegen + xtool-beta dev build --ipa 成功（exit 0），
IPA `xtool/Swifth.ipa` 34,795,626 字节（约 33.2MB）。

## 风险

- X entities 若服务端本身不下发，靠修复后的正文
  正则兜底；仍不见时看 [xtag] 汇总计数定位
  （entities=0 且 textHash>0 且 withTags=0 即解析问题，
  textHash=0 即帖子本无标签）。
- 贴吧图片宽高依赖内部块字段，个别帖无尺寸时单图
  fit 显示（上下/左右留底色边，不裁切）。
- 知乎关注问题/贴吧吧关注真接口未真机验证，失败
  如实提示不假成功。
