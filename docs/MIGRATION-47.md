# batch47 台账（2026-12-26）

本地编译通过，未 commit、未 push。IPA 42,226,466 字节（约40.3MB）`~/workspace/your_files/Swifth-batch47.ipa`。构建前核验代理 127.0.0.1:18080 正常（example.com 经代理 200）、beta Xcode 组件在位。构建警告两条为既有（shortcutItem 弃用、hasCustomSplash Sendable），非本批引入。

琦琦确认：RSS 长按一键已读、悬浮栏位置已解决（本批不改，仅记录）。

1. 关注页编辑模式替代私信（`HomePage.swift`/`FollowSearchPages.swift`/`UnifiedAuthor.swift`）：顶栏右圆钮信封改编辑（pencil，编辑中变 checkmark 完成），删私信占位 sheet；作者主页私信入口去掉（sendDirectMessage 底层留置）。点编辑后微博话题/贴吧/知乎问题/X 标签双列块进入抖动模式（±1.1° 旋转、相位错开、尊重减少动态效果），每块右上角红色圆形「－」徽标，点弹确认框写清删哪个：贴吧取消关注吧真接口、知乎取消关注问题真接口（条目新增 questionID 字段透传，旧快照无 id 时本地兜底或如实报错）、微博话题/X 标签删本地关注；删后块消失、同步预载仓与落盘快照防复活。抖动中点块开编辑 sheet：PhotosPicker 换头图（存 Application Support 文件）、备注改名（UserDefaults，空=恢复原名）、恢复默认头图/备注；备注头图只存本机按平台+条目 id，关注页与本地搜索显示/匹配同步用备注名。点完成或点空白退出抖动。顶栏收缩/双击刷新/胶囊搜索未动。
2. X 文章识别（`XWebAPI.swift`/`WeiboModels.swift`/`WeiboLiveCoreService.swift`/`XProvider.swift`/`UnifiedModel.swift`/`UnifiedCard.swift`/`UnifiedDetailScaffold.swift`/`UnifiedActions.swift`）：此前无解析。防御式多路径解析 GraphQL article.article_results.result（title/preview_text/cover_media/content_state DraftJS 块+entityMap 图片实体、媒体 id 递归收集兜底）、card binding_values、entities /i/article/ 链接。统一模型新增 UnifiedArticleRef；信息流/引用卡显封面+标题+摘要，详情全文走 bodyBlocks（文字/图片混排、标题单显、翻译/收藏/离线/计数同普通帖），拿不到全文详情显标题摘要封面+「打开原文」半屏系统浏览器，不编造正文。正文内文章链接 token 去掉防与文章卡重复；详情合并保留 feed 文章真值。
3. 搜索返回规则（`HomePage.swift`/`FollowSearchPages.swift`）：全局搜索结果返回重开搜索栏并保留提交词可改词再搜；热榜/话题/搜索历史点词进结果时记待返回词，返回搜索页重开搜索栏保留该词；退出搜索栏（点空白）清空搜索内容，再进入从空白开始。搜索二次点按 presentation、过滤多选、搜索历史未动。
4. 世界常用语言翻译识别补充（`UnifiedTranslation.swift`/`README.md`）：检测器补希腊/希伯来/阿拉伯/叙利亚/天城文/孟加拉/旁遮普/古吉拉特/奥里亚/泰米尔/泰卢固/卡纳达/马拉雅拉姆/僧伽罗/泰文/老挝/藏文/缅甸/格鲁吉亚/亚美尼亚/高棉/蒙古/埃塞俄比亚等常用脚本（另拉丁扩展/西里尔补充/半角假名），阈值同前（正文 >=8 且多于汉字、评论 >=3、假名直接触发、排除链接与 @ 串）防中文误判；DeepL/系统不支持语种失败按钮如实提示。README 功能缺失删翻译检测范围一条，贴吧私信一条改为私信功能整体不做，保留我的页全平台一条。
5. 详情字号选择（`UnifiedComponents.swift`/`UnifiedDetailScaffold.swift`/`UnifiedComment.swift`）：悬浮栏新增 textformat.size 按钮（记笔记/点赞/评论/收藏/字号/离线同栏，记笔记弹性收缩不重叠，悬浮栏高度/下沿不变），原生 Menu 四档小14pt/标准16pt/大18pt/特大20pt，当前档打勾；默认标准=现字号不改变排版；选择持久保存本机（detail.fontScale），详情正文/译文/标题与评论用户名/正文/时间按比例调整，楼中楼同口径。

风险：全部未真机验证——抖动/删除真接口（贴吧/知乎）/换头图备注、X 文章真实形状（无样本，全文块与封面字段为防御式多路径，拿不到全文走原文链接兜底）、搜索返回重开时机、印地语等触发翻译与 DeepL 实际译文、字号菜单与悬浮栏挤压。
