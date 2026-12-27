# MIGRATION-52

batch52（2026-12-26）：本地编译通过，未 commit、未 push。
IPA 42,867,918 字节（约 40.9MB），复制 `~/workspace/your_files/Swifth-batch52.ipa`。
构建前代理 127.0.0.1:18080 正常（example.com 200）、beta Xcode
组件在位（27.3 slim）；警告 2 条为既有。

## 带数字清单

1. **钥匙串残留登录**：为什么——新 bundle 刚装贴吧已登录，
   不是凭据编译进包，是钥匙串不随卸载/换 bundle 删除，
   贴吧 service 仍旧 `dev.infinityf4p.tiebapure.account`，
   且 FreshInstallCredentialCleanup 从未接线。改了什么——
   四平台 service 统一正式包名口径：贴吧
   `come.swifth.com.tieba`（account 同步改 `account`）、
   微博 `come.swifth.com.session` + `come.swifth.com.accounts`
   （X 共用 accounts，本就随 bundle，只统一兜底名）、
   知乎 `come.swifth.com.zhihu`（batch51 已改）。
   旧 service 凭据不再读。首次安装清理接线：贴吧
   TiebaLiveEngine 初始化跑 FreshInstallCredentialCleanup
   （哨兵改 `come.swifth.com.tieba.firstLaunchCompleted`，
   凭据创建早于容器创建即残留清除，判定失败走
   Deferred 包装本进程不可读、新登录替换后解锁）；
   知乎 ZhihuKeychain.dropLeftovers 同日期判定，
   CookieJar 读凭据前调用；微博/X dropLeftovers
   此前已接线。同 bundle 升级哨兵已在跳过、不误清；
   batch51 升上来知乎凭据创建晚于容器保留。
2. **账号行显示 @全称**：我的页账号行昵称下加第二行
   @全称右对齐——X @handle、知乎 @url_token、微博
   uid（昵称即 @名不重复）、贴吧名即账号名不另显；
   handle 与昵称同值不重复。截断优先保 handle 完整
   （fixedSize+layoutPriority，昵称先截断）。handle
   随 UnifiedAuthor 进 UnifiedAccountCache，首帧直显。

## 数据影响（如实标注）

贴吧换 service：batch51 新包刚重登的贴吧需再登一次；
微博/X/知乎 service 未变，登录保留。这是正式包干净
安装口径：任何手机首装四平台均未登录，卸载重装不
残留登录。

## 未验证

首装四平台未登录、贴吧重登、卸载重装无残留、账号行
@全称显示与截断，待真机。
