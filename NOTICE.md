# NOTICE — Swifth 上游与许可证汇总

整体许可证：**AGPL-3.0**（根 `LICENSE`）。各上游保留原版权
与许可证，不删除、不弱化。本文件在仓根，不参与构建。

源：旧仓 `Cici0225/Swift@42a74621405093febe9c33c32362ae5981329c7c`
经 GitHub 连接器逐文件顺序取（间隔约 1s），全程无 429。
上游仓库名/许可证名与旧仓 `App/AboutAndUpdate.swift` 的
UpstreamCatalog 逐项对照一致。

## 清单

| 组件 | 上游 | 许可证 | 随包位置（分置规则） | 状态 |
|---|---|---|---|---|
| Swifth 整体 | `Cici0225/Swifth`（对照 `Cici0225/Swift` 重写） | AGPL-3.0 | 仓根 `LICENSE`（不入包；About 全文读知乎 framework 同一份 AGPL 文本） | 已入仓：`LICENSE` 34523 B，与知乎 LICENSE 逐字节相同 |
| 贴吧 TiebaPure | `infinityf4p/TiebaPure-iOS` | GPL-3.0 | `Modules/Tieba/LICENSE` → TiebaModule framework | 已入仓：batch12 取回 35149 B |
| 知乎++ iOS | `LumosBW/zhihu-plus-plus-IOS` | AGPL-3.0 | `Modules/Zhihu/LICENSE` → ZhihuModule framework | 已入仓：34523 B |
| Zhihu++ Android 原项目（签名/接口移植来源） | `zly2006/zhihu-plus-plus` | AGPL-3.0 | 无独立文件；About 用知乎 framework 的 AGPL 全文 | 登记于 About 页上游清单（App/Pages/AboutPage.swift） |
| 微博/X Tidemeld 叠澜 | `leonfox28/tidemeld` | GPL-3.0 | `Modules/Weibo/LICENSE` → **App 包根** `LICENSE`（About 按 Bundle.main 读；包根只能有一份，故贴吧/知乎随 framework） | 已入仓：35150 B（与贴吧版仅差末尾一空行） |
| Tidemeld 隐私政策 / 使用条款 | `leonfox28/tidemeld` docs | —（上游文档） | `Modules/Weibo/docs/PRIVACY.md`、`TERMS.md` → App 包根 | 已入仓：7236 B / 2152 B；注意见下 |
| SwiftProtobuf 1.38.1 | `apple/swift-protobuf`（SPM exactVersion） | Apache-2.0 | `Modules/Tieba/LICENSES/SwiftProtobuf-Apache-2.0.txt` → TiebaModule framework `LICENSES/` | 已入仓：batch12 取回 |
| 知乎评论表情图（56 PNG） | `LumosBW/zhihu-plus-plus-IOS@9cb2c57…` | 随知乎++ AGPL-3.0 分发（上游仓内资源） | App 包根平铺，PNG 不入仓、CI fetch | mapping 已入仓；56 PNG 不入仓、CI fetch（scripts/fetch-assets.sh） |
| 贴吧表情图（59） | 运行时 `tb2.bdstatic.com` | 平台素材，运行时下载缓存、不随包分发 | Caches 缓存 | 无随包文件，运行时下载缓存 |

## 注意

1. **App 包根 `LICENSE` 是微博 GPL-3.0，不是整体 AGPL。**
   About 页逐项标注，
   不得把包根 LICENSE 说成 Swifth 整体许可证；整体 AGPL
   全文读 `com.cici0225.swifth.zhihu` framework 的 LICENSE
   （与根 LICENSE 同文本）。
2. **PRIVACY/TERMS 是 Tidemeld 上游文档**，内容含 Swifth 已
   剥离的发布功能描述（如发微博/上传图片）。About 入口应
   标注「微博 / X（Tidemeld）隐私政策 / 使用条款」，不得冒充
   Swifth 全 App 隐私政策；Swifth 自有隐私说明（如需）另行
   起草并经确认，不在本批编造。
3. 旧 TiebaLite 树未进 Swifth 构建，不是 在用上游，不列入
   About 清单（沿用旧仓 About 结论）。
4. 校验：解包 IPA 确认包根 `LICENSE`/`PRIVACY.md`/
   `TERMS.md`/`emoji_mapping.json`/`x-web.json`、三个
   framework 内各自 `LICENSE`（微博 framework 内不应有
   LICENSE）与 `PrivacyInfo.xcprivacy`、TiebaModule 内
   `LICENSES/SwiftProtobuf-Apache-2.0.txt`。
