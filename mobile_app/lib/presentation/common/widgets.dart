import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../core/network/api_client.dart';
import '../../core/theme/app_theme.dart';
import '../../domain/entities/job.dart';

/// The app logo from assets.
class LogoMark extends StatelessWidget {
  final double size;

  const LogoMark({super.key, this.size = 40});

  @override
  Widget build(BuildContext context) => Image.asset('assets/logo.png', width: size, height: size, filterQuality: FilterQuality.medium);
}

/// Text painted with the brand gradient.
class GradientText extends StatelessWidget {
  final String text;
  final TextStyle style;
  final Gradient gradient;

  const GradientText(this.text, {super.key, required this.style, this.gradient = AppColors.brandGradient});

  @override
  Widget build(BuildContext context) => ShaderMask(
        blendMode: BlendMode.srcIn,
        shaderCallback: (r) => gradient.createShader(Rect.fromLTWH(0, 0, r.width, r.height)),
        child: Text(text, style: style),
      );
}

/// Big call-to-action with the brand gradient.
class GradientButton extends StatelessWidget {
  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final bool busy;
  final Gradient gradient;

  const GradientButton({
    super.key,
    required this.label,
    this.icon,
    this.onPressed,
    this.busy = false,
    this.gradient = AppColors.brandGradient,
  });

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null && !busy;
    return Opacity(
      opacity: enabled ? 1 : 0.55,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: gradient,
          borderRadius: BorderRadius.circular(14),
          boxShadow: enabled
              ? [BoxShadow(color: AppColors.violet.withValues(alpha: 0.35), blurRadius: 18, offset: const Offset(0, 6))]
              : null,
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: enabled ? onPressed : null,
            child: SizedBox(
              height: 52,
              child: Center(
                child: busy
                    ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white))
                    : Row(mainAxisSize: MainAxisSize.min, children: [
                        if (icon != null) ...[Icon(icon, color: Colors.white, size: 20), const SizedBox(width: 8)],
                        Text(label, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 15)),
                      ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Rounded panel used for cards and sections.
class Panel extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final Color? color;
  final Gradient? borderGradient;

  const Panel({super.key, required this.child, this.padding = const EdgeInsets.all(16), this.onTap, this.color, this.borderGradient});

  @override
  Widget build(BuildContext context) {
    final inner = Material(
      color: color ?? AppColors.surface,
      borderRadius: BorderRadius.circular(18),
      clipBehavior: Clip.antiAlias,
      child: InkWell(onTap: onTap, child: Padding(padding: padding, child: child)),
    );
    if (borderGradient == null) {
      return DecoratedBox(
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(18), border: Border.all(color: AppColors.outline)),
        child: inner,
      );
    }
    return Container(
      padding: const EdgeInsets.all(1.2),
      decoration: BoxDecoration(gradient: borderGradient, borderRadius: BorderRadius.circular(19)),
      child: inner,
    );
  }
}

class Pill extends StatelessWidget {
  final String text;
  final Color color;
  final IconData? icon;

  const Pill(this.text, {super.key, this.color = AppColors.violet, this.icon});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.16),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: color.withValues(alpha: 0.45)),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (icon != null) ...[Icon(icon, size: 12, color: color), const SizedBox(width: 4)],
          Text(text, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: color, letterSpacing: 0.3)),
        ]),
      );
}

class SectionTitle extends StatelessWidget {
  final String title;
  final Widget? trailing;

  const SectionTitle(this.title, {super.key, this.trailing});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 18, 4, 10),
        child: Row(children: [
          Expanded(
            child: Text(title.toUpperCase(),
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: 1.2, color: AppColors.textMuted)),
          ),
          if (trailing != null) trailing!,
        ]),
      );
}

/// Image from the studio server (adds the pairing token), with a placeholder.
class StudioImage extends StatelessWidget {
  final String? url;
  final double? width;
  final double? height;
  final BoxFit fit;
  final double radius;
  final IconData placeholderIcon;

  const StudioImage({
    super.key,
    required this.url,
    this.width,
    this.height,
    this.fit = BoxFit.cover,
    this.radius = 12,
    this.placeholderIcon = Icons.image_outlined,
  });

