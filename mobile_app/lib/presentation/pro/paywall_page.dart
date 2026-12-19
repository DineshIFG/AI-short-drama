import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:in_app_purchase/in_app_purchase.dart';

import '../../core/billing/pro_store.dart';
import '../../core/theme/app_theme.dart';
import '../common/widgets.dart';

/// Opens the Pro screen. Returns true when the user is Pro afterwards.
Future<bool> openPaywall(BuildContext context, {String? reason}) async {
  await Navigator.of(context).push(MaterialPageRoute(builder: (_) => PaywallPage(reason: reason)));
  return context.mounted && context.read<ProStore>().isPro;
}

/// Returns true if the user may go on; otherwise shows the Pro screen.
Future<bool> requirePro(BuildContext context, String reason) async {
  final pro = context.read<ProStore>();
  if (pro.isPro) return true;
  return openPaywall(context, reason: reason);
}

class PaywallPage extends StatelessWidget {
  final String? reason;
  const PaywallPage({super.key, this.reason});

  @override
  Widget build(BuildContext context) {
    final store = context.read<ProStore>();
    return Scaffold(
      appBar: studioAppBar(context, title: const Text('ScenaAI Pro')),
      body: ListenableBuilder(
        listenable: store,
        builder: (context, _) {
          if (store.isPro) return _ProActive(owner: store.isOwner);
          return ListView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
            children: [
              if (reason != null) ...[
                Panel(
                  borderGradient: AppColors.warmGradient,
                  child: Row(children: [
                    const Icon(Icons.lock_rounded, color: AppColors.orange),
                    const SizedBox(width: 10),
                    Expanded(child: Text(reason!, style: const TextStyle(fontWeight: FontWeight.w700))),
                  ]),
                ),
                const SizedBox(height: 16),
              ],
              const GradientText('Make unlimited dramas', style: TextStyle(fontSize: 26, fontWeight: FontWeight.w900)),
              const SizedBox(height: 14),
              const _Perk(Icons.all_inclusive_rounded, 'Unlimited series and episodes'),
              const _Perk(Icons.water_drop_outlined, 'No "Made with ScenaAI" watermark'),
              const _Perk(Icons.movie_creation_outlined, 'Full-story compilation of all episodes'),
              const _Perk(Icons.crop_landscape_rounded, '16:9 version for YouTube'),
              const SizedBox(height: 20),
              if (!store.storeAvailable)
                const Text('The store is not available on this device. Install ScenaAI from Google Play to subscribe.',
                    style: TextStyle(color: AppColors.textMuted))
              else ...[
                if (store.yearly != null)
                  _PlanTile(
                    product: store.yearly!,
                    title: 'Yearly',
                    note: 'Best value · 7-day free trial',
                    highlight: true,
                    busy: store.busy,
                    onTap: () => store.buy(store.yearly!),
                  ),
                if (store.monthly != null)
                  _PlanTile(
                    product: store.monthly!,
                    title: 'Monthly',
                    note: 'Cancel any time',
                    busy: store.busy,
                    onTap: () => store.buy(store.monthly!),
                  ),
                if (store.yearly == null && store.monthly == null)
                  OutlinedButton.icon(
                    onPressed: store.loadProducts,
                    icon: const Icon(Icons.refresh_rounded),
                    label: const Text('Load plans'),
                  ),
                const SizedBox(height: 8),
                TextButton(onPressed: store.busy ? null : store.restore, child: const Text('Restore purchase')),
              ],
              if (store.error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(store.error!, style: const TextStyle(color: AppColors.red, fontSize: 12.5)),
                ),
              const SizedBox(height: 12),
              const Text(
                'Subscriptions renew automatically until cancelled in Google Play > Payments & subscriptions. '
                'Scripts use your own Gemini key and clips come from your Google Flow plan; those are billed by Google, not by ScenaAI.',
                style: TextStyle(color: AppColors.textMuted, fontSize: 11.5, height: 1.4),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _Perk extends StatelessWidget {
  final IconData icon;
  final String text;
  const _Perk(this.icon, this.text);

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(children: [
          Icon(icon, color: AppColors.cyan, size: 22),
          const SizedBox(width: 12),
          Expanded(child: Text(text, style: const TextStyle(fontSize: 15))),
        ]),
      );
}

class _PlanTile extends StatelessWidget {
  final ProductDetails product;
  final String title;
  final String note;
  final bool highlight;
  final bool busy;
  final VoidCallback onTap;

  const _PlanTile({
    required this.product,
    required this.title,
    required this.note,
    required this.busy,
    required this.onTap,
    this.highlight = false,
  });

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Panel(
          borderGradient: highlight ? AppColors.brandGradient : null,
          onTap: busy ? null : onTap,
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17)),
                const SizedBox(height: 2),
                Text(note, style: const TextStyle(color: AppColors.textMuted, fontSize: 12.5)),
              ]),
            ),
            busy
                ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2))
                : Text(product.price, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 18)),
          ]),
        ),
      );
}

class _ProActive extends StatelessWidget {
  final bool owner;
  const _ProActive({required this.owner});

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.workspace_premium_rounded, size: 64, color: AppColors.orange),
            const SizedBox(height: 12),
            GradientText(owner ? 'Owner account' : 'You are Pro', style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w900)),
            const SizedBox(height: 8),
            Text(
              owner ? 'This is your own build: every Pro feature is on, nothing to pay.' : 'Everything is unlocked. Thank you for supporting ScenaAI!',
              textAlign: TextAlign.center,
              style: const TextStyle(color: AppColors.textMuted),
            ),
          ]),
        ),
      );
}
