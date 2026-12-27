# MIGRATION-21：X 登录输入重复深查（batch20 未解决）

真机现象：X 登录账号框按 `le` 变 `lellel`；此前密码框按 `M` 变
`MMMMM`。batch20 直达 `x.com/i/flow/login` + 硬编码 iOS 18 Safari UA
未解决。本批只修 bug，不推进进度、不做新功能，未 commit、未 push。

## 逐项核对结论（五类常见根因）

| # | 嫌疑 | 核对结果 |
|---|---|---|
| 1 | updateUIView 反复 load/重建，页面 JS 监听叠加 | 微博/X、知乎 update 为空；贴吧 update 只同步闭包。均不重载。排除。 |
| 2 | 多个 WKWebView 实例叠加（sheet 重建/identity） | 入口单 sheet(item:)；但微博/X 同为 Skeleton 类型、无 identity 绑定，平台切换理论上可复用旧 store；makeUIView 无单实例守卫。已加固。 |
| 3 | user script / message handler 重复注册 | 微博/X、知乎无注入脚本；贴吧有外部导航守卫脚本+handler，configure 无 once 守卫。已加固。另发现知乎两处 dismantle 写成实例方法，UIViewRepresentable 要求 static，实例版从不被调用，Cookie 观察者从未注销、Coordinator 泄漏。已修。 |
| 4 | 键盘 accessory/输入法组合事件被页面重复处理 | 宿主无手势/键盘拦截。重复只能来自 WebKit 向 X 受控输入框重放同一次击键的 keydown/beforeinput，或页面旧输入分支与新 WebKit 事件叠加。针对性修：当前系统 UA + 同步重放去重守卫 + 安全区。 |
| 5 | WKWebView 无关配置 | allowsInlineMediaPlayback 等未设置；缺 uiDelegate（新窗口请求被丢弃）。已补 uiDelegate 同实例加载。 |

附加嫌疑（已处理）：

- UA 硬编码与系统不匹配：部署目标 iOS 26，微博/X/知乎硬编码
  iOS 18_0、贴吧 iOS 16_0。站点按旧 Safari 下发旧输入处理分支，
  与新 WebKit beforeinput/composition 事件叠加。对照开源 X 客户端
  luviris/NX 登录宿主：按 `UIDevice.current.systemVersion` 生成
  Safari UA、uiDelegate 同实例开新窗口、dismantle 空白页、不
  ignoresSafeArea。本批四平台对齐该口径。
- `.ignoresSafeArea(.bottom)`：四宿主全有。键盘弹出时 WebView
  延伸到键盘下，visual viewport 反复变化，页面受控输入框重渲染
  与 iOS marked text 叠加。四宿主全部移除，键盘时安全区收缩。

## 改动

- `App/Pages/LoginHosts.swift`（微博/X + 知乎宿主壳）
  - 微博/X Skeleton 加 `.id(platform)`，防同类型复用旧 store/起始页。
  - SkeletonWebView：单实例守卫（coordinator 持 weak webView，
    重复 make 返回已有实例）；当前系统版本 Safari UA（iPad 桌面
    UA）；补 uiDelegate 新窗口同实例加载；
    allowsBackForwardNavigationGestures；dismantle 摘双 delegate、
    停载、removeAllUserScripts、空白页终止页面脚本。
  - 输入去重守卫脚本（documentStart、主 frame、只注册一次）：
    只吞同步重放——单字符、非 composition、同一输入框、距上次
    已接受 keydown/beforeinput <16ms（一帧）时 preventDefault。
    真人连打含 ll 间隔远大于一帧不受影响；拼音 composition、
    粘贴/自动填充（data 长度 >1 或 inputType 不同）全放行；
    不改 value、不动选区。
  - 知乎宿主壳与 Skeleton 均移除 ignoresSafeArea(.bottom)。
- `Modules/Zhihu/Login/ZhihuWebAuthViews.swift`
  - 登录 WebView：单实例守卫、当前系统 Safari UA、uiDelegate、
    Cookie 观察者 once 注册、update 只同步闭包。
  - dismantle 改 static 真拆除（登录+风控验证两处），注销观察者、
    摘 delegate、停载、空白页。
  - 风控验证 WebView：加 coordinator 单实例守卫；桌面 UA 保留
    （风控页有意桌面口径，未动）；移除 ignoresSafeArea(.bottom)。
- `Modules/Tieba/TiebaLoginHostView.swift`：移除
  ignoresSafeArea(.bottom)。
- `Modules/Tieba/TiebaPure/Core/Auth/LoginWebView.swift`
  - 单实例守卫；当前系统 Safari UA；外部导航守卫脚本/handler
    once 注册；cancel 时 removeAllUserScripts、空白页、清引用。

## 验证

- 去重脚本 `node --check` 通过。
- 本地编译：xcodegen + xtool-beta dev build --ipa（结果见汇报）。
- 真机验证点（待琦琦）：X 账号框逐字输入 `le` 只出 `le`；
  密码含 ll 连打不丢字；拼音输入账号/验证码正常；粘贴账号正常；
  微博/知乎/贴吧登录输入逐字正常；四平台登录校验仍通；
  键盘弹出时登录页按钮不被键盘遮挡到不可点。

## 风险/未决

- 去重守卫针对「同步重放」一种机制；若真机仍重复，说明重复
  发生在 React state 写回层而非事件层，下一步需真机抓
  beforeinput/input 事件序列再定修法，不盲目扩大拦截。
- 移除 ignoresSafeArea 后键盘时 WebView 变矮，页面布局以真机为准。
