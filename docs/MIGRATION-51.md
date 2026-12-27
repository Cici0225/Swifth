# MIGRATION-51

batch51（2026-12-26）：本地编译通过，未 commit、未 push。
IPA 42,821,198 字节（约 40.8MB），复制 `~/workspace/your_files/Swifth-batch51.ipa`。
构建前代理 127.0.0.1:18080 正常（example.com 200）、beta Xcode 组件在位；警告为既有。

## 带数字清单

1. **三键尺寸回调**（与 Gemini 商量定值）：图标 20→16pt、数字 17→14pt 中等字重等宽数字、间距 6→5pt、视觉行高 48→40、上下各 2pt 透明热区补到 44。为什么——batch50 数字 17pt 超正文 16pt 层级倒挂显大；16/14 比原 13 大一圈又退在正文后。落点 `App/Unified/UnifiedComponents.swift` UnifiedActionBar.actionLabel，仅信息卡三键。
2. **Bundle ID 改正式包名 `come.swifth.com`**（琦琦原话照此）：project.yml 主 target 与模块（.tieba/.zhihu/.weibo）、bundleIdPrefix、BGTask 标识（come.swifth.com.hotrefresh）、App/Info.plist、桌面菜单 shortcutType、知乎 Keychain service、日志 subsystem、关于页显示、CI 自检、AGENTS/README/NOTICE 全仓引用同步（历史 MIGRATION 台账保留当时记录不改）。无 entitlements/app group/绑 bundle 的 URL scheme。核验 IPA Info.plist CFBundleIdentifier=come.swifth.com、BGTaskSchedulerPermittedIdentifiers=[come.swifth.com.hotrefresh]。

## 数据影响（如实标注）

Bundle 变化即新容器：旧 UserDefaults/文件/登录态不自动迁移，账号需重登，本地收藏/屏蔽/关注/笔记/RSS/设置新容器为空；旧包先在隐私页导出数据包，新包导入可恢复。知乎 Keychain service 同步改名，旧凭据不读。

## 未验证

三键新尺寸观感、新包名安装与重登、导出导入恢复，待真机。
