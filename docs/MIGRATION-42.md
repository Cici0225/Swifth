# MIGRATION-42（去写评论/翻译/浏览/关注/收藏/通知/X搜索/Space/添加账号/RSS）

本地编译通过（exit 0），未 commit、未 push。
IPA `xtool/Swifth.ipa` 40,103,060 字节（约 38.2MB），
副本 `~/workspace/your_files/Swifth-batch42.ipa`。
原生优先、统一层、底栏常驻不变（RSS 详情与
文章详情底栏常驻同口径）。

## 修复清单

1. **去掉写评论按钮**：详情评论头写评论按钮、
   sheet、state 删除；无入口的
   `UnifiedCommentEditorPage` 死代码删除。已存本地
   评论仍在评论区顶部回显可删，不再新增。
2. **自动翻译设置开关（系统 Translation）**：设置
   通用区「自动翻译」开关（默认关）。新
   `UnifiedTranslation.swift` 用系统 Translation
   框架译简体中文（zh-Hans）；检测器去链接后外文
   字母（拉丁/假名/谚文/西里尔）≥8 且多于汉字
   才译，中文帖零开销。卡片标题+正文、详情正文
   自动译；译文纯文本（链接/@ 不可点），切回
   原文恢复；失败按钮显「翻译失败，点按重试」。
   语言包首次使用系统可能弹下载确认。
3. **浏览记录全平台**：`UnifiedLocalStore` 新增
   history 整帖快照（上限 300、同帖去重置顶、旧
   存档逐项兜底解码不丢笔记/离线）；详情打开即记、
   全文到达更新快照；新 `UnifiedHistoryPage` 卡片
   列表、左滑删、清空，知乎账号记录单独入口保留；
   我的页入口已换。
4. **我的关注接入**：`UnifiedMyFollowsPage` 本地
   关注区 + 四平台账号关注（校验登录后 contacts
   following 并发拉、分页加载更多、未登录/失败
   如实标注），行点进统一作者页，底栏常驻。
5. **收藏显示/默认收藏/新建夹/全文/左滑删换夹**：
   根因旧收藏只存 id 键集合不存正文、我的收藏页
   接知乎夹显 0 条。新增收藏夹（默认收藏恒首位）
   + 收藏整帖记录；收藏/取消同步存删整帖入默认夹，
   收藏态回显认本地记录；文件夹列表 + 右上新建夹，
   知乎账号收藏夹入口保留；文件夹页卡片全文，
   左滑删除（同步开时同时取消账号收藏、失败如实
   提示）与换收藏夹。注意：旧版只存 id 的收藏无
   正文，不会出现在新收藏页，需重新收藏。
6. **阶段5通知定时推送开关时间**：设置「通知」
   真页，开关 + 时间选择（默认 09:00），本地通知
   每日重复（UNCalendarNotificationTrigger），开时
   请求授权、关时移除，文案不编造未读；前台横幅
   呈现 + 启动按存档重排。
7. **翻译按钮点击翻译再点原文**：同第 2 项统一
   实现——外文卡片/详情出翻译按钮，点按译文替换
   （标题一并译、显示译文时藏原标题），再点显示
   原文。收藏页全文同样可译。
8. **X 搜索失败无法识别内容修解析**：根因旧走
   1.1 REST `search/tweets` 已被 X 关闭/返回非
   JSON，统一报无法识别。改 GraphQL
   `SearchTimeline`（rawQuery/count 20/typed_query/
   Latest/cursor），解析
   `data.search_by_raw_query.search_timeline.timeline
   .instructions` 多路径兜底后复用 parseXEntries；
   打包配置缺 operation 时先拉 placeholder.json
   补规格；`x-web.json` 内嵌 SearchTimeline 兜底
   queryId（2026-12-26 查 fa0311/twitter-openapi
   placeholder.json）+ features，404/422 自愈更新。
   未真机验证，搜索结果有说法该 operation 曾被
   弃用/404，如仍失败发诊断日志定位。
9. **X Space 录制回放卡片信息流显示播放**：此前
   Space 卡完全未解析。`parseXSpace` 多路解析
   card.legacy binding_values（audiospace 卡）与
   entities.urls 的 /i/spaces/<id> 互兜底，标题/
   状态进统一模型 `UnifiedSpaceRef`；信息流卡片、
   引用卡、详情正文下显示 Space 播放行（波形图标
   + 标题 + 直播中/录制回放 + 统一播放器点按区）。
   点按经 `xspace|owner|spaceID` ref 解析：
   GraphQL `AudioSpaceById`（withReplays，queryId
   内嵌 x-web.json、404/422 自愈）取 media_key 与
   回放可用性，再 1.1 `live_video_stream/status/
   <media_key>` 取回放 m3u8 全屏播放；已结束未开
   回放/未开始/无权查看如实报错。未真机验证。
10. **账号下加一行添加账号**：我的页账号区四平台
    行下加「添加账号」行，点按选平台（微博/贴吧/
    知乎/X）进对应登录宿主，同平台再加一个账号
    也走这里。
11. **底栏 RSS 订阅模块（参考清阅）**：底栏新增
    RSS tab（关注与我的之间，未读数角标只反映
    真实未读）。顶栏同四模块口径：左「RSS」、中
    今天/未读/收藏/订阅分段胶囊、右 + 菜单
    （添加订阅/刷新全部/当前列表全部标已读/
    OPML 导入导出）。添加订阅粘贴网页或 Feed
    地址自动探测（alternate link + /feed 等常见
    路径），RSS 2.0/Atom 解析（content:encoded
    全文、enclosure/正文首图缩略图）；今天=今日
    发布、未读=全部未读、收藏=星标、订阅=源列表
    （未读计数、左滑删、点进该源文章）。文章行
    清阅式：未读点、标题两行、来源·相对时间、
    摘要两行、右侧缩略图，已读降透明；左滑标
    已读/未读、右滑收藏。文章详情清阅式阅读页：
    标题/来源作者时间、正文段落与图片混排清洗、
    字号调节（持久化）、收藏、标未读、分享、
    打开原文（半屏系统浏览器），打开即标已读，
    底栏常驻。数据全存本机
    Application Support/rss-store.json，每源保留
    最近 200 篇（收藏不淘汰），进模块过期
    （>30 分钟）自动刷新，下拉刷新。无默认订阅源，
    首次为空态引导添加。未真机验证。

## 风险与未验证

- 第 2/7 项 Translation 语言包、译文质量未真机
  验证；第 8 项 SearchTimeline、第 9 项
  AudioSpaceById/live_video_stream、第 11 项
  RSS 探测与解析均未真机验证，失败请发诊断日志
  或截图（源地址/文章链接）定位。
- 旧收藏（只存 id）无正文不进新收藏页，需重新
  收藏（第 5 项）。
- 阶段3我的页全平台仍按定案不补，功能缺失待
  写 GitHub 首页（推送时处理）。
