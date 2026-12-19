import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'json_util.dart';
import 'prompts.dart';
import 'validation.dart';

class LlmMessage {
  final String role; // user | assistant
  final String content;

  const LlmMessage(this.role, this.content);
}

abstract class LlmClient {
  String get name;
  Future<String> complete({required String system, required List<LlmMessage> messages});
}

class LlmException implements Exception {
  final String message;
  final bool tryNextModel;

  const LlmException(this.message, {this.tryNextModel = false});

  @override
  String toString() => message;
}

/// Gemini API (Google AI Studio key) called straight from the phone.
/// Low thinking for fast JSON writing, a timeout per call, and fallback to the next model when one is busy or retired.
class GeminiClient implements LlmClient {
  static const _base = 'https://generativelanguage.googleapis.com/v1beta';
  static const defaultModels = ['gemini-3.5-flash', 'gemini-flash-latest', 'gemini-3.5-flash-lite'];

  final String apiKey;
  final List<String> models;
  final Duration timeout;
  final void Function(String)? log;
  final http.Client _http;
  final Set<String> _noThinking = {};

  GeminiClient({
    required this.apiKey,
    List<String>? models,
    this.timeout = const Duration(seconds: 150),
    this.log,
    http.Client? httpClient,
  })  : models = (models == null || models.isEmpty) ? defaultModels : models,
        _http = httpClient ?? http.Client();

  @override
  String get name => 'gemini (${models.first})';

  /// Quick check that the key works (lists models, costs nothing).
  Future<void> verifyKey() async {
    final res = await _http.get(Uri.parse('$_base/models?pageSize=5'), headers: {'x-goog-api-key': apiKey}).timeout(const Duration(seconds: 20));
    if (res.statusCode == 400 || res.statusCode == 401 || res.statusCode == 403) {
      throw const LlmException('Google rejected this API key. Copy it again from aistudio.google.com (Get API key).');
    }
    if (res.statusCode >= 300) throw LlmException('Gemini answered HTTP ${res.statusCode}');
  }

  @override
  Future<String> complete({required String system, required List<LlmMessage> messages}) async {
    LlmException? last;
    for (final m in models) {
      try {
        return await _call(m, system, messages);
      } on LlmException catch (e) {
        last = e;
        if (!e.tryNextModel) rethrow;
        log?.call('    $m is busy or unavailable, trying the next model...');
      }
    }
    throw last ?? const LlmException('no Gemini model answered');
  }

  Future<String> _call(String model, String system, List<LlmMessage> messages) async {
    final useThinking = !_noThinking.contains(model);
    final body = {
      'systemInstruction': {
        'parts': [
          {'text': system}
        ]
      },
      'contents': [
        for (final msg in messages)
          {
            'role': msg.role == 'assistant' ? 'model' : 'user',
            'parts': [
              {'text': msg.content}
            ],
          }
      ],
      'generationConfig': {
        'responseMimeType': 'application/json',
        'maxOutputTokens': 16384,
        if (useThinking) 'thinkingConfig': {'thinkingLevel': 'low'},
      },
    };
    final path = model.startsWith('models/') ? model : 'models/$model';
    http.Response res;
    try {
      res = await _http
          .post(
            Uri.parse('$_base/$path:generateContent'),
            headers: {'x-goog-api-key': apiKey, 'content-type': 'application/json'},
            body: jsonEncode(body),
          )
          .timeout(timeout);
    } on TimeoutException {
      throw LlmException('$model took too long', tryNextModel: true);
    } catch (e) {
      throw LlmException('No internet connection to Gemini ($e)');
    }
    if (res.statusCode == 400 && useThinking && res.body.toLowerCase().contains('thinking')) {
      _noThinking.add(model);
      return _call(model, system, messages);
    }
    if (res.statusCode >= 300) {
      final retry = const {404, 429, 500, 503}.contains(res.statusCode);
      var msg = 'Gemini HTTP ${res.statusCode}';
      try {
        msg = '$msg: ${mapOf(mapOf(jsonDecode(res.body))['error'])['message']}';
      } catch (_) {}
      if (res.statusCode == 400 || res.statusCode == 403) msg = '$msg. Check your Gemini API key in Settings.';
      throw LlmException(msg, tryNextModel: retry);
    }
    final data = mapOf(jsonDecode(res.body));
    final candidates = mapsOf(data['candidates']);
    if (candidates.isEmpty) {
      throw LlmException('Gemini returned no answer (${mapOf(data['promptFeedback'])['blockReason'] ?? 'empty'})', tryNextModel: true);
    }
    final parts = mapsOf(mapOf(candidates.first['content'])['parts']);
    final text = parts.where((p) => p['thought'] != true).map((p) => str(p['text'])).join();
    if (text.trim().isEmpty) throw LlmException('$model returned an empty answer', tryNextModel: true);
    return text;
  }
}

/// Ask the LLM for one stage, validate, and send the errors back for a fix (like runStage.js).
Future<JsonMap> runStage({
  required LlmClient llm,
  required String stage,
  required String prompt,
  required CheckResult Function(JsonMap raw) check,
  required void Function(String) log,
  int maxRepairs = 2,
  String system = systemPrompt,
}) async {
  final messages = <LlmMessage>[LlmMessage('user', prompt)];
  for (var attempt = 0; attempt <= maxRepairs; attempt++) {
    log('  $stage: ${attempt == 0 ? 'writing' : 'repair attempt $attempt'}...');
    final started = DateTime.now();
    final text = await llm.complete(system: system, messages: messages);
    log('    answered in ${DateTime.now().difference(started).inSeconds}s');
    List<String> errors;
    var warnings = const <String>[];
    JsonMap? data;
    try {
      final r = check(extractJson(text));
      errors = r.errors;
      warnings = r.warnings;
      data = r.data;
    } catch (e) {
      errors = [e.toString()];
    }
    if (errors.isEmpty && data != null) {
      for (final w in warnings) {
        log('    warning: $w');
      }
      return data;
    }
    log('    ${errors.length} problem(s): ${errors.take(3).join(' | ')}');
    messages
      ..add(LlmMessage('assistant', text.isEmpty ? '{}' : text))
      ..add(LlmMessage('user', repairPrompt(errors)));
    if (attempt == maxRepairs) {
      throw LlmException('$stage failed after ${maxRepairs + 1} attempts:\n- ${errors.join('\n- ')}');
    }
  }
  throw LlmException('$stage failed');
}
