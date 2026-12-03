import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/models/trip.dart';
import '../../core/providers.dart';
import '../../core/theme/safar_theme.dart';
import '../../core/utils/format.dart';
import '../../core/widgets/safar_widgets.dart';
import '../auth/auth_controller.dart';

class DashboardScreen extends ConsumerWidget {
  const DashboardScreen({super.key});

  String _greeting() {
    final hour = DateTime.now().hour;
    if (hour < 12) return 'Good morning';
    if (hour < 18) return 'Good afternoon';
    return 'Good evening';
  }

  String _firstName(String fullName) {
    final trimmed = fullName.trim();
    if (trimmed.isEmpty) return 'traveller';
    return trimmed.split(RegExp(r'\s+')).first;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.safar;
    final auth = ref.watch(authControllerProvider);
    final trips = ref.watch(tripsProvider);
    final me = ref.watch(meProvider);
    final unread = ref.watch(notificationsProvider).valueOrNull?.unread ?? 0;
    final name =
        auth.user?.displayName ?? me.valueOrNull?.user.displayName ?? 'traveller';

    Future<void> refresh() async {
      ref.invalidate(tripsProvider);
      ref.invalidate(meProvider);
      ref.invalidate(notificationsProvider);
      try {
        await ref.read(tripsProvider.future);
      } on Object {
        // Error state rendered cleanly by AsyncView.
      }
    }

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          onRefresh: refresh,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(18, 10, 18, 28),
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'SAFAR',
                          style: TextStyle(
                            fontFamily: 'SafarSerif',
                            fontSize: 18,
                            letterSpacing: 3,
                            fontWeight: FontWeight.w700,
                            color: palette.ink,
                          ),
                        ),
                        const SizedBox(height: 1),
                        Text(
                          '${_greeting()}, ${_firstName(name)}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: context.texts.bodySmall?.copyWith(
                            color: palette.muted,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Container(
                        decoration: BoxDecoration(
                          color: palette.surface,
                          shape: BoxShape.circle,
                          border: Border.all(color: palette.line, width: 0.85),
                        ),
                        child: IconButton(
                          tooltip: 'Notifications',
                          onPressed: () => context.push('/notifications'),
                          icon: const Icon(
                            Icons.notifications_none_rounded,
                            size: 21,
                          ),
                        ),
                      ),
                      if (unread > 0)
                        Positioned(
                          right: 4,
                          top: 4,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 5,
                              vertical: 1.5,
                            ),
                            decoration: BoxDecoration(
                              color: palette.ember,
                              borderRadius: BorderRadius.circular(99),
                            ),
                            child: Text(
                              unread > 9 ? '9+' : '$unread',
                              style: TextStyle(
                                fontSize: 9,
                                fontWeight: FontWeight.w700,
                                color: palette.surface,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(width: 4),
                  Semantics(
                    button: true,
                    label: 'Your profile',
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => context.go('/profile'),
                      child: SizedBox(
                        width: 48,
                        height: 48,
                        child: Center(
                          child: SafarAvatar(
                            name: name,
                            size: 38,
                            imageUrl: auth.user?.avatarUrl,
                            highlight: true,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              AsyncView(
                value: trips,
                onRetry: () => ref.invalidate(tripsProvider),
                skeleton: const SkeletonList(count: 2),
                builder: (items) {
                  if (items.isEmpty) {
                    return _EmptyDashboard(
                      onCreate: () => context.push('/trips/new'),
                      onDiscover: () => context.go('/discover'),
                    );
                  }
                  final ordered = [...items]
                    ..sort((a, b) => a.startDate.compareTo(b.startDate));
                  final hero = ordered.firstWhere(
                    (trip) =>
                        (DateTime.tryParse(trip.endDate)?.isAfter(
                              DateTime.now().subtract(const Duration(days: 1)),
                            ) ??
                            true),
                    orElse: () => ordered.first,
                  );
                  final others =
                      ordered.where((trip) => trip.id != hero.id).toList();
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _TripHero(trip: hero),
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          Expanded(
                            child: _QuickPill(
                              icon: Icons.add_location_alt_outlined,
                              label: 'Plan a Trip',
                              caption: 'Group or Solo',
                              accent: palette.ember,
                              tint: palette.emberSoft,
                              onTap: () => context.push('/trips/new'),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: _QuickPill(
                              icon: Icons.explore_outlined,
                              label: 'Explore Places',
                              caption: 'Curated ideas',
                              accent: palette.jade,
                              tint: palette.jadeSoft,
                              onTap: () => context.go('/discover'),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: _QuickPill(
                              icon: Icons.auto_awesome_outlined,
                              label: 'Ask Assistant',
                              caption: 'Travel AI',
                              accent: palette.ink,
                              tint: palette.raised,
                              onTap: () => context.go('/assistant'),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 22),
                      if (others.isNotEmpty) ...[
                        SectionHeader(
                          title: 'Other journeys',
                          action: 'All (${ordered.length})',
                          onAction: () => context.go('/trips'),
                        ),
                        for (final trip in others)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: _TripRow(trip: trip),
                          ),
                      ] else ...[
                        SafarActionTile(
                          icon: Icons.luggage_outlined,
                          label: 'All trips (${ordered.length})',
                          caption: 'Manage group & solo journeys or start another',
                          onTap: () => context.go('/trips'),
                        ),
                      ],
                    ],
                  );
                },
              ),
              if (me.valueOrNull != null) ...[
                const SizedBox(height: 16),
                _TravelStyleCard(scores: me.valueOrNull!.dna.scores),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _QuickPill extends StatelessWidget {
  const _QuickPill({
    required this.icon,
    required this.label,
    required this.caption,
    required this.accent,
    required this.tint,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final String caption;
  final Color accent;
  final Color tint;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.safar;
    return SafarCard(
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
      radius: 18,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: tint,
              borderRadius: BorderRadius.circular(11),
            ),
            child: Icon(icon, size: 18, color: accent),
          ),
          const SizedBox(height: 10),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: context.texts.titleSmall?.copyWith(fontSize: 13),
          ),
          const SizedBox(height: 2),
          Text(
            caption,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: context.texts.labelSmall?.copyWith(
              color: palette.muted,
              fontWeight: FontWeight.w500,
              fontSize: 10.5,
            ),
          ),
        ],
      ),
    );
  }
}

class _TripHero extends StatelessWidget {
  const _TripHero({required this.trip});

  final Trip trip;

  @override
  Widget build(BuildContext context) {
    final palette = context.safar;
    final next = trip.nextAction;
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(26),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            palette.surface,
            palette.emberSoft.withValues(alpha: 0.65),
          ],
        ),
        border: Border.all(color: palette.line, width: 0.9),
        boxShadow: [
          BoxShadow(
            color: palette.shadow.withValues(alpha: 0.08),
            blurRadius: 24,
            offset: const Offset(0, 12),
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Eyebrow(
                    trip.destinationName.toUpperCase(),
                    color: palette.ember,
                    maxLines: 1,
                  ),
                ),
                if (trip.isSolo) ...[
                  const StatusChip('Solo', tone: ChipTone.neutral),
                  const SizedBox(width: 6),
                ],
                StatusChip(
                  trip.status,
                  tone: trip.status == 'confirmed'
                      ? ChipTone.jade
                      : ChipTone.ember,
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(trip.name, style: context.texts.headlineLarge),
            const SizedBox(height: 6),
            Wrap(
              spacing: 10,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.calendar_today_outlined,
                      size: 13,
                      color: palette.muted,
                    ),
                    const SizedBox(width: 5),
                    Text(
                      '${trip.dateRangeLabel} · ${trip.dayCount}d',
                      style: context.texts.bodySmall,
                    ),
                  ],
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      trip.isSolo
                          ? Icons.person_outline
                          : Icons.group_outlined,
                      size: 14,
                      color: palette.muted,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      trip.isSolo
                          ? 'Solo journey'
                          : '${trip.memberCount} travellers',
                      style: context.texts.bodySmall,
                    ),
                  ],
                ),
              ],
            ),
            if (next != null) ...[
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 13,
                  vertical: 11,
                ),
                decoration: BoxDecoration(
                  color: palette.surface.withValues(alpha: 0.9),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: palette.line, width: 0.8),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 28,
                      height: 28,
                      decoration: BoxDecoration(
                        color: palette.emberSoft,
                        borderRadius: BorderRadius.circular(9),
                      ),
                      child: Icon(
                        Icons.north_east_rounded,
                        size: 16,
                        color: palette.ember,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            next.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: context.texts.titleSmall,
                          ),
                          Text(
                            next.reason,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: context.texts.bodySmall,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: () => context.push('/trips/${trip.id}'),
                    icon: const Icon(Icons.arrow_forward_rounded, size: 17),
                    label: const Text('Open workspace'),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filledTonal(
                  tooltip: 'Timeline',
                  onPressed: () =>
                      context.push('/trips/${trip.id}/itinerary'),
                  icon: const Icon(Icons.calendar_month_outlined, size: 19),
                ),
                const SizedBox(width: 6),
                IconButton.filledTonal(
                  tooltip: 'Group Decisions',
                  onPressed: () =>
                      context.push('/trips/${trip.id}/proposals'),
                  icon: const Icon(Icons.how_to_vote_outlined, size: 19),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _TripRow extends StatelessWidget {
  const _TripRow({required this.trip});

  final Trip trip;

  @override
  Widget build(BuildContext context) {
    final palette = context.safar;
    final initial = trip.destinationName.isEmpty
        ? 'S'
        : trip.destinationName.substring(0, 1).toUpperCase();
    return SafarCard(
      onTap: () => context.push('/trips/${trip.id}'),
      padding: const EdgeInsets.all(14),
      radius: 18,
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: palette.emberSoft,
              borderRadius: BorderRadius.circular(13),
            ),
            alignment: Alignment.center,
            child: Text(
              initial,
              style: TextStyle(
                fontFamily: 'SafarSerif',
                fontSize: 19,
                fontWeight: FontWeight.w600,
                color: palette.ember,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  trip.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.texts.titleSmall,
                ),
                const SizedBox(height: 2),
                Text(
                  '${trip.destinationName} · ${trip.dateRangeLabel}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.texts.bodySmall,
                ),
              ],
            ),
          ),
          if (trip.isSolo) ...[
            const StatusChip('Solo', tone: ChipTone.neutral),
            const SizedBox(width: 6),
          ],
          StatusChip(
            trip.status,
            tone: trip.status == 'confirmed' ? ChipTone.jade : ChipTone.ember,
          ),
        ],
      ),
    );
  }
}

