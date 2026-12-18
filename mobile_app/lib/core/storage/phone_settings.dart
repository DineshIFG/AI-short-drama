import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Where the studio runs: on a PC (paired over Wi-Fi) or on this phone.
enum AppMode { none, pc, phone }

/// Phone-mode settings. The Gemini API key lives in the Keychain / Android Keystore, never in plain storage.
class PhoneSettings {
  static const _modeKey = 'app_mode';
  static const _modelsKey = 'gemini_models';
  static const _geminiKey = 'gemini_api_key';

  final SharedPreferences _prefs;
  final FlutterSecureStorage _secure;

  PhoneSettings(this._prefs, {FlutterSecureStorage? secure}) : _secure = secure ?? const FlutterSecureStorage();

  AppMode get mode => AppMode.values.firstWhere((m) => m.name == _prefs.getString(_modeKey), orElse: () => AppMode.none);
  Future<void> setMode(AppMode m) => _prefs.setString(_modeKey, m.name);

  List<String> get models {
    final v = _prefs.getStringList(_modelsKey);
    return v == null || v.isEmpty ? const ['gemini-3.5-flash', 'gemini-flash-latest', 'gemini-3.5-flash-lite'] : v;
  }

  Future<void> setModels(List<String> models) => _prefs.setStringList(_modelsKey, models);

  Future<String?> readGeminiKey() => _secure.read(key: _geminiKey);
  Future<void> writeGeminiKey(String key) => _secure.write(key: _geminiKey, value: key);
  Future<void> deleteGeminiKey() => _secure.delete(key: _geminiKey);
}
