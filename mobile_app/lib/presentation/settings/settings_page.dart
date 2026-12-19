import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../core/billing/pro_store.dart';
import '../../core/storage/credit_store.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/media_actions.dart';
import '../common/widgets.dart';
import '../pro/paywall_page.dart';
import '../session/connect_page.dart';
import '../session/session_cubit.dart';

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: studioAppBar(context, title: const Text('Settings')),
      body: BlocBuilder<SessionCubit, SessionState>(
        builder: (context, state) {
          final c = state.connection;
          final info = state.info;
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Panel(
                child: Row(children: [
                  const LogoMark(size: 64),
                  const SizedBox(width: 14),
                  const Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      GradientText('ScenaAI', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
                      SizedBox(height: 2),
                      Text('Version 1.0.0', style: TextStyle(color: AppColors.textMuted)),
                    ]),
                  ),
                ]),
              ),
              const SectionTitle('ScenaAI Pro'),
              const _ProCard(),
              SectionTitle(state.isPhone ? 'Studio: this phone' : 'Studio: your PC'),
              Panel(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  if (state.isPhone) ...[
                    const _Row(icon: Icons.phone_iphone_rounded, label: 'Runs on', value: 'This phone (no PC needed)'),
                    _Row(icon: Icons.auto_awesome_rounded, label: 'Script AI', value: 'gemini · ${info?.model ?? '-'}'),
                    const SizedBox(height: 8),
                    Row(children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () => _changeKey(context),
                          icon: const Icon(Icons.key_rounded, size: 18),
                          label: const Text('Gemini key'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () => _switchToPc(context),
                          icon: const Icon(Icons.computer_rounded, size: 18),
                          label: const Text('Use PC'),
                        ),
                      ),
                    ]),
                  ] else ...[
                    _Row(icon: Icons.computer_rounded, label: 'Address', value: c?.hostLabel ?? 'Not connected'),
                    _Row(icon: Icons.dns_rounded, label: 'PC name', value: info?.host.isNotEmpty == true ? info!.host : '-'),
                    _Row(
                      icon: Icons.auto_awesome_rounded,
                      label: 'Script AI',
                      value: info == null ? '-' : '${info.provider}${info.model.isEmpty ? '' : ' · ${info.model}'}',
                    ),
                    const SizedBox(height: 8),
                    Row(children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () => context.read<SessionCubit>().refreshInfo(),
                          icon: const Icon(Icons.refresh_rounded, size: 18),
                          label: const Text('Check'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ConnectPage(canGoBack: true))),
                          icon: const Icon(Icons.qr_code_scanner_rounded, size: 18),
                          label: const Text('Re-pair'),
                        ),
                      ),
                    ]),
                    const SizedBox(height: 8),
                    TextButton.icon(
                      onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ConnectPage(canGoBack: true))),
                      icon: const Icon(Icons.phone_iphone_rounded, size: 18),
                      label: const Text('Use on this phone only instead'),
                    ),
                  ],
                ]),
              ),
              const SectionTitle('Google Flow plan'),
              const _FlowPlanCard(),
              const SectionTitle('Tools'),
              Panel(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Column(children: [
                  ListTile(
                    leading: const Icon(Icons.movie_filter_rounded, color: AppColors.cyan),
                    title: const Text('Google Flow'),
                    subtitle: const Text('Make the video clips (Veo 3.1 Lite / Omni Flash)'),
                    trailing: const Icon(Icons.open_in_new_rounded, size: 18),
                    onTap: () => openLink(context, Links.flow),
                  ),
                  ListTile(
                    leading: const Icon(Icons.image_rounded, color: AppColors.violet),
                    title: const Text('Gemini'),
                    subtitle: const Text('Make character photos and shot images'),
                    trailing: const Icon(Icons.open_in_new_rounded, size: 18),
                    onTap: () => openLink(context, Links.gemini),
                  ),
                ]),
              ),
              const SizedBox(height: 24),
              TextButton.icon(
                style: TextButton.styleFrom(foregroundColor: AppColors.red),
                onPressed: () async {
                  final nav = Navigator.of(context);
                  await context.read<SessionCubit>().disconnect();
                  nav.popUntil((r) => r.isFirst);
                },
                icon: const Icon(Icons.logout_rounded),
                label: Text(state.isPhone ? 'Sign out (phone data stays on the phone)' : 'Disconnect from this PC'),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _ProCard extends StatelessWidget {
  const _ProCard();

  @override
  Widget build(BuildContext context) {
    final pro = context.read<ProStore>();
    return ListenableBuilder(
      listenable: pro,
      builder: (context, _) => Panel(
        borderGradient: pro.isPro ? null : AppColors.brandGradient,
        onTap: () => openPaywall(context),
        child: Row(children: [
          Icon(pro.isPro ? Icons.workspace_premium_rounded : Icons.lock_open_rounded, color: AppColors.orange),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(
                pro.isOwner ? 'Owner account (Pro)' : (pro.isPro ? 'Pro is active' : 'Free version'),
                style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
              ),
              const SizedBox(height: 2),
              Text(
                pro.isPro
                    ? 'Unlimited series, no watermark, full-story videos.'
                    : '${FreeLimits.series} series, ${FreeLimits.episodesPerSeries} episodes, watermark. Tap to go Pro.',
                style: const TextStyle(color: AppColors.textMuted, fontSize: 12.5),
              ),
            ]),
          ),
          const Icon(Icons.chevron_right_rounded),
        ]),
      ),
    );
  }
}

