import 'package:equatable/equatable.dart';

/// Where the studio server runs (your PC) and the pairing token it printed.
class ServerConnection extends Equatable {
  final String baseUrl; // e.g. http://192.168.1.20:4100
  final String token;

  const ServerConnection({required this.baseUrl, required this.token});

  /// Accepts what the QR code contains ("aishortdrama://connect?url=...&token=..."),
  /// or a plain address typed by hand ("192.168.1.20", "192.168.1.20:4100", "http://...").
  static ServerConnection? tryParse(String raw, {String token = ''}) {
    final text = raw.trim();
    if (text.isEmpty) return null;
    if (text.startsWith('aishortdrama://')) {
      final uri = Uri.tryParse(text);
      final url = uri?.queryParameters['url'];
      final t = uri?.queryParameters['token'] ?? '';
      if (url == null) return null;
      final base = normalizeUrl(url);
      return base == null ? null : ServerConnection(baseUrl: base, token: t);
    }
    final base = normalizeUrl(text);
    return base == null ? null : ServerConnection(baseUrl: base, token: token.trim());
  }

  /// "192.168.1.20" -> "http://192.168.1.20:4100"; keeps an explicit scheme and port; drops a trailing slash.
  static String? normalizeUrl(String input) {
    var s = input.trim();
    if (s.isEmpty) return null;
    if (!s.contains('://')) s = 'http://$s';
    final uri = Uri.tryParse(s);
    if (uri == null || uri.host.isEmpty) return null;
    final port = uri.hasPort ? uri.port : 4100;
    return Uri(scheme: uri.scheme, host: uri.host, port: port).toString().replaceAll(RegExp(r'/$'), '');
  }

  String get hostLabel => Uri.parse(baseUrl).authority;

  @override
  List<Object?> get props => [baseUrl, token];
}
