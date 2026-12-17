// Shared SAFAR widgets, following the original SAFAR mobile design (v1).
import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import 'api.dart';
import 'session.dart';
import 'theme.dart';

export 'theme.dart' show SafarThemeContext, SafarPalette, SafarThemePreset, kSerif;
export 'three_ui.dart';

// ---------------------------------------------------------------- formatting

String money(num? amount, [String currency = 'INR']) {
  if (amount == null) return '—';
  final symbol = currency == 'INR' ? '₹' : '$currency ';
  return symbol + NumberFormat.decimalPattern('en_IN').format(amount.round());
}

DateTime? parseDate(dynamic value) => value is String && value.isNotEmpty ? DateTime.tryParse(value) : null;

String dateRange(dynamic start, dynamic end) {
  final s = parseDate(start);
  final e = parseDate(end);
  if (s == null) return 'Dates not set';
  final short = DateFormat('d MMM');
  final full = DateFormat('d MMM yyyy');
  if (e == null || e == s) return full.format(s);
  if (s.year == e.year && s.month == e.month) return '${s.day}–${full.format(e)}';
  return '${short.format(s)} – ${full.format(e)}';
}

int dayCount(dynamic start, dynamic end) {
  final s = parseDate(start);
  final e = parseDate(end);
  if (s == null) return 0;
  if (e == null) return 1;
  return e.difference(s).inDays + 1;
}

String initials(String name) {
  final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
  if (parts.isEmpty) return '?';
  return (parts.first[0] + (parts.length > 1 ? parts.last[0] : '')).toUpperCase();
}

String titleCase(String value) {
  if (value.isEmpty) return value;
  final cleaned = value.replaceAll('_', ' ');
  return '${cleaned[0].toUpperCase()}${cleaned.substring(1)}';
}

void toast(BuildContext context, String message, {bool error = false}) {
  final palette = context.safar;
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      content: Text(message),
      backgroundColor: error ? palette.rose : palette.ink,
    ));
}

// ---------------------------------------------------------------- navigation

/// Back button that still works when a screen was opened directly (deep link,
/// web refresh): pops if possible, otherwise goes to [fallback].
class SafarBackButton extends StatelessWidget {
  const SafarBackButton({super.key, this.fallback = '/home'});
  final String fallback;

  @override
  Widget build(BuildContext context) => IconButton(
        tooltip: 'Back',
        icon: const Icon(Icons.arrow_back),
        onPressed: () => context.canPop() ? context.pop() : context.go(fallback),
      );
}

// ---------------------------------------------------------------- type

class SafarWordmark extends StatelessWidget {
  const SafarWordmark({super.key, this.size = 18, this.color});
  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) => Text(
        'SAFAR',
        style: TextStyle(
          fontFamily: kSerif,
          fontSize: size,
          letterSpacing: size / 6,
          fontWeight: FontWeight.w700,
          color: color ?? context.safar.ink,
          height: 1,
        ),
      );
}

class Eyebrow extends StatelessWidget {
  const Eyebrow(this.text, {super.key, this.color, this.maxLines});

  final String text;
  final Color? color;
  final int? maxLines;

  @override
  Widget build(BuildContext context) => Text(
        text.toUpperCase(),
        maxLines: maxLines,
        overflow: maxLines == null ? null : TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
          letterSpacing: 1.6,
          color: color ?? context.safar.faint,
        ),
      );
}

class SectionHeader extends StatelessWidget {
  const SectionHeader({super.key, required this.title, this.eyebrow, this.action, this.onAction});

  final String title;
  final String? eyebrow;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (eyebrow != null) ...[Eyebrow(eyebrow!), const SizedBox(height: 3)],
              Text(title, style: context.texts.headlineSmall),
            ]),
          ),
          if (action != null)
            TextButton(
              onPressed: onAction,
              style: TextButton.styleFrom(visualDensity: VisualDensity.compact, padding: const EdgeInsets.symmetric(horizontal: 8)),
              child: Text(action!, style: const TextStyle(fontSize: 13)),
            ),
        ]),
      );
}

// ---------------------------------------------------------------- surfaces

