import 'package:ai_short_drama/core/network/server_connection.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('QR pairing link is parsed', () {
    final c = ServerConnection.tryParse('aishortdrama://connect?url=http%3A%2F%2F192.168.1.20%3A4100&token=abc123');
    expect(c, isNotNull);
    expect(c!.baseUrl, 'http://192.168.1.20:4100');
    expect(c.token, 'abc123');
  });

  test('typed address gets http and the default port', () {
    expect(ServerConnection.normalizeUrl('192.168.1.20'), 'http://192.168.1.20:4100');
    expect(ServerConnection.normalizeUrl('http://10.0.0.5:5000/'), 'http://10.0.0.5:5000');
  });

  test('garbage is rejected', () {
    expect(ServerConnection.tryParse(''), isNull);
    expect(ServerConnection.tryParse('aishortdrama://connect?token=x'), isNull);
  });
}
