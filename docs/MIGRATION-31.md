# MIGRATION-31 阶段1 关注页+搜索页 + 补充（2026-12-25）

本地编译，未 commit、未 push。原生优先、统一层、四平台一致。

## 清单

1. **启动图黑夜反色**（`App/Shell/SplashView.swift`）：黑夜纯黑
   AMOLED 底 + 白雨燕（图标 colorInvert），白天白底黑雨燕；
   自定义开屏图保留、不反色。
2. **账号本地持久缓存**（新 `App/Unified/UnifiedAccountCache.swift`）：
   昵称+头像（图片本体落盘 Application Support/account-cache），
   我的页首帧同步读缓存直显、无「检查中」重载，后台静默校验
   回写；校验未登录/登出清对应平台缓存。
   **微博头像不显示根因**：头像只在 validate 时记进程缓存且
   `rememberValidatedWeibo` 从未被调用，accountSummary 恒无
   头像。修：validateLogin 顺带拉公开资料头像记入 Graph；
   Provider.account 缺头像时拉一次 authorProfile 补齐。
3. **关注页全双列**（新 `App/Pages/FollowSearchPages.swift`，
   顺序微博话题/贴吧/知乎问题/X 标签）：贴吧关注吧真数据
   （吧头像+关注数，点按进吧）+ **一键签到**（新接网页端点
   `/sign/add`，kw+tbs+BDUSS/STOKEN，逐吧签、结果汇总，
   1101 已签到算成功）；知乎/X 用 # 图标 44pt 同头像尺寸，
   微博话题 # 图标。胶囊本地搜索过滤已关注条目。
4. **搜索页热榜+热门话题重做**（双列，同序微博/贴吧/知乎/X）：
   微博热搜真数据（词/徽章/热度）、知乎热榜真数据
   （surface .hot）、X 趋势真数据；热门话题微博热搜词走
   `#词#` 搜索、知乎热门问题、X 热门标签。点按进统一搜索流。

## 缺口（如实占位，未编造）

- 微博关注话题、知乎关注问题、X 关注标签：Core 无接口，
  关注页对应区如实标注「接口未接入」。
- 贴吧热榜/热门话题：Core 无接口，搜索页对应区占位。
- 签到端点未真机验证（tbs 过期/风控时如实报失败吧名）。

## 编译

代理转发与 Xcode slim 组件本轮又消失，已恢复
（proxy-forward 重启、xtool xcode install --slim）。
xcodegen + xtool-beta dev build --ipa 成功（exit 0），IPA `xtool/Swifth.ipa` 33,501,050 字节（约 32MB）。