  @override
  Widget build(BuildContext context) {
    final placeholder = Container(
      width: width,
      height: height,
      color: AppColors.surfaceHigh,
      child: Icon(placeholderIcon, color: AppColors.textMuted),
    );
    final u = url;
    if (u != null && u.startsWith('file://')) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: Image.file(
          File(Uri.parse(u).toFilePath()),
          width: width,
          height: height,
          fit: fit,
          gaplessPlayback: true,
          cacheWidth: width == null ? null : (width! * MediaQuery.of(context).devicePixelRatio).round(),
          errorBuilder: (_, __, ___) => placeholder,
        ),
      );
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: u == null
          ? placeholder
          : Image.network(
              context.read<ApiClient>().mediaUrl(u),
              width: width,
              height: height,
              fit: fit,
              gaplessPlayback: true,
              errorBuilder: (_, __, ___) => placeholder,
              loadingBuilder: (c, child, progress) => progress == null
                  ? child
                  : Container(width: width, height: height, color: AppColors.surfaceHigh),
            ),
    );
  }
}

class Avatar extends StatelessWidget {
  final String name;
  final String? url;
  final double size;

  const Avatar({super.key, required this.name, this.url, this.size = 40});

  @override
  Widget build(BuildContext context) {
    final initial = name.isEmpty ? '?' : name[0].toUpperCase();
    return Container(
      width: size,
      height: size,
      padding: const EdgeInsets.all(1.5),
      decoration: const BoxDecoration(shape: BoxShape.circle, gradient: AppColors.brandGradient),
      child: ClipOval(
        child: url == null
            ? Container(
                color: AppColors.surfaceHigh,
                alignment: Alignment.center,
                child: Text(initial, style: TextStyle(fontWeight: FontWeight.w800, fontSize: size * 0.4)),
              )
            : StudioImage(url: url, width: size, height: size, radius: 0),
      ),
    );
  }
}

class EmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String message;
  final Widget? action;

  const EmptyState({super.key, required this.icon, required this.title, required this.message, this.action});

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(shape: BoxShape.circle, color: AppColors.violet.withValues(alpha: 0.12)),
              child: Icon(icon, size: 40, color: AppColors.violet),
            ),
            const SizedBox(height: 16),
            Text(title, textAlign: TextAlign.center, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
            const SizedBox(height: 8),
            Text(message, textAlign: TextAlign.center, style: const TextStyle(color: AppColors.textMuted, height: 1.4)),
            if (action != null) ...[const SizedBox(height: 20), action!],
          ]),
        ),
      );
}

class ErrorView extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;

  const ErrorView({super.key, required this.message, required this.onRetry});

  @override
  Widget build(BuildContext context) => EmptyState(
        icon: Icons.wifi_off_rounded,
        title: 'Something went wrong',
        message: message,
        action: OutlinedButton.icon(onPressed: onRetry, icon: const Icon(Icons.refresh), label: const Text('Try again')),
      );
}

/// Progress of a server job: label, spinner, last log line; error text when it failed.
class JobCard extends StatelessWidget {
  final Job job;
  final VoidCallback? onDismiss;

  const JobCard({super.key, required this.job, this.onDismiss});

  @override
  Widget build(BuildContext context) {
    final color = job.isError ? AppColors.red : job.isDone ? AppColors.green : AppColors.cyan;
    return Panel(
      borderGradient: job.isRunning ? AppColors.brandGradient : null,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          if (job.isRunning)
            const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2.2))
          else
            Icon(job.isDone ? Icons.check_circle_rounded : Icons.error_rounded, color: color, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              job.isRunning ? '${job.label}...' : job.isDone ? '${job.label}: done' : '${job.label} failed',
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
          ),
          if (!job.isRunning && onDismiss != null)
            IconButton(visualDensity: VisualDensity.compact, icon: const Icon(Icons.close, size: 18), onPressed: onDismiss),
        ]),
        const SizedBox(height: 8),
        Text(
          job.isError ? (job.error ?? 'Unknown error') : job.lastLog,
          maxLines: job.isError ? 8 : 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(color: job.isError ? AppColors.red : AppColors.textMuted, fontSize: 12.5, fontFamily: 'monospace'),
        ),
      ]),
    );
  }
}

/// Small labelled number, e.g. "8/12 clips".
class StatChip extends StatelessWidget {
  final IconData icon;
  final String text;
  final Color color;

  const StatChip({super.key, required this.icon, required this.text, this.color = AppColors.textMuted});

  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 14, color: color),
        const SizedBox(width: 4),
        Text(text, style: TextStyle(fontSize: 12, color: color, fontWeight: FontWeight.w600)),
      ]);
}

/// App bar that blends with the dark background.
PreferredSizeWidget studioAppBar(BuildContext context, {Widget? title, List<Widget>? actions, PreferredSizeWidget? bottom}) =>
    AppBar(
      title: title,
      actions: actions,
      bottom: bottom,
      backgroundColor: AppColors.background,
      surfaceTintColor: Colors.transparent,
      scrolledUnderElevation: 0,
      titleTextStyle: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: AppColors.text),
    );
