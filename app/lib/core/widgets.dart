import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import 'api.dart';
import 'theme.dart';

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

String initials(String name) {
  final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
  if (parts.isEmpty) return '?';
  return (parts.first[0] + (parts.length > 1 ? parts.last[0] : '')).toUpperCase();
}

void toast(BuildContext context, String message, {bool error = false}) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      content: Text(message),
      behavior: SnackBarBehavior.floating,
      backgroundColor: error ? Colors.red.shade700 : SafarColors.ink,
    ));
}

// ---------------------------------------------------------------- widgets

class NetImage extends ConsumerWidget {
  const NetImage(this.path, {super.key, this.fit = BoxFit.cover, this.borderRadius});

  final String? path;
  final BoxFit fit;
  final BorderRadius? borderRadius;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final url = ref.watch(apiProvider).url(path);
    Widget child = url.isEmpty
        ? const _ImagePlaceholder()
        : CachedNetworkImage(
            imageUrl: url,
            fit: fit,
            placeholder: (_, __) => const _ImagePlaceholder(),
            errorWidget: (_, __, ___) => const _ImagePlaceholder(icon: Icons.broken_image_outlined),
          );
    if (borderRadius != null) child = ClipRRect(borderRadius: borderRadius!, child: child);
    return child;
  }
}

class _ImagePlaceholder extends StatelessWidget {
  const _ImagePlaceholder({this.icon = Icons.landscape_outlined});
  final IconData icon;

  @override
  Widget build(BuildContext context) => Container(
        color: const Color(0xFFEDE7DD),
        alignment: Alignment.center,
        child: Icon(icon, color: SafarColors.muted),
      );
}

class Avatar extends StatelessWidget {
  const Avatar(this.name, {super.key, this.radius = 18});
  final String name;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final color = SafarColors.dayColors[name.hashCode.abs() % SafarColors.dayColors.length];
    return CircleAvatar(
      radius: radius,
      backgroundColor: color.withValues(alpha: 0.15),
      child: Text(initials(name),
          style: TextStyle(color: color, fontWeight: FontWeight.w700, fontSize: radius * 0.75)),
    );
  }
}

class Pill extends StatelessWidget {
  const Pill(this.label, {super.key, this.icon, this.color = SafarColors.teal});
  final String label;
  final IconData? icon;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(color: color.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(20)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (icon != null) ...[Icon(icon, size: 14, color: color), const SizedBox(width: 4)],
          Text(label, style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.w600)),
        ]),
      );
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key, this.trailing});
  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 20, bottom: 10),
        child: Row(children: [
          Expanded(child: Text(text, style: displayFont(size: 20))),
          if (trailing != null) trailing!,
        ]),
      );
}

class EmptyState extends StatelessWidget {
  const EmptyState({super.key, required this.icon, required this.title, this.message, this.action});
  final IconData icon;
  final String title;
  final String? message;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 56, color: SafarColors.teal.withValues(alpha: 0.5)),
            const SizedBox(height: 14),
            Text(title, style: displayFont(size: 20), textAlign: TextAlign.center),
            if (message != null) ...[
              const SizedBox(height: 8),
              Text(message!, textAlign: TextAlign.center, style: const TextStyle(color: SafarColors.muted)),
            ],
            if (action != null) ...[const SizedBox(height: 18), action!],
          ]),
        ),
      );
}

class AsyncBody<T> extends StatelessWidget {
  const AsyncBody({super.key, required this.value, required this.data, this.onRetry});
  final AsyncValue<T> value;
  final Widget Function(T data) data;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) => value.when(
        data: data,
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => EmptyState(
          icon: Icons.cloud_off_outlined,
          title: 'Could not load',
          message: e.toString(),
          action: onRetry == null ? null : OutlinedButton(onPressed: onRetry, child: const Text('Try again')),
        ),
      );
}

/// Card for a trip in lists (my trips, explore, matches).
class TripCard extends StatelessWidget {
  const TripCard({super.key, required this.trip, required this.onTap, this.footer});
  final Map<String, dynamic> trip;
  final VoidCallback onTap;
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    final cover = trip['cover_url'] as String? ?? '';
    final title = trip['title'] as String? ?? '';
    final color = SafarColors.dayColors[title.hashCode.abs() % SafarColors.dayColors.length];
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(
            height: 120,
            width: double.infinity,
            child: Stack(fit: StackFit.expand, children: [
              if (cover.isNotEmpty)
                NetImage(cover)
              else
                Container(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [color, color.withValues(alpha: 0.55)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                  ),
                  child: Align(
                    alignment: Alignment.bottomRight,
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Icon(Icons.travel_explore, size: 48, color: Colors.white.withValues(alpha: 0.5)),
                    ),
                  ),
                ),
              Positioned(
                left: 12,
                top: 12,
                child: Row(children: [
                  if (trip['is_public'] == true) const _Badge('Open trip', Icons.public),
                  if (trip['my_role'] == 'owner') const _Badge('Host', Icons.star_rounded),
                ]),
              ),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: displayFont(size: 18), maxLines: 1, overflow: TextOverflow.ellipsis),
              const SizedBox(height: 4),
              Row(children: [
                const Icon(Icons.place_outlined, size: 15, color: SafarColors.muted),
                const SizedBox(width: 3),
                Flexible(
                  child: Text('${trip['destination']}', overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: SafarColors.muted)),
                ),
                const SizedBox(width: 10),
                const Icon(Icons.calendar_today_outlined, size: 13, color: SafarColors.muted),
                const SizedBox(width: 4),
                Text(dateRange(trip['start_date'], trip['end_date']),
                    style: const TextStyle(color: SafarColors.muted, fontSize: 13)),
              ]),
              const SizedBox(height: 10),
              Row(children: [
                Avatar('${trip['host']?['name'] ?? ''}', radius: 12),
                const SizedBox(width: 6),
                Expanded(
                  child: Text('${trip['host']?['name'] ?? ''}',
                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500)),
                ),
                Pill('${trip['member_count']}/${trip['max_members']} going', icon: Icons.group_outlined),
              ]),
              if (footer != null) ...[const SizedBox(height: 10), footer!],
            ]),
          ),
        ]),
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge(this.label, this.icon);
  final String label;
  final IconData icon;

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(right: 6),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.45), borderRadius: BorderRadius.circular(20)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 13, color: Colors.white),
          const SizedBox(width: 4),
          Text(label, style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600)),
        ]),
      );
}
