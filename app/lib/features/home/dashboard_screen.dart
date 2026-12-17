import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/data.dart';
import '../../core/session.dart';
import '../../core/theme_studio.dart';
import '../../core/widgets.dart';
import '../notifications/notifications_screen.dart';
import '../trip/travel_screen.dart';
import 'my_trips_screen.dart' show joinWithCode, splitTrips, tripIsOver;

class DashboardScreen extends ConsumerWidget {
  const DashboardScreen({super.key});

  String _greeting() {
    final hour = DateTime.now().hour;
    if (hour < 12) return 'Good morning';
    if (hour < 18) return 'Good afternoon';
    return 'Good evening';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.safar;
    final name = ref.watch(sessionProvider).userName;
    final first = name.trim().isEmpty ? 'traveller' : name.trim().split(RegExp(r'\s+')).first;
    final trips = ref.watch(myTripsProvider);
    final requests = ref.watch(myRequestsProvider).valueOrNull;
    final incoming = ((requests?['incoming'] as List?) ?? const []).map((e) => Json.from(e as Map)).toList();

    Future<void> refresh() async {
      ref.invalidate(myTripsProvider);
      ref.invalidate(myRequestsProvider);
      try {
        await ref.read(myTripsProvider.future);
      } catch (_) {/* shown by AsyncView */}
    }

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          onRefresh: refresh,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(18, 10, 18, 108),
            children: [
              Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const SafarWordmark(),
                    const SizedBox(height: 4),
                    Text('${_greeting()}, $first',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.texts.bodySmall?.copyWith(color: palette.muted, fontWeight: FontWeight.w500)),
                  ]),
                ),
                Container(
                  decoration: BoxDecoration(
                    color: palette.glass,
                    shape: BoxShape.circle,
                    border: Border.all(color: palette.line, width: 0.85),
                  ),
                  child: IconButton(
                    tooltip: 'Theme Studio',
                    onPressed: () => showSafarThemeStudio(context),
                    icon: Icon(Icons.palette_outlined, size: 20, color: palette.ember),
                  ),
                ),
                const SizedBox(width: 6),
                Container(
                  decoration: BoxDecoration(
                    color: palette.glass,
                    shape: BoxShape.circle,
                    border: Border.all(color: palette.line, width: 0.85),
                  ),
                  child: const NotificationBell(),
                ),
                const SizedBox(width: 6),
                Container(
                  decoration: BoxDecoration(
                    color: palette.glass,
                    shape: BoxShape.circle,
                    border: Border.all(color: palette.line, width: 0.85),
                  ),
                  child: IconButton(
                    tooltip: 'Join with invite code',
                    onPressed: () => joinWithCode(context, ref),
                    icon: const Icon(Icons.vpn_key_outlined, size: 20),
                  ),
                ),
                const SizedBox(width: 4),
                GestureDetector(
                  onTap: () => context.go('/profile'),
                  child: SizedBox(
                    width: 48,
                    height: 48,
                    child: Center(child: SafarAvatar(name: name, size: 38, highlight: true)),
                  ),
                ),
              ]),
              const SizedBox(height: 18),
              Align(alignment: Alignment.centerRight, child: TextButton.icon(
                onPressed: () => context.push('/offline'), icon: const Icon(Icons.offline_pin_outlined),
                label: const Text('Offline trips'))),
              if (incoming.isNotEmpty) ...[
                SafarCard(
                  onTap: () => context.push('/trip/${incoming.first['trip_id']}/people'),
                  padding: const EdgeInsets.all(14),
                  radius: 18,
                  color: palette.jadeSoft,
                  borderColor: palette.jade.withValues(alpha: 0.3),
                  child: Row(children: [
                    IconBox(Icons.waving_hand_outlined, color: palette.jade, background: palette.surface),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(
                          incoming.length == 1
                              ? '${incoming.first['user']['name']} wants to join'
                              : '${incoming.length} travellers want to join',
                          style: context.texts.titleSmall,
                        ),
                        Text('${incoming.first['trip_title']} · tap to review',
                            maxLines: 1, overflow: TextOverflow.ellipsis, style: context.texts.bodySmall),
                      ]),
                    ),
                    Icon(Icons.chevron_right, size: 18, color: palette.jade),
                  ]),
                ),
                const SizedBox(height: 14),
              ],
              AsyncView(
                value: trips,
                onRetry: () => ref.invalidate(myTripsProvider),
                skeleton: const SkeletonList(count: 2),
                builder: (list) {
                  if (list.isEmpty) return const _EmptyDashboard();
                  final (upcoming, past) = splitTrips(list);
                  // Live trip first, then the next one; with nothing ahead, the latest memory.
                  final hero = upcoming.isNotEmpty ? upcoming.first : (past.isNotEmpty ? past.first : list.first);
                  final others = list.where((t) => t['id'] != hero['id']).take(4).toList();
                  return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    _TripHero(trip: hero),
                    TodayCard(id: hero['id'], compact: true),
                    const SizedBox(height: 16),
                    const _QuickActions(),
                    const SizedBox(height: 22),
                    if (others.isNotEmpty) ...[
                      SectionHeader(
                        title: 'Other journeys',
                        action: 'All (${list.length})',
                        onAction: () => context.go('/trips'),
                      ),
                      for (final t in others)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: TripRow(trip: t, onTap: () => context.push('/trip/${t['id']}')),
                        ),
                    ] else
                      SafarActionTile(
                        icon: Icons.luggage_outlined,
                        label: 'All trips (${list.length})',
                        caption: 'Manage group & solo journeys or start another',
                        onTap: () => context.go('/trips'),
                      ),
                  ]);
                },
              ),
              const SizedBox(height: 16),
              SafarActionTile(
                icon: Icons.travel_explore,
                label: 'Find travel buddies',
                caption: 'Open trips by travellers looking for company',
                onTap: () => context.go('/explore'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _QuickActions extends StatelessWidget {
  const _QuickActions();

  @override
  Widget build(BuildContext context) {
    final palette = context.safar;
    return Row(children: [
      Expanded(
        child: _QuickPill(
          icon: Icons.auto_awesome_outlined,
          label: 'Plan with AI',
          caption: 'Whole trip',
          accent: palette.ember,
          tint: palette.emberSoft,
          onTap: () => context.go('/plan'),
        ),
      ),
      const SizedBox(width: 10),
      Expanded(
        child: _QuickPill(
          icon: Icons.groups_2_outlined,
          label: 'Join a trip',
          caption: 'Open trips',
          accent: palette.jade,
          tint: palette.jadeSoft,
          onTap: () => context.go('/explore'),
        ),
      ),
      const SizedBox(width: 10),
      Expanded(
        child: _QuickPill(
          icon: Icons.auto_stories_outlined,
          label: 'Albums',
          caption: 'From photos',
          accent: palette.ink,
          tint: palette.raised,
          onTap: () => context.go('/trips'),
        ),
      ),
    ]);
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
  Widget build(BuildContext context) => SafarCard(
        onTap: onTap,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
        radius: 18,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          IconBox(icon, size: 34, color: accent, background: tint),
          const SizedBox(height: 10),
          Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.texts.titleSmall?.copyWith(fontSize: 13)),
          const SizedBox(height: 2),
          Text(caption,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: context.texts.labelSmall?.copyWith(color: context.safar.muted, fontWeight: FontWeight.w500, fontSize: 10.5)),
        ]),
      );
}

