String formatSeconds(double s) =>
    s >= 60 ? '${s ~/ 60}:${(s % 60).round().toString().padLeft(2, '0')}' : '${s.toStringAsFixed(s % 1 == 0 ? 0 : 1)}s';

String humanize(String id) {
  final t = id.replaceAll('_', ' ');
  return t.isEmpty ? t : t[0].toUpperCase() + t.substring(1);
}

const languages = <String, String>{
  'en': 'English',
  'si': 'Sinhala',
  'ta': 'Tamil',
  'hi': 'Hindi',
  'ar': 'Arabic',
};

String languageName(String code) => languages[code] ?? code;
