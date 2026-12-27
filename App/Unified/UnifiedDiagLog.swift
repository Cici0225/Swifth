import SwiftUI
import Synchronization
import UIKit

// batch28（反馈5）：轻量诊断日志。设置页开关默认关；
// 开启后记切换/刷新/加载/模型平台分布/投票形状，
// 查看页一键复制或系统分享直接发出，不转存文件。
// 只记结构与计数，不记正文/凭据。
enum UnifiedDiagLog {
    static let enabledKey = "diag.enabled"
    private static let lock = NSLock()
    private static let recentMessages = Mutex<Set<String>>([])

    static var isEnabled: Bool {
        UserDefaults.standard.bool(forKey: enabledKey)
    }

    private static var fileURL: URL? {
        FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask).first?
            .appendingPathComponent("diag.log")
    }

    static func log(_ category: String, _ message: String) {
        guard isEnabled, let url = fileURL else { return }
        let stamp = Date().formatted(
            .dateTime.hour().minute().second())
        let line = "\(stamp) [\(category)] \(message)\n"
        lock.lock()
        defer { lock.unlock() }
        // 同一消息会话内只记一次（投票形状等映射期日志防刷屏）。
        let dedupeKey = category + "|" + message
        let duplicate = recentMessages.withLock { set in
            if set.contains(dedupeKey) { return true }
            set.insert(dedupeKey)
            if set.count > 500 { set.removeAll() }
            return false
        }
        if duplicate { return }
        try? FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true)
        var data = (try? Data(contentsOf: url)) ?? Data()
        data.append(Data(line.utf8))
        // 上限约 200KB，超了保留后半。
        if data.count > 200_000 {
            data = Data(data.suffix(100_000))
        }
        try? data.write(to: url, options: .atomic)
    }

    static func readAll() -> String {
        guard let url = fileURL,
              let data = try? Data(contentsOf: url),
              !data.isEmpty else { return "（暂无日志）" }
        return String(decoding: data, as: UTF8.self)
    }

    static func clear() {
        lock.lock()
        defer { lock.unlock() }
        recentMessages.withLock { $0.removeAll() }
        if let url = fileURL {
            try? FileManager.default.removeItem(at: url)
        }
    }
}

/// 设置页诊断日志查看：开关、复制、分享、清空。
struct UnifiedDiagLogPage: View {
    @AppStorage(UnifiedDiagLog.enabledKey)
    private var enabled = false
    @State private var text = ""
    @State private var copied = false

    var body: some View {
        List {
            Section {
                Toggle("记录诊断日志", isOn: $enabled)
                Text("开启后记录平台切换、刷新、加载与投票字段形状，复现问题后复制或分享发回诊断。默认关，不记正文与凭据。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Section {
                Button {
                    UIPasteboard.general.string = text
                    copied = true
                } label: {
                    Label(copied ? "已复制" : "一键复制",
                          systemImage: "doc.on.doc")
                }
                ShareLink(item: text) {
                    Label("分享发送", systemImage: "square.and.arrow.up")
                }
                Button(role: .destructive) {
                    UnifiedDiagLog.clear()
                    text = UnifiedDiagLog.readAll()
                    copied = false
                } label: {
                    Label("清空日志", systemImage: "trash")
                }
            }
            Section("日志") {
                Text(text)
                    .font(.caption.monospaced())
                    .textSelection(.enabled)
            }
        }
        .navigationTitle("诊断日志")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { text = UnifiedDiagLog.readAll() }
    }
}
