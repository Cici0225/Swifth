import Foundation

/// TiebaModule 占位入口（批次0）。
/// 批次2迁入 TiebaPure 全量 + TiebaEntry.swift 后删除本文件；
/// 模块最终只保留登录 + 内容接口 + 账号宿主，UI 收编进 App/Unified/。
public enum TiebaModulePlaceholder {
    public static let moduleName = "TiebaModule"
}
