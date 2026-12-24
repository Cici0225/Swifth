# Swifth

贴吧 / 知乎 / 微博 / X 四合一自用 iOS App，对照 `Cici0225/Swift`
逐行核对重写：规范 / 有用 / 同类功能统一写法，控件尽可能用
Swift 6 原生液态玻璃（iOS 26）。

- Bundle ID：`com.cici0225.swifth`（模块
  `com.cici0225.swifth.tieba` / `.zhihu` / `.weibo`）。
  新 ID 意味着四平台需重新登录，旧 Swift 数据不迁移。
- 显示名：Swifth；App 模块名 `SwifthApp`。
- 构建真相源：`project.yml`（XcodeGen），全 target Swift 6 语言模式，
  iOS 26.0 起，iPhone + iPad，zh-Hans，主题跟随系统。
- 唯一 SPM 依赖：SwiftProtobuf 1.38.1（exactVersion，Apache-2.0）。

## 现状（批次5收尾时）

已落地：

- **批次0 骨架**：公开库、project.yml、空壳 App、三模块、CI
  （macos-15 + Xcode 26.3 出未签名 IPA）。
- **批次1 统一层 + 首页壳**：`App/Unified/` 八类唯一实现
  （卡片 / 列表 / 详情 / 评论 / 筛选 / 转场 / 图片 / 账号），
  首页顶栏三段式（左「首页」、中搜索框、右聚合切换），
  底栏 iOS 26 原生 `TabView` minimize + search role；
  发布功能全部砍掉（无发帖入口、无发布字段）。
- **批次2-4 四平台接口**：贴吧 / 知乎 / 微博 / X 各自的边界模型、
  Core 服务协议、账号 actor 宿主、Provider（实现统一层
  `PlatformContentProvider`）与统一页收编；聚合混排只含
  微博 / 贴吧 / 知乎，X 独立入口、未勾选零请求。

**Core 内部实现待迁入**（数据链路尚不可用，如实占位不编造）：
各平台现为 `Unavailable*CoreService` 占位，feed / 详情 / 评论
会如实报错或标注降级。逐文件迁入总顺序与清单见
`docs/MIGRATION-5.md`；迁入完成前不要把本包当日常主力。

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

按模块分批、每批 CI 绿 + IPA 才推进，逐行核对台账在 `docs/`：

| 批次 | 范围 | 状态 |
|---|---|---|
| 0 骨架 | 建库、project.yml、空壳、三模块占位、CI | 已落地，首跑出包 |
| 1 统一层 | App/Unified 全部 + Shell + Pages 骨架 | 已落地（未真机验收） |
| 2 贴吧 | 边界模型/协议/Provider/统一页；Core 待迁入 | 接口落地，Core 待迁 |
| 3 知乎 | 同上；表情资源管线待 Core 迁入验证 | 接口落地，Core 待迁 |
| 4 微博/X | 双协议/双 Provider；X 独立入口 | 接口落地，Core 待迁 |
| 5 收尾 | Tests 骨架、README/关于页、图标占位说明、Core 迁入总序 | 本批次 |

旧树（Sources/TiebaNative、TiebaLite、Extensions、Vendor、
Bazel 等）不进本仓，仅作行为参照。

## 统一层规范摘要

卡片 / 列表 / 详情 / 评论 / 筛选 / 转场 / 图片 / 账号八类功能
唯一实现落点 `App/Unified/`（账号在 Pages 我的页 + 模块账号
宿主），模块只提供登录 + 内容接口 + 账号宿主，禁止模块自带
同类 UI、禁止自绘模拟液态玻璃。详见 `AGENTS.md`。

## 来源与许可证

上游：TiebaPure（贴吧）、ZhihuPlusPlus（知乎）、Tidemeld
（微博/X），SwiftProtobuf 1.38.1（Apache-2.0，SPM）。
整体 AGPL-3.0；各上游 LICENSE 随 Core 迁入（贴吧/知乎随
各自 framework，微博在 App 包根），版权与许可证声明保留
原处，不删除弱化。清单见 `docs/MIGRATION-5.md`。
