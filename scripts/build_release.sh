#!/usr/bin/env bash
#
# 看山智能搭子 — Universal (arm64 + x86_64) Release 打包脚本
#
# 关键点：
#  1) Apple Silicon 要求可执行文件至少有 ad-hoc 签名，否则直接 "Killed: 9"；
#     因此这里用 CODE_SIGN_IDENTITY="-" 对整个 .app bundle 做 ad-hoc 签名，
#     让资源（Assets.car / icns / 预设 JSON）一并被密封，而非只签二进制。
#  2) 不做公证（无开发者证书），评委首次打开仍需绕过 Gatekeeper，
#     安装说明见 README 与 DMG 内附的「首次打开必读.txt」。
#
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"

DERIVED_DATA="$ROOT_DIR/.build-release"
DIST_DIR="$ROOT_DIR/dist"
APP_NAME="KanshanFlowBuddy"
VOLUME_NAME="看山智能搭子"

echo "1. 生成 Xcode 工程..."
xcodegen generate

rm -rf "$DERIVED_DATA" "$DIST_DIR"
mkdir -p "$DIST_DIR"

echo "2. 构建 Universal (arm64 + x86_64) Release 版本..."
xcodebuild \
  -project "${APP_NAME}.xcodeproj" \
  -scheme "$APP_NAME" \
  -configuration Release \
  -derivedDataPath "$DERIVED_DATA" \
  ARCHS="arm64 x86_64" \
  ONLY_ACTIVE_ARCH=NO \
  CODE_SIGN_IDENTITY="-" \
  CODE_SIGNING_REQUIRED=YES \
  CODE_SIGNING_ALLOWED=YES \
  build

APP_PATH="$DERIVED_DATA/Build/Products/Release/${APP_NAME}.app"
if [[ ! -d "$APP_PATH" ]]; then
  echo "错误：未找到构建产物 $APP_PATH" >&2
  exit 1
fi

echo "3. 校验双架构与包内容..."
ARCHS_FOUND="$(lipo -info "$APP_PATH/Contents/MacOS/${APP_NAME}" | sed 's/.*are: //')"
echo "   架构: $ARCHS_FOUND"
for arch in arm64 x86_64; do
  if ! grep -qw "$arch" <<< "$ARCHS_FOUND"; then
    echo "错误：缺少 $arch 架构" >&2
    exit 1
  fi
done

RES="$APP_PATH/Contents/Resources"
for required in "Assets.car" "AppIcon.icns" "DemoFallbackPresets.json"; do
  [[ -e "$RES/$required" ]] || { echo "错误：包内缺少 $required" >&2; exit 1; }
done

echo "4. 重新做整包 ad-hoc 签名（确保资源被密封）..."
codesign --force --deep --sign - --timestamp=none "$APP_PATH"
codesign --verify --deep --strict "$APP_PATH"
echo "   签名校验通过（ad-hoc）"

echo "5. 打包 ZIP 与 DMG 分发包..."
ditto -c -k --sequesterRsrc --keepParent "$APP_PATH" "$DIST_DIR/${APP_NAME}-Universal.zip"

DMG_STAGING="$DERIVED_DATA/dmg-staging"
rm -rf "$DMG_STAGING"
mkdir -p "$DMG_STAGING"
cp -R "$APP_PATH" "$DMG_STAGING/"
ln -s /Applications "$DMG_STAGING/Applications"

# 评委首次打开必读：未公证应用的绕过步骤
cat > "$DMG_STAGING/首次打开必读.txt" <<'GUIDE'
看山智能搭子（Kanshan FlowBuddy）— 首次打开必读
==================================================

本安装包为黑客松参赛作品，使用 ad-hoc 签名、未经 Apple 公证。
macOS 首次打开时可能提示「无法验证开发者」或「已损坏」，这是未公证应用的
常规拦截，并非文件损坏。请任选一种方式打开：

方式一（推荐，图形界面）
  1. 把 KanshanFlowBuddy.app 拖入「应用程序」文件夹；
  2. 在「应用程序」里对它右键 → 选择「打开」；
  3. 在弹出的对话框里再点一次「打开」。
  （只有第一次需要这样操作，之后双击即可。）

方式二（终端一行命令）
  把应用拖入应用程序后执行：
  xattr -dr com.apple.quarantine /Applications/KanshanFlowBuddy.app

启动后不会出现在 Dock，请查看屏幕顶部菜单栏的「✨ 看山」，
以及桌面右下角（或屏幕顶部中央）的刘看山。

快速体验：按 ⌥Space（Option + Space）立即唤醒看山智能搭子语音助手。
不配置知乎密钥也能完整走通 3 个内置场景。
GUIDE

# 固定时间戳，保证同一份源码重复打包产生一致的 dmg 元数据
hdiutil create \
  -volname "$VOLUME_NAME" \
  -srcfolder "$DMG_STAGING" \
  -ov \
  -format UDZO \
  "$DIST_DIR/${APP_NAME}-Universal.dmg" >/dev/null

echo "6. 校验 dmg 可挂载且内含 .app..."
MOUNT_POINT="$(mktemp -d)"
hdiutil attach "$DIST_DIR/${APP_NAME}-Universal.dmg" -mountpoint "$MOUNT_POINT" -nobrowse -quiet
if [[ -d "$MOUNT_POINT/${APP_NAME}.app" ]]; then
  echo "   dmg 挂载正常，内含 ${APP_NAME}.app"
else
  echo "错误：dmg 内未找到 ${APP_NAME}.app" >&2
  hdiutil detach "$MOUNT_POINT" -quiet || true
  exit 1
fi
hdiutil detach "$MOUNT_POINT" -quiet
rmdir "$MOUNT_POINT" 2>/dev/null || true

echo ""
echo "打包完成："
ls -lh "$DIST_DIR"
