# AI Short Drama - one-time setup of the Flutter app (Windows PowerShell).
#   cd mobile_app
#   powershell -ExecutionPolicy Bypass -File setup.ps1
$ErrorActionPreference = 'Stop'
Set-Location $PSScriptRoot

Write-Host '1/5 Creating android/ and ios/ project folders (your lib/ code is kept)...'
flutter create --org com.dineshifg --project-name ai_short_drama --platforms=android,ios .

Write-Host '2/5 Getting packages...'
flutter pub get

Write-Host '3/5 Permissions, network and app name...'
dart run tool/setup_platforms.dart

Write-Host '4/5 App icon from assets/icon.png...'
dart run flutter_launcher_icons

Write-Host '5/5 Splash screen...'
dart run flutter_native_splash:create

Write-Host ''
Write-Host 'Done. Connect your Android phone (USB debugging on) and run:  flutter run'
Write-Host 'Release APK:  flutter build apk --release   (build\app\outputs\flutter-apk\app-release.apk)'
