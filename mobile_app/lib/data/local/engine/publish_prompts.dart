// Post kit: titles, captions, hashtags and thumbnail text for one finished episode.
import 'json_util.dart';
import 'validation.dart' show CheckResult;

const publishSystemPrompt = '''You are the social media manager of a short-drama channel on YouTube Shorts, TikTok, Facebook Reels and Instagram Reels.
You write packaging that makes people stop scrolling and watch to the end, without lying about the story and without spoilers of the twist.
Rules you always follow:
- Reply with ONE valid JSON object only. No markdown, no comments, no text before or after it.
- Never name real people, real brands or real companies. No clickbait that the episode does not deliver.
- Follow each platform's limits exactly.''';

String publishKitPrompt({
  required JsonMap series,
  required JsonMap outline,
  required JsonMap screenplay,
  required int episodeNumber,
  required List<JsonMap> shots,
}) {
  final format = mapOf(series['format']);
  final language = str(format['language']).isEmpty ? 'en' : str(format['language']);
  final lines = [
    for (final sc in mapsOf(screenplay['scenes']))
      for (final l in mapsOf(sc['lines'])) '${l['character_id']}: ${l['text']}'
  ].take(60).join('\n');
  final shotList = [
    for (final s in shots) '${s['id']}: ${str(s['subject_action'])} (${str(s['shot_size'])})'
  ].join('\n');
  return '''Write the post kit for episode $episodeNumber of the series "${series['title']}".

Series: genre "${series['genre']}", tone "${series['tone']}", audience "${str(series['audience'])}".
Episode title: "${outline['title']}"
Logline: ${outline['logline']}
Cliffhanger (do NOT reveal it): ${outline['cliffhanger']}

Dialogue:
$lines

Shots:
$shotList

Language: write every caption, title and description in the series dialogue language (code "$language"), the way people on social media in that language really write (natural mix with English is fine if that is how they post).
"hook_text_en" is ALWAYS English (it is drawn on the thumbnail).

Return exactly this JSON:
{
  "youtube": {
    "title": "<= 90 characters, curiosity hook, ends with #shorts",
    "description": "3-5 short lines: hook question, one-line story tease, 'Episode $episodeNumber of ${series['title']}', a follow/subscribe call, then 5-8 hashtags",
    "tags": ["8-15 search tags, lower case, no #"]
  },
  "tiktok": { "caption": "<= 150 characters including hashtags, 3-5 hashtags, a question that makes people comment" },
  "facebook": { "caption": "2-4 short lines with a hook and a question for comments, 3-5 hashtags at the end" },
  "instagram": { "caption": "hook line, one-line tease, call to follow for part ${episodeNumber + 1}, then 8-12 hashtags" },
  "pinned_comment": "one comment to pin: a question that starts a debate about a character's choice",
  "hook_text_en": "2-5 word thumbnail text in CAPITALS, the emotional hook (e.g. SHE KNEW ALL ALONG)",
  "thumbnail_shot_id": "the id of the most dramatic shot from the list above (a face with strong emotion is best)"
}''';
}

CheckResult checkPublishKit(JsonMap raw, Set<String> shotIds) {
  final errors = <String>[];
  final yt = mapOf(raw['youtube']);
  final tt = mapOf(raw['tiktok']);
  final fb = mapOf(raw['facebook']);
  final ig = mapOf(raw['instagram']);
  final title = str(yt['title']).trim();
  if (title.isEmpty) errors.add('youtube.title is missing');
  if (title.length > 100) errors.add('youtube.title must be at most 100 characters (it has ${title.length})');
  if (str(yt['description']).trim().isEmpty) errors.add('youtube.description is missing');
  final tiktok = str(tt['caption']).trim();
  if (tiktok.isEmpty) errors.add('tiktok.caption is missing');
  if (tiktok.length > 2200) errors.add('tiktok.caption is too long');
  if (str(fb['caption']).trim().isEmpty) errors.add('facebook.caption is missing');
  if (str(ig['caption']).trim().isEmpty) errors.add('instagram.caption is missing');
  final hook = str(raw['hook_text_en']).trim();
  if (hook.isEmpty) errors.add('hook_text_en is missing');
  if (hook.split(RegExp(r'\s+')).length > 6) errors.add('hook_text_en must be 2-5 words');
  if (RegExp(r'[^\x20-\x7E]').hasMatch(hook)) errors.add('hook_text_en must be plain English (ASCII) text');
  if (errors.isNotEmpty) return CheckResult(errors, const []);

  final shotId = str(raw['thumbnail_shot_id']);
  return CheckResult(const [], const [], {
    'youtube': {
      'title': title,
      'description': str(yt['description']).trim(),
      'tags': strsOf(yt['tags']).map((t) => t.replaceAll('#', '').trim()).where((t) => t.isNotEmpty).take(20).toList(),
    },
    'tiktok': {'caption': tiktok},
    'facebook': {'caption': str(fb['caption']).trim()},
    'instagram': {'caption': str(ig['caption']).trim()},
    'pinned_comment': str(raw['pinned_comment']).trim(),
    'hook_text_en': hook.toUpperCase(),
    'thumbnail_shot_id': shotIds.contains(shotId) ? shotId : (shotIds.isEmpty ? '' : shotIds.last),
  });
}

/// Splits the thumbnail text into at most 2 balanced lines.
String thumbnailLines(String hook) {
  final words = hook.trim().split(RegExp(r'\s+'));
  if (words.length <= 2) return words.join(' ');
  final half = (words.length / 2).ceil();
  return '${words.take(half).join(' ')}\n${words.skip(half).join(' ')}';
}
