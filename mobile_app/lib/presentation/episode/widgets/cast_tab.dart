import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/theme/app_theme.dart';
import '../../../domain/entities/episode.dart';
import '../../common/widgets.dart';
import '../../series/character_sheet.dart';
import '../episode_cubit.dart';

/// Characters of the series: reference photos and Flow voices. Same data as the series screen.
class CastTab extends StatelessWidget {
  final EpisodeDetail detail;
  final String seriesId;

  const CastTab({super.key, required this.detail, required this.seriesId});

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<EpisodeCubit>();
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 40),
      children: [
        const Text(
          'Keep every character looking and sounding the same: add their reference photos once, '
          'and save the Flow preset voice you chose for them.',
          style: TextStyle(color: AppColors.textMuted, height: 1.4),
        ),
        const SizedBox(height: 14),
        for (final c in detail.characters) ...[
          Panel(
            onTap: () => showCharacterSheet(context, seriesId: seriesId, character: c, onChanged: () => cubit.load(silent: true)),
            child: Row(children: [
              Avatar(name: c.name, url: c.avatarUrl, size: 54),
              const SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(c.name, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
                  Text(c.role, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: AppColors.textMuted, fontSize: 12.5)),
                  const SizedBox(height: 8),
                  Wrap(spacing: 6, runSpacing: 6, children: [
                    Pill('${c.refCount}/${c.refs.length} photos', color: c.refCount > 0 ? AppColors.green : AppColors.orange, icon: Icons.photo_camera_front_rounded),
                    Pill(c.flowVoice.isEmpty ? 'no Flow voice' : c.flowVoice, color: c.flowVoice.isEmpty ? AppColors.orange : AppColors.pink, icon: Icons.mic_rounded),
                  ]),
                ]),
              ),
              const Icon(Icons.chevron_right_rounded, color: AppColors.textMuted),
            ]),
          ),
          const SizedBox(height: 10),
        ],
      ],
    );
  }
}
