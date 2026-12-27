# MIGRATION-78

batch78：以 batch77 为基础。贴吧一键
签到完成不弹必须确认关闭的通知，
改小字显示结果。本地编译通过，
未 commit/push。
IPA 45,597,241 字节（约 43.5MB），
比 batch77（45,590,201）多 7,040 字节。

## 带数字清单

1. 删签到结果 alert：FollowSearchPages
   原 `.alert("一键签到")`（好按钮必须
   点关闭）整段删除，残留 grep
   `alert("一键签到"` 在 App 零命中。
2. 结果小字显示：signAllButton 改
   VStack，签到结果 signMessage 以
   caption2 次要色小字显示在按钮下方
   右对齐；成功「已签到 N 个吧」、
   部分失败「签到 N 个，失败 M 个：
   吧名」文案不变，如实汇总不假成功。
3. 签到逻辑未动：逐吧签、全部成功记
   当日完成态按钮变「已签到」灰色
   不可点、次日恢复，均同 batch77。
4. 只改 App/Pages/FollowSearchPages.swift
   一文件；其余模块、底栏、推送待补
   未动，未改 project.yml，沿用已
   生成工程。

## 未验证待真机

签到后小字位置与排版、失败吧名多时
小字换行、按钮下方小字是否挤压贴吧
区标题行。
构建：代理 200，build78.log
Build completed、error 零条，警告既有。
