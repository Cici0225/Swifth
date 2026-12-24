# MIGRATION-0 — 批次0骨架台账

> 逐行核对留痕：源路径 → 新路径 / 处置 / 核对结论 / 验证。
> 对照源：`Cici0225/Swift` main（project.yml、.github/workflows/build-ipa.yml、
> scripts/build-ipa.sh 全文核对，2026-12-24）。

## 文件登记

| 源路径 | 新路径 | 处置 | 核对结论 | 验证 |
|---|---|---|---|---|
| Swift/project.yml | project.yml | 改写 | name Swift→Swifth；Bundle ID com.cici0225.swift→com.cici0225.swifth（模块 .tieba/.zhihu/.weibo 同步）；模块名 SwiftApp→SwifthApp；SWIFT_VERSION 全 target 5.0/6.0 混排→base 6.0；SwiftProtobuf 1.38.1 exact 保留并链接 TiebaModule+App（embed 规则不变）；Info.plist 生成键全套逐项核对保留；骨架阶段 sources 只指占位目录，资源/AppIcon 引用以注释登记待对应批次加回，避免引用不存在路径 | 待 CI |
| Swift/App/SwiftApp.swift（结构参照） | App/SwifthApp.swift | 改写 | @main 入口，主题跟随系统不设 preferredColorScheme | 待 CI |
| Swift/App/ShellRootView.swift（行为参照） | App/Shell/ShellRootView.swift | 改写 | 原生 TabView 首页/关注/我的 + Tab(role:.search) + tabBarMinimizeBehavior(.onScrollDown)，禁止自绘 | 待 CI |
| —（新增） | App/Pages/PlaceholderPage.swift | 新增 | 占位页验证 NavigationStack/toolbar/.searchable/.buttonStyle(.glass) 基线，批次1替代 | 待 CI |
| —（新增） | App/Unified/UnifiedPlaceholder.swift | 新增 | 占统一层目录，批次1迁入后删除 | 待 CI |
| —（新增） | Modules/Tieba/TiebaModulePlaceholder.swift | 新增 | 占位入口，批次2迁入 TiebaPure+Entry 后删除 | 待 CI |
| —（新增） | Modules/Zhihu/ZhihuModulePlaceholder.swift | 新增 | 占位入口，批次3迁入 ZhihuPlusPlus 后删除 | 待 CI |
| —（新增） | Modules/Weibo/WeiboModulePlaceholder.swift | 新增 | 占位入口，批次4迁入 Tidemeld 后删除 | 待 CI |
| Swift/.github/workflows/build-ipa.yml | .github/workflows/build-ipa.yml | 改写 | 修正旧仓注释写 macos-15 但 runs-on macos-26 的不一致：runs-on macos-15 + sudo xcode-select Xcode_26.3；IPA 名 Swift→Swifth；自检加严为 MinimumOSVersion=26.0 且 CFBundleIdentifier=com.cici0225.swifth 硬校验；触发 push main/PR/tag/workflow_dispatch 不变 | 待 CI（网页端创建） |
| Swift/scripts/build-ipa.sh | scripts/build-ipa.sh | 改写 | Swift.app/Swift.xcodeproj/scheme Swift→Swifth；表情/AppIcon 存在性检查随批次3/5 加回，骨架阶段移除并注释登记；MinimumOSVersion 补齐与自检保留 | 待 CI |
| Swift/scripts/fetch-assets.sh（职责参照） | scripts/fetch-assets.sh | 改写 | 批次0无二进制资产占位成功；批次3实现表情定版拉取 | 待 CI |
| Swift/README.md、AGENTS.md（决策继承） | README.md、AGENTS.md | 改写 | 更新仓库/Bundle ID/批次计划；统一层八类、液态玻璃基线、台账规则成文 | — |
| —（新增） | .gitignore、docs/MIGRATION-0.md | 新增 | 忽略生成工程/build/表情 PNG；本台账 | — |

## 批次0出口标准核对

- [ ] CI 出未签名 IPA artifact（name: ipa）
- [ ] 自检 MinimumOSVersion=26.0、CFBundleIdentifier=com.cici0225.swifth
- [ ] IPA 内含 TiebaModule/ZhihuModule/WeiboModule 三 framework
- [ ] 真机可装可开，底栏三页 + 搜索圆钮、滚动收缩行为正常
- [ ] CI run 链接回填本台账「验证」列

## 后续批次台账

批次1起每批新建 `docs/MIGRATION-<批次>.md`，沿用本表格式逐文件登记；
删除文件写理由并复核引用归零；上游改动注明来源提交。
