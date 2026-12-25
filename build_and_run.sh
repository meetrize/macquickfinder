#!/bin/bash

# Exit on any error
set -e
set -o pipefail

# release（默认）或 debug（编译更快，适合日常迭代；可用 ./build_debug.sh）
BUILD_CONFIG="${BUILD_CONFIG:-release}"
FAST_DEBUG="${FAST_DEBUG:-0}"

filter_known_spm_warnings() {
    awk '
        /could not determine XCTest paths/ { skip=1; next }
        skip && (/^[[:space:]]+/ || /xcrun: error/ || /PlatformPath/) { next }
        { skip=0; print }
    '
}

echo "==> 编译 String Catalog (.xcstrings -> .lproj)"
bash Scripts/compile_localizations.sh

# Catalog 在 Localization/（Sources 外），Resources 仅含 .lproj；可直接 swift build。

# Build the project
build_args=(-c "$BUILD_CONFIG" --disable-automatic-resolution)
if [ "$BUILD_CONFIG" = "debug" ] && [ "$FAST_DEBUG" = "1" ]; then
    # 仅编译 Explorer 可执行产物；--product 会链接二进制，--target 只编译不链接
    build_args+=(--product Explorer -q)
fi

if [ "$BUILD_CONFIG" = "debug" ] && [ "$FAST_DEBUG" = "1" ]; then
    swift build "${build_args[@]}"
    swift build -c "$BUILD_CONFIG" --product DocumentOpener -q
    swift build -c "$BUILD_CONFIG" --product meofind -q
else
    swift build "${build_args[@]}" 2>&1 | filter_known_spm_warnings
    swift build -c "$BUILD_CONFIG" --product DocumentOpener -q 2>&1 | filter_known_spm_warnings
    swift build -c "$BUILD_CONFIG" --product meofind -q 2>&1 | filter_known_spm_warnings
fi
build_status=$?
if [ "$build_status" -ne 0 ]; then
    exit "$build_status"
fi

# Create the app bundle structure
APP_NAME="MeoFind.app"
APP_DIR="$APP_NAME/Contents"
MACOS_DIR="$APP_DIR/MacOS"
RESOURCES_DIR="$APP_DIR/Resources"
FRAMEWORKS_DIR="$APP_DIR/Frameworks"
APP_ROOT_DIR="$APP_NAME"

mkdir -p "$MACOS_DIR"
mkdir -p "$RESOURCES_DIR"
mkdir -p "$FRAMEWORKS_DIR"

# Copy the executable
cp ".build/$BUILD_CONFIG/Explorer" "$MACOS_DIR/"

# Embed meofind CLI（设置 → AI → 安装命令行工具 → ~/.local/bin/meofind）
mkdir -p "$RESOURCES_DIR/bin"
if [ -f ".build/$BUILD_CONFIG/meofind" ]; then
    cp ".build/$BUILD_CONFIG/meofind" "$RESOURCES_DIR/bin/meofind"
    chmod +x "$RESOURCES_DIR/bin/meofind"
else
    echo "Warning: meofind CLI binary not found at .build/$BUILD_CONFIG/meofind"
fi

# Embed Document Opener helper (分离「默认打开」与 NSFileViewer，以区分 open / open -R)
HELPER_APP_DIR="$APP_DIR/Library/Helpers/MeoFindDocumentOpener.app/Contents"
mkdir -p "$HELPER_APP_DIR/MacOS"
cp ".build/$BUILD_CONFIG/DocumentOpener" "$HELPER_APP_DIR/MacOS/DocumentOpener"
cp Explorer/DocumentOpener-Info.plist "$HELPER_APP_DIR/Info.plist"
chmod +x "$HELPER_APP_DIR/MacOS/DocumentOpener"
echo "APPL????" > "$HELPER_APP_DIR/PkgInfo"

# Copy SPM localization resource bundles
copy_spm_bundle() {
    local pattern="$1"
    local bundle_path
    bundle_path=$(find -L ".build/$BUILD_CONFIG" -name "$pattern" -type d 2>/dev/null | head -1)
    if [ -n "$bundle_path" ]; then
        rm -rf "$MACOS_DIR/$pattern" "$RESOURCES_DIR/$pattern" "$APP_ROOT_DIR/$pattern"
        # Bundle.module 从可执行文件同目录加载；Resources 供标准 bundle 链路。
        cp -R "$bundle_path" "$MACOS_DIR/"
        cp -R "$bundle_path" "$RESOURCES_DIR/"
    else
        echo "Warning: SPM resource bundle not found: $pattern"
    fi
}
copy_spm_bundle "Explorer_Explorer.bundle"
copy_spm_bundle "Explorer_FileList.bundle"

# Embed SPM binary frameworks (e.g. GLTFKit2) and point @rpath at Contents/Frameworks
bash Scripts/embed_spm_frameworks.sh "$BUILD_CONFIG" "$FRAMEWORKS_DIR"
if [ -d "$FRAMEWORKS_DIR/GLTFKit2.framework" ]; then
    install_name_tool -add_rpath "@executable_path/../Frameworks" "$MACOS_DIR/Explorer" 2>/dev/null \
        || true
fi

