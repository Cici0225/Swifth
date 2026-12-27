# MIGRATION-30（batch30）

真机反馈（2026-12-25 晚）：评论间距仍偏紧；悬浮栏相较底栏太靠上、退出时底栏出现太早。录屏核定字号行距后整批修，不 commit 不 push，本地 xtool 出包。

## 1. 评论/正文排版（酷安实测）
- 评论间距 12 → 18pt（UnifiedCommentList LazyVStack spacing）。
- 详情正文 .body → 16pt / lineSpacing 7（正文块与无块正文两路统一）。
- 评论正文 15.5pt / lineSpacing 5.5 → 6；用户名 14 Medium 主题色（batch29 已落，本批核对保留；楼中楼 13 / 正文 14 / 行距 4.5 不变）。

## 2. 悬浮栏对齐底栏 + pop 恢复动画
- 根因：悬浮栏旧走 safeAreaInset(.bottom)，底栏 isHidden 后安全区仍保留底栏预留高，悬浮栏被顶在预留区上方，下沿明显高于底栏。
- 改 overlay(.bottom) + ignoresSafeArea 贴屏底；高/下沿对齐底栏实测：InteractivePopEnabler 隐藏底栏前量取 tabBar frame（高 50–70 / 下沿距屏底 10–35 才采信），回填 SwiftUI；缺省估值高 62 / 下沿 21。内容底部留白 72 → 112 防末尾评论被遮。
- 底栏恢复：旧 viewWillDisappear 立即 isHidden=false（提前出现）。改仅真 pop（isMovingFromParent）恢复，transitionCoordinator alongside 动画 alpha 0→1 + 下移 12→0 随 pop 进度淡入上移；交互取消回滚隐藏（防计数重复 +1）。悬浮栏经 onPopProgress 同步淡出下移（交互按 percentComplete，非交互按转场时长动画）。
- 嵌套详情引用计数保留：push 下级不恢复，pop 回上级不显底栏。

## 验证
- 本地 xtool 编译出 IPA（见汇报大小），未 commit 未 push。
- 风险：底栏实测 frame 形态异常时走缺省估值，真机核对下沿是否齐平；pop 动画需真机验交互取消/点返回两路。
