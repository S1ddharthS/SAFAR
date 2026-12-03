import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/models/itinerary.dart';
import '../../core/providers.dart';
import '../../core/realtime/live_status_chip.dart';
import '../../core/theme/safar_theme.dart';
import '../../core/utils/format.dart';
import '../../core/widgets/safar_widgets.dart';

enum _TripTab { overview, plan, spend, memories }

class TripOverviewScreen extends ConsumerStatefulWidget {
  const TripOverviewScreen({super.key, required this.tripId});

  final String tripId;

  @override
  ConsumerState<TripOverviewScreen> createState() => _TripOverviewScreenState();
}

class _TripOverviewScreenState extends ConsumerState<TripOverviewScreen> {
  _TripTab _tab = _TripTab.overview;

  String get tripId => widget.tripId;

  Future<void> _refresh() async {
    ref.invalidate(tripProvider(tripId));
    ref.invalidate(membersProvider(tripId));
    ref.invalidate(itineraryProvider(tripId));
    ref.invalidate(engineProvider(tripId));
    ref.invalidate(expensesProvider(tripId));
    ref.invalidate(pulseProvider(tripId));
    try {
      await ref.read(tripProvider(tripId).future);
    } on Object {
      // AsyncView renders failures.
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.safar;
    final trip = ref.watch(tripProvider(tripId));
    final members = ref.watch(membersProvider(tripId));
    final itinerary = ref.watch(itineraryProvider(tripId));
    final engine = ref.watch(engineProvider(tripId));
    final expenses = ref.watch(expensesProvider(tripId));

    return Scaffold(
      body: AsyncView(
        value: trip,
        onRetry: () => ref.invalidate(tripProvider(tripId)),
        skeleton: const SkeletonList(count: 2),
        builder: (data) {
          final next = data.nextAction;
          return RefreshIndicator(
            onRefresh: _refresh,
            child: CustomScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                SliverAppBar(
                  pinned: true,
                  leading: IconButton(
                    tooltip: 'Back',
                    onPressed: () => context.canPop()
                        ? context.pop()
                        : context.go('/dashboard'),
                    icon: const Icon(Icons.arrow_back),
                  ),
                  actions: [
                    Padding(
                      padding: const EdgeInsets.only(right: 4),
                      child: Center(
                        child: TripLiveChip(tripId: tripId, compact: true),
                      ),
                    ),
                    IconButton(
                      tooltip: 'All tools',
                      onPressed: () => context.push('/trips/$tripId/more'),
                      icon: const Icon(Icons.widgets_outlined),
                    ),
                    IconButton(
                      tooltip: 'Assistant',
                      onPressed: () =>
                          context.push('/trips/$tripId/assistant'),
                      icon: const Icon(Icons.auto_awesome_outlined),
                    ),
                    const SizedBox(width: 4),
                  ],
                  title: Text(
                    data.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(18, 4, 18, 36),
                  sliver: SliverList(
                    delegate: SliverChildListDelegate([
                      _HeaderBanner(
                        tripId: tripId,
                        destinationName: data.destinationName,
                        name: data.name,
                        isSolo: data.isSolo,
                        status: data.status,
                        dateRangeLabel: data.dateRangeLabel,
                        dayCount: data.dayCount,
                        memberCount: data.memberCount,
                        description: data.description,
                        members: members,
                      ),
                      const SizedBox(height: 14),
                      SafarSegmentedBar<_TripTab>(
                        selected: _tab,
                        onSelected: (value) => setState(() => _tab = value),
                        items: const [
                          SafarTabItem(
                            value: _TripTab.overview,
                            label: 'Overview',
                            icon: Icons.dashboard_outlined,
                          ),
                          SafarTabItem(
                            value: _TripTab.plan,
                            label: 'Plan',
                            icon: Icons.calendar_month_outlined,
                          ),
                          SafarTabItem(
                            value: _TripTab.spend,
                            label: 'Spend',
                            icon: Icons.account_balance_wallet_outlined,
                          ),
                          SafarTabItem(
                            value: _TripTab.memories,
                            label: 'Memories',
                            icon: Icons.auto_stories_outlined,
                          ),
                        ],
                      ),
                      const SizedBox(height: 18),
                      if (_tab == _TripTab.overview) ...[
                        if (data.isSolo) ...[
                          _SafetyHighlightCard(
                            onTap: () =>
                                context.push('/trips/$tripId/safety'),
                          ),
                          const SizedBox(height: 12),
                        ],
                        if (next != null) ...[
                          SafarCard(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 12,
                            ),
                            color: palette.surface,
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Container(
                                  width: 34,
                                  height: 34,
                                  decoration: BoxDecoration(
                                    color: palette.emberSoft,
                                    borderRadius: BorderRadius.circular(11),
                                  ),
                                  child: Icon(
                                    Icons.north_east_rounded,
                                    size: 18,
                                    color: palette.ember,
                                  ),
                                ),
                                const SizedBox(width: 11),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      const Eyebrow('Next move'),
                                      const SizedBox(height: 2),
                                      Text(
                                        next.title,
                                        style: context.texts.titleSmall,
                                      ),
                                      Text(
                                        next.reason,
                                        style: context.texts.bodySmall,
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 14),
                        ],
                        const SectionHeader(
                          eyebrow: 'The plan',
                          title: 'Itinerary',
                        ),
                        itinerary.when(
                          loading: () =>
                              const SkeletonBox(height: 148, radius: 24),
                          error: (error, stack) => SafarActionTile(
                            icon: Icons.error_outline,
                            label: 'Itinerary could not be loaded',
                            caption: 'Tap to retry',
                            onTap: () =>
                                ref.invalidate(itineraryProvider(tripId)),
                          ),
                          data: (plan) {
                            final progress = _planProgress(plan);
                            return SafarCard(
                              onTap: () =>
                                  context.push('/trips/$tripId/itinerary'),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          progress.items == 0
                                              ? 'Nothing confirmed yet'
                                              : '${progress.items} items across ${progress.days} days',
                                          style: context.texts.titleSmall,
                                        ),
                                      ),
                                      StatusChip('v${progress.version}'),
                                    ],
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    progress.items == 0
                                        ? 'Open Timeline or Group Decisions to build your schedule.'
                                        : '${formatMoney(progress.cost, progress.currency)} planned · ${formatMoney(progress.perPerson, progress.currency)} per person',
                                    style: context.texts.bodySmall,
                                  ),
                                  if (progress.items > 0) ...[
                                    const SizedBox(height: 12),
                                    ClipRRect(
                                      borderRadius: BorderRadius.circular(99),
                                      child: LinearProgressIndicator(
                                        value: (progress.items /
                                                (progress.days * 4))
                                            .clamp(0.05, 1),
                                        minHeight: 6,
                                        backgroundColor: palette.raised,
                                        color: palette.jade,
                                      ),
                                    ),
                                  ],
                                  const SizedBox(height: 12),
                                  Row(
                                    children: [
                                      Text(
                                        'Open timeline',
                                        style: context.texts.labelMedium
                                            ?.copyWith(color: palette.ember),
                                      ),
                                      const SizedBox(width: 4),
                                      Icon(
                                        Icons.arrow_forward,
                                        size: 15,
                                        color: palette.ember,
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                        const SizedBox(height: 14),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: expenses.when(
                                data: (exp) {
                                  final currency = exp.totals.keys.isEmpty
                                      ? data.currency
                                      : exp.totals.keys.first;
                                  final total = exp.totals[currency] ?? 0;
                                  return StatTile(
                                    label: 'Budget',
                                    value: exp.items.isEmpty
                                        ? 'No spend'
                                        : formatMoney(total, currency),
                                    hint: exp.items.isEmpty
                                        ? 'Tap Spend tab'
                                        : '${exp.items.length} entries',
                                    icon: Icons.account_balance_wallet_outlined,
                                  );
                                },
                                loading: () => const SkeletonBox(
                                  height: 96,
                                  radius: 18,
                                ),
                                error: (_, _) => const StatTile(
                                  label: 'Budget',
                                  value: 'Expenses',
                                  hint: 'Tap Spend tab',
                                  icon: Icons.account_balance_wallet_outlined,
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: engine.when(
                                data: (batch) {
                                  final count = batch?.items.length ?? 0;
                                  final top = count > 0
                                      ? batch!.items.first
                                      : null;
                                  return StatTile(
                                    label: 'Group Fit',
                                    value: top == null
                                        ? 'Ready'
                                        : '${top.averageFit.round()}% fit',
                                    hint: top == null
                                        ? 'Find options'
                                        : '$count ranked ideas',
                                    icon: Icons.auto_awesome_outlined,
                                  );
                                },
                                loading: () => const SkeletonBox(
                                  height: 96,
                                  radius: 18,
                                ),
                                error: (_, _) => const StatTile(
                                  label: 'Group Fit',
                                  value: 'Options',
                                  hint: 'Group Decisions',
                                  icon: Icons.auto_awesome_outlined,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        SafarActionTile(
                          icon: Icons.auto_stories_outlined,
                          label: 'Travel Book PDF & Memories',
                          caption:
                              'Relive your story, export printable PDF, scan notes',
                          onTap: () =>
                              setState(() => _tab = _TripTab.memories),
                        ),
                        const SizedBox(height: 10),
                        SafarActionTile(
                          icon: Icons.widgets_outlined,
                          label: 'All trip tools & settings',
                          caption:
                              'Tasks, fact alerts, ground questions, offline sync',
                          onTap: () => context.push('/trips/$tripId/more'),
                        ),
                        const SizedBox(height: 16),
                        const InfoBanner(
                          text:
                              'Confirmed itineraries only change through a group proposal. '
                              'Member preferences and budgets stay private.',
                          icon: Icons.lock_outline,
                        ),
                      ] else if (_tab == _TripTab.plan) ...[
                        const SectionHeader(
                          eyebrow: 'Schedule & fairness',
                          title: 'Plan & Group Decisions',
                        ),
                        SafarActionTile(
                          icon: Icons.calendar_month_outlined,
                          label: 'Itinerary Timeline',
                          caption: 'Day-by-day schedule, times & protected plans',
                          onTap: () =>
                              context.push('/trips/$tripId/itinerary'),
                        ),
                        const SizedBox(height: 10),
                        engine.when(
                          data: (batch) {
                            final top = batch?.items.isNotEmpty == true
                                ? batch!.items.first
                                : null;
                            if (top == null) {
                              return SafarActionTile(
                                icon: Icons.auto_awesome_outlined,
                                label: 'Group Decisions Engine',
                                caption:
                                    'Find activities that balance every member\'s style',
                                onTap: () =>
                                    context.push('/trips/$tripId/engine'),
                              );
                            }
                            return SafarCard(
                              onTap: () =>
                                  context.push('/trips/$tripId/engine'),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      const Expanded(
                                        child: Eyebrow('Top Group Match'),
                                      ),
                                      StatusChip(
                                        'Avg ${top.averageFit.round()}% fit',
                                        tone: ChipTone.jade,
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    top.activity?.name ??
                                        'Recommended activity',
                                    style: context.texts.titleMedium,
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    top.explanation.summary,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: context.texts.bodySmall,
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    'Tap to compare options & propose to group',
                                    style: context.texts.labelSmall
                                        ?.copyWith(color: palette.ember),
                                  ),
                                ],
                              ),
                            );
                          },
                          loading: () =>
                              const SkeletonBox(height: 76, radius: 18),
                          error: (_, _) => SafarActionTile(
                            icon: Icons.auto_awesome_outlined,
                            label: 'Group Decisions Engine',
                            caption: 'Find balanced group recommendations',
                            onTap: () =>
                                context.push('/trips/$tripId/engine'),
                          ),
                        ),
                        const SizedBox(height: 10),
                        SafarActionTile(
                          icon: Icons.how_to_vote_outlined,
                          label: 'Proposals & Group Voting',
                          caption: 'Vote Yes/No and review cost impact before confirming',
                          onTap: () =>
                              context.push('/trips/$tripId/proposals'),
                        ),
                        const SizedBox(height: 10),
                        SafarActionTile(
                          icon: Icons.compare_arrows_rounded,
                          label: 'Smart Trip Planner (Trip Twin)',
                          caption: 'Compare a confirmed day with an alternative',
                          onTap: () => context.push('/trips/$tripId/twin'),
                        ),
                        const SizedBox(height: 10),
                        SafarActionTile(
                          icon: Icons.rule_outlined,
                          label: 'Group Travel Agreement (Pact)',
                          caption: 'Agreed must-dos, exceptions & private limits',
                          onTap: () => context.push('/trips/$tripId/pact'),
                        ),
                        const SizedBox(height: 10),
                        SafarActionTile(
                          icon: Icons.checklist_rtl_outlined,
                          label: 'Shared Trip Tasks & Windows',
                          caption: 'Manage pre-trip checklists or open free slots',
                          onTap: () => context.push('/trips/$tripId/tasks'),
                        ),
                      ] else if (_tab == _TripTab.spend) ...[
                        const SectionHeader(
                          eyebrow: 'Money & wellbeing',
                          title: 'Spend, Safety & Assistance',
                        ),
                        expenses.when(
                          data: (exp) {
                            final currency = exp.totals.keys.isEmpty
                                ? data.currency
                                : exp.totals.keys.first;
                            final total = exp.totals[currency] ?? 0;
                            return SafarActionTile(
                              icon: Icons.account_balance_wallet_outlined,
                              label: exp.items.isEmpty
                                  ? 'Shared Expenses & Splits'
                                  : '${formatMoney(total, currency)} Shared Expenses',
                              caption: exp.items.isEmpty
                                  ? 'Track costs, settle balances & export CSV'
                                  : '${exp.items.length} entries · View splits & export CSV',
                              onTap: () =>
                                  context.push('/trips/$tripId/expenses'),
                            );
                          },
                          loading: () =>
                              const SkeletonBox(height: 68, radius: 18),
                          error: (_, _) => SafarActionTile(
                            icon: Icons.account_balance_wallet_outlined,
                            label: 'Shared Expenses & Splits',
                            caption: 'Track costs & export CSV',
                            onTap: () =>
                                context.push('/trips/$tripId/expenses'),
                          ),
                        ),
                        const SizedBox(height: 10),
                        _SafetyHighlightCard(
                          onTap: () => context.push('/trips/$tripId/safety'),
                        ),
                        const SizedBox(height: 10),
                        SafarActionTile(
                          icon: Icons.directions_bus_outlined,
                          label: 'Trip Assistance (Backup Plans)',
                          caption: 'Instant weather or closure alternatives',
                          onTap: () => context.push('/trips/$tripId/rescue'),
                        ),
                        const SizedBox(height: 10),
                        SafarActionTile(
                          icon: Icons.bolt_outlined,
                          label: 'Explore Nearby & Local Pulse',
                          caption: 'Live crowd reports, distances & local vibe',
                          onTap: () => context.push('/trips/$tripId/pulse'),
                        ),
                        const SizedBox(height: 10),
                        SafarActionTile(
                          icon: Icons.notification_important_outlined,
                          label: 'Smart Fact Alerts & Offline Copy',
                          caption: 'Watch venue changes or carry plan offline',
                          onTap: () => context.push('/trips/$tripId/watch'),
                        ),
                      ] else ...[
                        const SectionHeader(
                          eyebrow: 'Keep the journey',
                          title: 'Memories & Travel Book',
                        ),
                        Container(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(22),
                            gradient: LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: [palette.emberSoft, palette.surface],
                            ),
                            border: Border.all(color: palette.line),
                          ),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(22),
                            onTap: () => context.push('/trips/$tripId/replay'),
                            child: Padding(
                              padding: const EdgeInsets.all(18),
                              child: Row(
                                children: [
                                  Container(
                                    width: 44,
                                    height: 44,
                                    decoration: BoxDecoration(
                                      color: palette.ember,
                                      borderRadius: BorderRadius.circular(14),
                                    ),
                                    child: Icon(
                                      Icons.picture_as_pdf_outlined,
                                      color: palette.surface,
                                    ),
                                  ),
                                  const SizedBox(width: 14),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          'Replay & PDF Travel Book',
                                          style: context.texts.titleMedium,
                                        ),
                                        const SizedBox(height: 3),
                                        Text(
                                          'Generate a multi-page keepsake PDF with photos & expenses',
                                          style: context.texts.bodySmall,
                                        ),
                                      ],
                                    ),
                                  ),
                                  Icon(
                                    Icons.chevron_right,
                                    color: palette.ember,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        SafarActionTile(
                          icon: Icons.photo_library_outlined,
                          label: 'Trip Memories & Audio Notes',
                          caption:
                              'Upload photos, videos & record voice reflections',
                          onTap: () =>
                              context.push('/trips/$tripId/memories'),
                        ),
                        const SizedBox(height: 10),
                        SafarActionTile(
                          icon: Icons.psychology_outlined,
                          label: 'Memory Studio',
                          caption:
                              'Visual similarity search & on-device voice transcription',
                          onTap: () => context.push('/trips/$tripId/studio'),
                        ),
                        const SizedBox(height: 10),
                        SafarActionTile(
                          icon: Icons.document_scanner_outlined,
                          label: 'Smart Note & Photo Import (OCR)',
                          caption:
                              'Scan handwritten notes, tickets & screenshots cleanly',
                          onTap: () => context.push('/trips/$tripId/import'),
                        ),
                      ],
                    ]),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  _Progress _planProgress(Itinerary itinerary) {
    return _Progress(
      items: itinerary.totals.items,
      days: itinerary.totals.days,
      cost: itinerary.totals.cost,
      perPerson: itinerary.totals.perPerson,
      currency: itinerary.totals.currency,
      version: itinerary.confirmedVersion,
    );
  }
}

class _HeaderBanner extends StatelessWidget {
  const _HeaderBanner({
    required this.tripId,
    required this.destinationName,
    required this.name,
    required this.isSolo,
    required this.status,
    required this.dateRangeLabel,
    required this.dayCount,
    required this.memberCount,
    required this.description,
    required this.members,
  });

  final String tripId;
  final String destinationName;
  final String name;
  final bool isSolo;
  final String status;
  final String dateRangeLabel;
  final int dayCount;
  final int memberCount;
  final String? description;
  final AsyncValue<List<dynamic>> members;

  @override
  Widget build(BuildContext context) {
    final palette = context.safar;
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(26),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            palette.surface,
            palette.emberSoft.withValues(alpha: 0.72),
          ],
        ),
        border: Border.all(color: palette.line, width: 0.9),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Eyebrow(
                  destinationName,
                  color: palette.ember,
                  maxLines: 2,
                ),
              ),
              const SizedBox(width: 8),
              if (isSolo) ...[
                const StatusChip('Solo', tone: ChipTone.neutral),
                const SizedBox(width: 6),
              ],
              StatusChip(
                status,
                tone: status == 'confirmed' ? ChipTone.jade : ChipTone.ember,
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(name, style: context.texts.headlineLarge),
          const SizedBox(height: 6),
          Text(
            isSolo
                ? '$dateRangeLabel · $dayCount days · Solo Journey'
                : '$dateRangeLabel · $dayCount days · $memberCount travellers',
            style: context.texts.bodySmall,
          ),
          if (description != null && description!.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              description!,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: context.texts.bodySmall?.copyWith(height: 1.45),
            ),
          ],
          const SizedBox(height: 12),
          members.when(
            data: (list) => InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () => context.push('/trips/$tripId/members'),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 7,
                ),
                decoration: BoxDecoration(
                  color: palette.surface.withValues(alpha: 0.85),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: palette.line, width: 0.8),
                ),
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    for (final member in list.take(6))
                      Tooltip(
                        message: '${member.displayName} · ${member.role}',
                        child: SafarAvatar(
                          name: member.displayName,
                          size: 28,
                          highlight: member.isSelf,
                          imageUrl: member.user?.avatarUrl,
                        ),
                      ),
                    if (list.length > 6)
                      Text(
                        '+${list.length - 6}',
                        style: context.texts.labelSmall,
                      ),
                    if (list.isNotEmpty)
                      Text(
                        list.length == 1
                            ? 'Just you · Invite'
                            : '${list.length} members · Manage',
                        style: context.texts.labelSmall?.copyWith(
                          color: palette.ink,
                        ),
                      ),
                    const Icon(Icons.chevron_right_rounded, size: 17),
                  ],
                ),
              ),
            ),
            loading: () => const SkeletonBox(height: 30, width: 160, radius: 99),
            error: (_, _) => Text(
              'Members could not be loaded',
              style: context.texts.labelSmall,
            ),
          ),
        ],
      ),
    );
  }
}

class _SafetyHighlightCard extends StatelessWidget {
  const _SafetyHighlightCard({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.safar;
    return SafarCard(
      onTap: onTap,
      padding: const EdgeInsets.all(14),
      radius: 18,
      color: palette.emberSoft.withValues(alpha: 0.5),
      borderColor: palette.ember.withValues(alpha: 0.3),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: palette.surface,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(Icons.shield_outlined, size: 20, color: palette.ember),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Solo Safety Centre', style: context.texts.titleSmall),
                Text(
                  'Check-ins, emergency contacts & offline dialers',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.texts.bodySmall,
                ),
              ],
            ),
          ),
          Icon(Icons.chevron_right, size: 18, color: palette.ember),
        ],
      ),
    );
  }
}

class _Progress {
  const _Progress({
    required this.items,
    required this.days,
    required this.cost,
    required this.perPerson,
    required this.currency,
    required this.version,
  });

  final int items;
  final int days;
  final double cost;
  final double perPerson;
  final String currency;
  final int version;
}
