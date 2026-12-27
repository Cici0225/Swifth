import SwiftUI

// 贴吧登录宿主（batch14 路A，E-06）：TiebaModule 内 public 包装
// internal LoginWebView，App 层不直认 Core 类型（BaiduCookies 不出
// 模块）。形态对齐 batch11 知乎宿主：自带 NavigationStack + 取消 +
// 错误文案 + 重试（换 identity 重建非持久化 WebView）。
//
// 成功判定：onCookiesReady 只代表拿到 Cookie，必须经
// TiebaLiveEngine.completeLogin 做服务端校验（validateLogin）并
// save 成功后才回调 onSuccess 并关闭；校验/保存失败停留本页如实
// 报错，绝不凭 Cookie 存在假成功。取消会取消校验任务；若保存已
// 过 AccountStore 提交点，账号仍会落盘（提交点语义），账号区下次
// 刷新以 accountSummary 实况为准。未编译，见 NOTES.md。

public struct TiebaLoginHostView: View {
    private let onSuccess: () -> Void
    private let onCancel: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var errorMessage: String?
    @State private var validating = false
    @State private var finished = false
    /// 校验失败后 LoginWebView 已进入 terminal 状态、不会再回调，
    /// 重试靠换 identity 重建非持久化 WebView 重新登录。
    @State private var attempt = 0
    @State private var validationTask: Task<Void, Never>?

    public init(
        onSuccess: @escaping () -> Void = {},
        onCancel: @escaping () -> Void = {}
    ) {
        self.onSuccess = onSuccess
        self.onCancel = onCancel
    }

    public var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if let errorMessage {
                    HStack(spacing: 8) {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(.red)
                        Spacer()
                        Button("重新登录") {
                            self.errorMessage = nil
                            attempt += 1
                        }
                        .font(.footnote)
                        .disabled(validating)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                }
                LoginWebView(
                    onCookiesReady: { cookies in
                        startValidation(cookies)
                    },
                    onError: { error in
                        reportWebError(error)
                    }
                )
                .id(attempt)
                // batch21：不 ignoresSafeArea(.bottom)，键盘时
                // 安全区收缩 WebView，四平台统一（X 重复输入
                // 嫌疑之一是键盘下 viewport 反复变化）。
                if validating {
                    HStack(spacing: 8) {
                        ProgressView()
                        Text("正在校验登录…").font(.footnote)
                    }
                    .padding(.vertical, 8)
                }
            }
            .navigationTitle("登录贴吧")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") {
                        validationTask?.cancel()
                        validationTask = nil
                        onCancel()
                        dismiss()
                    }
                }
            }
        }
        .onDisappear {
            validationTask?.cancel()
            validationTask = nil
        }
    }

    private func startValidation(_ cookies: BaiduCookies) {
        guard finished == false, validating == false else { return }
        validating = true
        errorMessage = nil
        validationTask = Task { @MainActor in
            do {
                _ = try await TiebaLiveEngine.shared.completeLogin(cookies: cookies)
                finished = true
                validating = false
                validationTask = nil
                onSuccess()
                dismiss()
            } catch is CancellationError {
                validating = false
                validationTask = nil
            } catch {
                validating = false
                validationTask = nil
                errorMessage = "登录校验失败：\(error.localizedDescription)"
            }
        }
    }

    private func reportWebError(_ error: Error) {
        guard finished == false, validating == false else { return }
        errorMessage = "登录失败：\(TiebaLiveMapping.mapError(error).localizedDescription)"
    }
}
