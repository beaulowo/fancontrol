#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

CONFIG="${1:-Release}"

xcodegen generate
xcodebuild \
  -project FanControl.xcodeproj \
  -scheme FanControl \
  -configuration "$CONFIG" \
  -derivedDataPath build/DerivedData \
  build

APP_PATH="build/DerivedData/Build/Products/${CONFIG}/FanControl.app"
codesign --verify --deep --strict "$APP_PATH"
echo "Built and verified: $APP_PATH"
