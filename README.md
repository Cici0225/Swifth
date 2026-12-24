# Swifth

贴吧 / 知乎 / 微博 / X 四合一自用 iOS App，对照 `Cici0225/Swift`
逐行核对重写：规范 / 有用 / 同类功能统一写法，控件尽可能用
Swift 6 原生液态玻璃（iOS 26）。

- Bundle ID：`com.cici0225.swifth`（新 ID，四平台需重新登录，
  旧 Swift 数据不迁移）
- 构建真相源：`project.yml`（XcodeGen），全 target Swift 6 语言模式
- CI：`.github/workflows/build-ipa.yml`，macos-15 + Xcode 26.3，
  出未签名 IPA artifact，供 SideStore / AltStore 重签侧载；
  不需要 Apple 账号或 secret
- 本地构建：`bash scripts/build-ipa.sh` → `build/prebuilt.ipa`

## 批次计划

按模块分批、每批 CI 绿 + IPA 才推进，逐行核对台账在 `docs/`：

| 批次 | 范围 | 出口标准 |
|---|---|---|
| 0 骨架 | 建库、project.yml、空壳 App、三模块占位、CI、AGENTS/README | CI 出未签名 IPA，Bundle ID/MinimumOSVersion 自检通过，真机可装可开 |
| 1 统一层 | App/Unified 全部 + Shell + Pages 骨架 | 编译通过，四平台入口可达占位页 |
| 2 贴吧 | Modules/Tieba 全量，原生页收编统一层 | 登录/信息流/帖子/评论真机可用 |
| 3 知乎 | Modules/Zhihu 全量，表情资源管线 | 登录/聚合流/详情/评论可用 |
| 4 微博/X | Modules/Weibo 全量，X 独立入口 | 微博/X 登录、聚合混排三平台齐 |
| 5 收尾 | Tests 重建、docs 精选、图标定稿、许可证核对 | 全量 CI + 真机验收清单逐项过 |

旧树（Sources/TiebaNative、TiebaLite、Extensions、Vendor、Bazel 等）
不进本仓，仅作行为参照。

## 统一层规范摘要

卡片 / 列表 / 详情 / 评论 / 筛选 / 转场 / 图片 / 账号八类功能
唯一实现落点 `App/Unified/`（账号在 Pages 我的页 + 模块 Entry
账号宿主），模块只提供登录 + 内容接口 + 账号宿主，
禁止模块自带同类 UI、禁止自绘模拟液态玻璃。详见 `AGENTS.md`。

## 来源与许可证

上游：TiebaPure（贴吧）、ZhihuPlusPlus（知乎）、Tidemeld（微博/X），
SwiftProtobuf 1.38.1（Apache-2.0，SPM）。整体 AGPL-3.0；
各上游 LICENSE 随对应批次迁入（贴吧/知乎随各自 framework，
微博在 App 包根），版权与许可证声明保留原处，不删除弱化。
