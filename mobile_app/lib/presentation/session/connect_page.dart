import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../core/network/server_connection.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/media_actions.dart';
import '../common/widgets.dart';
import 'scan_page.dart';
import 'session_cubit.dart';

/// First screen: pair the app with the studio running on your PC (QR code or typed address + token).
class ConnectPage extends StatefulWidget {
  final bool canGoBack;

  const ConnectPage({super.key, this.canGoBack = false});

  @override
  State<ConnectPage> createState() => _ConnectPageState();
}

class _ConnectPageState extends State<ConnectPage> {
  final _url = TextEditingController();
  final _token = TextEditingController();
  final _key = TextEditingController();
  bool _manual = false;
  bool _phone = false;

  @override
  void initState() {
    super.initState();
    final c = context.read<SessionCubit>().state.connection;
    if (c != null) {
      _url.text = c.hostLabel;
      _token.text = c.token;
    }
  }

  @override
  void dispose() {
    _url.dispose();
    _token.dispose();
    _key.dispose();
    super.dispose();
  }

  Future<void> _usePhone() async {
    final ok = await context.read<SessionCubit>().usePhone(_key.text);
    if (ok && mounted && widget.canGoBack) Navigator.of(context).pop();
  }

  Future<void> _connect(ServerConnection c) async {
    final ok = await context.read<SessionCubit>().connect(c);
    if (ok && mounted && widget.canGoBack) Navigator.of(context).pop();
  }

  Future<void> _scan() async {
    final raw = await Navigator.of(context).push<String>(MaterialPageRoute(builder: (_) => const ScanPage()));
    if (raw == null || !mounted) return;
    final c = ServerConnection.tryParse(raw);
    if (c == null) {
      showSnack(context, 'That QR code is not from the AI Short Drama studio', error: true);
      return;
    }
    await _connect(c);
  }

  Future<void> _connectManual() async {
    final c = ServerConnection.tryParse(_url.text, token: _token.text);
    if (c == null) {
      showSnack(context, 'Type the address shown in the studio window, e.g. 192.168.1.20:4100', error: true);
      return;
    }
    await _connect(c);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: widget.canGoBack ? studioAppBar(context, title: const Text('Connect')) : null,
      body: SafeArea(
        child: BlocBuilder<SessionCubit, SessionState>(
          builder: (context, state) {
            final busy = state.status == ConnectStatus.connecting;
            return ListView(
              padding: const EdgeInsets.fromLTRB(24, 32, 24, 32),
              children: [
                const Center(child: LogoMark(size: 150)),
                const SizedBox(height: 20),
                const Center(
                  child: GradientText('AI Short Drama', style: TextStyle(fontSize: 30, fontWeight: FontWeight.w900, letterSpacing: -0.5)),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Write, shoot and edit AI drama episodes for TikTok, YouTube Shorts and Reels - from your phone.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: AppColors.textMuted, height: 1.4),
                ),
                const SizedBox(height: 28),
                Panel(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: const [
                    Text('Connect to your studio', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                    SizedBox(height: 10),
                    _Step(n: 1, text: 'On your PC, double-click start-studio.bat in the ai-short-drama folder.'),
                    _Step(n: 2, text: 'Keep the phone on the same Wi-Fi as the PC.'),
                    _Step(n: 3, text: 'Tap "Scan QR code" and scan the code in the studio window.'),
                  ]),
                ),
                const SizedBox(height: 20),
                GradientButton(label: 'Scan QR code', icon: Icons.qr_code_scanner_rounded, busy: busy && !_manual, onPressed: busy ? null : _scan),
                const SizedBox(height: 12),
                TextButton(
                  onPressed: () => setState(() => _manual = !_manual),
                  child: Text(_manual ? 'Hide manual connection' : 'Type the address instead'),
                ),
                if (_manual) ...[
                  const SizedBox(height: 8),
                  TextField(
                    controller: _url,
                    keyboardType: TextInputType.url,
                    autocorrect: false,
                    decoration: fieldDecoration(label: 'Server', hint: '192.168.1.20:4100', prefixIcon: const Icon(Icons.computer_rounded)),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _token,
                    autocorrect: false,
                    enableSuggestions: false,
                    decoration: fieldDecoration(label: 'Token', hint: 'shown under the QR code', prefixIcon: const Icon(Icons.key_rounded)),
                  ),
                  const SizedBox(height: 16),
                  FilledButton(onPressed: busy ? null : _connectManual, child: Text(busy ? 'Connecting...' : 'Connect')),
                ],
                if (state.status == ConnectStatus.error && state.error != null) ...[
                  const SizedBox(height: 18),
                  Panel(
                    color: const Color(0xFF2A1220),
                    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      const Icon(Icons.error_outline_rounded, color: AppColors.red),
                      const SizedBox(width: 10),
                      Expanded(child: Text(state.error!, style: const TextStyle(height: 1.4))),
                    ]),
                  ),
                ],
                const SizedBox(height: 28),
                Panel(
                  borderGradient: _phone ? AppColors.warmGradient : null,
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Row(children: [
                      const Icon(Icons.phone_iphone_rounded, color: AppColors.orange),
                      const SizedBox(width: 10),
                      const Expanded(
                        child: Text('No PC? Use it on this phone only', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                      ),
                      Switch(value: _phone, onChanged: (v) => setState(() => _phone = v)),
                    ]),
                    const SizedBox(height: 6),
                    const Text(
                      'The AI writes the scripts with your own Gemini API key, the clips come from Google Flow, '
                      'and the video is rendered and stored on this phone. Delete episodes after posting to free space.',
                      style: TextStyle(color: AppColors.textMuted, fontSize: 12.5, height: 1.4),
                    ),
                    if (_phone) ...[
                      const SizedBox(height: 14),
                      TextField(
                        controller: _key,
                        autocorrect: false,
                        enableSuggestions: false,
                        obscureText: true,
                        decoration: fieldDecoration(
                          label: 'Gemini API key',
                          hint: 'AIza...',
                          prefixIcon: const Icon(Icons.key_rounded),
                          helper: 'Free at aistudio.google.com (Get API key). Saved in the phone\'s secure storage.',
                        ),
                      ),
                      const SizedBox(height: 8),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton.icon(
                          onPressed: () => openLink(context, 'https://aistudio.google.com/apikey'),
                          icon: const Icon(Icons.open_in_new_rounded, size: 18),
                          label: const Text('Get a key'),
                        ),
                      ),
                      const SizedBox(height: 6),
                      GradientButton(
                        label: 'Start on this phone',
                        icon: Icons.rocket_launch_rounded,
                        gradient: AppColors.warmGradient,
                        busy: busy && _phone,
                        onPressed: busy ? null : _usePhone,
                      ),
                    ],
                  ]),
                ),
                const SizedBox(height: 24),
                const Text(
                  'Away from home? Install Tailscale on the PC and the phone, then type the PC\'s Tailscale address here.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: AppColors.textMuted, fontSize: 12, height: 1.4),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _Step extends StatelessWidget {
  final int n;
  final String text;

  const _Step({required this.n, required this.text});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(
            width: 22,
            height: 22,
            alignment: Alignment.center,
            decoration: const BoxDecoration(shape: BoxShape.circle, gradient: AppColors.brandGradient),
            child: Text('$n', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: Colors.white)),
          ),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: const TextStyle(height: 1.35))),
        ]),
      );
}
