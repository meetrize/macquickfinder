#!/bin/bash
# 将 build_and_run.sh 产出的 MeoFind.app 安装到 /Applications，并用稳定身份重签。
#
# 用法：
#   ./Scripts/install_to_applications.sh
#   ./build_install.sh
#
# 可选：在项目根目录创建 .install.local.env（见 .install.local.env.example）以非交互 sudo / 解锁钥匙串。
#
# 关于「完全磁盘访问」：
#   新版 macOS 的系统 TCC.db 受 SIP 保护，sudo 也无法写入。真正有效的做法是用固定
#   「MeoFind Dev」证书签名，授权一次后跨重装保留。本脚本仍会尽力写 TCC（SIP 关闭时），
#   并在首次创建证书时打开系统设置引导勾选。

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$REPO_ROOT"

APP_NAME="MeoFind.app"
SRC_APP="$REPO_ROOT/$APP_NAME"
DEST_APP="/Applications/$APP_NAME"
BUNDLE_ID="com.explorer.app"
ENTITLEMENTS="$REPO_ROOT/Explorer/Explorer.entitlements"
TCC_SERVICE="kTCCServiceSystemPolicyAllFiles"
TCC_DB="/Library/Application Support/com.apple.TCC/TCC.db"

if [[ -f "$REPO_ROOT/.install.local.env" ]]; then
    # shellcheck source=/dev/null
    source "$REPO_ROOT/.install.local.env"
fi

# shellcheck source=Scripts/ensure_dev_codesign_identity.sh
source "$REPO_ROOT/Scripts/ensure_dev_codesign_identity.sh"

run_sudo() {
    if [[ -n "${SUDO_PASSWORD:-}" ]]; then
        # 用 here-string 提供密码，避免 `echo | sudo -S` 在凭据已缓存时
        # 把密码行泄漏给子进程 stdin（sqlite3 会当成 SQL 解析）。
        sudo -S -p '' "$@" <<< "${SUDO_PASSWORD}"
    else
        sudo "$@"
    fi
}

if [[ ! -d "$SRC_APP" ]]; then
    echo "错误: 未找到 $SRC_APP，请先运行 ./build_and_run.sh 或 ./build_install.sh" >&2
    exit 1
fi

ensure_meofind_codesign_identity
CODESIGN_IDENTITY="${MEOFIND_CODESIGN_IDENTITY:--}"

echo "==> 退出正在运行的 MeoFind"
osascript -e 'tell application "MeoFind" to quit' >/dev/null 2>&1 || true
pkill -x Explorer >/dev/null 2>&1 || true
sleep 0.2

echo "==> 安装到 $DEST_APP"
if [[ -d "$DEST_APP" ]]; then
    run_sudo rm -rf "$DEST_APP"
fi
run_sudo ditto "$SRC_APP" "$DEST_APP"
run_sudo chown -R "$(whoami):admin" "$DEST_APP"

echo "==> 对安装副本签名 (身份: ${CODESIGN_IDENTITY})"
# app 根目录的 SPM bundle 副本会导致 deep sign 报 unsealed contents；Resources 内已有副本。
run_sudo rm -rf \
    "$DEST_APP/Explorer_Explorer.bundle" \
    "$DEST_APP/Explorer_FileList.bundle" 2>/dev/null || true

sign_app() {
    local target="$1"
    local entitlements="${2:-}"
    # 安装副本属主已是当前用户；优先不用 sudo 调 codesign，以便使用 login keychain 私钥。
    if [[ -n "$entitlements" && -f "$entitlements" ]]; then
        codesign --force --sign "${CODESIGN_IDENTITY}" --entitlements "$entitlements" "$target"
    else
        codesign --force --sign "${CODESIGN_IDENTITY}" "$target"
    fi
}

if sign_app "$DEST_APP/Contents/MacOS/Explorer" "$ENTITLEMENTS" \
    && sign_app "$DEST_APP/Contents/Library/Helpers/MeoFindDocumentOpener.app/Contents/MacOS/DocumentOpener" \
    && sign_app "$DEST_APP/Contents/Library/Helpers/MeoFindDocumentOpener.app" \
    && sign_app "$DEST_APP"; then
    echo "    签名完成"
    codesign -dv --verbose=2 "$DEST_APP" 2>&1 | grep -E '^(Authority|Identifier|Signature)=' || true
