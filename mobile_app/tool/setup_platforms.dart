// Adds what the app needs to the android/ and ios/ folders that `flutter create` generates:
// network access to the studio server on your PC (plain http on Wi-Fi), camera (QR pairing),
// photo library (pick clips, save videos) and the app name.
//
// Safe to run more than once: every change checks whether it is already there.
//   dart run tool/setup_platforms.dart
import 'dart:io';

const appName = 'ScenaAI';
const appId = 'com.scenaai.app';

void main() {
  var ok = true;
  ok &= _android();
  ok &= _ios();
  ok &= _podfile();
  ok &= _iosDeploymentTarget();
  ok &= _androidSkipLintVital();
  ok &= _androidMinSdk();
  ok &= _appId();
  ok &= _androidSigning();
  stdout.writeln(ok ? '\nPlatform setup done.' : '\nPlatform setup finished with warnings (see above).');
}

String? _read(String path) {
  final f = File(path);
  if (!f.existsSync()) {
    stdout.writeln('  skip: $path not found (run "flutter create --platforms=android,ios ." first)');
    return null;
  }
  return f.readAsStringSync();
}

bool _android() {
  const path = 'android/app/src/main/AndroidManifest.xml';
  final raw = _read(path);
  if (raw == null) return false;
  var xml = raw;
  final before = raw;

  const permissions = [
    '<uses-permission android:name="android.permission.INTERNET"/>',
    '<uses-permission android:name="android.permission.CAMERA"/>',
    '<uses-permission android:name="android.permission.WRITE_EXTERNAL_STORAGE" android:maxSdkVersion="28"/>',
  ];
  for (final p in permissions) {
    final name = RegExp(r'android:name="([^"]+)"').firstMatch(p)!.group(1)!;
    if (!xml.contains('"$name"')) {
      xml = xml.replaceFirst('<application', '$p\n    <application');
    }
  }

  // The studio server on your PC speaks plain http on the local network.
  if (!xml.contains('usesCleartextTraffic')) {
    xml = xml.replaceFirst('<application', '<application\n        android:usesCleartextTraffic="true"');
  }
  xml = xml.replaceFirst(RegExp(r'android:label="[^"]*"'), 'android:label="$appName"');

  // url_launcher: allow opening https links (Google Flow, Gemini) on Android 11+.
  const viewHttps = '''
        <intent>
            <action android:name="android.intent.action.VIEW" />
            <data android:scheme="https" />
        </intent>''';
  if (!xml.contains('android:scheme="https"')) {
    if (xml.contains('<queries>')) {
      xml = xml.replaceFirst('<queries>', '<queries>$viewHttps');
    } else {
      xml = xml.replaceFirst('</manifest>', '    <queries>$viewHttps\n    </queries>\n</manifest>');
    }
  }

  if (xml != before) {
    File(path).writeAsStringSync(xml);
    stdout.writeln('  android: AndroidManifest.xml updated');
  } else {
    stdout.writeln('  android: already set up');
  }
  return true;
}

bool _ios() {
  const path = 'ios/Runner/Info.plist';
  final raw = _read(path);
  if (raw == null) return false;
  var plist = raw;
  final before = raw;

  final entries = <String, String>{
    'NSCameraUsageDescription': '<string>Scan the QR code shown by the studio on your PC to connect.</string>',
    'NSPhotoLibraryUsageDescription': '<string>Pick images and Flow video clips to add to your episode.</string>',
    'NSPhotoLibraryAddUsageDescription': '<string>Save finished episodes and reference images to your Photos.</string>',
    'NSLocalNetworkUsageDescription': '<string>Connect to the ScenaAI studio running on your PC over Wi-Fi.</string>',
    'NSAppTransportSecurity':
        '<dict>\n\t\t<key>NSAllowsArbitraryLoads</key>\n\t\t<true/>\n\t\t<key>NSAllowsLocalNetworking</key>\n\t\t<true/>\n\t</dict>',
  };
  final buffer = StringBuffer();
  for (final e in entries.entries) {
    if (!plist.contains('<key>${e.key}</key>')) buffer.write('\t<key>${e.key}</key>\n\t${e.value}\n');
  }
  if (buffer.isNotEmpty) {
    final end = plist.lastIndexOf('</dict>');
    plist = plist.substring(0, end) + buffer.toString() + plist.substring(end);
  }

  final display = RegExp(r'(<key>CFBundleDisplayName</key>\s*<string>)[^<]*(</string>)');
  if (display.hasMatch(plist)) {
    plist = plist.replaceFirstMapped(display, (m) => '${m[1]}$appName${m[2]}');
  }

  if (plist != before) {
    File(path).writeAsStringSync(plist);
    stdout.writeln('  ios: Info.plist updated');
  } else {
    stdout.writeln('  ios: already set up');
  }
  return true;
}

/// Android lint ("lintVital") crashes inside some plugins (image_picker_android) on recent AGP versions.
/// It only checks plugin source code, so it is skipped for release builds.
bool _androidSkipLintVital() {
  const marker = '// ai_short_drama: skip lintVital';
  final kts = File('android/build.gradle.kts');
  final groovy = File('android/build.gradle');
  final file = kts.existsSync() ? kts : groovy;
  if (!file.existsSync()) return true;
  final text = file.readAsStringSync();
  if (text.contains(marker)) return true;
  final snippet = kts.existsSync()
      ? '\n$marker\ngradle.taskGraph.whenReady {\n    allTasks.filter { it.name.startsWith("lintVital") }.forEach { it.enabled = false }\n}\n'
      : '\n$marker\ngradle.taskGraph.whenReady { graph ->\n    graph.allTasks.findAll { it.name.startsWith("lintVital") }.each { it.enabled = false }\n}\n';
  file.writeAsStringSync(text + snippet);
  stdout.writeln('  android: release lint (lintVital) disabled');
  return true;
}

