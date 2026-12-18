import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../domain/entities/series.dart';
import '../common/widgets.dart';

/// Bottom sheet: describe a series idea; the AI writes the bible (characters, looks, voices, places).
Future<NewSeriesRequest?> showNewSeriesSheet(BuildContext context) => showModalBottomSheet<NewSeriesRequest>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => const _NewSeriesSheet(),
    );

class _NewSeriesSheet extends StatefulWidget {
  const _NewSeriesSheet();

  @override
  State<_NewSeriesSheet> createState() => _NewSeriesSheetState();
}

class _NewSeriesSheetState extends State<_NewSeriesSheet> {
  final _idea = TextEditingController();
  final _audience = TextEditingController();
  Production _production = Production.aiVideo;
  double _seconds = 180;
  String _language = 'en';
  String _ending = 'cliffhanger';

  static const _examples = [
    'A Colombo office romance where the new manager hides a secret',
    'A Dubai taxi driver finds a bag of cash and must return it before midnight',
    'Kids cartoon: a baby elephant learns to share with forest friends',
  ];

  @override
  void dispose() {
    _idea.dispose();
    _audience.dispose();
    super.dispose();
  }

  void _submit() {
    final idea = _idea.text.trim();
    if (idea.length < 10) return;
    Navigator.of(context).pop(NewSeriesRequest(
      idea: idea,
      production: _production,
      targetSeconds: _seconds.round(),
      language: _language,
      ending: _ending,
      audience: _audience.text.trim(),
    ));
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Text('New series', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900)),
          const SizedBox(height: 4),
          const Text('Describe the idea. AI creates the characters, their looks and voices, and the locations.',
              style: TextStyle(color: AppColors.textMuted, height: 1.4)),
          const SizedBox(height: 16),
          TextField(
            controller: _idea,
            minLines: 3,
            maxLines: 6,
            textCapitalization: TextCapitalization.sentences,
            onChanged: (_) => setState(() {}),
            decoration: fieldDecoration(label: 'Series idea', hint: 'Who, where, what is the conflict?'),
          ),
          const SizedBox(height: 8),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final e in _examples)
              ActionChip(
                label: Text(e, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12)),
                onPressed: () => setState(() => _idea.text = e),
              ),
          ]),
          const SectionTitle('How it is made'),
          SegmentedButton<Production>(
            segments: const [
              ButtonSegment(value: Production.aiVideo, icon: Icon(Icons.movie_filter_rounded), label: Text('Real video')),
              ButtonSegment(value: Production.stills, icon: Icon(Icons.photo_library_rounded), label: Text('Images')),
            ],
            selected: {_production},
            onSelectionChanged: (s) => setState(() => _production = s.first),
          ),
          const SizedBox(height: 8),
          Text(
            _production == Production.aiVideo
                ? 'Every shot is an AI video clip with dialogue and lip sync, made in Google Flow (Veo / Omni). Best quality.'
                : 'AI images with camera motion and free voices made on your PC. Cheapest, no lip sync.',
            style: const TextStyle(color: AppColors.textMuted, fontSize: 12.5, height: 1.4),
          ),
          const SectionTitle('Episode length'),
          Row(children: [
            Expanded(
              child: Slider(
                value: _seconds,
                min: 30,
                max: 300,
                divisions: 18,
                label: formatSeconds(_seconds),
                onChanged: (v) => setState(() => _seconds = v),
              ),
            ),
            SizedBox(width: 56, child: Text(formatSeconds(_seconds), textAlign: TextAlign.end, style: const TextStyle(fontWeight: FontWeight.w800))),
          ]),
          const SectionTitle('Language and ending'),
          Row(children: [
            Expanded(
              child: DropdownButtonFormField<String>(
                initialValue: _language,
                decoration: fieldDecoration(label: 'Dialogue'),
                items: [for (final e in languages.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
                onChanged: (v) => setState(() => _language = v ?? 'en'),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: DropdownButtonFormField<String>(
                initialValue: _ending,
                decoration: fieldDecoration(label: 'Ending'),
                items: const [
                  DropdownMenuItem(value: 'cliffhanger', child: Text('Cliffhanger')),
                  DropdownMenuItem(value: 'lesson', child: Text('Lesson (kids)')),
                ],
                onChanged: (v) => setState(() => _ending = v ?? 'cliffhanger'),
              ),
            ),
          ]),
          if (_language != 'en')
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text('Tip: test 2-3 clips first. AI video speaks English best; other languages can sound less natural.',
                  style: TextStyle(color: AppColors.orange, fontSize: 12.5, height: 1.4)),
            ),
          const SizedBox(height: 12),
          TextField(
            controller: _audience,
            decoration: fieldDecoration(label: 'Audience (optional)', hint: 'e.g. 18-35, Sri Lankan families, kids 3-6'),
          ),
          const SizedBox(height: 22),
          GradientButton(
            label: 'Create series',
            icon: Icons.auto_awesome_rounded,
            onPressed: _idea.text.trim().length >= 10 ? _submit : null,
          ),
        ]),
      ),
    );
  }
}
