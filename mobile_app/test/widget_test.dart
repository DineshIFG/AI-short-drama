import 'package:ai_short_drama/core/utils/formatters.dart';
import 'package:flutter_test/flutter_test.dart';

// Kept so "flutter create ." does not add its counter-app test (it only creates missing files).
void main() {
  test('seconds are shown as s or m:ss', () {
    expect(formatSeconds(8), '8s');
    expect(formatSeconds(75), '1:15');
    expect(humanize('medium_close'), 'Medium close');
  });
}