class SafarCard extends StatelessWidget {
  const SafarCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(18),
    this.onTap,
    this.color,
    this.borderColor,
    this.radius = 22,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final Color? color;
  final Color? borderColor;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final palette = context.safar;
    if (palette.isClassic) {
      final content = AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOutCubic,
        padding: padding,
        decoration: BoxDecoration(
          color: color ?? palette.surface,
          borderRadius: BorderRadius.circular(radius),
          border: Border.all(color: borderColor ?? palette.line, width: 0.85),
          boxShadow: [BoxShadow(color: palette.shadow.withValues(alpha: 0.04), blurRadius: 16, offset: const Offset(0, 6))],
        ),
        child: child,
      );
      if (onTap == null) return content;
      return Material(
        color: Colors.transparent,
        child: InkWell(onTap: onTap, borderRadius: BorderRadius.circular(radius), child: content),
      );
    }
    final br = BorderRadius.circular(radius);
    final customFill = color != null;
    final content = AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      padding: padding,
      decoration: BoxDecoration(
        color: customFill ? color : null,
        gradient: customFill
            ? null
            : LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  palette.glass,
                  Color.lerp(palette.surface, palette.raised, palette.isDark ? 0.42 : 0.18)!
                      .withValues(alpha: palette.isDark ? 0.84 : 0.91),
                ],
              ),
        borderRadius: br,
        border: Border.all(
          color: borderColor ?? (palette.isDark ? palette.glassRim.withValues(alpha: 0.22) : palette.line),
          width: 0.95,
        ),
        boxShadow: [
          BoxShadow(
            color: palette.shadow.withValues(alpha: palette.isDark ? 0.28 : 0.055),
            blurRadius: 20,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: child,
    );
    if (onTap == null) return content;
    return Material(
      color: Colors.transparent,
      child: InkWell(onTap: onTap, borderRadius: br, child: content),
    );
  }
}

/// Gradient glass hero panel used for top banners (dashboard trip, trip header).
class HeroPanel extends StatelessWidget {
  const HeroPanel({super.key, required this.child, this.padding = const EdgeInsets.fromLTRB(20, 18, 20, 18)});
  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final palette = context.safar;
    if (palette.isClassic) {
      return Container(
        padding: padding,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(26),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [palette.surface, palette.emberSoft.withValues(alpha: 0.7)],
          ),
          border: Border.all(color: palette.line, width: 0.9),
          boxShadow: [BoxShadow(color: palette.shadow.withValues(alpha: 0.08), blurRadius: 24, offset: const Offset(0, 12))],
        ),
        child: child,
      );
    }
    final radius = BorderRadius.circular(26);
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        borderRadius: radius,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            palette.glass,
            Color.lerp(palette.surface, palette.emberSoft, palette.isDark ? 0.65 : 0.72)!,
          ],
        ),
        border: Border.all(
          color: palette.isDark ? palette.ember.withValues(alpha: 0.35) : palette.line,
          width: 1.0,
        ),
        boxShadow: [
          BoxShadow(
            color: palette.shadow.withValues(alpha: palette.isDark ? 0.36 : 0.08),
            blurRadius: 26,
            offset: const Offset(0, 12),
          ),
          BoxShadow(
            color: palette.glow.withValues(alpha: palette.isDark ? 0.14 : 0.06),
            blurRadius: 30,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: child,
    );
  }
}

class IconBox extends StatelessWidget {
  const IconBox(this.icon, {super.key, this.size = 38, this.color, this.background});
  final IconData icon;
  final double size;
  final Color? color;
  final Color? background;

  @override
  Widget build(BuildContext context) {
    final palette = context.safar;
    final bg = background ?? palette.emberSoft;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color.lerp(bg, Colors.white, palette.isDark ? 0.08 : 0.25)!, bg],
        ),
        borderRadius: BorderRadius.circular(size * 0.32),
        border: Border.all(color: (color ?? palette.ember).withValues(alpha: 0.22), width: 0.8),
      ),
      child: Icon(icon, size: size * 0.5, color: color ?? palette.ember),
    );
  }
}

class SafarAvatar extends StatelessWidget {
  const SafarAvatar({super.key, required this.name, this.size = 40, this.highlight = false});

  final String name;
  final double size;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    final palette = context.safar;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: highlight ? palette.emberSoft : palette.raised,
        border: Border.all(color: highlight ? palette.ember : palette.line, width: 1.2),
      ),
      alignment: Alignment.center,
      child: Text(
        initials(name),
        style: TextStyle(
          fontFamily: kSerif,
          fontSize: size * 0.36,
          fontWeight: FontWeight.w600,
          color: highlight ? palette.ember : palette.muted,
        ),
      ),
    );
  }
}

