# MIGRATION-40（视频钮/数据包/搜索预载闪退/主页/外观/桌面菜单/@跳主页）

本地编译通过（exit 0），未 commit、未 push。
IPA `xtool/Swifth.ipa` 37,228,256 字节（约 35.5MB）。
原生优先、统一层、底栏常驻不变。代理在位，
Xcode 组件本轮未消失。警告：launchOptions
shortcutItem iOS 26 已弃用（冷启桌面菜单走
performActionFor 兜底，见风险）。

## 修复清单

1. **视频全屏两钮**：保存/SenPlayer 从右上移到底部
   右侧原生控件上方独立层（zIndex 10、44pt 命中面、
   contentShape 定形、下边距 96 避进度/静音控件），
   不再与静音键重叠、点按不被播放器控件层吞。
2. **隐私数据包**：新 `UnifiedDataArchive`——导出
   所有数据到 ZIP 压缩包（defaults.plist 全部
   UserDefaults 持久域 + Application Support/
   Documents 全部文件，笔记/离线/账号缓存/开屏图/
   快照全含；图片缓存属 Caches 不入包），ZIP stored
   格式自写自读不引第三方库，ShareLink 分享保存；
   从压缩包导入恢复（fileImporter 选包，覆盖同名、
   防路径穿越，完成后提示重启生效）。页脚明示
   包含账号相关信息需妥善保管。
3. **搜索页预载**：新 `SearchPreloadStore`，进应用
   即加载（开屏期间与关注预载并行），内存+落盘
   快照首帧直显，进搜索页不再现拉。
4. **点热搜闪退/话题加载失败**：根因三处——条目
   Identifiable id 可重复（同词上榜）ForEach 重复
   id；点按同帧 simultaneousGesture 改历史状态与
   导航抢帧；热榜/话题两页各拉一遍互相取消/限流，
   刷新失败整页覆盖成「话题加载失败」。改：ForEach
   下标 id、历史改目的地出现时记、两页共用预载仓
   单飞、失败/取消分区保留旧好数据不覆盖、条目
   按 id 去重。
5. **搜索钮/顶栏模糊**：底栏去掉 role:.search 系统
   液态玻璃搜索钮，改与前三项同规格普通 Tab 图标；
   moduleTopBar 新增 blurred 参数，搜索 presentation
   时顶栏与整页同帧收缩 0.92+模糊 14（此前顶栏在
   safeAreaBar 独立层没被模糊）。
6. **个人主页**：收缩头像再右移 16（顶行间距
   16→32，量图重叠约 8pt、留 8pt 安全距）；信息区
   去掉面色渐变底，按首页顶栏方案控件底下无底
   完全透明、渐隐交 soft scroll edge、控件各自玻璃。
7. **外观**：分段控件行去 List 分组底与内边距，
   不再胶囊套胶囊；新 `unifiedAppearance()` 修饰
   在设置 sheet 内层再绑 preferredColorScheme+tint，
   黑/白/跟随系统切换当前界面即时跟随。
8. **桌面上下文菜单**：AppDelegate 动态
   shortcutItems 四项聚合/微博/贴吧/知乎配图标
   （聚合 square.grid.2x2 同现聚合钮、微博 at、
   贴吧 bubble.left.and.bubble.right、知乎
   questionmark.bubble；本地无原 Swift 仓可核对
   原图标，如与原项目不一致待琦琦指出再换），
   点按回首页并直达对应平台（冷/热启统一
   ShortcutRouter 落待处理项+通知消费）。
9. **@跳主页**：信息流卡片（含引用）与详情正文
   @用户名带 swifth-mention:// 链接，宿主拦截进
   解析页——平台搜索找同名/同 handle 作者直达
   统一主页，找不到列候选/如实空态不编造。

## 风险

- 全部未真机验证：视频钮命中、数据包导出导入
  （ZIP stored 自写格式，系统文件 App 应可打开）、
  搜索预载/闪退修复、顶栏模糊、主页间距与透明底、
  外观跟随、桌面菜单、@解析。
- 桌面菜单冷启 launchOptions.shortcutItem iOS 26
  弃用警告，系统通常仍回调 performActionFor；
  若冷启点菜单只进首页未切平台，需改 UIScene
  ConnectionOptions 路线。
- 搜索钮改普通 Tab 后选中态仍随全局主题色
  （与前三项一致）；如要求搜索钮选中也不带
  主题色，需单独处理底栏 tint。
- @解析靠平台搜索结果作者匹配，搜索未返回该
  用户时只能列候选/空态；评论区 @ 未接（无平台
  上下文传入），本批只信息流+详情正文。
- 导入覆盖 defaults 后部分已加载状态需重启
  应用才完全生效，页内已明示。
