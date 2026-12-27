# MIGRATION-50

batch50：微博/贴吧表情行内图片、信息卡三键
参考酷安调大。本地 xtool 编译通过，未
commit、未 push。IPA 42,818,034 字节
（约 40.8MB），
`~/workspace/your_files/Swifth-batch50.ipa`。
构建前代理与 beta Xcode 组件均消失，已重启
proxy-forward（example.com 200）并从本地
Xcode_27.3.xip 重装 slim（27.3）恢复；
警告 5 条为既有。首轮编译 4 处 NSLock 异步
上下文错误，已抽同步 helper 修复后通过。

## 带数字清单

1. **微博/贴吧表情**：改了什么——新
   `App/Unified/UnifiedEmoticon.swift` 统一
   表情存储/解析：微博官方映射
   https://h5.sinaimg.cn/m/emoticon/all.json
   （2026-12-26 实测结构：名称->{class,
   source,group}，source 协议相对 URL，共
   308 个）拉取缓存本机 Caches、24 小时
   刷新、失败 1 小时内不重试，内置 80 余
   常用表情兜底（地址取自官方表实测值，
   含 doge/泪/笑cry/二哈/喵喵）；贴吧名称
   ->image_emoticonN 与 TiebaEmoticon 同源
   同值，图片 tb2.bdstatic.com 规则出图。
   `RichTextSegment.emoticon` 改带图片 URL
   （text 保留 [表情] 原文，自定义 Codable
   保旧快照解码）。展开在 RichTextView
   渲染前做，只替换已知表情名（微博 [名]、
   贴吧 [名]/#(名)/(#名)），普通方括号
   不误伤，旧收藏/浏览快照纯文本代码同样
   生效；行内图 Text(Image) 拼接、边长约
   字号 1.15 倍、基线下沉对齐，走统一
   图片管线预载，未到/失败回落 [表情]
   文字。信息流卡/引用/热评（改走富文本
   传平台）/详情正文与正文块/评论/楼中楼
   统一生效。plainText 保留原文，复制全文
   不丢；翻译切段保护已知表情代码不送译、
   检测清洗去表情代码不误判外文。为什么——
   此前微博 [表情] 未解析当文字，贴吧只转
   「[滑稽]」文字不出图。
2. **三键调大**：UnifiedActionBar 图标
   footnote 13 改 20pt、数字 17pt、行高
   44 改 48，间距 5 改 6；评论/点赞
   （知乎赞同）/收藏统一，激活色不变。
   该组件仅信息卡使用，详情悬浮栏独立
   组件未动。

未验证：全部未真机验证——微博远程映射
拉取与缓存、表情图行内基线/大小观感、
贴吧表情出图、热评/引用/收藏旧快照
表情、三键新尺寸观感。
