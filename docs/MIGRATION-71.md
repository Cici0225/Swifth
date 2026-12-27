# MIGRATION-71

batch71：搜索页胶囊改等尺寸搜索栏、删话题
tab、右上改过滤、搜索展开压暗模糊动画；
追加 RSS 长按三键手势。本地编译通过，
未 commit/push。IPA 45,814,489 字节
（约 43.7MB）。

## 带数字清单

1. 居中搜索栏：原热榜/话题切换胶囊改为
   等尺寸搜索栏（屏宽 38%×44，同胶囊
   规格），左原生返回保留，右上原搜索
   圆钮改平台过滤按钮（popover 多选，
   默认微博/贴吧/知乎、不勾 X，至少留一）。
   顶栏下常驻 UISearchBar+筛选第二行删除，
   NativeSearchBar 结构体整删。
2. 搜索展开动画：点搜索栏聚焦，内容区
   全屏压暗模糊（ultraThinMaterial 模糊 +
   黑 0.35 压暗，盖历史/热搜至底栏下，
   顶栏不被盖），搜索栏弹簧展开变宽至
   左右圆钮之间（moduleTopBar 新增
   capsuleExpanded，其余模块恒 false），
   输入法展开；点压暗区/展开中点返回/
   提交退出反向收起，返回保留词不调键盘。
3. 删搜索页话题所有相关代码：话题 tab、
   mode 状态、SearchContentView 的 mode/
   单列榜/单平台续刷 revealCount、预载仓
   topicSections 与话题榜构造（含知乎
   surfaceFeed 热榜问题拉取）、旧快照键
   改 search.hot.snapshot.v2 只存热榜。
   常驻保留：历史胶囊描边、热搜双栏前 10
   （微博/贴吧/知乎/X 左 1-5 右 6-10，
   不受过滤裁剪）。
4. RSS 手势（追加定案）：横滑切全部/已读
   （原生分页容器跟手）、纵滑列表、长按
   文章行弹三键未读/收藏/离线缓存
   （contextMenu，未读标未读、收藏切换
   星标、离线缓存同旧逻辑，均有 toast）、
   点按进正文。撤右缘 64pt swipeActions
   三键、右缘手势、锁分页 pagingLocked
   （含 TopBarModeContainer 参数）。
   单订阅页文章行同长按三键；订阅管理页
   左滑编辑/删除保留（与文章行无关）。
   文章行删除键随 swipeActions 一并撤掉。
5. 删代码行数（diff 对 batch70）：四文件
   合计删除 362 行、新增 146 行、净 -218 行
   （HomePage -102/+69、FollowSearchPages
   -190/+35、ShellTopBar -3/+20、RSSPages
   -67/+22）。残留 grep：topicSections/
   热门话题/hotDoubleColumn/NativeSearchBar/
   onEdgeSwipe/pagingLocked 在 App 零命中
   （仅详情脚手架一处「热榜/话题流」注释，
   与搜索话题 tab 无关；关注页标题「话题」
   是底栏模块名，保留）。

## 验证

本地 xtool 编译通过（代理 200，build71.log
Build completed，警告既有；首次构建缺
copypng 垫片 PATH 失败，补
~/workspace/xtool/bin 后成功；沿用已生成
工程，未改 project.yml）。
未验证待真机：搜索栏等尺寸观感、展开
变宽与压暗模糊动画、键盘进出、点压暗
退出、过滤 popover 位置、历史/双栏保留、
RSS 横滑切页与长按三键是否误触纵滚/点按。
