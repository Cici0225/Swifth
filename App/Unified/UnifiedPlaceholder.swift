import Foundation

/// 统一层占位（批次1落地，见 AGENTS.md 八类唯一落点）。
/// 批次0仅占目录，保证 App/Unified/ 结构与计划一致；
/// UnifiedCard/UnifiedFeed/UnifiedDetailScaffold/UnifiedComment/
/// UnifiedFilter/UnifiedImage/UnifiedModel 等在此逐个迁入，
/// 迁入后删除本文件并登记 docs/MIGRATION-1.md 台账。
enum UnifiedPlaceholder {}