Future<void> _changeKey(BuildContext context) async {
  final ctrl = TextEditingController();
  final cubit = context.read<SessionCubit>();
  final key = await showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Gemini API key'),
      content: TextField(
        controller: ctrl,
        obscureText: true,
        autocorrect: false,
        decoration: fieldDecoration(hint: 'Paste the new key'),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(ctx, ctrl.text), child: const Text('Save')),
      ],
    ),
  );
  ctrl.dispose();
  if (key == null || key.trim().isEmpty) return;
  final ok = await cubit.usePhone(key);
  if (context.mounted) showSnack(context, ok ? 'Gemini key saved' : (cubit.state.error ?? 'Key not saved'), error: !ok);
}

Future<void> _switchToPc(BuildContext context) async {
  final cubit = context.read<SessionCubit>();
  if (cubit.hasSavedPc) {
    final ok = await cubit.usePc();
    if (context.mounted && !ok) showSnack(context, cubit.state.error ?? 'Cannot reach the PC studio', error: true);
    if (ok && context.mounted) Navigator.of(context).popUntil((r) => r.isFirst);
    return;
  }
  if (context.mounted) {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ConnectPage(canGoBack: true)));
  }
}

class _Row extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;

  const _Row({required this.icon, required this.label, required this.value});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(children: [
          Icon(icon, size: 18, color: AppColors.textMuted),
          const SizedBox(width: 10),
          SizedBox(width: 82, child: Text(label, style: const TextStyle(color: AppColors.textMuted))),
          Expanded(child: Text(value, style: const TextStyle(fontWeight: FontWeight.w700))),
        ]),
      );
}

/// Which Flow plan you pay for, so the app can show how many credits / episodes are left this month.
class _FlowPlanCard extends StatefulWidget {
  const _FlowPlanCard();

  @override
  State<_FlowPlanCard> createState() => _FlowPlanCardState();
}

class _FlowPlanCardState extends State<_FlowPlanCard> {
  late final CreditStore _store = context.read<CreditStore>();
  late final TextEditingController _custom = TextEditingController(text: '${_store.customMonthly}');

  @override
  void dispose() {
    _custom.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _store,
      builder: (context, _) => Panel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          DropdownButtonFormField<FlowPlan>(
            initialValue: _store.plan,
            decoration: fieldDecoration(label: 'Plan'),
            items: [
              for (final p in FlowPlan.values)
                DropdownMenuItem(
                  value: p,
                  child: Text(switch (p) {
                    FlowPlan.custom => p.label,
                    FlowPlan.free => '${p.label} · 50 credits/day',
                    _ => '${p.label} · ${p.price} · ${p.monthlyCredits} credits/month',
                  }),
                ),
            ],
            onChanged: (p) {
              if (p != null) _store.setPlan(p);
            },
          ),
          if (_store.plan == FlowPlan.custom) ...[
            const SizedBox(height: 12),
            TextField(
              controller: _custom,
              keyboardType: TextInputType.number,
              decoration: fieldDecoration(label: 'Credits per month'),
              onChanged: (v) => _store.setCustomMonthly(int.tryParse(v.trim()) ?? 0),
            ),
          ],
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: _store.dailyFree,
            onChanged: _store.setDailyFree,
            title: const Text('Count the free 50 credits a day'),
          ),
          Text(
            'Budget this month: ${_store.monthlyBudget} · used ~${_store.usedThisMonth} · left ${_store.remaining}. '
            'A 3-minute episode on Veo 3.1 Lite needs about 350 credits with retries.',
            style: const TextStyle(color: AppColors.textMuted, fontSize: 12.5, height: 1.4),
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(onPressed: _store.resetMonth, child: const Text('Reset this month\'s count')),
          ),
        ]),
      ),
    );
  }
}
