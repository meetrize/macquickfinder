#!/bin/bash
# 确保本机存在稳定的「MeoFind Dev」代码签名身份。
#
# 背景：ad-hoc（codesign -s -）每次构建 csreq/cdhash 都变，TCC「完全磁盘访问」会失效；
# 系统 TCC.db 受 SIP 保护，即使有 sudo 密码也无法写入。用固定自签证书后，授权一次即可跨重装保留。
#
# 用法（须用 bash；由 build_and_run / install_to_applications 自动 source）：
#   source Scripts/ensure_dev_codesign_identity.sh
#   ensure_meofind_codesign_identity   # 导出 MEOFIND_CODESIGN_IDENTITY
#
# 证书备份：.install.local/MeoFindDev.p12（gitignore，勿删、勿重新生成，否则旧授权全部失效）

MEOFIND_CODESIGN_IDENTITY_NAME="${MEOFIND_CODESIGN_IDENTITY_NAME:-MeoFind Dev}"
MEOFIND_CODESIGN_P12_PASS="${MEOFIND_CODESIGN_P12_PASS:-meofind-dev-local}"
# Homebrew OpenSSL 3/4 导出的 p12 常被 macOS security 标为 NOT_TRUSTED；强制系统 LibreSSL。
MEOFIND_OPENSSL="${MEOFIND_OPENSSL:-/usr/bin/openssl}"

_meofind_script_dir() {
    local src="${BASH_SOURCE[0]:-}"
    if [[ -n "$src" ]]; then
        cd "$(dirname "$src")" && pwd
        return 0
    fi
    return 1
}

_meofind_login_keychain() {
    local kc
    kc="$(security login-keychain 2>/dev/null | sed -E 's/^ *"//; s/" *$//' | head -1)"
    if [[ -n "$kc" && -f "$kc" ]]; then
        printf '%s\n' "$kc"
        return 0
    fi
    for candidate in \
        "$HOME/Library/Keychains/login.keychain-db" \
        "$HOME/Library/Keychains/login.keychain"; do
        if [[ -f "$candidate" ]]; then
            printf '%s\n' "$candidate"
            return 0
        fi
    done
    return 1
}

_meofind_identity_installed() {
    security find-identity -v -p codesigning 2>/dev/null \
        | grep -F "\"${MEOFIND_CODESIGN_IDENTITY_NAME}\"" >/dev/null
}

_meofind_run_sudo() {
    if [[ -n "${SUDO_PASSWORD:-}" ]]; then
        sudo -S -p '' "$@" <<< "${SUDO_PASSWORD}"
    else
        sudo "$@"
    fi
}

_meofind_unlock_keychain_if_possible() {
    local kc="$1"
    local pass="${KEYCHAIN_PASSWORD:-${SUDO_PASSWORD:-}}"
    [[ -n "$pass" ]] || return 0
    security unlock-keychain -p "$pass" "$kc" >/dev/null 2>&1 || true
    security set-key-partition-list \
        -S apple-tool:,apple:,codesign: \
        -s \
        -k "$pass" \
        "$kc" >/dev/null 2>&1 || true
}

_meofind_trust_cert() {
    local cert_pem="$1"
    # 用户域 + Admin 域都试；trustRoot + codeSign 在本机验证有效。
    security add-trusted-cert -r trustRoot -p codeSign "$cert_pem" >/dev/null 2>&1 || true
    _meofind_run_sudo security add-trusted-cert -d -r trustRoot -p codeSign "$cert_pem" >/dev/null 2>&1 || true
    _meofind_run_sudo security add-trusted-cert -d -r trustRoot "$cert_pem" >/dev/null 2>&1 || true
}

_meofind_import_p12() {
    local p12="$1"
    local kc="$2"
    local cert_pem="$3"
    security import "$p12" \
        -k "$kc" \
        -P "$MEOFIND_CODESIGN_P12_PASS" \
        -T /usr/bin/codesign \
        -T /usr/bin/security \
        >/dev/null 2>&1 || true
    if [[ -n "$cert_pem" && -f "$cert_pem" ]]; then
        _meofind_trust_cert "$cert_pem"
    else
        local tmp_pem
        tmp_pem="$(mktemp)"
        if "$MEOFIND_OPENSSL" pkcs12 -in "$p12" \
            -passin "pass:${MEOFIND_CODESIGN_P12_PASS}" \
            -nokeys -out "$tmp_pem" 2>/dev/null; then
            _meofind_trust_cert "$tmp_pem"
        fi
        rm -f "$tmp_pem"
    fi
    _meofind_unlock_keychain_if_possible "$kc"
}

