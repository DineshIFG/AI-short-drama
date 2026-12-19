import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../core/billing/pro_store.dart';
import '../pro/paywall_page.dart';
import '../session/session_cubit.dart';
import '../../core/theme/app_theme.dart';
import '../../domain/entities/series.dart';
import '../../domain/repositories/studio_repository.dart';
import '../common/widgets.dart';
import '../settings/settings_page.dart';
import 'new_series_sheet.dart';
import 'series_detail_page.dart';
import 'series_list_cubit.dart';

/// Home: all series on the studio PC.
class SeriesListPage extends StatelessWidget {
  const SeriesListPage({super.key});

  @override
  Widget build(BuildContext context) => BlocProvider(
        create: (ctx) => SeriesListCubit(ctx.read<StudioRepository>())..load(),
        child: const _SeriesListView(),
      );
}

class _SeriesListView extends StatelessWidget {
  const _SeriesListView();

  Future<void> _newSeries(BuildContext context) async {
    final cubit = context.read<SeriesListCubit>();
    final phone = context.read<SessionCubit>().state.isPhone;
    if (phone && cubit.state.series.length >= FreeLimits.series) {
      final ok = await requirePro(context, 'The free version makes ${FreeLimits.series} series. Go Pro for unlimited series.');
      if (!ok || !context.mounted) return;
    }
    final request = await showNewSeriesSheet(context);
    if (request != null) await cubit.createSeries(request);
  }

  Future<void> _open(BuildContext context, String id) async {
    final cubit = context.read<SeriesListCubit>();
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => SeriesDetailPage(seriesId: id)));
    cubit.load(silent: true);
  }

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<SeriesListCubit, SeriesListState>(
      listenWhen: (a, b) => a.createdSeriesId != b.createdSeriesId && b.createdSeriesId != null,
      listener: (context, state) {
        final id = state.createdSeriesId!;
        context.read<SeriesListCubit>().consumeCreated();
        _open(context, id);
      },
      builder: (context, state) {
        final creating = state.createJob?.isRunning ?? false;
        return Scaffold(
          appBar: studioAppBar(
            context,
            title: const Row(children: [
              LogoMark(size: 34),
              SizedBox(width: 10),
              GradientText('ScenaAI', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
            ]),
            actions: [
              IconButton(
                tooltip: 'Settings',
                icon: const Icon(Icons.settings_outlined),
                onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SettingsPage())),
              ),
            ],
          ),
          floatingActionButton: FloatingActionButton.extended(
            onPressed: creating ? null : () => _newSeries(context),
            backgroundColor: AppColors.violet,
            foregroundColor: Colors.white,
            icon: const Icon(Icons.add_rounded),
            label: const Text('New series', style: TextStyle(fontWeight: FontWeight.w800)),
          ),
          body: RefreshIndicator(
            onRefresh: () => context.read<SeriesListCubit>().load(silent: true),
            child: _body(context, state),
          ),
        );
      },
    );
  }

  Widget _body(BuildContext context, SeriesListState state) {
    final cubit = context.read<SeriesListCubit>();
    if (state.status == LoadStatus.loading && state.series.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (state.status == LoadStatus.error && state.series.isEmpty) {
      return ListView(children: [
        SizedBox(height: MediaQuery.of(context).size.height * 0.15),
        ErrorView(message: state.error ?? 'Unknown error', onRetry: cubit.load),
      ]);
    }
    final job = state.createJob;
    final valid = state.series.where((s) => s.isValid).toList();
    final broken = state.series.where((s) => !s.isValid).toList();
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 100),
      children: [
        if (job != null) ...[JobCard(job: job, onDismiss: cubit.dismissJob), const SizedBox(height: 12)],
        if (valid.isEmpty && job == null)
          const EmptyState(
            icon: Icons.theaters_rounded,
            title: 'No series yet',
            message: 'Tap "New series", describe your idea, and the AI builds the cast and the world.',
          ),
        for (final s in valid) ...[
          _SeriesCard(series: s, onTap: () => _open(context, s.id!)),
          const SizedBox(height: 12),
        ],
        for (final s in broken)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Panel(
              color: const Color(0xFF2A1220),
              child: Text('${s.file}: ${s.error}', style: const TextStyle(fontSize: 12, color: AppColors.red)),
            ),
          ),
      ],
    );
  }
}

class _SeriesCard extends StatelessWidget {
  final SeriesSummary series;
  final VoidCallback onTap;

  const _SeriesCard({required this.series, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final s = series;
    final ai = s.production == Production.aiVideo;
    final shown = s.cast.length > 5 ? 5 : s.cast.length;
    return Panel(
      onTap: onTap,
      padding: EdgeInsets.zero,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Container(
          height: 6,
          decoration: BoxDecoration(gradient: ai ? AppColors.brandGradient : AppColors.warmGradient),
        ),
        Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(
                child: Text(s.title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
              ),
              Pill(s.production.short, color: ai ? AppColors.cyan : AppColors.orange, icon: ai ? Icons.movie_filter_rounded : Icons.photo),
            ]),
            const SizedBox(height: 4),
            Text('${s.genre} · ${s.tone}', maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: AppColors.textMuted)),
            const SizedBox(height: 14),
            Row(children: [
              SizedBox(
                height: 34,
                width: shown == 0 ? 0.0 : 34.0 + 22.0 * (shown - 1),
                child: Stack(children: [
                  for (var i = 0; i < shown; i++)
                    Positioned(left: 22.0 * i, child: Avatar(name: s.cast[i].name, url: s.cast[i].refUrl, size: 34)),
                ]),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(s.cast.map((c) => c.name).join(', '),
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)),
              ),
              StatChip(icon: Icons.video_library_outlined, text: '${s.episodes} ep'),
              const SizedBox(width: 10),
              StatChip(icon: Icons.timer_outlined, text: '${s.targetSeconds}s'),
            ]),
          ]),
        ),
      ]),
    );
  }
}