# Copy Info.plist localizations
for lproj in Explorer/Resources/*.lproj; do
    if [ -d "$lproj" ]; then
        cp -R "$lproj" "$RESOURCES_DIR/"
    fi
done

# Create Info.plist in Contents directory
cp Explorer/Info.plist "$APP_DIR/"

# Create PkgInfo
echo "APPL????" > "$APP_DIR/PkgInfo"

# Create app icon from PNG
ICON_PNG="Explorer/Resources/icon.png"
ICON_PATH="$RESOURCES_DIR/AppIcon.icns"
ICONSET_DIR="$RESOURCES_DIR/AppIcon.iconset"

if [ -f "$ICON_PNG" ]; then
    # debug 快速模式：已有 icns 则完全跳过；否则仅在 PNG 更新时重建
    icon_stale=false
    if [ ! -f "$ICON_PATH" ] || [ "$ICON_PNG" -nt "$ICON_PATH" ]; then
        icon_stale=true
    fi
    if [ "$FAST_DEBUG" = "1" ] && [ -f "$ICON_PATH" ]; then
        icon_stale=false
    fi
    if [ "$icon_stale" = true ]; then
        mkdir -p "$ICONSET_DIR"
        sips -z 16 16 "$ICON_PNG" --out "${ICONSET_DIR}/icon_16x16.png" >/dev/null
        sips -z 32 32 "$ICON_PNG" --out "${ICONSET_DIR}/icon_16x16@2x.png" >/dev/null
        sips -z 32 32 "$ICON_PNG" --out "${ICONSET_DIR}/icon_32x32.png" >/dev/null
        sips -z 64 64 "$ICON_PNG" --out "${ICONSET_DIR}/icon_32x32@2x.png" >/dev/null
        sips -z 128 128 "$ICON_PNG" --out "${ICONSET_DIR}/icon_128x128.png" >/dev/null
        sips -z 256 256 "$ICON_PNG" --out "${ICONSET_DIR}/icon_128x128@2x.png" >/dev/null
        sips -z 256 256 "$ICON_PNG" --out "${ICONSET_DIR}/icon_256x256.png" >/dev/null
        sips -z 512 512 "$ICON_PNG" --out "${ICONSET_DIR}/icon_256x256@2x.png" >/dev/null
        sips -z 512 512 "$ICON_PNG" --out "${ICONSET_DIR}/icon_512x512.png" >/dev/null
        sips -z 1024 1024 "$ICON_PNG" --out "${ICONSET_DIR}/icon_512x512@2x.png" >/dev/null
        iconutil -c icns "$ICONSET_DIR" >/dev/null 2>&1
    fi

    if ! grep -q "CFBundleIconFile" "$APP_DIR/Info.plist"; then
        sed -i '' 's/<dict>/<dict>\
    <key>CFBundleIconFile<\/key>\
    <string>AppIcon<\/string>/' "$APP_DIR/Info.plist"
    fi
else
    EXISTING_ICON="Explorer/Resources/AppIcon.icns"
    if [ ! -f "$EXISTING_ICON" ]; then
        EXISTING_ICON="Explorer.app/Contents/Resources/AppIcon.icns"
    fi
    if [ -f "$EXISTING_ICON" ] && [ "$EXISTING_ICON" != "$ICON_PATH" ]; then
        cp "$EXISTING_ICON" "$ICON_PATH"
    fi
fi

# Make the binary executable
chmod +x "$MACOS_DIR/Explorer"

# 稳定本地签名（避免 ad-hoc 每次换 cdhash 导致完全磁盘访问失效）
ENTITLEMENTS="Explorer/Explorer.entitlements"
HELPER_BINARY="$APP_DIR/Library/Helpers/MeoFindDocumentOpener.app/Contents/MacOS/DocumentOpener"
# shellcheck source=Scripts/ensure_dev_codesign_identity.sh
source "$(cd "$(dirname "$0")" && pwd)/Scripts/ensure_dev_codesign_identity.sh"
ensure_meofind_codesign_identity
CODESIGN_IDENTITY="${MEOFIND_CODESIGN_IDENTITY:--}"

sign_meofind_app() {
    local identity="${CODESIGN_IDENTITY}"
    local entitlements_arg=()
    if [ -f "$ENTITLEMENTS" ]; then
        entitlements_arg=(--entitlements "$ENTITLEMENTS")
    fi
    for bundle in "$MACOS_DIR"/Explorer_*.bundle; do
        [ -d "$bundle" ] || continue
        codesign --force --sign "$identity" "$bundle"
    done
    for framework in "$FRAMEWORKS_DIR"/*.framework; do
        [ -d "$framework" ] || continue
        codesign --force --sign "$identity" --timestamp=none "$framework"
    done
    codesign --force --sign "$identity" "${entitlements_arg[@]}" "$MACOS_DIR/Explorer" \
        && codesign --force --sign "$identity" "$HELPER_BINARY" \
        && codesign --force --sign "$identity" "$APP_DIR/Library/Helpers/MeoFindDocumentOpener.app" \
        && codesign --force --sign "$identity" "./$APP_NAME"
}

echo "==> 代码签名身份: ${CODESIGN_IDENTITY}"
if sign_meofind_app; then
    :
else
    echo "Warning: codesign failed"
fi

# Quit any running instance so the new binary is loaded on launch
osascript -e 'tell application "MeoFind" to quit' >/dev/null 2>&1 || true
sleep 0.1

if [[ "${SKIP_OPEN:-0}" != "1" ]]; then
    # Open the app
    open "./$APP_NAME"
fi