/// Image from the SAFAR server (protected paths receive Bearer auth and account-scoped cache keys).
class NetImage extends ConsumerWidget {
  const NetImage(this.path, {super.key, this.fit = BoxFit.cover, this.borderRadius, this.label});

  final String? path;
  final BoxFit fit;
  final BorderRadius? borderRadius;
  final String? label;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final api = ref.watch(apiProvider);
    final session = ref.watch(sessionProvider);
    final url = api.url(path);
    final isServerMedia = url.isNotEmpty && (url.startsWith(api.baseUrl) || (path != null && path!.startsWith('/')));
    final wiki = !kIsWeb && const {'thumb.wikimedia.org', 'upload.wikimedia.org'}.contains(Uri.tryParse(url)?.host);
    final headers = (isServerMedia && session.token != null && session.token!.isNotEmpty)
        ? {'Authorization': 'Bearer ${session.token}'}
        : wiki
            ? {'User-Agent': 'SAFAR-PBL-student-project/2.0 (https://github.com/S1ddharthS/SAFAR)'}
            : null;
    final cacheKey = isServerMedia ? '${session.userId}:$url' : url;
    Widget child = url.isEmpty
        ? _ImageFallback(label: label)
        : CachedNetworkImage(
            imageUrl: url,
            cacheKey: cacheKey,
            httpHeaders: headers,
            fit: fit,
            placeholder: (_, __) => const _ImageFallback(loading: true),
            errorWidget: (_, __, ___) => _ImageFallback(label: label),
          );
    if (borderRadius != null) child = ClipRRect(borderRadius: borderRadius!, child: child);
    return child;
  }
}

class _ImageFallback extends StatelessWidget {
  const _ImageFallback({this.label, this.loading = false});
  final String? label;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final palette = context.safar;
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [palette.raised, palette.emberSoft],
        ),
      ),
      alignment: Alignment.center,
      child: loading
          ? SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2, color: palette.faint.withValues(alpha: 0.6)),
            )
          : label == null
              ? Icon(Icons.landscape_outlined, color: palette.faint, size: 26)
              : Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(
                    label!,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: kSerif,
                      fontSize: 22,
                      fontWeight: FontWeight.w600,
                      color: palette.ink.withValues(alpha: 0.75),
                    ),
                  ),
                ),
    );
  }
}

// ---------------------------------------------------------------- chips & banners

enum ChipTone { neutral, ember, jade, rose }

(Color, Color) _toneColors(SafarPalette palette, ChipTone tone) => switch (tone) {
      ChipTone.neutral => (palette.raised, palette.muted),
      ChipTone.ember => (palette.emberSoft, palette.ember),
      ChipTone.jade => (palette.jadeSoft, palette.jade),
      ChipTone.rose => (palette.rose.withValues(alpha: 0.12), palette.rose),
    };

class StatusChip extends StatelessWidget {
  const StatusChip(this.label, {super.key, this.tone = ChipTone.neutral, this.icon});

  final String label;
  final ChipTone tone;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final (bg, fg) = _toneColors(context.safar, tone);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: fg.withValues(alpha: 0.25)),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (icon != null) ...[Icon(icon, size: 12, color: fg), const SizedBox(width: 4)],
        Flexible(
          child: Text(
            titleCase(label),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: fg, letterSpacing: 0.1),
          ),
        ),
      ]),
    );
  }
}

class InfoBanner extends StatelessWidget {
  const InfoBanner({super.key, required this.text, this.icon = Icons.info_outline, this.tone = ChipTone.neutral});

  final String text;
  final IconData icon;
  final ChipTone tone;

  @override
  Widget build(BuildContext context) {
    final (bg, fg) = _toneColors(context.safar, tone);
    return Container(
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: fg.withValues(alpha: 0.22)),
      ),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(icon, size: 17, color: fg),
        const SizedBox(width: 10),
        Expanded(child: Text(text, style: context.texts.bodySmall?.copyWith(color: fg, height: 1.45))),
      ]),
    );
  }
}

class StatTile extends StatelessWidget {
  const StatTile({super.key, required this.label, required this.value, this.hint, this.icon, this.onTap});

