# MIGRATION-74

batch74：五模块顶栏三个控件全部原生、
等高 44——左页面名大字、中间长控件、
右圆形胶囊。本地编译通过，未 commit/push。
IPA 45,485,913 字节（约 43.4MB），
比 batch73（45,536,713）少 50,800 字节。

## 带数字清单

1. 顶栏布局重构（ShellTopBar.swift）：
   删 ZStack 绝对居中 38% 短胶囊，改
   HStack 三控件——左标题 Text（24 粗，
   固定宽、高 44）、中间长控件占满标题
   与圆钮之间（maxWidth infinity、高 44）、
   右圆钮 44×44 系统 glassEffect 玻璃圆，
   间距 12、横边距 16。五模块
   （首页/话题/RSS/我的/搜索）同一规格。
2. 删自拼胶囊壳：Capsule 填充
   （shellFill 0.45）、中间 glassEffect
   套壳、capsuleShell 开关、
   capsuleWidthRatio 0.38、右圆钮
   Circle 填充底全部删除；右圆钮只剩
   系统玻璃圆一层。残留 grep
   （TopBarSegmentedCapsule/capsuleShell/
   capsuleWidthRatio/shellFill）在
   App/**/*.swift 零命中。
3. 首页（推荐/关注）、RSS（全部/已读）
   切换改原生 UISegmentedControl
   （NativeTopBarSegmentedControl，
   等宽分段、16pt、选中 semibold 主字色、
   未选灰字，系统框底与选中块）。
   自拼下划线分段 TopBarSegmentedCapsule
   整删。下划线随之取消，改原生选中块：
   页面横向 paging 跟手
   （TopBarModeContainer 不变），
   progress 过半时选中块弹簧滑动落位；
   点按段驱动 paging 弹簧滚页。原生
   分段无公开连续进度接口，选中块不做
   1:1 跟手，只过半滑动——如实标注。
   话题类页面热门/最新分段同换原生
   （UnifiedTopicClassPage），撤其
   glassEffect 胶囊套壳。
4. 话题（搜索话题）、我的（搜索设置）、
   搜索（搜索用户和信息）中间改长原生
   搜索栏：同一 NativeTopBarSearchBar
   （UISearchBar），占满中间、高 44，
   搜索框底高约束拉到 44 与左字/右圆钮
   等高（系统默认约 36），字号 body。
   三处同一套系统动画（聚焦取消滑入、
   键盘弹出、清除钮，退出反向）不变，
   三处逻辑未动。
5. 改动行数（diff 对 batch73）：
   四文件合计删除 143 行、新增 157 行、
   净 +14 行（ShellTopBar -128/+143，
   297→317 行；HomePage -8/+7，
   1221→1220 行；RSSPages -5/+6，
   1871→1872 行；UnifiedTopicClassPage
   -2/+1，941→940 行）。净增主因是
   原生分段 representable 与注释，
   无新增文件。底栏、推送待补未动。

## 验证

本地 xtool 编译通过（代理 127.0.0.1:18080
返回 200，build74.log Build completed，
error 零条，警告既有；copypng 垫片在
PATH，沿用已生成工程，未改
project.yml，未 commit/push）。
IPA 已复制到
~/workspace/your_files/Swifth-batch74.ipa，
45,485,913 字节。
未验证待真机：五模块三控件等高 44
观感、中间长控件宽度、原生分段框底
与选中块过半滑动、页面跟手与点按
滚页、长搜索栏框底是否真拉到 44
（约束与系统内约束仲裁）、取消钮
滑入后搜索栏剩余宽度、深/浅色观感。