else
    echo "警告: codesign 部分失败，完全磁盘访问可能需手动重新授权" >&2
fi

open_full_disk_access_settings() {
    echo "==> 打开「完全磁盘访问」系统设置（请手动勾选 MeoFind）"
    open "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_AllFiles" \
        2>/dev/null \
        || open "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles" \
        2>/dev/null \
        || true
}

grant_full_disk_access() {
    local client="$1"
    local client_type="$2"
    local now client_sql sql
    now="$(date +%s)"
    # SQL 单引号转义
    client_sql="${client//\'/\'\'}"

    if [[ ! -f "$TCC_DB" ]]; then
        echo "警告: 未找到 TCC 数据库 $TCC_DB"
        return 1
    fi

    # SQL 必须走参数而非 stdin：stdin 可能被 sudo 密码占用/泄漏。
    # 列名按较新 macOS TCC.db（indirect_object_code_identity；非旧版 _code_id）。
    sql="INSERT OR REPLACE INTO access
  (service, client, client_type, auth_value, auth_reason, auth_version,
   csreq, policy_id, indirect_object_identifier_type, indirect_object_identifier,
   indirect_object_code_identity, flags, last_modified)
VALUES
  ('${TCC_SERVICE}', '${client_sql}', ${client_type}, 2, 4, 1,
   NULL, NULL, 0, 'UNUSED', NULL, 0, ${now});"

    # 关闭 stdin，防止缓存凭据时密码 here-string 残留被 sqlite3 继续读入。
    local err
    if err="$(run_sudo sqlite3 "$TCC_DB" "$sql" < /dev/null 2>&1)"; then
        return 0
    fi
    # 只读 / SIP 保护是新版 macOS 常态，不把 sqlite 噪音打满终端。
    if [[ "$err" == *"readonly database"* ]] \
        || [[ "$err" == *"authorization denied"* ]] \
        || [[ "$err" == *"unable to open database"* ]]; then
        return 1
    fi
    echo "    sqlite3: $err" >&2
    return 1
}

echo "==> 尝试写入 TCC「完全磁盘访问」（SIP 开启时通常会失败，属预期）"
FDA_OK=false
if grant_full_disk_access "$BUNDLE_ID" 0; then
    echo "    已写入 Bundle ID: $BUNDLE_ID"
    FDA_OK=true
else
    echo "    Bundle ID 写入跳过（SIP / 只读）"
fi

if grant_full_disk_access "$DEST_APP" 1; then
    echo "    已写入应用路径: $DEST_APP"
    FDA_OK=true
else
    echo "    应用路径写入跳过（SIP / 只读）"
fi

if $FDA_OK; then
    echo "==> 刷新 TCC 守护进程"
    run_sudo killall tccd 2>/dev/null || true
    sleep 0.5
    echo "    完全磁盘访问权限已写入 TCC 数据库"
elif [[ "${CODESIGN_IDENTITY}" != "-" ]]; then
    echo "==> 使用稳定签名 [${CODESIGN_IDENTITY}]：重装后无需反复重授完全磁盘访问"
    if [[ "${MEOFIND_CODESIGN_JUST_CREATED:-0}" == "1" ]]; then
        echo "    首次创建证书：请现在勾选一次 MeoFind（之后安装可跳过）"
        open_full_disk_access_settings
    else
        echo "    若桌面/文稿仍打不开，到「系统设置 → 隐私与安全性 → 完全磁盘访问」确认已勾选 MeoFind"
    fi
else
    echo "==> 当前为 ad-hoc 签名，每次重装后需重新勾选完全磁盘访问"
    open_full_disk_access_settings
fi

echo ""
echo "==> 安装完成: $DEST_APP"
echo ""
if $FDA_OK; then
    echo "请重启 MeoFind 以使完全磁盘访问权限生效："
    echo "  open -a /Applications/MeoFind.app"
elif [[ "${CODESIGN_IDENTITY}" != "-" && "${MEOFIND_CODESIGN_JUST_CREATED:-0}" != "1" ]]; then
    echo "可直接打开："
    echo "  open -a /Applications/MeoFind.app"
else
    echo "请在系统设置中为 MeoFind 开启「完全磁盘访问」后打开应用。"
fi