  final String label;
  final String value;
  final String? hint;
  final IconData? icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.safar;
    return SafarCard(
      padding: const EdgeInsets.all(14),
      radius: 18,
      onTap: onTap,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          if (icon != null) ...[Icon(icon, size: 14, color: palette.faint), const SizedBox(width: 5)],
          Expanded(child: Eyebrow(label, maxLines: 1)),
        ]),
        const SizedBox(height: 8),
        Text(value, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.texts.titleLarge?.copyWith(fontSize: 19)),
        if (hint != null) ...[
          const SizedBox(height: 3),
          Text(hint!, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.texts.bodySmall),
        ],
      ]),
    );
  }
}

class SafarActionTile extends StatelessWidget {
  const SafarActionTile({super.key, required this.icon, required this.label, this.caption, this.onTap, this.trailing});

  final IconData icon;
  final String label;
  final String? caption;
  final VoidCallback? onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final palette = context.safar;
    return SafarCard(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
      radius: 18,
      onTap: onTap,
      child: Row(children: [
        IconBox(icon),
        const SizedBox(width: 10),
        Expanded(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.texts.titleSmall),
            if (caption != null)
              Text(caption!, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.texts.bodySmall),
          ]),
        ),
        if (trailing != null) ...[trailing!, const SizedBox(width: 4)],
        Icon(Icons.chevron_right, size: 18, color: palette.faint),
      ]),
    );
  }
}

// ---------------------------------------------------------------- states

class SafarEmpty extends StatelessWidget {
  const SafarEmpty({super.key, required this.title, this.message, this.icon = Icons.explore_outlined, this.action});

  final String title;
  final String? message;
  final IconData icon;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final palette = context.safar;
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 36),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(color: palette.emberSoft, shape: BoxShape.circle),
            child: Icon(icon, color: palette.ember),
          ),
          const SizedBox(height: 16),
          Text(title, textAlign: TextAlign.center, style: context.texts.titleMedium),
          if (message != null) ...[
            const SizedBox(height: 6),
            Text(message!, textAlign: TextAlign.center, style: context.texts.bodySmall),
          ],
          if (action != null) ...[const SizedBox(height: 18), action!],
        ]),
      ),
    );
  }
}

class SafarErrorView extends StatelessWidget {
  const SafarErrorView({super.key, required this.message, this.onRetry});

  final String message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final palette = context.safar;
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 32),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(color: palette.raised, shape: BoxShape.circle, border: Border.all(color: palette.line)),
            child: Icon(Icons.cloud_off_outlined, color: palette.muted),
          ),
          const SizedBox(height: 16),
          Text('Something interrupted the journey', textAlign: TextAlign.center, style: context.texts.titleMedium),
          const SizedBox(height: 6),
          Text(message, textAlign: TextAlign.center, style: context.texts.bodySmall),
          if (onRetry != null) ...[
            const SizedBox(height: 18),
            OutlinedButton(onPressed: onRetry, child: const Text('Try again')),
          ],
        ]),
      ),
    );
  }
}

class _Shimmer extends StatefulWidget {
  const _Shimmer({required this.child});
  final Widget child;

  @override
  State<_Shimmer> createState() => _ShimmerState();
}

class _ShimmerState extends State<_Shimmer> with SingleTickerProviderStateMixin {
  late final AnimationController _controller =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 1100))..repeat(reverse: true);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
        opacity: Tween<double>(begin: 0.45, end: 0.9).animate(CurvedAnimation(parent: _controller, curve: Curves.easeInOut)),
        child: widget.child,
      );
}

class SkeletonBox extends StatelessWidget {
  const SkeletonBox({super.key, this.height = 14, this.width, this.radius = 10});
  final double height;
  final double? width;
  final double radius;

  @override
  Widget build(BuildContext context) => Container(
        height: height,
        width: width,
        decoration: BoxDecoration(
          color: context.safar.line.withValues(alpha: 0.55),
          borderRadius: BorderRadius.circular(radius),
        ),
      );
}

class SkeletonList extends StatelessWidget {
  const SkeletonList({super.key, this.count = 3});
  final int count;

