import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/media_actions.dart';
import '../../../domain/entities/episode.dart';
import '../../common/widgets.dart';

/// The screenplay as written: hook, scenes with dialogue, ending.
class ScriptTab extends StatelessWidget {
  final EpisodeDetail detail;

  const ScriptTab({super.key, required this.detail});

  String _plainText() {
    final d = detail;
    final b = StringBuffer('${d.outline.title}\n\n${d.outline.logline}\n\n');
    for (final s in d.scenes) {
      b.writeln('${s.id} - ${s.timeOfDay.toUpperCase()}');
      b.writeln(s.description);
      for (final l in s.lines) {
        b.writeln('${d.speakerName(l.characterId).toUpperCase()} (${l.emotion}): ${l.text}');
      }
      b.writeln();
    }
    b.writeln('Ending: ${d.outline.cliffhanger}');
    return b.toString();
  }

  @override
  Widget build(BuildContext context) {
    final d = detail;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 40),
      children: [
        Panel(
          borderGradient: AppColors.brandGradient,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              const Expanded(
                child: Text('LOGLINE', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: AppColors.textMuted, letterSpacing: 1)),
              ),
              IconButton(
                tooltip: 'Copy script',
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.copy_rounded, size: 18),
                onPressed: () => copyText(context, _plainText(), 'Script'),
              ),
            ]),
            Text(d.outline.logline, style: const TextStyle(fontSize: 15, height: 1.45)),
            const SizedBox(height: 12),
            _Labeled('HOOK (first 3 seconds)', d.outline.hook, AppColors.cyan),
          ]),
        ),
        for (final s in d.scenes) ...[
          SectionTitle('${s.id} · ${s.timeOfDay}'),
          Panel(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(s.description, style: const TextStyle(fontStyle: FontStyle.italic, color: AppColors.textMuted, height: 1.4)),
              for (final l in s.lines) ...[
                const SizedBox(height: 12),
                Text(d.speakerName(l.characterId).toUpperCase(),
                    style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 12.5, letterSpacing: 0.8, color: AppColors.cyan)),
                Text('(${l.emotion})', style: const TextStyle(fontSize: 12, color: AppColors.textMuted)),
                const SizedBox(height: 2),
                Text(l.text, style: const TextStyle(fontSize: 15.5, height: 1.4)),
              ],
            ]),
          ),
        ],
        const SizedBox(height: 16),
        Panel(child: _Labeled('ENDING', d.outline.cliffhanger, AppColors.pink)),
      ],
    );
  }
}

class _Labeled extends StatelessWidget {
  final String label;
  final String text;
  final Color color;

  const _Labeled(this.label, this.text, this.color);

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: color, letterSpacing: 1)),
        const SizedBox(height: 4),
        Text(text, style: const TextStyle(height: 1.45)),
      ]);
}
