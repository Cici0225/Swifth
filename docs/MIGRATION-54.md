# MIGRATION-54

本地编译，未 commit、未 push。IPA 44,006,846 字节。
构建前代理转发正常（127.0.0.1:18080，example.com
200），beta Xcode 组件在位（27.3 slim）。首轮因
知乎表情 PNG 入包触发 slim 组件缺 copypng 失败，
加 ~/workspace/xtool/bin/copypng 复制垫片后通过；
警告为既有。知乎表情 56 PNG 已 fetch-assets
拉取并核验进 IPA（包根平铺+mapping）。

## 清单（7 项，batch53 验收反馈）

1. **长图**：普通竖图真实比例锁框+高封顶 450
   （信息流）/520（详情），封顶收窄居中不裁边；
   超长图（高宽比>2.5）才满宽顶部裁切+长图
   标记+全屏滚动；无宽高单图图到后校正框比例
   一次（内存缓存首帧即用）；宽图钳制不动。
   落点 UnifiedImage/UnifiedDetailScaffold。
2. **话题图标三处**（X 首图不动）：微博
   object.image.url 是超话拼图封面，改头像类
   字段防御多键优先，超话只有拼图宁缺显 #，
   形状记 devLog 待真机核对字段；贴吧吧图标/
   帖子/关注从帖子话题卡透传（此前只查已关注
   吧）；知乎首图 media+bodyBlocks 都找、帖数
   变化重取（此前时序漏触发）。
3. **RSS 头像**：只用源提供的图（channel
   image/itunes:image/webfeeds/logo/icon/media
   频道级），不猜 favicon；每次打开应用刷新
   抓取更新；图标缓存 record 接线（此前从未
   调用，详情读不到）；无图首字色块。
4. **Space 进度条**：纯音频自带播放器——进度
   条+已播/总时长+拖动定位+播放暂停；直播/
   时长未知显直播状态。落点 UnifiedImage
   UnifiedAudioPlayerView，Space 卡 audioOnly。
5. **知乎表情**：统一层接 emoji_mapping 包根
   映射，[蹲][大哭] 等 56 个行内图，信息流/
   详情/评论同组件，复制保留原文；PNG 本地
   fetch 拉取进包核验。
6. **编辑图标**：铅笔换 slider.horizontal.3。
7. **搜索返回**：删热榜/话题/历史待返回词机制
   （误触发根源）；只真搜索结果返回重开搜索栏
   保留词且不调键盘，主动点搜索图标才聚焦。

## 未验证（待真机）

全部待真机：长图/竖图比例与卡高、微博超话
图标字段是否命中（devLog shape 可查）、贴吧
图标数据、知乎首图、RSS 两源头像、Space
进度拖动、知乎表情出图、编辑图标、搜索返回。
