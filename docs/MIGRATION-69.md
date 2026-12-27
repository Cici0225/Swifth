# MIGRATION-69

batch69：RSS 横滑残影/顶栏统一/原生三键 +
我的页剔除 RSS 栏 + 搜索常驻页真改。
本地编译通过，未 commit/push。
IPA 46,106,057 字节（约 44.0MB）。

## 带数字清单（逐项对照）

1. RSS 横滑重叠残影：撤 batch68 自绘
   GeometryReader+HStack 双 List offset 跟手，
   改首页同款原生横向分页容器
   TopBarModeContainer（ScrollView paging
   跟手吸附、onScrollGeometry progress 同源
   驱动顶栏下划线）。点击胶囊切换保留
   （selection 同步分页滚动）。
2. RSS 顶栏跟随主页样式：与首页共用
   TopBarModeContainer + moduleTopBar 同一
   规格（左 RSS 大字、中间屏宽 38% 胶囊
   全部/已读下划线、右更多圆钮、系统
   scrollEdge soft 模糊），不再自绘容器。
3. 右滑三键原生：撤自绘色块三键/reveal
   手势，改原生 swipeActions（已读蓝/
   离线缓存绿/删除红，iOS 26 系统胶囊
   样式）。只有从行最右侧 64pt 内起滑才
   锁横向分页出三键（松手 0.35s 解锁），
   其余位置横滑由分页容器切全部/已读跟手。
   单订阅页同原生三键、无分页可锁。
4. 剔除我的页 RSS 订阅栏：删 MyPage 的
   RSS 订阅 NavigationLink 行；订阅管理
   只在 RSS 页右上更多菜单。相关空态/
   登录宿主文案同步改指更多菜单，
   「我的 RSS 订阅栏」残留引用清零
   （仅台账注释保留 batch69 说明）。
5. 搜索常驻页真正改：左上角原「搜索」
   汉字换原生返回按键（chevron 玻璃圆钮，
   点按回首页 tab，shellSearchBack 通知）；
   中间热榜/话题胶囊、右搜索圆钮不变。
   常驻热榜改双栏（此前只展开层双栏、
   常驻单栏原样是「没改」根源）：微博/
   贴吧/知乎/X 顺序、每平台双栏左 1-5
   右 6-10 前 10，胶囊描边搜索历史在
   热榜上方；话题页保持单列话题榜。
6. 搜索展开：点右搜索圆钮原地展开压暗
   （0.45）淡入上移缩放、退出反向收回
   并收键盘；顶部原生 UISearchBar+右侧
   筛选钮，下面胶囊描边历史，下面热搜
   双栏前 10；展开自动弹键盘，取消双击
   （batch66 已删）保留。
7. 底栏搜索与其他断开：Tab(role:.search)
   系统独立搜索圆钮原样，tabBarMinimize
   Behavior(.onScrollDown) 回收动画不变；
   底栏其余未动。推送待补（连推四条、
   长按闪退）不修。

## 验证

本地 xtool 编译通过（代理 200，build69.log
Build completed，警告既有）。未验证待真机：
RSS 分页跟手无残影、右缘 64pt 锁分页与
原生三键手势仲裁（其余位置是否误出三键）、
顶栏与主页一致观感、搜索返回键回首页、
常驻双栏热搜、展开压暗动画与键盘、底栏
搜索回收动画。
