# MIGRATION-70

batch70：搜索页点右上按钮弹出的展开层界面
彻底删除。本地编译通过，未 commit/push。
IPA 46,037,305 字节（约 43.9MB）。

## 带数字清单

1. 删展开层：HomePage.swift 原约 1220-1400
   的 searchExpansion 压暗 overlay、状态
   showingSearchBar/searchAutoFocus、弹簧
   presentationSpring、closeSearchBar、结果
   返回重开逻辑全删。diff 删除 127 行，
   文件 1393→1314 行（净 -79）。
2. FollowSearchPages.swift 展开层相关删除：
   onOpenEntry 回调 prop 与 3 处调用、
   expansionHotDoubleColumn 改名
   hotDoubleColumn（常驻双栏语义）、展开层
   文案改常驻文案。diff 删除 13 行，
   文件 1657→1652 行（净 -5）。
   两文件合计 diff 删除 140 行、净 -84 行。
3. 残留 grep 归零：showingSearchBar /
   searchExpansion / expansionHotDoubleColumn /
   onOpenEntry / searchAutoFocus /
   presentationSpring / closeSearchBar /
   「展开层」在 App/**/*.swift 零命中。
4. 搜索页常驻保留：左原生返回按键（回首页
   tab）、中间热榜/话题胶囊、右搜索圆钮；
   顶栏下常驻原生 UISearchBar + 平台筛选钮，
   再下搜索历史胶囊描边、热搜双栏前 10
   （微博/贴吧/知乎/X，左 1-5 右 6-10）。
5. 右上按钮改直接聚焦常驻原生搜索框：
   focusTrigger 递增，NativeSearchBar
   updateUIView 里 becomeFirstResponder 弹
   键盘，不弹任何层。提交进结果页，返回
   保留词、不自动调键盘（点框才弹）。

## 验证

本地 xtool 编译通过（代理 200，build70.log
Build completed，警告既有；xcodegen 不在
PATH，沿用已生成工程，未改 project.yml）。
未验证待真机：右圆钮聚焦弹键盘、常驻搜索
框+筛选布局、历史胶囊与双栏热搜、返回键。
