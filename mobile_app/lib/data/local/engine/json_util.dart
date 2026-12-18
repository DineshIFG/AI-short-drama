import 'dart:convert';

typedef JsonMap = Map<String, dynamic>;

/// Pull a JSON object out of an LLM reply (handles ```json fences and stray text).
JsonMap extractJson(String text) {
  if (text.trim().isEmpty) throw const FormatException('empty response');
  final fenced = RegExp(r'```(?:json)?\s*([\s\S]*?)```', caseSensitive: false).firstMatch(text);
  final candidate = fenced != null ? fenced.group(1)! : text;
  final start = candidate.indexOf('{');
  final end = candidate.lastIndexOf('}');
  if (start == -1 || end == -1 || end < start) throw const FormatException('no JSON object found in response');
  final decoded = jsonDecode(candidate.substring(start, end + 1));
  if (decoded is! Map) throw const FormatException('the JSON is not an object');
  return JsonMap.from(decoded);
}

String slugify(String text, [int max = 40]) {
  var s = text.toLowerCase().replaceAll(RegExp(r'[^a-z0-9\s_-]'), '').trim();
  s = s.replaceAll(RegExp(r'[\s_]+'), '-').replaceAll(RegExp(r'-+'), '-');
  if (s.length > max) s = s.substring(0, max);
  s = s.replaceAll(RegExp(r'-$'), '');
  return s.isEmpty ? 'episode' : s;
}

// ---- tolerant readers for decoded JSON ----
String str(dynamic v) => v == null ? '' : v.toString();
int intOf(dynamic v, [int fallback = 0]) => v is num ? v.toInt() : int.tryParse('$v') ?? fallback;
double numOf(dynamic v, [double fallback = 0]) => v is num ? v.toDouble() : double.tryParse('$v') ?? fallback;
JsonMap mapOf(dynamic v) => v is Map ? JsonMap.from(v) : <String, dynamic>{};
List<JsonMap> mapsOf(dynamic v) => v is List ? v.whereType<Map>().map((e) => JsonMap.from(e)).toList() : <JsonMap>[];
List<String> strsOf(dynamic v) => v is List ? v.map((e) => e.toString()).toList() : <String>[];

const prettyJson = JsonEncoder.withIndent('  ');
