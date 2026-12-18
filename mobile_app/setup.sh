#!/usr/bin/env bash
# AI Short Drama - one-time setup of the Flutter app (macOS / Linux).
#   cd mobile_app && bash setup.sh
set -euo pipefail
cd "$(dirname "$0")"
echo "1/5 Creating android/ and ios/ project folders (your lib/ code is kept)..."
flutter create --org com.dineshifg --project-name ai_short_drama --platforms=android,ios .
echo "2/5 Getting packages..."
flutter pub get
echo "3/5 Permissions, network and app name..."
dart run tool/setup_platforms.dart
echo "4/5 App icon..."
dart run flutter_launcher_icons
echo "5/5 Splash screen..."
dart run flutter_native_splash:create
if [[ "$(uname)" == "Darwin" ]]; then
  (cd ios && pod install) || true
  dart run tool/setup_platforms.dart
fi
echo
echo "Done. Run:  flutter run"
