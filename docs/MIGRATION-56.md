# batch56 台账（2026-12-26）

个人主页+话题类页面改 MeloX 歌单大胆布局，未 commit/push。
IPA 44,125,406 字节，本地 xtool 编译通过（代理 200、
Xcode 27.3 slim 在位，copypng 垫片在 PATH）。

参考：youshen2/MeloX（GPL-3.0）PlaylistDetailContent /
ArtworkAccentColorProvider，取色逻辑改写并在代码标注出处。

1. 新 `App/Unified/UnifiedBoldHeader.swift`：左上返回玻璃
   圆钮深色箭头、右上分享+更多胶囊（复制链接/名称）、
   200 大方图居中圆角24、名称/账号或平台/数据/简介居中、
   笔记圆钮·关注大黑胶囊（已关注灰+勾）·屏蔽圆钮。
2. 底色 MeloX 逻辑：大图缩160、CoreImage 区域平均、
   亮度<0.52 深底否则浅底、文字深浅自动、NSCache 缓存；
   整页背景随 palette。
3. 笔记键复用 UnifiedNoteEditorView/UnifiedLocalStore，
   以 author-note/topic-note 合成帖关联作者/话题，只存本地。
4. 话题页操作排下方大间距（28）长条胶囊热门/最新，
   横滑切换保留；主页下方关注/粉丝列表入口。
5. 上下滑动不收缩：删 AuthorCollapsingHeader、两页
   collapse 状态与跟手插值；底栏常驻、返回手势保留。
6. 四平台统一同一组件，数据口径不变（关注/屏蔽语义、
   同步开关、话题图标来源均未动）。

未验证：全部待真机——大图观感、取色深浅、分享链接
各平台拼法、笔记关联、热门/最新间距、不收缩滚动。
