#!/usr/bin/env bash
set -euo pipefail

# Builds an unsigned ARM64 iOS device executable (iphoneos SDK),
# generates its matching dSYM, and packages Payload/ExampleApp.app into ExampleApp.ipa.
# No Apple Developer provisioning profile or code signing is required.

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
BUILD_DIR="$SCRIPT_DIR/build"
APP_DIR="$BUILD_DIR/Payload/ExampleApp.app"

rm -rf "$BUILD_DIR"
mkdir -p "$APP_DIR"

IOS_SDK="$(xcrun --sdk iphoneos --show-sdk-path)"

echo "Compiling ARM64 iOS executable (iphoneos SDK)..."
xcrun --sdk iphoneos swiftc \
  -O \
  -g \
  -parse-as-library \
  -target arm64-apple-ios17.0 \
  -sdk "$IOS_SDK" \
  "$SCRIPT_DIR/App.swift" \
  -o "$APP_DIR/ExampleApp"

echo "Generating matching dSYM..."
xcrun dsymutil "$APP_DIR/ExampleApp" -o "$BUILD_DIR/ExampleApp.dSYM"

cp "$SCRIPT_DIR/Info.plist" "$APP_DIR/Info.plist"

echo "Packaging ExampleApp.ipa..."
(cd "$BUILD_DIR" && zip -qr "ExampleApp.ipa" Payload)

echo "Built: $BUILD_DIR/ExampleApp.ipa"
echo "dSYM:  $BUILD_DIR/ExampleApp.dSYM"
