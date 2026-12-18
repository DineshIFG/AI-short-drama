import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/media_actions.dart';
import '../../domain/entities/series.dart';
import '../../domain/repositories/studio_repository.dart';
import '../common/widgets.dart';

/// Character passport: reference images (front / 3/4 / profile), look, and the Flow voice name.
/// Calls [onChanged] after any change so the page behind can reload.
Future<void> showCharacterSheet(
  BuildContext context, {
  required String seriesId,
  required Character character,
  required VoidCallback onChanged,
}) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _CharacterSheet(seriesId: seriesId, character: character, onChanged: onChanged),
    );

class _CharacterSheet extends StatefulWidget {
  final String seriesId;
  final Character character;
  final VoidCallback onChanged;

  const _CharacterSheet({required this.seriesId, required this.character, required this.onChanged});

  @override
  State<_CharacterSheet> createState() => _CharacterSheetState();
}

class _CharacterSheetState extends State<_CharacterSheet> {
  late Character _c = widget.character;
  late final TextEditingController _voice = TextEditingController(text: widget.character.flowVoice);
  final Set<String> _busy = {};

  StudioRepository get _repo => context.read<StudioRepository>();

  @override
  void dispose() {
    _voice.dispose();
    super.dispose();
  }

  Future<void> _run(String key, Future<void> Function() action, String done) async {
    setState(() => _busy.add(key));
    try {
      await action();
      widget.onChanged();
      if (mounted) showSnack(context, done);
    } catch (e) {
      if (mounted) showSnack(context, e.toString(), error: true);
    } finally {
      if (mounted) setState(() => _busy.remove(key));
    }
  }

  Future<void> _upload(CharacterRef ref) async {
    final path = await pickImageFromGallery();
    if (path == null) return;
    await _run(ref.view, () async {
      final refs = await _repo.uploadCharacterRef(widget.seriesId, _c.id, ref.view, path);
      if (mounted) setState(() => _c = _c.copyWith(refs: refs));
    }, '${ref.label} saved');
  }

  Future<void> _delete(CharacterRef ref) async {
    await _run(ref.view, () async {
      final refs = await _repo.deleteCharacterRef(widget.seriesId, _c.id, ref.view);
      if (mounted) setState(() => _c = _c.copyWith(refs: refs));
    }, '${ref.label} removed');
  }

  Future<void> _saveVoice() async {
    final v = _voice.text.trim();
    await _run('voice', () async {
      await _repo.updateSeries(widget.seriesId, characterId: _c.id, flowVoice: v);
      if (mounted) setState(() => _c = _c.copyWith(flowVoice: v));
    }, 'Flow voice saved');
  }

  @override
  Widget build(BuildContext context) {
    final c = _c;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Avatar(name: c.name, url: c.avatarUrl, size: 56),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(c.name, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900)),
                Text(c.role, style: const TextStyle(color: AppColors.textMuted)),
              ]),
            ),
          ]),
          const SizedBox(height: 14),
          Panel(
            padding: const EdgeInsets.all(14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('LOOK', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: AppColors.textMuted, letterSpacing: 1)),
              const SizedBox(height: 4),
              Text(c.visual, style: const TextStyle(height: 1.4)),
              const SizedBox(height: 4),
              Text('Wearing ${c.wardrobe}', style: const TextStyle(color: AppColors.textMuted, height: 1.4)),
              if (c.voiceDescription.isNotEmpty) ...[
                const SizedBox(height: 10),
                const Text('VOICE', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: AppColors.textMuted, letterSpacing: 1)),
                const SizedBox(height: 4),
                Text(c.voiceDescription, style: const TextStyle(height: 1.4)),
              ],
            ]),
          ),
          const SectionTitle('Reference images'),
          const Text(
            'Make each view once (Gemini works well), save it to your Photos, then upload it here. '
            'Every episode reuses these so the character always looks the same.',
            style: TextStyle(color: AppColors.textMuted, fontSize: 12.5, height: 1.4),
          ),
          const SizedBox(height: 12),
          for (final ref in c.refs) ...[
            _RefRow(
              ref: ref,
              busy: _busy.contains(ref.view),
              onCopy: () => copyText(context, ref.prompt, '${ref.label} prompt'),
              onGemini: () => openLink(context, Links.gemini),
              onUpload: () => _upload(ref),
              onDelete: ref.url == null ? null : () => _delete(ref),
            ),
            const SizedBox(height: 10),
          ],
          const SectionTitle('Voice in Google Flow'),
          TextField(
            controller: _voice,
            textCapitalization: TextCapitalization.words,
            decoration: fieldDecoration(
              label: 'Preset voice name',
              hint: 'e.g. the voice you picked for ${c.name}',
              helper: 'Pick one preset voice in Flow for this character and always use the same one. It is shown on every talking shot.',
              suffixIcon: _busy.contains('voice')
                  ? const Padding(padding: EdgeInsets.all(14), child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)))
                  : IconButton(icon: const Icon(Icons.check_rounded), onPressed: _saveVoice),
            ),
            onSubmitted: (_) => _saveVoice(),
          ),
        ]),
      ),
    );
  }
}

class _RefRow extends StatelessWidget {
  final CharacterRef ref;
  final bool busy;
  final VoidCallback onCopy;
  final VoidCallback onGemini;
  final VoidCallback onUpload;
  final VoidCallback? onDelete;

  const _RefRow({required this.ref, required this.busy, required this.onCopy, required this.onGemini, required this.onUpload, this.onDelete});

  @override
  Widget build(BuildContext context) {
    return Panel(
      padding: const EdgeInsets.all(10),
      child: Row(children: [
        StudioImage(url: ref.url, width: 72, height: 96, placeholderIcon: Icons.person_outline),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Text(ref.label, style: const TextStyle(fontWeight: FontWeight.w800)),
              const SizedBox(width: 8),
              if (ref.url != null) const Pill('DONE', color: AppColors.green, icon: Icons.check),
            ]),
            const SizedBox(height: 6),
            Wrap(spacing: 4, runSpacing: 4, children: [
              _SmallButton(icon: Icons.copy_rounded, label: 'Prompt', onTap: onCopy),
              _SmallButton(icon: Icons.open_in_new_rounded, label: 'Gemini', onTap: onGemini),
              busy
                  ? const Padding(padding: EdgeInsets.all(8), child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)))
                  : _SmallButton(icon: Icons.upload_rounded, label: ref.url == null ? 'Upload' : 'Replace', onTap: onUpload, strong: true),
              if (onDelete != null && !busy) _SmallButton(icon: Icons.delete_outline_rounded, label: 'Remove', onTap: onDelete!),
            ]),
          ]),
        ),
      ]),
    );
  }
}

class _SmallButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool strong;

  const _SmallButton({required this.icon, required this.label, required this.onTap, this.strong = false});

  @override
  Widget build(BuildContext context) => Material(
        color: strong ? AppColors.violet.withValues(alpha: 0.22) : AppColors.surfaceHigh,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(icon, size: 15, color: strong ? AppColors.text : AppColors.textMuted),
              const SizedBox(width: 5),
              Text(label, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: strong ? AppColors.text : AppColors.textMuted)),
            ]),
          ),
        ),
      );
}