  @override
  Widget build(BuildContext context) => _Shimmer(
        child: SingleChildScrollView(
          physics: const NeverScrollableScrollPhysics(),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          child: Column(children: [
            for (var i = 0; i < count; i++) ...[
              const SafarCard(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  SkeletonBox(height: 12, width: 90),
                  SizedBox(height: 12),
                  SkeletonBox(height: 18),
                  SizedBox(height: 8),
                  SkeletonBox(height: 12, width: 180),
                ]),
              ),
              if (i != count - 1) const SizedBox(height: 12),
            ],
          ]),
        ),
      );
}

class AsyncView<T> extends StatelessWidget {
  const AsyncView({super.key, required this.value, required this.builder, this.onRetry, this.skeleton});

  final AsyncValue<T> value;
  final Widget Function(T data) builder;
  final VoidCallback? onRetry;
  final Widget? skeleton;

  @override
  Widget build(BuildContext context) => value.when(
        skipLoadingOnRefresh: true,
        data: builder,
        loading: () => skeleton ?? const SkeletonList(),
        error: (error, _) => SafarErrorView(message: error.toString(), onRetry: onRetry),
      );
}

// ---------------------------------------------------------------- sheets

class SafarSheetHeader extends StatelessWidget {
  const SafarSheetHeader({super.key, required this.title, this.subtitle});
  final String title;
  final String? subtitle;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: context.texts.headlineSmall),
          if (subtitle != null) ...[const SizedBox(height: 4), Text(subtitle!, style: context.texts.bodySmall)],
        ]),
      );
}

/// Bottom sheet in the SAFAR style. Resolves after the sheet is popped and its
/// subtree unmounted, so callers can safely dispose controllers afterwards.
Future<T?> showSafarSheet<T>(BuildContext context, {required WidgetBuilder builder}) async {
  final unmounted = Completer<void>();
  final result = await showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useRootNavigator: true,
    builder: (context) => _SheetScope(
      onUnmounted: () {
        if (!unmounted.isCompleted) unmounted.complete();
      },
      child: Padding(
        padding: EdgeInsets.only(
          left: 20,
          right: 20,
          top: 4,
          bottom: MediaQuery.viewInsetsOf(context).bottom + MediaQuery.paddingOf(context).bottom + 24,
        ),
        child: builder(context),
      ),
    ),
  );
  await unmounted.future.timeout(const Duration(seconds: 2), onTimeout: () {});
  return result;
}

class _SheetScope extends StatefulWidget {
  const _SheetScope({required this.onUnmounted, required this.child});
  final VoidCallback onUnmounted;
  final Widget child;

  @override
  State<_SheetScope> createState() => _SheetScopeState();
}

class _SheetScopeState extends State<_SheetScope> {
  @override
  void dispose() {
    widget.onUnmounted();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Simple one-field prompt in a SAFAR sheet. Returns the trimmed text or null.
Future<String?> askText(
  BuildContext context, {
  required String title,
  String? subtitle,
  String? hint,
  String action = 'Continue',
  int maxLines = 3,
  TextCapitalization capitalization = TextCapitalization.sentences,
}) async {
  final controller = TextEditingController();
  final result = await showSafarSheet<String>(
    context,
    builder: (context) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SafarSheetHeader(title: title, subtitle: subtitle),
      TextField(
        controller: controller,
        autofocus: true,
        minLines: 1,
        maxLines: maxLines,
        textCapitalization: capitalization,
        decoration: InputDecoration(hintText: hint),
      ),
      const SizedBox(height: 16),
      FilledButton(onPressed: () => Navigator.pop(context, controller.text.trim()), child: Text(action)),
    ]),
  );
  controller.dispose();
  return result;
}

// ---------------------------------------------------------------- segmented bar

class SafarTabItem<T> {
  const SafarTabItem({required this.value, required this.label, this.icon});
  final T value;
  final String label;
  final IconData? icon;
}

class SafarSegmentedBar<T> extends StatelessWidget {
  const SafarSegmentedBar({super.key, required this.items, required this.selected, required this.onSelected, this.padding});

