#!/bin/bash
# 编译打包 → 安装到 /Applications → 用稳定「MeoFind Dev」证书签名
#
# 为何不再每次重授「完全磁盘访问」：
#   系统 TCC.db 受 SIP 保护，sudo 也无法写入。ad-hoc 签名每次 cdhash 都变，
#   授权会失效。本流程使用本地自签证书（.install.local/MeoFindDev.p12），
#   授权一次即可跨重装保留。
#
# 首次使用（可选，避免每次输入 sudo / 钥匙串密码）：
#   cp .install.local.env.example .install.local.env
#   # 编辑 .install.local.env，填入 SUDO_PASSWORD=你的登录密码
#   # 首次安装后到「系统设置 → 隐私与安全性 → 完全磁盘访问」勾选一次 MeoFind
#
# 日常：
#   ./build_install.sh

set -euo pipefail
cd "$(dirname "$0")"

export SKIP_OPEN=1
export BUILD_CONFIG="${BUILD_CONFIG:-debug}"
export FAST_DEBUG="${FAST_DEBUG:-1}"

./build_and_run.sh "$@"
./Scripts/install_to_applications.sh