_meofind_create_and_backup_p12() {
    local p12_out="$1"
    local cert_pem_out="$2"
    local tmp
    tmp="$(mktemp -d "${TMPDIR:-/tmp}/meofind-codesign.XXXXXX")"

    cleanup() {
        rm -rf "$tmp"
    }

    if [[ ! -x "$MEOFIND_OPENSSL" ]]; then
        echo "错误: 找不到 $MEOFIND_OPENSSL" >&2
        cleanup
        return 1
    fi

    cat >"$tmp/openssl.cnf" <<EOF
[req]
distinguished_name = req_dn
prompt = no
x509_extensions = v3_ext

[req_dn]
CN = ${MEOFIND_CODESIGN_IDENTITY_NAME}

[v3_ext]
basicConstraints = critical, CA:false
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
subjectKeyIdentifier = hash
EOF

    if ! "$MEOFIND_OPENSSL" req -x509 -newkey rsa:2048 -days 3650 -nodes \
        -keyout "$tmp/key.pem" -out "$tmp/cert.pem" \
        -config "$tmp/openssl.cnf" \
        >/dev/null 2>&1; then
        echo "错误: openssl 生成证书失败" >&2
        cleanup
        return 1
    fi

    if ! "$MEOFIND_OPENSSL" pkcs12 -export \
        -inkey "$tmp/key.pem" -in "$tmp/cert.pem" \
        -out "$tmp/cert.p12" \
        -password "pass:${MEOFIND_CODESIGN_P12_PASS}" \
        -name "$MEOFIND_CODESIGN_IDENTITY_NAME" \
        >/dev/null 2>&1; then
        echo "错误: openssl 导出 p12 失败" >&2
        cleanup
        return 1
    fi

    mkdir -p "$(dirname "$p12_out")"
    cp "$tmp/cert.p12" "$p12_out"
    chmod 600 "$p12_out"
    if [[ -n "$cert_pem_out" ]]; then
        cp "$tmp/cert.pem" "$cert_pem_out"
    fi
    cleanup
    return 0
}

# 解析并导出：MEOFIND_CODESIGN_IDENTITY、MEOFIND_CODESIGN_JUST_CREATED(0|1)
ensure_meofind_codesign_identity() {
    MEOFIND_CODESIGN_JUST_CREATED=0
    export MEOFIND_CODESIGN_JUST_CREATED

    local repo_root="${REPO_ROOT:-}"
    if [[ -z "$repo_root" ]]; then
        local script_dir
        if script_dir="$(_meofind_script_dir)"; then
            repo_root="$(cd "$script_dir/.." && pwd)"
        else
            repo_root="$(pwd)"
        fi
    fi
    local backup_dir="$repo_root/.install.local"
    local p12_backup="$backup_dir/MeoFindDev.p12"
    local kc

    if ! kc="$(_meofind_login_keychain)"; then
        echo "警告: 找不到 login keychain，回退 ad-hoc 签名（每次安装需重授完全磁盘访问）" >&2
        MEOFIND_CODESIGN_IDENTITY="-"
        export MEOFIND_CODESIGN_IDENTITY
        return 0
    fi

    if [[ -f "$repo_root/.install.local.env" ]]; then
        if [[ -z "${SUDO_PASSWORD:-}" && -z "${KEYCHAIN_PASSWORD:-}" ]]; then
            # shellcheck disable=SC1091
            source "$repo_root/.install.local.env"
        fi
    fi

    _meofind_unlock_keychain_if_possible "$kc"

    if _meofind_identity_installed; then
        MEOFIND_CODESIGN_IDENTITY="$MEOFIND_CODESIGN_IDENTITY_NAME"
        export MEOFIND_CODESIGN_IDENTITY
        return 0
    fi

    # 钥匙串里有未信任副本时，先用备份 p12 的 pem 补 trust
    if [[ -f "$p12_backup" ]]; then
        echo "==> 从备份导入/信任代码签名证书: $p12_backup"
        _meofind_import_p12 "$p12_backup" "$kc" ""
        if _meofind_identity_installed; then
            MEOFIND_CODESIGN_IDENTITY="$MEOFIND_CODESIGN_IDENTITY_NAME"
            export MEOFIND_CODESIGN_IDENTITY
            return 0
        fi
        echo "警告: 备份证书仍不可用（可能需手动在钥匙串中信任）" >&2
    fi

    local legacy_backup
    legacy_backup="$(cd "$repo_root/.." && pwd)/.install.local/MeoFindDev.p12"
    if [[ -f "$legacy_backup" && ! -f "$p12_backup" ]]; then
        echo "==> 发现旧路径备份，迁移到 $p12_backup"
        mkdir -p "$backup_dir"
        cp "$legacy_backup" "$p12_backup"
        chmod 600 "$p12_backup"
        _meofind_import_p12 "$p12_backup" "$kc" ""
        if _meofind_identity_installed; then
            MEOFIND_CODESIGN_IDENTITY="$MEOFIND_CODESIGN_IDENTITY_NAME"
            export MEOFIND_CODESIGN_IDENTITY
            return 0
        fi
    fi

    echo "==> 创建稳定代码签名证书「${MEOFIND_CODESIGN_IDENTITY_NAME}」（仅首次）"
    echo "    之后完全磁盘访问可跨重装保留；请勿删除 $p12_backup"
    local tmp_pem
    tmp_pem="$(mktemp)"
    if ! _meofind_create_and_backup_p12 "$p12_backup" "$tmp_pem"; then
        rm -f "$tmp_pem"
        echo "警告: 无法生成证书，回退 ad-hoc 签名" >&2
        MEOFIND_CODESIGN_IDENTITY="-"
        export MEOFIND_CODESIGN_IDENTITY
        return 0
    fi
    _meofind_import_p12 "$p12_backup" "$kc" "$tmp_pem"
    rm -f "$tmp_pem"

    if _meofind_identity_installed; then
        MEOFIND_CODESIGN_IDENTITY="$MEOFIND_CODESIGN_IDENTITY_NAME"
        MEOFIND_CODESIGN_JUST_CREATED=1
        export MEOFIND_CODESIGN_IDENTITY MEOFIND_CODESIGN_JUST_CREATED
        return 0
    fi

    echo "警告: 无法安装「${MEOFIND_CODESIGN_IDENTITY_NAME}」，回退 ad-hoc 签名" >&2
    echo "    可手动检查: security find-identity -v -p codesigning" >&2
    MEOFIND_CODESIGN_IDENTITY="-"
    export MEOFIND_CODESIGN_IDENTITY
    return 0
}
