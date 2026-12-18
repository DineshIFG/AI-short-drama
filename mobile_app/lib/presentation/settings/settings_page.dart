import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/media_actions.dart';
import '../common/widgets.dart';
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
                      GradientText('AI Short Drama', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
                      SizedBox(height: 2),
                      Text('Version 1.0.0', style: TextStyle(color: AppColors.textMuted)),
                    ]),
                  ),
                ]),
              ),
              const SectionTitle('Studio server'),
              Panel(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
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
                ]),
              ),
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
                label: const Text('Disconnect from this PC'),
              ),
            ],
          );
        },
      ),
    );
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
