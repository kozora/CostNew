#!/usr/bin/env bash
set -euo pipefail

# 在 macOS（已安装 Xcode 15.3+ 与 Flutter 3.50.3）上生成未签名 IPA。
# 用法：bash scripts/build_unsigned_ipa.sh [输出目录]
# 产物：build/ios/ipa/iCostClone-unsigned.ipa
# 签名：使用你自己的 Apple Developer 证书/描述文件，在 Xcode Organizer 或 zsign 中签名后安装。

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
APP_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
cd "$APP_DIR"

if ! command -v flutter >/dev/null 2>&1; then
  echo "未找到 flutter。请先安装 Flutter 3.50.3 并加入 PATH。" >&2
  exit 1
fi
if ! command -v xcodebuild >/dev/null 2>&1; then
  echo "未找到 xcodebuild。请在 macOS + Xcode 环境中运行本脚本。" >&2
  exit 1
fi

echo "==> Flutter 版本"
flutter --version

# ML Kit iOS 走 Swift Package Manager；确保该开关打开（Flutter 3.50 默认通常已开启）
flutter config --enable-swift-package-manager >/dev/null 2>&1 || true

echo "==> 获取 Dart 依赖"
flutter pub get

echo "==> CocoaPods 安装"
if [ -f ios/Podfile ]; then
  (cd ios && pod install --repo-update)
fi

echo "==> 构建 iOS Release（不签名）"
flutter build ios --release --no-codesign

APP_PATH="build/ios/iphoneos/Runner.app"
if [ ! -d "$APP_PATH" ]; then
  echo "未找到 $APP_PATH，构建可能失败。" >&2
  exit 1
fi

OUT_DIR_INPUT="${1:-build/ios/ipa}"
mkdir -p "$OUT_DIR_INPUT"
OUT_DIR="$(cd "$OUT_DIR_INPUT" && pwd)"
WORK_DIR="$(mktemp -d)"
trap 'rm -rf "$WORK_DIR"' EXIT
mkdir -p "$WORK_DIR/Payload"
cp -R "$APP_PATH" "$WORK_DIR/Payload/Runner.app"

OUT_FILE="$OUT_DIR/iCostClone-unsigned.ipa"
rm -f "$OUT_FILE"
(
  cd "$WORK_DIR"
  zip -qry "$OUT_FILE" Payload
)
echo "==> 未签名 IPA 已生成：$OUT_FILE"
echo "下一步：用你的证书签名，例如 Xcode 打开 ios/Runner.xcworkspace 配置 Team 后 Product > Archive，或使用 zsign/重签工具。"
