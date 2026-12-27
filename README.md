# Swifth

贴吧 / 知乎 / 微博 / X / RSS 五模块自用 iOS App（版本 1.0.0，构建 2），对照 `Cici0225/Swift`
逐行核对重写：规范 / 有用 / 同类功能统一写法，控件尽可能用
Swift 6 原生液态玻璃（iOS 26）。

- Bundle ID：`come.swifth.com`（模块
  `come.swifth.com.tieba` / `.zhihu` / `.weibo`）。
  新 ID 意味着四平台需重新登录，旧 Swift 数据不迁移。
- 显示名：Swifth；App 模块名 `SwifthApp`。
- 构建真相源：`project.yml`（XcodeGen），全 target Swift 6 语言模式，
  iOS 26.0 起，iPhone + iPad，zh-Hans，主题跟随系统。
- 唯一 SPM 依赖：SwiftProtobuf 1.38.1（exactVersion，Apache-2.0）。

## 现状（1.0.0，batch78）

四平台信息流、详情、评论、关注、搜索、话题类页面、个人主页、
收藏/屏蔽/浏览记录/笔记/离线缓存与 RSS 阅读已落地；统一层
`App/Unified/` 为卡片、列表、详情、评论等同类功能的唯一实现，
平台模块只注入数据。底栏五模块：首页 / 话题 / RSS / 我的 / 搜索。
逐批核对台账见 `docs/MIGRATION-*.md`（至 batch78）。

## 安装（SideStore / AltStore 重签）

CI 出的是**未签名 IPA**，不需要 Apple 账号或 secret：

1. 在 GitHub Actions 的 `Build Swifth Unsigned IPA` run 里下载
   artifact `ipa`（`Swifth-unsigned-<短SHA>.ipa`；打 tag 时
   Release 里是 `Swifth-vX.Y.Z.ipa`）。
2. 用 SideStore / AltStore 导入该 IPA，以自己的 Apple ID
   重签安装（免费账号 7 天需刷新，按 SideStore/AltStore
   自身流程走）。
3. 首次打开后四平台逐个登录（新 Bundle ID，旧登录态不迁移）。

本地构建：`bash scripts/build-ipa.sh` → `build/prebuilt.ipa`
（需 Xcode 26.3 + XcodeGen；构建前 `scripts/fetch-assets.sh`
拉取不入仓的二进制资产）。

## 批次与台账

逐批台账在 `docs/MIGRATION-*.md`，1.0.0 对应 batch78。

## 统一层规范摘要

卡片 / 列表 / 详情 / 评论 / 筛选 / 转场 / 图片 / 账号八类功能
唯一实现落点 `App/Unified/`（账号在 Pages 我的页 + 模块账号
宿主），模块只提供登录 + 内容接口 + 账号宿主，禁止模块自带
同类 UI、禁止自绘模拟液态玻璃。详见 `AGENTS.md`。

## 功能缺失

以下功能尚未实现或不完整，如实标注，不冒充已完成：

- **我的页全平台数据**：原阶段 3 已从计划去掉，先不补。
- **推送**：本地通知为待补功能，真机问题未完全修复。
- **私信**：私信功能整体不做（无私信列表/会话/发送入口）。

## 来源与许可证

上游：TiebaPure（贴吧）、zhihu-plus-plus-IOS 知乎++ iOS 版（知乎）、Tidemeld
（微博/X），SwiftProtobuf 1.38.1（Apache-2.0，SPM）。
整体 AGPL-3.0；各上游 LICENSE 随 Core 迁入（贴吧/知乎随
各自 framework，微博在 App 包根），版权与许可证声明保留
原处，不删除弱化。清单见 `docs/MIGRATION-5.md`。
