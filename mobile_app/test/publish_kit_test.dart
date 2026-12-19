import 'package:ai_short_drama/data/local/engine/publish_prompts.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final good = {
    'youtube': {'title': 'She opened the letter... #shorts', 'description': 'Who sent it?', 'tags': ['#drama', 'short drama']},
    'tiktok': {'caption': 'Would you forgive her? #drama'},
    'facebook': {'caption': 'Part 1 #drama'},
    'instagram': {'caption': 'Follow for part 2 #drama'},
    'pinned_comment': 'Was she right?',
    'hook_text_en': 'she knew all along',
    'thumbnail_shot_id': 'SH9',
  };

  test('a good post kit passes and is cleaned up', () {
    final r = checkPublishKit(good, {'SH1', 'SH2'});
    expect(r.ok, isTrue);
    expect(r.data!['hook_text_en'], 'SHE KNEW ALL ALONG');
    expect((r.data!['youtube'] as Map)['tags'], ['drama', 'short drama']);
    expect(r.data!['thumbnail_shot_id'], 'SH2'); // unknown id -> last shot
  });

  test('missing captions and non-English hook text are rejected', () {
    final r = checkPublishKit({...good, 'tiktok': {}, 'hook_text_en': 'ඇය දැනගෙන'}, {'SH1'});
    expect(r.ok, isFalse);
    expect(r.errors.length, 2);
  });

  test('thumbnail text is split over two lines', () {
    expect(thumbnailLines('SHE KNEW ALL ALONG'), 'SHE KNEW\nALL ALONG');
    expect(thumbnailLines('BETRAYED'), 'BETRAYED');
  });
}
