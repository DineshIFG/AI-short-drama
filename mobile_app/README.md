# AI Short Drama - iOS / Android app

Flutter app (clean architecture + BLoC) for the AI Short Drama studio running on your PC.

## Setup (once)

Needs Flutter 3.35 or newer (`flutter --version`) and, for Android, Android Studio with an SDK.

```powershell
cd mobile_app
powershell -ExecutionPolicy Bypass -File setup.ps1
```

`setup.ps1` (or `setup.sh` on Mac/Linux):

1. `flutter create --platforms=android,ios .` - creates the `android/` and `ios/` folders (your `lib/` is kept)
2. `flutter pub get`
3. `dart run tool/setup_platforms.dart` - Wi-Fi access to the studio (http on the local network), camera for the
   QR code, Photos access, app name "AI Short Drama"
4. `dart run flutter_launcher_icons` - app icon from `assets/icon.png` (adaptive icon on Android)
5. `dart run flutter_native_splash:create` - dark splash screen with the logo

## Run

```powershell
flutter run                       # phone connected with USB debugging
flutter build apk --release       # build\app\outputs\flutter-apk\app-release.apk
```

iPhone: on a Mac, `bash setup.sh`, open `ios/Runner.xcworkspace` in Xcode once to pick your Apple team for signing,
then `flutter run`.

## Connect

1. On the PC run `start-studio.bat` (repo root). It shows a QR code.
2. Phone on the same Wi-Fi, open the app, tap **Scan QR code**.

No camera? Tap *Type the address instead* and enter the address and token shown in the studio window.

## Structure

```
lib/
  core/           theme, API client (token), connection store, media actions (share, save, pickers)
  domain/         entities (series, episode, shot, Flow kit, job) and the repository interface
  data/           JSON mappers and the repository implementation
  presentation/
    session/      pairing: connect page, QR scanner, session cubit
    series/       series list, new series, series detail, character sheet
    episode/      episode tabs (Shots, Script, Cast, Produce), shot page with the Flow kit
    settings/
```
