# batch60 台账（2026-12-26）

未 commit/push。IPA 46,163,849 字节，本地 xtool
编译通过（代理 200；xcodegen USER=hatch；
copypng 垫片在 PATH）。编译修两处：推送回调
userInfo 字典跨隔离 sending 检查改只传字符串；
reschedule 任务组 @MainActor 标注触发隔离
检查器 bug 去标注。警告含既有 + summaryArgument
iOS15 弃用 2 条（新推送代码，无害）。

1. 笔记按钮图标：UnifiedBoldHeader 笔记改
   note.text 图标，中性色不应用主题色。
2. 微博收藏接口：主通道误写 addFavorites，
   改 weibo.com ajax 正确端点（公开实测依据
   见 WeiboAPI 注释）；失败人话提示不弹原始链接。
3. 三大键乐观动画：点按立刻变色计数+弹跳，
   网络后台同步，失败回滚+提示；详情悬浮栏同。
4. 屏蔽图标统一：全应用 person.slash，话题卡
   原 hand.raised 已改；语义靠无障碍标签区分。
5. 昵称重点色：信息流发帖人+热评昵称应用
   accent，与详情评论昵称一致。
6. 贴吧表情补全：61-137 新一批映射（含
   [小乖]=66）；未知短名去括号显名称不裸露代码。
7. 聚合混排：推荐保留各平台算法顺序微博/
   贴吧/知乎轮转各一条，分页同规则比例恒定，
   增量上屏同混排；关注流按时间。去重 platform+id。
8. 推送重建：NotificationPush.swift。每平台
   一条共用 threadIdentifier 折叠一组；平台
   选择勾选（微博贴吧知乎X/RSS）；标题钩子/
   副标题平台·作者/正文摘要；首图前置下载
   落盘做附件，无图降级纯文本；长按收藏/稍后
   读后台存、打开深链直达详情，快照缺失回退
   半屏浏览器；开关+多时间+早午晚预设；提前
   抓取预定未来 3 时点 UNCalendarNotificationTrigger
   到点必响，后台刷新/打开应用刷新预定内容；
   夜间延次日 07:45，七天去重，没新内容不推；
   设置页权限区列通知权限/后台刷新状态+说明+
   去开启入口。
9. 五模块顶栏滚动边缘：moduleTopBar 外层 +
   各模块主滚动容器（UnifiedFeed 首页、
   FollowSearchPages 话题/搜索、HomePage 我的、
   RSS List）顶边 scrollEdgeEffectStyle 升
   .hard（原 .soft 真机透字），底边保持 .soft；
   胶囊/圆钮玻璃 tint systemBackground 0.45
   加深底衬；整栏 ultraThinMaterial 渐变罩
   上实下隐补标题区底衬；不改布局尺寸，展开/
   合并都生效，五模块一致。注：UnifiedFeed
   .hard 亦覆盖其非底栏复用处（作者/话题帖子区
   独立滚动时），详情/话题类页面顶栏仍 .soft
   未动。

未验证：全部待真机。重点：微博收藏新端点、
乐观回滚、混排比例体感、推送准时/附件图/
长按后台存/权限区状态、顶栏 .hard+渐变罩
深浅色观感与是否压内容。
