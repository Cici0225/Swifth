# MIGRATION-79

batch79：以 batch78（1.0.0 本地提交 1ad034c）
为基础。两项反馈：OPML 导入没做全、进入
文件夹没有选择选项；信息流图片全屏没有
双击放大和跟随手指缩放。本地编译通过，
未 commit/push。
IPA 45,882,705 字节（约 43.8MB），
比 batch78（45,597,241）多 285,464 字节。

## 带数字清单

1. OPML 文件可选：Info.plist 新增
   UTImportedTypeDeclarations 声明
   org.opml.opml（conforms public.xml、
   扩展名 opml、MIME text/x-opml），
   代码 UTType.opml 同步；两处导入入口
   fileImporter 类型改 [.opml, .xml,
   .plainText]（原 .xml/.plainText/.data，
   .opml 在文件选择器进文件夹后灰色
   不可选）。IPA 内 Info.plist 已核验
   声明在包内。
2. OPML 结构化解析：删正则抽 xmlUrl 的
   opmlFeedURLs（标题/文件夹/htmlUrl 全丢、
   实体不解码），改系统 XMLParser 解析
   outline 层级——无 xmlUrl 是文件夹
   （嵌套路径「/」连接）、有 xmlUrl 是订阅
   （标题 title/text、站点 htmlUrl），
   同 xmlUrl 去重。Linux Swift 实测：
   足球/英超 嵌套、&amp; 实体、根目录源
   三条解析正确。
3. 导入选择页：选文件后不直接全量导入，
   出选择页按文件夹分组，每条单独勾选、
   每组全选整组/取消整组、顶部全选，
   已订阅标注「已订阅」默认不勾且不可选；
   导入按钮带选中数，结果汇总已导入/
   跳过已存在/失败（含失败原因）如实
   报告。RSS 页与订阅管理两入口共用
   rssOPMLImporter 修饰符，原两份重复
   fileImporter 代码删除。
4. 文件夹落盘与管理：RSSFeedRecord 新增
   folder 可选字段（旧存档兼容），导入
   保留文件夹与 OPML 标题为订阅名；
   订阅管理按文件夹分组显示（未分组
   在后）；添加/编辑表单新增文件夹字段。
5. OPML 导出做全：按文件夹嵌套 outline
   还原分组，带 htmlUrl，属性值完整
   XML 转义（& < > "，原只转义引号）；
   导出文件类型改 .opml。
6. 图片全屏原生缩放：UnifiedBrowserImagePage
   改系统 UIScrollView（SwiftUI 无原生捏合
   缩放容器，UIScrollView 是系统方案，
   登记理由）——双指跟手捏合（1–4 倍、
   边界回弹）、双击定点放大 2.5 倍/再
   双击还原、放大后拖动平移；超长图
   满宽纵滚口径不变（batch53）且同样
   可捏合。缩略图垫底、原图换上走统一
   图片管线不变。
7. 手势共存：单击退出改 UIKit 单击识别器
   等双击判定失败才触发（不误退）；长按
   保存钮出在手指处不变（UIKit 长按拿
   坐标）；放大中或长图纵滚时上下拖归
   图片平移/滚动，不触发拖拽退出
   （zoomedPages 按页记录）；横向翻页、
   关闭钮、页码不变。
8. 改动三文件：App/Pages/RSSPages.swift、
   App/Unified/UnifiedImage.swift、
   App/Info.plist；未改 project.yml，
   沿用已生成工程。推送待补未动。

## 未验证待真机

文件选择器里 .opml 是否可选、选择页勾选
与整组全选、导入虎扑分类 OPML 后文件夹
分组显示；全屏图双击放大位置、双指跟手
缩放、放大后平移与横向翻页冲突、单击
退出延迟感（等双击判定）、长图纵滚与
拖拽退出互斥。
构建：中转代理重启返回 200，Xcode 组件
slim 重装后 build79.log Build completed、
error 零条，警告既有。
