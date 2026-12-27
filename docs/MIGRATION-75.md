# MIGRATION-75

batch75：以 71 后定案只留三项——搜索页
左上返回改汉字「搜索」（batch72 已落地，
本批核实保留、无返回残留）、五模块汉字
调大与搜索框等高 44、三处搜索栏调起
统一并修点一次没反应。本地编译通过，
未 commit/push。IPA 45,487,849 字节
（约 43.4MB），比 batch74
（45,485,913）多 1,936 字节。

## 带数字清单

1. 搜索页左上汉字「搜索」：核实
   HomePage.swift SearchPage 走
   moduleTopBar(title: "搜索")，batch69
   返回按键分支与 shellSearchBack 通知
   已在 batch72 删除，本批 grep 无残留
   （UnifiedAuthor/UnifiedTopicClassPage
   的 onBack 是详情页返回，与搜索页
   无关，保留）。本项无代码改动。
2. 五模块汉字调大等高：顶栏左标题
   24 粗 → 32 粗（ShellTopBar.swift
   FloatingModuleTopBar），frame 高仍
   44，与中间搜索框/分段、右圆钮 44
   等高观感。五模块（首页/话题/RSS/
   我的/搜索）同一规格，标题变宽后
   中间长控件相应变窄、仍占满剩余。
3. 三处搜索栏调起统一（话题搜索话题/
   我的搜索设置/搜索搜索用户和信息，
   同一 NativeTopBarSearchBar 组件）：
   键盘类型、return 键、取消钮、清除钮、
   自动大写/纠错/拼写全部在组件一处
   定死，页面只剩业务回调差异（话题
   就地过滤、我的过滤设置、搜索提交
   进结果），调起方式与系统动画一致：
   点按聚焦、取消滑入、键盘弹出，
   取消/提交退出反向。
4. 修点一次没反应、聚焦失效，四处：
   ①整行撤 GlassEffectContainer，只右
   圆钮自带 glassEffect——玻璃容器对
   容器内 UIKit 原生控件首点做交互
   采样，概率吞点按（batch29 聚合
   Menu 点按被吞同因），是三处共同
   根源，首页/RSS 原生分段同受益；
   ②搜索栏全域命中：新增
   TopBarSearchBarView 子类，44 高内
   框底（默认约 36）上下死区点按转发
   文本框一点即聚焦，取消钮区与文本框
   内（含清除钮）仍走系统命中；
   ③聚焦回调延后一轮 runloop 再改
   SwiftUI 状态——话题页聚焦即插入
   过滤覆盖层，同步重建打断 first
   responder 转移，表现为键盘闪退/
   要点第二次；
   ④编辑中 updateUIView 不回写 text，
   防绑定同步触发的重建重置输入框丢焦。
5. 改动行数（diff 对 batch74）：只改
   ShellTopBar.swift 一文件，删除 26 行、
   新增 96 行、净 +70 行（317→387 行），
   净增主因是命中子类与根源注释。
   底栏、推送待补未动，未改 project.yml。

## 验证

本地 xtool 编译通过（代理 127.0.0.1:18080
返回 200，build75.log Build completed、
error 零条，警告既有；copypng 垫片在
PATH，沿用已生成工程，未 commit/push）。
IPA 已复制到
~/workspace/your_files/Swifth-batch75.ipa，
45,487,849 字节。
未验证待真机：三处搜索栏点一次即聚焦
弹键盘（尤其话题页覆盖层插入时）、
三处调起动画是否完全一致、32 号汉字
与 44 搜索框等高观感及中间控件变窄
后取消钮滑入剩余宽度、撤玻璃容器后
右圆钮玻璃观感与顶栏整体观感。
