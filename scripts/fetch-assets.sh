#!/usr/bin/env bash
# 拉取不入仓的二进制资产（批次0占位：当前无资产，直接成功）。
# 批次3迁入知乎模块时，在此实现表情 56 PNG + emoji_mapping.json
# 的定版拉取（对照 Cici0225/Swift 的 scripts/fetch-assets.sh 逐行核对）。
# SKIP_BUILD=1 时只拉资产不构建（CI 使用）。
set -euo pipefail
cd "$(dirname "$0")/.."
echo "fetch-assets: 批次0无二进制资产，跳过。"
