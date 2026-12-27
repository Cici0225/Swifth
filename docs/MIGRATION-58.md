# batch58 台账（2026-12-26）

未 commit/push。IPA 44,625,614 字节，本地 xtool
编译通过（代理 200、copypng 垫片在 PATH，警告既有）。
参考 youshen2/MeloX（GPL-3.0），代码标注出处。

1. 统一 MeloX 源码公式（不再像素缩放）：
   `UnifiedBoldHeader` 重写——封面宽=屏宽×0.68
   上限 300、圆角 12、阴影黑 0.18 半径 18 y10；
   标题 title2 粗距图 24 横边 24、副 title3 距 8、
   数据 subheadline medium 距 7、操作排距 17
   间距 14（GlassEffectContainer）、圆钮系统
   glass+large 图标框 30、关注 glassProminent
   capsule 最小宽 116 高 30 title3 粗 tint 黑/白
   随底色、整块顶 26 底 22。返回/右上分享+更多
   改系统导航栏工具栏（`unifiedBoldToolbar`，
   toolbarBackground hidden、系统返回钮+玻璃尺寸），
   主页/话题页宿主不再隐藏导航栏、不自绘顶排。
2. 主题/个人记笔记齐全：笔记键进编辑器关联
   author-note/topic-note 存本地；已有笔记在顶栏
   操作排下回显「我的笔记」摘要点按编辑；编辑器
   加删除笔记入口；我的笔记列表作者/主题笔记
   点按进编辑（此前进假帖详情）、左滑编辑/删除、
   显示更新时间，帖子笔记仍进原文。
3. 关注栏改名话题：底栏无障碍名与顶栏大字
   「关注」→「话题」（首页推荐/关注分段不变）。
4. 话题图标透传：话题卡 destination 四平台带
   topic.avatarURL、关注块带 entry.avatarURL，
   经 UnifiedSearchFeedPage/UnifiedForumFeedPage
   进 UnifiedTopicClassPage initialIconURL，首帧
   作 nativeIconURL 真值并落动态缓存共用图片
   缓存；帖子话题卡补图扩四平台（此前只贴吧）。
5. 补充转场残影：主页/话题页不透明底色先行
   （push 旧页不透出）、横滑容器 clipped、顶栏
   去 .id(followTick) 强制重建（只读失效）。
6. 补充横滑跟手：话题页热门/最新同首页推荐/
   关注原生横向分页——scrollID 状态真值、paging
   拖多少跟多少松手吸附、进度隔离盒驱动既定
   长胶囊分段 thumb 同步、点按弹簧滚页不跳页；
   逐帧进度只失效分段胶囊不连带双 feed 重绘。

未验证：全部待真机——源码公式观感与系统工具栏
尺寸、笔记回显/编辑/删除、话题改名、短剧推广
等话题图标首帧、转场残影、横滑跟手与分段同步。
