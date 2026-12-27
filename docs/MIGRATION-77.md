# MIGRATION-77

batch77：以 batch76 为基础。搜索展开
压暗模糊盖满顶部含顶栏区域完全模糊，
只搜索框/汉字/过滤钮清晰。本地编译
通过，未 commit/push。
IPA 45,590,201 字节（约 43.5MB），
比 batch76（45,589,849）多 352 字节。

## 带数字清单

1. 根源：batch71/76 搜索展开压暗层
   （ultraThinMaterial + 黑 0.35）挂在
   SearchContentView 内容区 overlay 上，
   只 ignoresSafeArea(.bottom)，顶栏
   safeAreaBar 那一条不在覆盖范围，
   展开时顶部留清晰黑带、与下方压暗区
   有明显分界（真机图：顶部没有完全
   模糊）。
2. 修法：压暗层改
   ignoresSafeArea(edges: [.top, .bottom])，
   向上延伸盖满顶栏与状态栏区域背后，
   全屏同一层压暗模糊、无分界线；
   材质与压暗浓度不变（ultraThinMaterial
   + 黑 0.35）。
3. 控件清晰：压暗层仍挂内容区、
   moduleTopBar 的 safeAreaBar 在其上层，
   左汉字「搜索」、中间搜索框（展开变宽
   弹簧不变）、右过滤圆钮都在模糊层
   之上保持清晰，可点按；点压暗区
   （含顶部空白处）退出收键盘不变，
   提交/返回保留词不调键盘不变。
4. 只改 App/Pages/HomePage.swift 一文件
   （1248→1255 行，净 +7，均为注释 +
   一行 ignoresSafeArea 改动）；其余
   模块、底栏、推送待补未动，未改
   project.yml，沿用已生成工程。

## 未验证待真机

- 展开时顶部是否与下方同一压暗模糊、
  无清晰黑带分界；
- 左汉字/搜索框/过滤钮是否清晰且
  点按正常（过滤 popover、清除钮）；
- 点顶部压暗空白处退出、键盘进出、
  深/浅色观感。

构建：代理 200，build77.log
Build completed、error 零条，警告既有。
