import 'package:ai_short_drama/data/local/engine/json_util.dart';
import 'package:ai_short_drama/data/local/engine/validation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('JSON is pulled out of a model reply with code fences', () {
    final j = extractJson('Here it is:\n```json\n{"a": 1, "b": [2, 3]}\n```\nDone');
    expect(j['a'], 1);
    expect(strsOf(j['b']), ['2', '3']);
  });

  test('slugify makes safe ids', () {
    expect(slugify('The Last Train Home!'), 'the-last-train-home');
  });

  test('Flow clip lengths round up to 4, 6 or 8 seconds', () {
    expect(flowClipLength(3), 4);
    expect(flowClipLength(5.2), 6);
    expect(flowClipLength(7), 8);
    expect(flowClipLength(12), 8);
  });

  test('ai_video mode is detected from the series format', () {
    expect(isAiVideo({'format': {'production': 'ai_video'}}), isTrue);
    expect(isAiVideo({'format': {'production': 'stills'}}), isFalse);
  });

  test('speech time grows with the line length', () {
    expect(estimateSpeechSeconds('Hi.'), lessThan(estimateSpeechSeconds('I told you never to come back to this house again, Amma.')));
  });

  test('a broken series is rejected with errors', () {
    final r = checkSeries({'title': ''});
    expect(r.ok, isFalse);
    expect(r.errors, isNotEmpty);
  });
}
