import 'package:shared_preferences/shared_preferences.dart';

import '../network/server_connection.dart';

/// Remembers the paired studio server between app launches.
class ConnectionStore {
  static const _urlKey = 'server_url';
  static const _tokenKey = 'server_token';

  final SharedPreferences _prefs;

  ConnectionStore(this._prefs);

  ServerConnection? load() {
    final url = _prefs.getString(_urlKey);
    if (url == null || url.isEmpty) return null;
    return ServerConnection(baseUrl: url, token: _prefs.getString(_tokenKey) ?? '');
  }

  Future<void> save(ServerConnection c) async {
    await _prefs.setString(_urlKey, c.baseUrl);
    await _prefs.setString(_tokenKey, c.token);
  }

  Future<void> clear() async {
    await _prefs.remove(_urlKey);
    await _prefs.remove(_tokenKey);
  }
}
