# MIGRATION-28 整批修（batch27 真机反馈 9 项）

只修 bug + 琦琦点名小功能（诊断日志），不推进新阶段。
未 commit、未 push。

## 逐项根因 / 改动

1. **顶栏不沉浸（黑夜尤甚）**
   regularMaterial 全宽底板暗色偏灰，与 scrollEdgeEffect
   叠出双层亮度/裁切线。去全宽底，safeAreaBar 只放
   控件，渐隐全交 scrollEdgeEffectStyle(.soft, for: .top)
   （moduleTopBar 已挂），胶囊/圆钮各自 glassEffect。
   `ShellTopBar.swift`
2. **圆点指示器压图**
   系统 page 指示器只能叠图内。改 indexDisplayMode
   .never + 图下方圆点行（当前点高亮，带无障碍标签）。
   `UnifiedDetailScaffold.swift`
3. **回顶触顶/状态栏概率误刷新**
   到顶自动刷新状态机（武装+回顶触发）与状态栏回顶
   回弹误触发 refreshable。删状态机，只有主动下拉与
   双击刷新；快速回顶落顶后 1.2 秒抑制下拉刷新，
   主动下拉逐帧负偏移不落判定。`UnifiedFeed.swift`
4. **贴吧进详情图片尺寸缩放变化**
   贴吧信息流媒体无宽高首帧锁 4:3，详情正文块带真
   宽高，pager 比例随 currentPost 变、详情落地跳变。
   比例按初始帖首帧锁死全程不变，换像素不改框。
   `UnifiedDetailScaffold.swift`
5. **聚合不切换 + 诊断日志**
   观察链：selectedTab 此前只在闭包/safeAreaBar 读，
   @Observable 追踪登记丢失时勾变 feed 不重算。改
   body 本体直接读并显式传参（tab/epoch）。
   内容校准：partial 只上屏单平台置 isPartialOnly，
   切 tab 时模型空/降级/partial/过旧（>5 分钟或从未
   刷新）静默刷新，秒显不空白。
   诊断日志：新 UnifiedDiagLog（设置页开关默认关、
   查看、一键复制/系统分享直发、清空，上限 200KB），
   记切换（from→to+模型平台分布）、feed appear、
   refresh start/done、calibrate、pull 抑制、投票形状。
   `HomePage.swift`、`UnifiedFeed.swift`、
   `UnifiedDiagLog.swift`（新）
6. **重登/删除按钮太大**
   图标+文字 Label 撑宽。改纯文字「重登/删除」小
   按钮，同浏览记录左滑删除大小。`HomePage.swift`
7. **详情正文溢出左右被裁**
   富文本固有宽撑爆 VStack。RichTextView 限宽左对齐
   强制换行，详情内容列/标题 frame maxWidth 限宽。
   `UnifiedComponents.swift`、`UnifiedDetailScaffold.swift`
8. **楼中楼原地展开**
   改 Push 进评论详情页：预览 2 条，点「共X条回复」
   进入，顶原评论+全部回复，childComments 分页续拉，
   加载/错误重试。`UnifiedComment.swift`
9. **微博投票卡没显示**
   此前只查顶层 vote_info 等与 page_info 投票类型，
   嵌 url_struct/card_info/object_info 深层或换键名
   漏检。改全树递归（限深 4）找 vote/poll 键容器或
   options 类数组，选项支持纯字符串/更多文案票数键，
   嵌套 data/info 再钻。疑似投票未解析时字段形状
   （只键名类型）经 summary 透传记诊断日志。
   `Status.swift`、`WeiboModels.swift`、
   `WeiboLiveCoreService.swift`、`WeiboProvider.swift`

## 改动文件

- `App/Shell/ShellTopBar.swift`（1）
- `App/Unified/UnifiedDetailScaffold.swift`（2/4/7）
- `App/Unified/UnifiedFeed.swift`（3/5）
- `App/Unified/UnifiedDiagLog.swift`（5 新）
- `App/Pages/HomePage.swift`（5/6）
- `App/Unified/UnifiedComponents.swift`（7）
- `App/Unified/UnifiedComment.swift`（8）
- `Modules/Weibo/Data/Model/Status.swift`、
  `WeiboModels.swift`、`WeiboLiveCoreService.swift`、
  `App/Pages/WeiboProvider.swift`（9）
- 本台账。工作区 diff 含 batch19–27 未提交改动。

## 验证

- 代理转发与 Xcode slim 组件本轮又消失，已恢复
  （proxy-forward 重启、xcode install --slim）。
- 本地 xcodegen + xtool-beta dev build --ipa 成功
  （exit 0），IPA `xtool/Swifth.ipa` 32,936,138 字节（约 31MB）。
- 真机验证点：顶栏黑夜沉浸、圆点在图下、回顶/
  状态栏不刷新（下拉/双击仍刷）、贴吧详情图不缩放
  跳变、切回聚合一次到位（不开日志先验；仍复现开
  诊断日志复现后复制发回）、重登/删除小按钮、详情
  正文不裁、楼中楼 Push 评论详情、微博投票卡
  （不显示时开日志看 poll 形状行）。
- 风险：去顶栏底板后两行展开态可读性靠 soft 渐隐，
  亮图首屏可能透；切 tab 校准过旧阈值 5 分钟会增加
  静默刷新频次；投票递归解析限深 4，超深嵌套仍靠
  诊断形状补。

## 计划（后续再做）
- 翻译按钮：点翻译，再点显示原文（2026-12-25 琦琦定，加入计划后续做）