  final List<SafarTabItem<T>> items;
  final T selected;
  final ValueChanged<T> onSelected;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    final palette = context.safar;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: padding,
      child: Row(children: [
        for (var i = 0; i < items.length; i++) ...[
          if (i > 0) const SizedBox(width: 8),
          Builder(builder: (context) {
            final item = items[i];
            final active = item.value == selected;
            return InkWell(
              onTap: () => onSelected(item.value),
              borderRadius: BorderRadius.circular(999),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                curve: Curves.easeOutCubic,
                padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 10),
                decoration: BoxDecoration(
                  gradient: active
                      ? LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            palette.ink,
                            Color.lerp(palette.ink, palette.ember, 0.18)!,
                          ],
                        )
                      : null,
                  color: active ? null : palette.glass,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: active ? palette.ink : palette.line,
                    width: 0.95,
                  ),
                  boxShadow: active
                      ? [
                          BoxShadow(
                            color: palette.glow.withValues(alpha: palette.isDark ? 0.24 : 0.14),
                            blurRadius: 12,
                            offset: const Offset(0, 4),
                          ),
                        ]
                      : null,
                ),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  if (item.icon != null) ...[
                    Icon(item.icon, size: 16, color: active ? palette.surface : palette.muted),
                    const SizedBox(width: 6),
                  ],
                  Text(
                    item.label,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: active ? FontWeight.w700 : FontWeight.w600,
                      color: active ? palette.surface : palette.ink,
                    ),
                  ),
                ]),
              ),
            );
          }),
        ],
      ]),
    );
  }
}

// ---------------------------------------------------------------- trips

/// Trip cover: the group's best photo, or a stock photo with its credit.
class TripCover extends StatelessWidget {
  const TripCover({super.key, required this.trip, this.height = 150, this.radius = 18, this.showCredit = true});
  final Map<String, dynamic> trip;
  final double height;
  final double radius;
  final bool showCredit;

  @override
  Widget build(BuildContext context) => CreditedImage(
        url: '${trip['cover_url'] ?? ''}',
        credit: showCredit ? '${trip['cover_credit'] ?? ''}' : '',
        height: height,
        radius: radius,
        label: '${trip['destination'] ?? ''}',
      );
}

/// A photo with a small "Photo: credit" tag, as Unsplash and Wikimedia ask for.
class CreditedImage extends StatelessWidget {
  const CreditedImage({
    super.key,
    required this.url,
    this.credit = '',
    this.height = 150,
    this.width = double.infinity,
    this.radius = 18,
    this.label,
    this.onTap,
  });
  final String url;
  final String credit;
  final double height;
  final double width;
  final double radius;
  final String? label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    if (url.isEmpty) return const SizedBox.shrink();
    return SizedBox(
      height: height,
      width: width,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: Stack(fit: StackFit.expand, children: [
          NetImage(url, label: label),
          if (credit.isNotEmpty)
            Positioned(
              right: 8,
              bottom: 8,
              child: Container(
                constraints: BoxConstraints(maxWidth: width.isFinite ? width - 16 : 240),
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.45), borderRadius: BorderRadius.circular(8)),
                child: Text(
                  'Photo: $credit',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white, fontSize: 9.5, fontWeight: FontWeight.w500),
                ),
              ),
            ),
          if (onTap != null) Material(color: Colors.transparent, child: InkWell(onTap: onTap)),
        ]),
      ),
    );
  }
}

/// Full-screen photo with pinch-zoom, title and credit.
Future<void> showPhotoViewer(BuildContext context, {required String url, String title = '', String credit = ''}) {
  return showDialog<void>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.92),
    builder: (c) => GestureDetector(
      onTap: () => Navigator.pop(c),
      child: Material(
        color: Colors.transparent,
        child: SafeArea(
          child: Column(children: [
            Align(
              alignment: Alignment.centerRight,
              child: IconButton(onPressed: () => Navigator.pop(c), icon: const Icon(Icons.close, color: Colors.white)),
            ),
            Expanded(child: InteractiveViewer(child: Center(child: NetImage(url, fit: BoxFit.contain, label: title)))),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
              child: Column(children: [
                if (title.isNotEmpty)
                  Text(title, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w600)),
                if (credit.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text('Photo: $credit', textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70, fontSize: 11.5)),
                ],
              ]),
            ),
          ]),
        ),
      ),
    ),
  );
}

