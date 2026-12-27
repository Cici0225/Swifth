# MIGRATION-76

batch76：以 batch71 为基础编译。当前
batch75 是 72-75 叠加，无 71 源码快照，
按 MIGRATION-72 至 75 台账逐项回退
72-74 改动恢复 71 基线，只留三项。
本地编译通过，未 commit/push。
IPA 45,589,849 字节（约 43.5MB），
比 batch71（45,814,489）少 224,640 字节，
比 batch75（45,487,849）多 102,000 字节。

## 回退项（72-74 全回退）

1. 回退 72 底栏 prominent：ShellRootView
   删 #available(iOS 27) role:.prominent
   分支，恢复 71 的 Tab(role:.search)
   单一写法，回收 minimize 不变。
2. 回退 72 删压暗变长：恢复 71 搜索展开
   ——点搜索栏聚焦，内容区全屏压暗模糊
   （ultraThinMaterial + 黑 0.35，盖历史/
   热搜至底栏下、顶栏不被盖），胶囊
   capsuleExpanded 弹簧变宽，输入法展开；
   点压暗区/提交退出反向，返回保留词
   不调键盘。
3. 回退 72-73 三页原生 UISearchBar 套壳/
   去壳：NativeTopBarSearchBar、
   TopBarSearchBarView、capsuleShell 开关
   全删；话题/我的/搜索恢复 71 等尺寸
   搜索栏（屏宽 38%×44 居中胶囊内
   放大镜 + 输入框），胶囊玻璃壳 +
   0.45 半透衬底恢复。
4. 回退 74 五模块全原生等高长控件：
   NativeTopBarSegmentedControl 全删；
   顶栏恢复 71 一行浮层 ZStack 绝对居中
   38% 胶囊、左汉字、右玻璃圆钮；
   首页推荐/关注、RSS 全部/已读、话题类
   页面热门/最新恢复下划线分段
   TopBarSegmentedCapsule（主题色短下划线
   随 paging progress 1:1 跟手、点按
   弹簧滚页，话题类页恢复玻璃胶囊套壳）。
5. 71 保留项未动：搜索页话题 tab 已删、
   右上过滤 popover、历史胶囊描边、热搜
   双栏前 10（微博/贴吧/知乎/X）、RSS
   横滑切全部已读/纵滑/长按三键未读收藏
   离线缓存/点按进正文、我的页无 RSS 栏。

## 只留三项

6. 搜索页左上返回改汉字「搜索」：
   moduleTopBar(title:"搜索")，71 的原生
   返回按键/onBack/shellSearchBack 无残留
   （UnifiedAuthor/UnifiedTopicClassPage 的
   onBack 是详情返回，无关保留）。
7. 五模块汉字调大等高：左标题 24→32 粗，
   frame 高 44，与中间胶囊/搜索框、右圆钮
   等高观感，五模块同一规格。
8. 三个搜索栏调起统一、修点一次没反应：
   话题搜索话题/我的搜索设置/搜索搜索
   用户和信息同一 TopBarSearchFieldCapsule
   组件，整胶囊点按即聚焦弹键盘、return
   搜索键提交收键盘、清除钮清词，键盘/
   自动大写/纠错一处定死；整行不包
   GlassEffectContainer（吞首点根源），
   胶囊全域 contentShape 点按转发
   FocusState。业务差异只剩就地过滤/
   过滤设置/提交进结果+压暗变宽。

## 行数与残留

9. 五文件对 batch75 合计删除 311 行、
   新增 237 行、净 -74 行（ShellTopBar
   -260/+160、387→269 行；ShellRootView
   -22/+10、190→178 行；HomePage
   -24/+52、1220→1248 行；RSSPages
   -4/+4、1872 行；UnifiedTopicClassPage
   -1/+11、940→950 行）。残留 grep
   （NativeTopBarSegmentedControl/
   NativeTopBarSearchBar/capsuleShell/
   role:.prominent）在 App 零命中。
   底栏其余、推送待补未动，未改
   project.yml。

## 验证

本地 xtool 编译通过（代理 127.0.0.1:18080
返回 200，build76.log Build completed、
error 零条，警告既有；copypng 垫片在
PATH，沿用已生成工程，未 commit/push）。
IPA 已复制到
~/workspace/your_files/Swifth-batch76.ipa，
45,589,849 字节。
未验证待真机：71 基线观感是否如旧
（38% 胶囊居中、下划线跟手、搜索压暗
变宽）、32 号汉字等高、三处搜索栏点
一次即聚焦且调起一致、底栏 role:.search
在 iOS 27.3 的形态、RSS 长按三键。