/// Store id: com.scenaai.app on both platforms (the Dart package keeps its old name).
bool _appId() {
  for (final path in ['android/app/build.gradle.kts', 'android/app/build.gradle']) {
    final f = File(path);
    if (!f.existsSync()) continue;
    final text = f.readAsStringSync();
    final updated = text.replaceAll(RegExp(r'applicationId\s*=?\s*"[^"]+"'), path.endsWith('.kts') ? 'applicationId = "$appId"' : 'applicationId "$appId"');
    if (updated != text) f.writeAsStringSync(updated);
  }
  final pbx = File('ios/Runner.xcodeproj/project.pbxproj');
  if (pbx.existsSync()) {
    final text = pbx.readAsStringSync();
    final updated = text
        .replaceAll(RegExp(r'PRODUCT_BUNDLE_IDENTIFIER = [^;]*RunnerTests;'), 'PRODUCT_BUNDLE_IDENTIFIER = $appId.RunnerTests;')
        .replaceAll(RegExp(r'PRODUCT_BUNDLE_IDENTIFIER = (?![^;]*RunnerTests)[^;]+;'), 'PRODUCT_BUNDLE_IDENTIFIER = $appId;');
    if (updated != text) pbx.writeAsStringSync(updated);
  }
  stdout.writeln('  app id: $appId');
  return true;
}

/// Release signing with the Play upload key when android/key.properties exists (CI writes it from secrets).
bool _androidSigning() {
  final f = File('android/app/build.gradle.kts');
  if (!f.existsSync()) return true;
  var text = f.readAsStringSync();
  const marker = '// scenaai: release signing';
  if (text.contains(marker)) return true;
  // Imports go at the top of a .kts file (inside the script `java` means the Gradle java extension).
  text = 'import java.io.FileInputStream\nimport java.util.Properties\n\n$text';
  text = text.replaceFirst('android {', '''$marker
val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
if (keystorePropertiesFile.exists()) {
    keystoreProperties.load(FileInputStream(keystorePropertiesFile))
}

android {
    signingConfigs {
        create("release") {
            if (keystorePropertiesFile.exists()) {
                keyAlias = keystoreProperties["keyAlias"] as String
                keyPassword = keystoreProperties["keyPassword"] as String
                storeFile = file(keystoreProperties["storeFile"] as String)
                storePassword = keystoreProperties["storePassword"] as String
            }
        }
    }
''');
  text = text.replaceAll('signingConfig = signingConfigs.getByName("debug")',
      'signingConfig = if (keystorePropertiesFile.exists()) signingConfigs.getByName("release") else signingConfigs.getByName("debug")');
  f.writeAsStringSync(text);
  stdout.writeln('  android: release signing from key.properties (if present)');
  return true;
}

/// FFmpeg (phone mode) needs Android 7.0 / API 24 or newer.
bool _androidMinSdk() {
  final kts = File('android/app/build.gradle.kts');
  final groovy = File('android/app/build.gradle');
  if (kts.existsSync()) {
    final text = kts.readAsStringSync();
    final updated = text.replaceAll(RegExp(r'minSdk\s*=\s*flutter\.minSdkVersion'), 'minSdk = maxOf(24, flutter.minSdkVersion)');
    if (updated != text) {
      kts.writeAsStringSync(updated);
      stdout.writeln('  android: minSdk >= 24');
    }
  } else if (groovy.existsSync()) {
    final text = groovy.readAsStringSync();
    final updated = text.replaceAll(RegExp(r'minSdkVersion\s+flutter\.minSdkVersion'), 'minSdkVersion Math.max(24, flutter.minSdkVersion)');
    if (updated != text) {
      groovy.writeAsStringSync(updated);
      stdout.writeln('  android: minSdk >= 24');
    }
  }
  return true;
}

/// The Runner target must not be older than the plugins (mobile_scanner).
bool _iosDeploymentTarget() {
  final f = File('ios/Runner.xcodeproj/project.pbxproj');
  if (!f.existsSync()) return true;
  final text = f.readAsStringSync();
  final updated = text.replaceAll(RegExp(r'IPHONEOS_DEPLOYMENT_TARGET = [0-9.]+;'), 'IPHONEOS_DEPLOYMENT_TARGET = 15.5;');
  if (updated != text) {
    f.writeAsStringSync(updated);
    stdout.writeln('  ios: deployment target set to 15.5');
  }
  return true;
}

/// mobile_scanner needs a newer iOS than the template default.
bool _podfile() {
  final f = File('ios/Podfile');
  if (!f.existsSync()) return true; // created by the first "pod install" on a Mac
  final text = f.readAsStringSync();
  final line = RegExp(r"^#?\s*platform :ios, '[^']*'", multiLine: true);
  final updated = line.hasMatch(text) ? text.replaceFirst(line, "platform :ios, '15.5'") : "platform :ios, '15.5'\n$text";
  if (updated != text) {
    f.writeAsStringSync(updated);
    stdout.writeln("  ios: Podfile platform set to 15.5");
  }
  return true;
}
