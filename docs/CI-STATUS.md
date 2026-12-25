# CI 状态记录

- run #24（commit `5918ba9`）：Build job 未被 macos-15 hosted runner 接走，排队约 15 分钟后取消；无 step 执行、无编译错误。
- run #25（commit `ae170d2`，https://github.com/Cici0225/Swifth/actions/runs/51561984612）：同样 Failure，15m3s，annotations：`The job was not acquired by Runner of type hosted even after multiple attempts` + macOS arm64 容量提示；无 artifacts。
- run #26（commit `dd823d6`）：ci-retry 触发后约 15 分钟，按要求再次重跑触发。
- 结论：runner 容量问题，非代码问题；run23 的 Swift6 并发修复尚未被 CI 验证。
- 本文件提交用于重新触发 CI 验证同一代码。
- run #33（commit `dfa41a8`，batch16）：排队超 15 分钟未见接走，重触发 CI 验证同一代码。
- run #36（commit `d81784b`，https://github.com/Cici0225/Swifth/actions/runs/51603982513）：排队约 15 分钟未被 hosted runner 接走（The job was not acquired by Runner of type hosted），非编译错误、无 artifacts；ci-retry 重触发 CI 验证同一代码（run35 guard/MainActor 修复）。
- run #37（commit `b76970a`，https://github.com/Cici0225/Swifth/actions/runs/51612765636）：排队 15m2s 未被 hosted runner 接走（The job was not acquired by Runner of type hosted even after multiple attempts + macOS arm64 容量提示），非编译错误、无 artifacts；ci-retry 重触发 CI 验证同一代码（run35 guard/MainActor 修复）。
- 2026-12-25 00:06 CST：按要求立即重触发 CI 验证同一代码，只修 bug、不扩范围。
- run43（8f13cbc）排队未被 runner 接走取消，ci-retry 重触发验证 batch17。
- 2026-12-25 08:43 CST：ci-retry 再推抢 runner，验证 batch17 同一代码，只修 bug、不加下阶段内容。
- 2026-12-25 09:07 CST：ci-retry 重跑抢 runner，验证 batch17 同一代码，只修 bug、不加下阶段内容。
- run46（d036acc，https://github.com/Cici0225/Swifth/actions/runs/51696228320）：15m3s 未被 hosted runner 接走（macOS arm64 容量），非编译错误、无 artifacts；2026-12-25 09:56 CST ci-retry 再推抢 runner 验证 batch17，只修 bug、不加下阶段。
