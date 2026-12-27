# batch57 台账（2026-12-26）

未 commit/push。IPA 44,487,966 字节，本地 xtool 编译
通过（代理 200、copypng 垫片在 PATH）。
参考 youshen2/MeloX（GPL-3.0），代码标注出处。

1. 大胆布局尺寸按 MeloX 截图实测（420pt 基准等比
   缩放钳制 0.85–1.1）：返回 46×47 左距 19、右上
   胶囊 106×47、大图 287 居中距上排 33、标题 22
   距图 23、副行 20 距 6、数据 15 距 7、操作排
   圆钮 63、关注胶囊 158×63、间距 11、左右留 57、
   距数据 16。`UnifiedBoldHeader` 重写。
2. 底色三层（MeloX MusicCollectionArtworkBackdrop）：
   平均色混底（亮度<0.52 深底×0.38+深灰，否则浅底
   ×0.30+近白 0.94）+模糊图 0.22（高斯半径 18）+
   渐变罩（深黑 0.08→0.40/浅白 0.06→0.30），
   `UnifiedArtworkBackdrop` 共用；详情取顶部媒体首图
   （次视频封面/文章封面/头像，无图默认底），主页
   头像、话题图标；整页 colorScheme 随底色，卡片/
   评论 system 色随 scheme 不白块断层。
3. 主页/话题顶栏进 feed 滚动容器随页面正常滑动
   （`UnifiedFeedView.header` 注入+背景透传），
   不固定、不收缩；热门/最新胶囊在话题顶栏内随滚。
4. 关注胶囊加图标（person.badge.plus/已关注勾），
   笔记圆钮去图标只留文字。
5. RSS 知乎日报头像：真因站点 shortcut icon 为
   http://static.daily.zhihu.com/favicon.ico，该子域
   https 连不上（实测 000），升 https 恒色块；
   daily.zhihu.com/favicon.ico https 实测 200。
   改候选链逐个验证（feed 图→站点 og/apple-touch/
   icon link 全量→站点根 favicon→feed 域根 favicon，
   GET 200 且 CGImageSource 可解码才用），虎扑首个
   候选即过行为不变。
6. 热榜/话题挪搜索栏展开层下方（分段+过滤+榜单
   面板，点词进搜索流并收起）；搜索页平时只显
   搜索历史，顶栏长胶囊/圆钮点按展开搜索。
7. 两个过滤按钮不应用主题色：图标中性 primary，
   popover 开关/完成钮 tint 中性。

未验证：全部待真机——实测尺寸观感、三层底深浅与
长文对比、顶栏随滚手感、知乎日报头像、展开层
热榜/话题与键盘遮挡、过滤钮颜色。