class _TravelStyleCard extends StatelessWidget {
  const _TravelStyleCard({required this.scores});

  final Map<String, double> scores;

  @override
  Widget build(BuildContext context) {
    final palette = context.safar;
    final entries = scores.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final top = entries.take(3).toList();
    if (top.isEmpty) return const SizedBox.shrink();
    return SafarCard(
      onTap: () => context.push('/journey-dna'),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: palette.jadeSoft,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(Icons.fingerprint, size: 17, color: palette.jade),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Travel Preferences', style: context.texts.titleSmall),
                    Text(
                      'Journey DNA style',
                      style: context.texts.labelSmall
                          ?.copyWith(color: palette.muted),
                    ),
                  ],
                ),
              ),
              Icon(Icons.tune_rounded, size: 18, color: palette.faint),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            'Your style leans towards ${top.map((e) => e.key).join(', ')}.',
            style: context.texts.bodySmall?.copyWith(color: palette.ink),
          ),
          const SizedBox(height: 12),
          for (final entry in top) ...[
            Row(
              children: [
                SizedBox(
                  width: 92,
                  child: Text(
                    titleCase(entry.key),
                    style: context.texts.bodySmall?.copyWith(
                      color: palette.muted,
                    ),
                  ),
                ),
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(99),
                    child: LinearProgressIndicator(
                      value: (entry.value / 10).clamp(0, 1),
                      minHeight: 6,
                      backgroundColor: palette.raised,
                      color: palette.jade,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Text(
                  entry.value.toStringAsFixed(1),
                  style: context.texts.labelSmall,
                ),
              ],
            ),
            const SizedBox(height: 8),
          ],
        ],
      ),
    );
  }
}

class _EmptyDashboard extends StatelessWidget {
  const _EmptyDashboard({required this.onCreate, required this.onDiscover});

  final VoidCallback onCreate;
  final VoidCallback onDiscover;

  @override
  Widget build(BuildContext context) {
    final palette = context.safar;
    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(26),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [palette.emberSoft, palette.surface],
        ),
        border: Border.all(color: palette.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Eyebrow('First journey'),
          const SizedBox(height: 8),
          Text(
            'Plan together or solo, without the noise.',
            style: context.texts.headlineLarge,
          ),
          const SizedBox(height: 8),
          Text(
            'Pick a destination and dates. SAFAR keeps private budgets safe and '
            'explains every recommendation.',
            style: context.texts.bodySmall?.copyWith(height: 1.5),
          ),
          const SizedBox(height: 18),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              FilledButton(
                onPressed: onCreate,
                child: const Text('Create a trip'),
              ),
              OutlinedButton(
                onPressed: onDiscover,
                child: const Text('Explore'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