class _TripHero extends StatelessWidget {
  const _TripHero({required this.trip});
  final Json trip;

  @override
  Widget build(BuildContext context) {
    final palette = context.safar;
    final members = trip['member_count'] as int? ?? 1;
    final days = dayCount(trip['start_date'], trip['end_date']);
    final start = parseDate(trip['start_date']);
    final daysAway = start?.difference(DateTime.now()).inDays;
    final hasPlan = trip['has_plan'] == true;
    final liveNow = trip['status'] == 'live';
    final over = tripIsOver(trip);
    final today = DateUtils.dateOnly(DateTime.now());
    final startable = hasPlan && !over &&
        (trip['status'] ?? 'planned') == 'planned' &&
        trip['my_role'] == 'owner' &&
        (start == null || !today.isBefore(DateUtils.dateOnly(start).subtract(const Duration(days: 1))));
    final (nextTitle, nextReason, nextIcon) = over
        ? ('Relive it ✨', 'Make the AI album, settle up and look back at your journey', Icons.auto_stories_outlined)
        : liveNow
        ? ("You're on the trip! 🧭", "Follow today's places, add photos, get the next route", Icons.explore_outlined)
        : startable
            ? ('Trip time! 🚀', 'Start the trip and follow the plan place by place', Icons.rocket_launch_outlined)
            : !hasPlan
        ? ('Generate the plan', 'Let AI build stays, places and food for each day', Icons.auto_awesome_outlined)
        : daysAway != null && daysAway >= 0
            ? (
                '$daysAway days to go',
                switch (trip['trip_type']) {
                  'solo' => 'Add an emergency contact and tick off your checklist',
                  'open' => 'Listed on Explore, travellers can ask to join',
                  _ => 'Share the invite code with your friends',
                },
                Icons.north_east_rounded,
              )
            : ('Turn photos into an album', 'Upload photos and let AI write the story', Icons.auto_stories_outlined);
    return HeroPanel(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if ('${trip['cover_url'] ?? ''}'.isNotEmpty) ...[
          GestureDetector(onTap: () => context.push('/trip/${trip['id']}'), child: TripCover(trip: trip, height: 160)),
          const SizedBox(height: 14),
        ],
        Row(children: [
          Expanded(child: Eyebrow('${trip['destination']}', color: palette.ember, maxLines: 1)),
          if (liveNow) ...[
            const StatusChip('LIVE', tone: ChipTone.rose, icon: Icons.circle),
            const SizedBox(width: 6),
          ] else if (over) ...[
            const StatusChip('Memory', icon: Icons.auto_stories_outlined),
            const SizedBox(width: 6),
          ],
          if (trip['is_public'] == true) ...[
            const StatusChip('Open', tone: ChipTone.jade),
            const SizedBox(width: 6),
          ] else if (trip['trip_type'] == 'solo') ...[
            const StatusChip('Solo', icon: Icons.person_outline),
            const SizedBox(width: 6),
          ],
          StatusChip(trip['my_role'] == 'owner' ? 'Host' : 'Member', tone: ChipTone.ember),
        ]),
        const SizedBox(height: 10),
        Text('${trip['title']}', style: context.texts.headlineLarge),
        const SizedBox(height: 6),
        Wrap(spacing: 10, runSpacing: 4, children: [
          Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.calendar_today_outlined, size: 13, color: palette.muted),
            const SizedBox(width: 5),
            Text('${dateRange(trip['start_date'], trip['end_date'])}${days > 0 ? ' · ${days}d' : ''}',
                style: context.texts.bodySmall),
          ]),
          Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(members <= 1 ? Icons.person_outline : Icons.group_outlined, size: 14, color: palette.muted),
            const SizedBox(width: 4),
            Text(members <= 1 ? 'Solo journey' : '$members travellers', style: context.texts.bodySmall),
          ]),
        ]),
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
          decoration: BoxDecoration(
            color: palette.surface.withValues(alpha: 0.9),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: palette.line, width: 0.8),
          ),
          child: Row(children: [
            IconBox(nextIcon, size: 28),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(nextTitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.texts.titleSmall),
                Text(nextReason, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.texts.bodySmall),
              ]),
            ),
          ]),
        ),
        const SizedBox(height: 16),
        Row(children: [
          Expanded(
            child: (liveNow || startable)
                ? ThreeIgnitionButton(
                    expand: true,
                    height: 52,
                    onPressed: () => context.push('/trip/${trip['id']}/live'),
                    icon: liveNow ? Icons.explore_outlined : Icons.rocket_launch_outlined,
                    label: liveNow ? 'Continue journey' : 'Start trip',
                  )
                : ThreeLiquidMetalButton(
                    height: 50,
                    onPressed: () => context.push('/trip/${trip['id']}'),
                    icon: over ? Icons.auto_stories_outlined : Icons.arrow_forward_rounded,
                    trailingIcon: null,
                    label: over ? 'Open memories' : 'Open trip',
                  ),
          ),
          const SizedBox(width: 8),
          IconButton.filledTonal(
            tooltip: 'Plan',
            onPressed: () => context.push('/trip/${trip['id']}/plan'),
            icon: const Icon(Icons.calendar_month_outlined, size: 19),
          ),
          const SizedBox(width: 6),
          IconButton.filledTonal(
            tooltip: 'Photos',
            onPressed: () => context.push('/trip/${trip['id']}/photos'),
            icon: const Icon(Icons.photo_library_outlined, size: 19),
          ),
        ]),
      ]),
    );
  }
}

class _EmptyDashboard extends StatelessWidget {
  const _EmptyDashboard();

  @override
  Widget build(BuildContext context) {
    return ThreeGlassCard(
      padding: const EdgeInsets.all(22),
      radius: 26,
      enableBlur: true,
      glowBorder: true,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Eyebrow('First journey'),
        const SizedBox(height: 8),
        Text('Where do you want to go?', style: context.texts.headlineLarge),
        const SizedBox(height: 8),
        Text(
          'Type something like "4 days in Kerala, ₹30k, love nature and food" and SAFAR plans '
          'stays, places, food and costs for every day.',
          style: context.texts.bodySmall?.copyWith(height: 1.5),
        ),
        const SizedBox(height: 18),
        Wrap(spacing: 10, runSpacing: 10, children: [
          ThreeIgnitionButton(
            expand: false,
            height: 52,
            onPressed: () => context.go('/plan'),
            icon: Icons.auto_awesome,
            label: 'Plan with AI',
          ),
          ThreeGlassButton(
            onPressed: () => context.go('/explore'),
            icon: Icons.explore_outlined,
            spinningBorder: true,
            label: 'Join an open trip',
          ),
        ]),
      ]),
    );
  }
}
