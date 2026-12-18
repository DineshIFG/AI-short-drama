import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../core/storage/credit_store.dart';
import '../../core/theme/app_theme.dart';
import '../settings/settings_page.dart';
import 'widgets.dart';

/// "This month: 650 / 2550 Flow credits" with an optional episode estimate.
class CreditBudgetCard extends StatelessWidget {
  final int? episodeCredits; // planned credits for an episode (with retries)
  final int? episodeRemaining; // credits still needed for it

  const CreditBudgetCard({super.key, this.episodeCredits, this.episodeRemaining});

  @override
  Widget build(BuildContext context) {
    final store = context.read<CreditStore>();
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final budget = store.monthlyBudget;
        final used = store.usedThisMonth;
        final left = store.remaining;
        final progress = budget == 0 ? 0.0 : (used / budget).clamp(0.0, 1.0);
        final perEpisode = episodeCredits;
        final low = episodeRemaining != null && episodeRemaining! > left;
        return Panel(
          padding: const EdgeInsets.all(14),
          onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SettingsPage())),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              const Icon(Icons.toll_rounded, size: 18, color: AppColors.orange),
              const SizedBox(width: 8),
              Expanded(
                child: Text('Flow credits this month: $used / $budget',
                    style: const TextStyle(fontWeight: FontWeight.w800)),
              ),
              Text(store.plan.label, style: const TextStyle(fontSize: 11.5, color: AppColors.textMuted)),
            ]),
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: progress,
                minHeight: 6,
                backgroundColor: AppColors.surfaceHigh,
                color: progress > 0.85 ? AppColors.red : AppColors.orange,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              perEpisode == null
                  ? '$left left (estimate from the clips you added)'
                  : low
                      ? 'This episode still needs ~$episodeRemaining, only $left left this month.'
                      : 'This episode: ~$perEpisode with retries. $left left = about ${perEpisode == 0 ? 0 : left ~/ perEpisode} more like it.',
              style: TextStyle(fontSize: 12.5, color: low ? AppColors.red : AppColors.textMuted, height: 1.35),
            ),
          ]),
        );
      },
    );
  }
}
