# MIGRATION-44 — 过滤菜单/搜索留右/RSS 图文/长按已读/推送五条/翻译/X 搜索

本地整批，未 commit、未 push。原生优先、统一层、底栏常驻。

## 修复清单（带数字）

1. **过滤菜单连续勾选不关**：搜索页两个平台过滤（热榜/话题、搜索结果）由原生 Menu 改原生 popover（紧凑尺寸强制 popover 形态），Toggle 勾选/取消不关闭，可连续多选，点空白或「完成」收起；默认勾微博/贴吧/知乎、不勾 X、至少保留一个口径不变。
2. **五底栏搜索留右**：恢复搜索 Tab 的 `role: .search`。普通 Tab 在底栏收缩（minimize）后只剩选中项在左，只有系统搜索钮收缩态独立留在右，这是唯一原生方案；代价是 batch40 去掉的系统玻璃搜索圆钮随之回来（留右优先于去玻璃）。
3. **RSS 图真实比例锁框 fit 高清**：解析层多图候选取高清（media:content/enclosure 按声明宽比较，media:thumbnail 不再后到顶掉大图）；正文 img 解析 srcset 取最大档、data-src 懒加载兜底、width/height 声明透传、1x1 追踪像素跳过；头图宽高存文章记录（可选字段旧存档兼容）并透传统一媒体。详情无声明宽高时图片 fit 不裁切，图到后按真实像素比例校正锁框一次；比例钳制放宽 0.6–2.2（长方形/竖图不再被 0.75 下限裁切拉糊）。已存旧文章无宽高，靠图到校正；刷新订阅后新文章带声明宽高首帧即真比例。
4. **文字限宽断行 + 悬浮栏 safeAreaInset**：详情内容列宽度锁死容器宽（GeometryReader 锁宽，RSS 大图固有宽不再撑爆整页致文字左右被裁、悬浮栏错位）；标题/译文 fixedSize 纵向、限宽左对齐强制换行（正文 RichText 已有同口径）；底部悬浮栏由 overlay 绝对定位改 `safeAreaInset(edge: .bottom)`，系统预留底部空间、安全区自动避让，宽度锁满容器。代价：悬浮栏下沿不再与底栏下沿像素对齐（batch30 overlay 口径让位于 safeAreaInset），待真机看位置。
5. **顶栏未读/全部长按一键已读**：RSS 顶栏右圆钮点按切换全部/未读不变，长按 0.5 秒一键已读（近七天范围内，与页面口径一致），完成弹提示标了几篇/没有未读。
6. **推送五平台各一条 + 可加时间**：通知设置可添加多个推送时间（左滑删，至少保留一个，旧单时间自动迁移）；每个时间一条每日重复本地推送，内容为微博/贴吧/知乎/X 热榜首条 + RSS 最新未读共五条，抓不到如实写「暂无热门/暂无未读/尚未添加订阅」不编造。内容在启动、改设置、后台刷新（BGAppRefreshTask，`fetch` 后台模式 + permitted identifier 已核验进包 Info.plist）时抓取重排；后台刷新由系统调度不保证准点更新内容，通知本身按设定时间发。
7. **自动翻译失败查实际代码**：batch43 已修目标语言写死问题；本批查实际代码再补三处——①自动翻译开时信息流多张外文卡同时起 TranslationSession 并 prepareTranslation，系统下载确认只有一个界面、互相冲突整批失败（语言包已下载仍全失败的原因之一），改全局串行门逐个排队翻译；②源语言识别前去掉链接/@/话题标签噪声，防 X 帖误判源语言致配对不支持；③prepare/翻译失败记诊断日志（错误原文+源/目标语言，设置说明区诊断日志可复制发出），真机仍失败可定位。首次仍可能弹系统语言包下载确认（prepareTranslation 原生界面）。
8. **X 搜索 404**：SearchTimeline 改走网页端实际通道 `x.com/i/api/graphql` POST（此前 api.x.com GET 通道该 operation 已 404）；404/422/500 时自愈拉 twitter-openapi placeholder 新规格重试（queryId 相同但 features 变也算更新，此前同 id 直接放弃），仍失败换另一通道再试，不直接把 404 抛给用户。读操作 POST 不再被写操作「结果未确认」文案掩盖真错误。

## 验证

- 本地 xtool 编译通过（exit 0），IPA 40,959,042 字节（约 39.1MB），复制为 your_files/Swifth-batch44.ipa，未 commit、未 push。本轮 Xcode 组件又消失，已用本地 Xcode_27.3.xip slim 重装恢复；代理转发在位。
- 已核验 IPA 内 Info.plist 含 `UIBackgroundModes=[audio, fetch]` 与 `BGTaskSchedulerPermittedIdentifiers=[com.cici0225.swifth.hotrefresh]`（INFOPLIST_KEY 数组值会被 xtool 丢弃，改 project.yml 显式 info 属性生成 App/Info.plist）。
- 未真机验证：popover 过滤形态、搜索钮留右与玻璃圆钮、RSS 图比例/清晰度、详情限宽与悬浮栏新位置、长按一键已读、推送内容与后台刷新、翻译串行后是否成功、X 搜索新通道。