/// Compact trip row (dashboard "other journeys", trips list).
class TripRow extends StatelessWidget {
  const TripRow({super.key, required this.trip, required this.onTap});
  final Map<String, dynamic> trip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.safar;
    final destination = '${trip['destination'] ?? ''}';
    final initial = destination.isEmpty ? 'S' : destination[0].toUpperCase();
    final solo = trip['trip_type'] == 'solo' || (trip['trip_type'] == null && (trip['member_count'] as int? ?? 1) <= 1);
    return SafarCard(
      onTap: onTap,
      padding: const EdgeInsets.all(14),
      radius: 18,
      child: Row(children: [
        if ('${trip['cover_url'] ?? ''}'.isNotEmpty)
          SizedBox(
            width: 48,
            height: 48,
            child: NetImage('${trip['cover_url']}', label: initial, borderRadius: BorderRadius.circular(13)),
          )
        else
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(color: palette.emberSoft, borderRadius: BorderRadius.circular(13)),
            alignment: Alignment.center,
            child: Text(initial,
                style: TextStyle(fontFamily: kSerif, fontSize: 19, fontWeight: FontWeight.w600, color: palette.ember)),
          ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${trip['title']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: context.texts.titleSmall),
            const SizedBox(height: 2),
            Text('$destination · ${dateRange(trip['start_date'], trip['end_date'])}',
                maxLines: 1, overflow: TextOverflow.ellipsis, style: context.texts.bodySmall),
          ]),
        ),
        const SizedBox(width: 6),
        if (trip['is_public'] == true)
          const StatusChip('Open', tone: ChipTone.jade)
        else
          StatusChip(solo ? 'Solo' : 'Group'),
      ]),
    );
  }
}

/// Larger trip card with cover, used on Explore and matches.
class TripCard extends StatelessWidget {
  const TripCard({super.key, required this.trip, required this.onTap, this.footer});
  final Map<String, dynamic> trip;
  final VoidCallback onTap;
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    final palette = context.safar;
    final host = Map<String, dynamic>.from((trip['host'] as Map?) ?? const {});
    return SafarCard(
      onTap: onTap,
      padding: EdgeInsets.zero,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(
          height: 128,
          width: double.infinity,
          child: Stack(fit: StackFit.expand, children: [
            NetImage(
              trip['cover_url'] as String?,
              label: '${trip['destination'] ?? ''}',
              borderRadius: const BorderRadius.vertical(top: Radius.circular(21)),
            ),
            if ('${trip['cover_credit'] ?? ''}'.isNotEmpty)
              Positioned(
                right: 8,
                bottom: 8,
                child: Container(
                  constraints: const BoxConstraints(maxWidth: 220),
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                  decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.45), borderRadius: BorderRadius.circular(8)),
                  child: Text('Photo: ${trip['cover_credit']}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white, fontSize: 9.5, fontWeight: FontWeight.w500)),
                ),
              ),
            Positioned(
              left: 12,
              top: 12,
              child: Row(children: [
                if (trip['is_over']==true||trip['status']=='ended')const StatusChip('Completed',tone:ChipTone.jade) else if (trip['is_public'] == true) const StatusChip('Open trip', tone: ChipTone.jade, icon: Icons.public),
                if (trip['my_role'] == 'owner') ...[
                  const SizedBox(width: 6),
                  const StatusChip('Host', tone: ChipTone.ember, icon: Icons.star_rounded),
                ],
              ]),
            ),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Eyebrow('${trip['destination'] ?? ''}', color: palette.ember, maxLines: 1),
            const SizedBox(height: 4),
            Text('${trip['title']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: context.texts.headlineSmall),
            const SizedBox(height: 4),
            Row(children: [
              Icon(Icons.calendar_today_outlined, size: 13, color: palette.muted),
              const SizedBox(width: 5),
              Text(dateRange(trip['start_date'], trip['end_date']), style: context.texts.bodySmall),
            ]),
            const SizedBox(height: 12),
            Row(children: [
              SafarAvatar(name: '${host['name'] ?? ''}', size: 26),
              const SizedBox(width: 8),
              Expanded(
                child: Text('Hosted by ${host['name'] ?? ''}',
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: context.texts.labelMedium?.copyWith(color: palette.ink)),
              ),
              StatusChip(trip['is_over']==true||trip['status']=='ended'?'${trip['member_count']} travellers':'${trip['member_count']}/${trip['max_members']} going', icon: Icons.group_outlined),
            ]),
            if (footer != null) ...[const SizedBox(height: 12), footer!],
          ]),
        ),
      ]),
    );
  }
}
