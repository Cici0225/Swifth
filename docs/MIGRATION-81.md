# MIGRATION-81

batch81：以 batch80 为基础。反馈：导入
football.opml（足球信息站空间生成）选择页
空白、导入 0 个。本地编译通过，未
commit/push。IPA 45,983,542 字节，比 batch80
（45,941,750）多 41,792 字节。

## 带数字清单

1. 排查结论：解析不是 0 条。两条入口（应用内
   选择器、分享菜单外部打开）都对空解析做了
   拦截、空时不弹选择页；真机选择页弹出了
   却空白，说明条目已解析、sheet 拿到的却是
   旧的空 entries。根因是 sheet(isPresented:)
   内容捕获独立 @State entries，呈现时捕获到
   更新前的空数组（ViewModifier 内 @State 与
   fullScreenCover 关闭叠加时序）。
   Linux Swift 实测解析器：虎扑分类 OPML
   6 条、文件夹/标题/&amp; 解码正确。
2. 呈现改原子传数据：新增 OPMLImportPayload
   （Identifiable，携带 entries），应用内导入
   与外部打开两处都改 sheet(item:)，条目随
   呈现一起交给选择页，不再有捕获旧空数组
   的窗口；每次导入新 payload、选择页全新
   实例，默认勾选重新计算。
3. 解析兜底：XMLParser 中途报错不再整份丢弃
   （原 guard parse() else return []）；报错
   或 0 条时走正则兜底抽 outline 的
   text/title 与 xmlUrl/feedUrl/url 属性，
   单引号属性、未转义 &、实体手动解码都
   处理，兜底条数不少于已收集时用兜底
   （防实体误读截断/改写 URL）。实测构造
   坏 OPML（未转义 &、单引号、url 属性）
   兜底得 3 条且 URL 完整；标准 OPML 仍
   走 XMLParser 保留文件夹层级，6 条不变。
4. 选择页空状态：entries 为空时显示
   ContentUnavailableView「没有可导入的订阅」
   说明，不再整页空白无解释。
5. 改动两文件：App/Pages/RSSPages.swift、
   App/SwifthApp.swift。构建 build81.log
   Build completed、error 零条，IPA zip
   校验通过（107 项，testzip 无损坏）。

## 未验证待真机

装 batch81 导入 football.opml：选择页是否
列出 11 个分类源并默认勾选、导入成功数；
分享菜单用 Swifth 打开 OPML 同样直达
非空选择页。
