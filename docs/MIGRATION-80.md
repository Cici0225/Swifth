# MIGRATION-80

batch80：以 batch79 为基础。反馈：football.opml
在文件选择器里亮着但点选不了；追加需求：
选择 OPML 格式时出现在分享菜单里，Swifth
注册为 OPML 打开方式。本地编译通过，未
commit/push。IPA 45,941,750 字节，比 batch79
（45,882,705）多 59,045 字节。

## 带数字清单

1. 根因判断：batch79 声明已进包、文件在选择器
   里高亮，说明类型匹配；点选无反应是 SwiftUI
   fileImporter 对导入型 UTType
   （org.opml.opml）与文件提供方类型不一致时
   只高亮不回调，加上 fileImporter 关闭与导入
   选择 sheet 同帧呈现竞态，选择页可能被吞。
2. 选择器换系统原生 UIDocumentPickerViewController
   （UIViewControllerRepresentable，asCopy 复制
   进沙盒），类型放宽 .item 保证任何文件可点，
   回调按扩展名（opml/xml/txt）校验，非 OPML
   明确提示；选择页等选择器关闭 0.45 秒后再弹。
   RSS 页与订阅管理两入口共用 rssOPMLImporter。
3. 注册 OPML 打开方式：Info.plist 新增
   CFBundleDocumentTypes（org.opml.opml，
   Viewer，LSHandlerRank Alternate）与
   LSSupportsOpeningDocumentsInPlace，分享菜单/
   文件 App「用 Swifth 打开」会出现；IPA 内
   Info.plist 已核验两项与 UTImportedTypeDeclarations
   都在包内。
4. 外部文件处理：SwifthApp 根 onOpenURL 读
   .opml/.xml 文件（安全作用域），parseOPML
   解析后弹 batch79 导入选择页勾选导入；
   冷启动点开文件同样走此路（开屏自动收起）。

## 未验证待真机

选择器里点 football.opml 是否进入选择页；
分享菜单/长按文件是否出现 Swifth、用 Swifth
打开是否直达选择页并导入成功。构建：
build80.log Build completed，error 零条。
