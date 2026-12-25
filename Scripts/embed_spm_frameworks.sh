#!/bin/bash
# 将 SPM binary XCFramework（如 GLTFKit2）嵌入 App Contents/Frameworks。
# 由 build_and_run.sh 调用；参数：BUILD_CONFIG FRAMEWORKS_DIR
set -euo pipefail

BUILD_CONFIG="${1:?BUILD_CONFIG required}"
FRAMEWORKS_DIR="${2:?FRAMEWORKS_DIR required}"
mkdir -p "$FRAMEWORKS_DIR"

copy_framework() {
    local src="$1"
    local name
    name=$(basename "$src")
    echo "==> 嵌入框架: $name"
    rm -rf "$FRAMEWORKS_DIR/$name"
    cp -R "$src" "$FRAMEWORKS_DIR/"
}

# Prefer macOS universal / arm64 slice from xcframework
candidates=()
while IFS= read -r path; do
    [ -n "$path" ] || continue
    candidates+=("$path")
done < <(
    find -L ".build" \
        \( -path "*/macos-arm64_x86_64/GLTFKit2.framework" \
           -o -path "*/macos-arm64/GLTFKit2.framework" \
           -o -path "*/GLTFKit2.xcframework/macos-arm64_x86_64/GLTFKit2.framework" \
           -o -name "GLTFKit2.framework" \) \
        -type d 2>/dev/null | sort -u
)

if [ "${#candidates[@]}" -eq 0 ]; then
    echo "Warning: GLTFKit2.framework not found under .build (3D glTF preview may fail at runtime)"
    exit 0
fi

# Prefer universal slice if present
preferred=""
for path in "${candidates[@]}"; do
    case "$path" in
        *macos-arm64_x86_64*) preferred="$path"; break ;;
    esac
done
if [ -z "$preferred" ]; then
    preferred="${candidates[0]}"
fi
copy_framework "$preferred"
