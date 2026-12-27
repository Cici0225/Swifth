# MIGRATION-72

batch72：底栏搜索截断断开、搜索页左上
改回「搜索」汉字、删自绘压暗变长、
话题/我的/搜索三页顶栏搜索框统一原生。
本地编译通过，未 commit/push。
IPA 45,531,945 字节（约 43.4MB）。

## 带数字清单

1. 底栏搜索与其他截断断开、单独圆钮，
   回收（tabBarMinimizeBehavior
   .onScrollDown）动画不变。根源核实：
   iOS 26 role:.search 系统自动分离，
   iOS 27 起不再自动分离（真机未截断），
   SDK（Xcode 27.3）TabRole.prominent
   标注 anyAppleOS 27、专为分离圆钮。
   实现：#available(iOS 27) 用
   role:.prominent，iOS 26 回退
   role:.search，内容仍是搜索页，
   其余四项与 minimize 未动。
2. 搜索页左上返回按键改回「搜索」汉字
   大字（moduleTopBar title 路径）；
   onBack 分支与 shellSearchBack 通知
   一并删除，残留 grep 归零。
3. 去掉点击搜索全屏压暗模糊与搜索框
   变长自绘动画：SearchPage 的
   ultraThinMaterial+黑 0.35 overlay、
   capsuleExpanded 变宽、FocusState
   全删；ShellTopBar 的 capsuleExpanded
   参数与宽度动画删除，胶囊恒屏宽 38%。
4. 话题页/我的页/搜索页顶栏搜索框都
   替换原生 UISearchBar，同一组件
   NativeTopBarSearchBar（ShellTopBar.swift，
   UIViewRepresentable，minimal 样式、
   本体透明透出顶栏玻璃胶囊壳）。
   三处同一套系统动画：聚焦取消按钮
   滑入（setShowsCancelButton animated）、
   键盘弹出、系统清除钮，取消/提交
   退出反向收起。占位分别为搜索话题/
   搜索设置/搜索用户和信息。
   - 话题页：此前入口胶囊弹 sheet +
     自拼 ShellTopBarSearchField，改为
     原生框就地过滤已关注吧和话题
     （聚焦/有词时结果盖内容，取消
     清词收起），sheet 删除。
   - 我的页：原生框绑 settingsQuery，
     过滤设置项逻辑不变。
   - 搜索页：原生框提交进结果页，
     返回保留词不调键盘，右过滤圆钮、
     历史胶囊、热搜双栏前 10 不变。
5. 删代码行数（diff 对 batch71）：
   三文件合计删除 311 行、新增 154 行、
   净 -157 行（ShellRootView -22/+22、
   ShellTopBar -186/+86、HomePage
   -103/+46）。自拼搜索胶囊两件套、
   弹框搜索框、压暗 overlay、变宽
   动画、返回分支全删，残留 grep
   （capsuleExpanded/shellSearchBack/
   TopBarSearchFieldCapsule/
   TopBarSearchEntryCapsule/
   ShellTopBarSearchField/
   showingLocalSearch）在 App 零命中。

## 验证

本地 xtool 编译通过（代理 200，
build72.log Build completed，警告既有；
沿用已生成工程，未改 project.yml）。
未验证待真机：底栏搜索在 iOS 27 是否
真截断成单独圆钮且回收动画不变、
三处原生搜索框在玻璃胶囊壳内的观感
（取消钮滑入时胶囊 38% 宽内是否拥挤）、
三处动画一致性、话题就地过滤盖层、
搜索提交与返回保留词。
