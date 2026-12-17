import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/api.dart';
import '../../core/data.dart';
import '../../core/device.dart' show timeAgo;
import '../../core/session.dart';
import '../../core/travel_sync.dart';
import '../planner/itinerary_editor.dart';
import '../../core/widgets.dart';
import '../notifications/notifications_screen.dart' show CountBadge;
import '../planner/plan_view.dart';
import 'face_match_sheet.dart';
import 'invite_widgets.dart';
import '../planner/trip_type.dart';

/// Trip workspace: header + segmented sections. Each section links to its own screen.
class TripScreen extends ConsumerWidget {
  const TripScreen({super.key, required this.tripId});
  final String tripId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final trip = ref.watch(tripProvider(tripId));
    if(trip.valueOrNull?['my_role']!=null)ref.listen(updatesProvider(tripId),(_,event){
      if(event.hasValue){ref.invalidate(tripProvider(tripId));ref.invalidate(myTripsProvider);}
    });
    return trip.when(
      skipLoadingOnRefresh: true,
      loading: () => Scaffold(appBar: AppBar(), body: const SkeletonList(count: 3)),
      error: (e, _) => Scaffold(
        appBar: AppBar(),
        body: Column(children: [
          Expanded(child: SafarErrorView(message: e.toString(), onRetry: () => ref.invalidate(tripProvider(tripId)))),
          SafeArea(child: OutlinedButton.icon(onPressed: () => context.push('/offline'),
            icon: const Icon(Icons.offline_pin_outlined), label: const Text('Open offline trips'))),
        ]),
      ),
      data: (t) => t['my_role'] == null ? _PublicPreview(trip: t) : _Workspace(trip: t),
    );
  }
}

/// Shows the trip's invite code with Copy / Share.
Future<void> shareInvite(BuildContext context, WidgetRef ref, String tripId) => showInviteSheet(context, tripId);

enum _Section { overview, plan, people, spend, memories }

bool _over(Json trip)=>trip['is_over']==true||trip['status']=='ended';

class _Workspace extends ConsumerStatefulWidget {
  const _Workspace({required this.trip});
  final Json trip;

  @override
  ConsumerState<_Workspace> createState() => _WorkspaceState();
}

class _WorkspaceState extends ConsumerState<_Workspace> {
  _Section _section = _Section.overview;
  bool _checkedJoinNotice = false;
  Timer? _pictureTimer;
  int _pictureRefreshes = 0;

  void _schedulePictures() {
    _pictureTimer?.cancel();
    if (trip['images_pending'] != true || _pictureRefreshes >= 24) return;
    _pictureTimer = Timer(const Duration(seconds: 15), () {
      if (!mounted) return;
      if (WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed ||
          ref.read(tripProvider(id)).isLoading) {
        _schedulePictures();
        return;
      }
      _pictureRefreshes++;
      ref.invalidate(tripProvider(id));
    });
  }

  @override
  void didUpdateWidget(covariant _Workspace oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.trip['id'] != id || oldWidget.trip['images_pending'] != true) {
      _pictureRefreshes = 0;
    }
    _schedulePictures();
  }

  @override
  void dispose() {
    _pictureTimer?.cancel();
    super.dispose();
  }

  Json get trip => widget.trip;
  String get id => trip['id'] as String;
  bool get isOwner => trip['my_role'] == 'owner';

  @override
  void initState() {
    super.initState();
    _schedulePictures();
    WidgetsBinding.instance.addPostFrameCallback((_) => _maybeShowJoinPrivacy());
  }

  Future<void> _maybeShowJoinPrivacy() async {
    if (!mounted || _checkedJoinNotice || isOwner || trip['my_role'] == null) return;
    _checkedJoinNotice = true;
    try {
      final userId = ref.read(sessionProvider).userId;
      if (userId.isEmpty) return;
      final prefs = ref.read(prefsProvider);
      if (prefs.getBool(joinPrivacySeenKey(userId, id)) == true) return;
      await showJoinAlbumPrivacySheet(
        context,
        ref,
        tripId: id,
        tripTitle: '${trip['title'] ?? 'this trip'}',
      );
    } catch (_) {}
  }

  Future<void> _refresh() async {
    ref.invalidate(tripProvider(id));
    ref.invalidate(myGalleryProvider((tripId: id, filter: 'all')));
    ref.invalidate(photoReviewProvider((tripId: id, status: 'pending')));
    ref.invalidate(photoReviewProvider((tripId: id, status: 'all')));
    ref.invalidate(myAlbumProvider(id));
    ref.invalidate(matchesProvider(id));
    ref.invalidate(proposalsProvider(id));
    ref.invalidate(balancesProvider(id));
    ref.invalidate(checklistProvider(id));
    if (isOwner) ref.invalidate(joinRequestsProvider(id));
    try {
      await ref.read(tripProvider(id).future);
    } catch (_) {}
  }

  Future<void> _editSettings() async {
    final changed = await showSafarSheet<bool>(context, builder: (_) => _TripSettingsSheet(trip: trip));
    if (changed == true) {
      ref.invalidate(tripProvider(id));
      ref.invalidate(myTripsProvider);
    }
  }

  Future<void> _leaveOrDelete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(isOwner ? 'Delete this trip?' : 'Leave this trip?'),
        content: Text(isOwner ? 'The plan, photos and albums will be deleted for everyone.' : _over(trip)?'You will lose access to these memories.':'You can rejoin with a new invite.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(isOwner ? 'Delete' : 'Leave')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final api = ref.read(apiProvider);
    try {
      if (isOwner) {
        await api.delete('/trips/$id');
      } else {
        await api.delete('/trips/$id/members/${ref.read(sessionProvider).userId}');
      }
      ref.invalidate(myTripsProvider);
      if (mounted) context.go('/trips');
    } catch (e) {
      if (mounted) toast(context, e.toString(), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.safar;
    return Scaffold(
      body: ThreeUiBackdrop(
        intensity: ThreeUiBackdropIntensity.subtle,
        child: RefreshIndicator(
          onRefresh: _refresh,
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              SliverAppBar(
                pinned: true,
                backgroundColor: palette.paper.withValues(alpha: 0.85),
                leading: const SafarBackButton(),
                title: Text('${trip['title']}', maxLines: 1, overflow: TextOverflow.ellipsis),
                actions: [
                  if (!isSolo(trip)) IconButton(
                    tooltip: 'Trip chat',
                    onPressed: () async {
                      await context.push('/trip/$id/chat');
                      ref.invalidate(tripProvider(id));
                    },
                    icon: CountBadge(
                      count: trip['unread_messages'] as int? ?? 0,
                      child: const Icon(Icons.forum_outlined),
                    ),
                  ),
                  if(!_over(trip)) IconButton(
                    tooltip: 'AI assistant',
                    onPressed: () => context.push('/trip/$id/assistant'),
                    icon: const Icon(Icons.auto_awesome_outlined),
                  ),
                  if (!_over(trip)&&!isSolo(trip)) IconButton(
                    tooltip: 'Invite friends',
                    onPressed: () => shareInvite(context, ref, id),
                    icon: const Icon(Icons.person_add_alt_1_outlined),
                  ),
                  PopupMenuButton<String>(
                    onSelected: (v) => v == 'settings' ? _editSettings() : _leaveOrDelete(),
                    itemBuilder: (_) => [
                      if (isOwner&&!_over(trip)) const PopupMenuItem(value: 'settings', child: Text('Trip settings')),
                      PopupMenuItem(value: 'leave', child: Text(isOwner ? 'Delete trip' : 'Leave trip')),
                    ],
                  ),
                  const SizedBox(width: 4),
                ],
              ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(18, 4, 18, 36),
                sliver: SliverList.list(children: [
                  _HeaderBanner(trip: trip),
                  const SizedBox(height: 14),
                  SafarSegmentedBar<_Section>(
                    selected: _section,
                    onSelected: (s) => setState(() => _section = s),
                    items: [
                      const SafarTabItem(value: _Section.overview, label: 'Overview', icon: Icons.dashboard_outlined),
                      const SafarTabItem(value: _Section.plan, label: 'Plan', icon: Icons.calendar_month_outlined),
                      isSolo(trip)
                          ? const SafarTabItem(value: _Section.people, label: 'Me', icon: Icons.person_pin_outlined)
                          : const SafarTabItem(value: _Section.people, label: 'People', icon: Icons.group_outlined),
                      const SafarTabItem(value: _Section.spend, label: 'Spend', icon: Icons.account_balance_wallet_outlined),
                      const SafarTabItem(value: _Section.memories, label: 'Memories', icon: Icons.auto_stories_outlined),
                    ],
                  ),
                  const SizedBox(height: 18),
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 200),
                    child: KeyedSubtree(
                      key: ValueKey(_section),
                      child: switch (_section) {
                        _Section.overview => _OverviewSection(trip: trip, onSection: (s) => setState(() => _section = s)),
                        _Section.plan => _PlanSection(trip: trip),
                        _Section.people => !_over(trip)&&isSolo(trip) ? _SoloSection(trip: trip) : _PeopleSection(trip: trip),
                        _Section.spend => _SpendSection(trip: trip),
                        _Section.memories => _MemoriesSection(trip: trip),
                      },
                    ),
                  ),
                ]),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HeaderBanner extends StatelessWidget {
  const _HeaderBanner({required this.trip});
  final Json trip;

  @override
  Widget build(BuildContext context) {
    final palette = context.safar;
    final members = ((trip['members'] as List?) ?? const []).map((e) => Json.from(e as Map)).toList();
    final days = dayCount(trip['start_date'], trip['end_date']);
    final solo = members.length <= 1;
    final description = '${trip['description'] ?? ''}';
    return HeroPanel(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if ('${trip['cover_url'] ?? ''}'.isNotEmpty) ...[
          TripCover(trip: trip, height: 170),
          const SizedBox(height: 14),
        ],
        Row(children: [
          Expanded(child: Eyebrow('${trip['destination']}', color: palette.ember, maxLines: 2)),
          const SizedBox(width: 8),
          if (_over(trip)) const StatusChip('Completed',tone:ChipTone.jade) else if (trip['is_public'] == true) ...[
            const StatusChip('Open trip', tone: ChipTone.jade),
            const SizedBox(width: 6),
          ],
          StatusChip(solo ? 'Solo' : 'Group'),
        ]),
        const SizedBox(height: 8),
        Text('${trip['title']}', style: context.texts.headlineLarge),
        const SizedBox(height: 6),
        Text(
          [
            dateRange(trip['start_date'], trip['end_date']),
            if (days > 0) '$days days',
            solo ? 'Solo journey' : '${members.length} travellers',
          ].join(' · '),
          style: context.texts.bodySmall,
        ),
        if (description.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(description, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.texts.bodySmall?.copyWith(height: 1.45)),
        ],
        const SizedBox(height: 12),
        InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () => context.push('/trip/${trip['id']}/people'),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            decoration: BoxDecoration(
              color: palette.surface.withValues(alpha: 0.85),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: palette.line, width: 0.8),
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              for (final m in members.take(5))
                Padding(
                  padding: const EdgeInsets.only(right: 4),
                  child: SafarAvatar(name: '${m['name']}', size: 28, highlight: m['role'] == 'owner'),
                ),
              if (members.length > 5) Text('+${members.length - 5} ', style: context.texts.labelSmall),
              const SizedBox(width: 4),
              Text(
                  _over(trip)?'Travellers':isSolo(trip)
                      ? 'Solo · Find buddies'
                      : members.length == 1
                          ? 'Just you · Invite'
                          : '${members.length} members · Manage',
                  style: context.texts.labelSmall?.copyWith(color: palette.ink)),
              const Icon(Icons.chevron_right_rounded, size: 17),
            ]),
          ),
        ),
      ]),
    );
  }
}

// ---------------------------------------------------------------- sections

class _OverviewSection extends ConsumerWidget {
  const _OverviewSection({required this.trip, required this.onSection});
  final Json trip;
  final ValueChanged<_Section> onSection;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = trip['id'] as String;
    final plan = trip['plan'] as Map?;
    final days = (plan?['days'] as List?)?.length ?? 0;
    final photos = trip['photo_count'] as int? ?? 0;
    if(_over(trip)){
      return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        const SectionHeader(eyebrow:'Trip complete',title:'Your memories'),
        if(trip['started_at']!=null)_JourneyBanner(tripId:id,live:false,ended:true,host:trip['my_role']=='owner'),
        for(final row in [
          ('album','Yaadein album','Relive your trip or export your book',Icons.auto_stories_outlined),
          ('photos','Trip photos','$photos photos · Browse and review',Icons.photo_library_outlined),
          ('expenses','Expenses & settle up','Review spending and outstanding balances',Icons.account_balance_wallet_outlined),
          ('today','Trip recap','Stops, spending and saved documents',Icons.dashboard_outlined),
          if(plan!=null)('plan','Itinerary','View the saved plan and map',Icons.map_outlined)
        ])Padding(padding:const EdgeInsets.only(top:12),child:SafarActionTile(icon:row.$4,label:row.$2,caption:row.$3,onTap:()=>context.push('/trip/$id/${row.$1}')))
      ]);
    }
    final pendingReview = trip['pending_review_count'] as int? ?? 0;
    final flaggedReview = trip['flagged_review_count'] as int? ?? 0;
    final reviewTotal = pendingReview + flaggedReview;
    final budget = (plan?['budget_breakdown'] as Map?)?['total'] as num? ?? trip['budget'] as num?;
    final album = ref.watch(myAlbumProvider(id)).valueOrNull;
    final albumReady = album?['state'] == 'ready';

    final (nextTitle, nextReason, nextIcon, nextRoute) = plan == null
        ? ('Generate your plan', 'AI builds stays, places, food and costs for each day', Icons.auto_awesome_outlined, 'plan')
        : reviewTotal > 0
            ? (
                'Review $reviewTotal uploaded photo${reviewTotal == 1 ? '' : 's'}',
                'Confirm who can see them before they appear in any personal album',
                Icons.fact_check_outlined,
                'review',
              )
            : photos == 0
                ? (
                    'Add your trip photos',
                    isSolo(trip) ? 'Places are read from each photo automatically' : 'Upload photos, then pick who can see each shot',
                    Icons.add_photo_alternate_outlined,
                    'photos',
                  )
                : !albumReady
                    ? ('Open your Yaadein album', '$photos shared photos ready for your story', Icons.auto_stories_outlined, 'album')
                    : ('Share your Yaadein album', 'View your book, switch presets, or export PDF', Icons.ios_share_outlined, 'album');

    final pendingRequests = trip['my_role'] == 'owner'
        ? (ref.watch(joinRequestsProvider(id)).valueOrNull ?? const []).where((r) => r['status'] == 'pending').length
        : 0;

    final liveNow = trip['status'] == 'live';
    final start = parseDate(trip['start_date']);
    final today = DateUtils.dateOnly(DateTime.now());
    final endedJourney = trip['status'] == 'ended' && trip['started_at'] != null;
    final startable = plan != null &&
        trip['is_over'] != true &&
        (trip['status'] ?? 'planned') == 'planned' &&
        (start == null || !today.isBefore(DateUtils.dateOnly(start).subtract(const Duration(days: 1))));

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SafarActionTile(
        icon: Icons.dashboard_outlined,
        label: 'Trip dashboard',
        caption: 'Group, schedule, bookings and offline access',
        onTap: () => context.push('/trip/$id/today'),
      ),
      const SizedBox(height: 12),
      if (liveNow || startable || endedJourney) ...[
        _JourneyBanner(tripId: id, live: liveNow, ended: endedJourney, host: trip['my_role'] == 'owner'),
        const SizedBox(height: 12),
      ],
      if (pendingRequests > 0) ...[
        SafarCard(
          onTap: () => onSection(_Section.people),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          color: context.safar.jadeSoft.withValues(alpha: 0.7),
          borderColor: context.safar.jade.withValues(alpha: 0.4),
          child: Row(children: [
            IconBox(Icons.waving_hand_outlined, size: 34, color: context.safar.jade, background: context.safar.surface),
            const SizedBox(width: 11),
            Expanded(
              child: Text(
                pendingRequests == 1 ? '1 person wants to join' : '$pendingRequests people want to join',
                style: context.texts.titleSmall,
              ),
            ),
            Text('Review', style: context.texts.labelMedium?.copyWith(color: context.safar.jade)),
            Icon(Icons.chevron_right, size: 18, color: context.safar.jade),
          ]),
        ),
        const SizedBox(height: 12),
      ],
      SafarCard(
        onTap: () => context.push('/trip/$id/$nextRoute'),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(children: [
          IconBox(nextIcon, size: 34),
          const SizedBox(width: 11),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Eyebrow('Next move'),
              const SizedBox(height: 2),
              Text(nextTitle, style: context.texts.titleSmall),
              Text(nextReason, style: context.texts.bodySmall),
            ]),
          ),
          Icon(Icons.chevron_right, size: 18, color: context.safar.faint),
        ]),
      ),
      const SizedBox(height: 14),
      Row(children: [
        Expanded(
          child: StatTile(
            label: 'Plan',
            value: days == 0 ? 'Not yet' : '$days days',
            hint: plan == null ? 'Tap to generate' : 'Day by day',
            icon: Icons.calendar_month_outlined,
            onTap: () => onSection(_Section.plan),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: StatTile(
            label: 'Budget',
            value: budget == null ? '—' : money(budget, '${trip['currency'] ?? 'INR'}'),
            hint: 'Track spending',
            icon: Icons.account_balance_wallet_outlined,
            onTap: () => onSection(_Section.spend),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: StatTile(
            label: 'Photos',
            value: '$photos',
            hint: albumReady ? 'Yaadein album ready' : 'No album yet',
            icon: Icons.photo_library_outlined,
            onTap: () => onSection(_Section.memories),
          ),
        ),
      ]),
      const SizedBox(height: 14),
      SafarActionTile(
        icon: Icons.calendar_month_outlined,
        label: 'Day-by-day plan & map',
        caption: 'Stays, places, food, costs and Maps links',
        onTap: () => context.push('/trip/$id/plan'),
      ),
      const SizedBox(height: 10),
      SafarActionTile(
        icon: isSolo(trip) ? Icons.connect_without_contact : Icons.group_outlined,
        label: isSolo(trip) ? 'Travel buddies' : 'Travellers & matches',
        caption: isSolo(trip) ? 'People going the same way, if you want company' : 'Members, join requests and people going your way',
        onTap: () => context.push('/trip/$id/people'),
      ),
      const SizedBox(height: 10),
      SafarActionTile(
        icon: Icons.photo_library_outlined,
        label: 'Trip photos',
        caption: reviewTotal > 0
            ? '$reviewTotal awaiting your audience review · Tap to browse & upload'
            : 'Upload from your gallery or camera',
        trailing: reviewTotal > 0 ? StatusChip('$reviewTotal review', tone: flaggedReview > 0 ? ChipTone.rose : ChipTone.ember) : null,
        onTap: () => context.push('/trip/$id/photos'),
      ),
      const SizedBox(height: 10),
      SafarActionTile(
        icon: Icons.auto_stories_outlined,
        label: 'Yaadein album',
        caption: 'Your permission-filtered story, gallery and PDF book',
        onTap: () => context.push('/trip/$id/album'),
      ),
      const SizedBox(height: 22),
      const SectionHeader(eyebrow: 'On the trip', title: 'Travel tools'),
      if (((trip['members'] as List?)?.length ?? 1) <= 1) ...[
        _SafetyHighlight(tripId: id),
        const SizedBox(height: 10),
      ],
      Row(children: [
        Expanded(child: _ToolTile(icon: Icons.auto_awesome_outlined, label: 'Assistant', onTap: () => context.push('/trip/$id/assistant'))),
        const SizedBox(width: 10),
        Expanded(child: _ToolTile(icon: Icons.place_outlined, label: 'Nearby', onTap: () => context.push('/trip/$id/nearby'))),
        const SizedBox(width: 10),
        Expanded(child: _ToolTile(icon: Icons.checklist_rounded, label: 'Checklist', onTap: () => context.push('/trip/$id/checklist'))),
        const SizedBox(width: 10),
        Expanded(child: _ToolTile(icon: Icons.shield_outlined, label: 'Safety', onTap: () => context.push('/trip/$id/safety'))),
      ]),
      const SizedBox(height: 16),
      const InfoBanner(
        text: 'Plans are AI-suggested: check prices and opening times before booking. '
            'Only members can see the trip\'s photos.',
        icon: Icons.lock_outline,
      ),
    ]);
  }
}

class _PlanSection extends StatelessWidget {
  const _PlanSection({required this.trip});
  final Json trip;

  @override
  Widget build(BuildContext context) {
    final palette = context.safar;
    final id = trip['id'] as String;
    final plan = trip['plan'] == null ? null : Json.from(trip['plan'] as Map);
    if (plan == null) {
      if(_over(trip))return const Center(child:Text('No saved itinerary'));
      return SafarEmpty(
        icon: Icons.auto_awesome,
        title: 'No plan yet',
        message: 'Let AI build a day-by-day plan with stays, food and costs.',
        action: FilledButton.icon(
          onPressed: () => context.push('/trip/$id/plan'),
          icon: const Icon(Icons.auto_awesome, size: 17),
          label: const Text('Generate plan'),
        ),
      );
    }
    final days = ((plan['days'] as List?) ?? const []).map((e) => Json.from(e as Map)).toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SafarCard(
        onTap: () => context.push('/trip/$id/plan'),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Expanded(child: Eyebrow('AI plan')),
            StatusChip('${days.length} days', tone: ChipTone.jade),
          ]),
          const SizedBox(height: 6),
          Text('${plan['title'] ?? trip['title']}', style: context.texts.titleMedium),
          const SizedBox(height: 4),
          Text('${plan['summary'] ?? ''}', maxLines: 3, overflow: TextOverflow.ellipsis, style: context.texts.bodySmall),
          const SizedBox(height: 12),
          Row(children: [
            Text('Open full plan & map', style: context.texts.labelMedium?.copyWith(color: palette.ember)),
            const SizedBox(width: 4),
            Icon(Icons.arrow_forward, size: 15, color: palette.ember),
          ]),
        ]),
      ),
      const SizedBox(height: 10),
      EditPlanButton(trip:trip),
      if (!_over(trip)&&!isSolo(trip)) _VotesTile(tripId: id),
      const SizedBox(height: 18),
      const SectionHeader(eyebrow: 'Schedule', title: 'Day by day'),
      for (final d in days)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: SafarCard(
            onTap: () => context.push('/trip/$id/plan'),
            padding: const EdgeInsets.all(14),
            radius: 18,
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: palette.day(d['day'] as int? ?? 1).withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(11),
                ),
                alignment: Alignment.center,
                child: Text('${d['day']}',
                    style: TextStyle(
                        fontFamily: kSerif, fontWeight: FontWeight.w700, fontSize: 16, color: palette.day(d['day'] as int? ?? 1))),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${d['title']}', style: context.texts.titleSmall),
                  const SizedBox(height: 2),
                  Text(
                    ((d['items'] as List?) ?? const [])
                        .where((i) => (i as Map)['type'] != 'transport')
                        .map((i) => (i as Map)['name'])
                        .take(4)
                        .join(' · '),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: context.texts.bodySmall,
                  ),
                ]),
              ),
              if ('${d['image'] ?? ''}'.isNotEmpty) ...[
                const SizedBox(width: 10),
                CreditedImage(url: '${d['image']}', height: 58, width: 58, radius: 12, label: '${d['base'] ?? ''}'),
              ],
            ]),
          ),
        ),
    ]);
  }
}

class _PeopleSection extends ConsumerWidget {
  const _PeopleSection({required this.trip});
  final Json trip;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = trip['id'] as String;
    final isOwner = trip['my_role'] == 'owner';
    final members = ((trip['members'] as List?) ?? const []).map((e) => Json.from(e as Map)).toList();
    if(_over(trip))return Column(children:[for(final m in members)ListTile(leading:SafarAvatar(name:m['name'],size:36),title:Text(m['name']),subtitle:Text(m['role']=='owner'?'Host':'Traveller'))]);
    final pending = isOwner
        ? (ref.watch(joinRequestsProvider(id)).valueOrNull ?? const []).where((r) => r['status'] == 'pending').length
        : 0;
    final matches = ref.watch(matchesProvider(id)).valueOrNull?.length;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SectionHeader(
        eyebrow: 'Travellers',
        title: '${members.length} of ${trip['max_members']} going',
        action: 'Manage',
        onAction: () => context.push('/trip/$id/people'),
      ),
      SafarCard(
        padding: EdgeInsets.zero,
        child: Column(children: [
          for (var i = 0; i < members.length; i++) ...[
            if (i > 0) const Divider(height: 1),
            ListTile(
              leading: SafarAvatar(name: '${members[i]['name']}', size: 36, highlight: members[i]['role'] == 'owner'),
              title: Text('${members[i]['name']}', style: context.texts.titleSmall),
              subtitle: Text('${members[i]['home_city'] ?? ''}', style: context.texts.bodySmall),
              trailing: members[i]['role'] == 'owner' ? const StatusChip('Host', tone: ChipTone.ember) : null,
            ),
          ],
        ]),
      ),
      if (isOwner) ...[
        const SizedBox(height: 20),
        SectionHeader(
          eyebrow: trip['is_public'] == true ? 'From Explore' : 'Open trips only',
          title: pending == 0 ? 'Join requests' : 'Join requests ($pending)',
        ),
        JoinRequestsPanel(
          tripId: id,
          emptyText: trip['is_public'] == true
              ? 'No requests right now. Travellers on Explore can ask to join.'
              : 'Make it an Open trip (⋮ → Trip settings) to get requests from travellers.',
        ),
      ],
      const SizedBox(height: 20),
      const SectionHeader(eyebrow: 'Friends', title: 'Invite with a code'),
      InviteCodeCard(tripId: id),
      const SizedBox(height: 14),
      SafarActionTile(
        icon: Icons.connect_without_contact,
        label: 'Travellers going your way',
        caption: matches == null ? 'Same place, overlapping dates' : '$matches matching trip(s) on overlapping dates',
        onTap: () => context.push('/trip/$id/people'),
      ),
    ]);
  }
}

class _MemoriesSection extends ConsumerWidget {
  const _MemoriesSection({required this.trip});
  final Json trip;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = trip['id'] as String;
    final gallery = ref.watch(myGalleryProvider((tripId: id, filter: 'all'))).valueOrNull;
    final photos = ((gallery?['items'] as List?) ?? const []).map((e) => Json.from(e as Map)).toList();
    final album = ref.watch(myAlbumProvider(id)).valueOrNull;
    final pendingReview = trip['pending_review_count'] as int? ?? 0;
    final flaggedReview = trip['flagged_review_count'] as int? ?? 0;
    final needReview = pendingReview + flaggedReview;
    final albumState = '${album?['state'] ?? 'empty'}';
    final chapters = ((album?['manifest'] as Map?)?['chapters'] as List?)?.length ?? 0;

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (needReview > 0) ...[
        SafarActionTile(
          icon: Icons.fact_check_outlined,
          label: 'Review $needReview photo${needReview == 1 ? '' : 's'} you uploaded',
          caption: 'Pick who can see them before they join any album',
          trailing: StatusChip('$needReview', tone: flaggedReview > 0 ? ChipTone.rose : ChipTone.ember),
          onTap: () => context.push('/trip/$id/review'),
        ),
        const SizedBox(height: 14),
      ],
      SectionHeader(
        eyebrow: 'Shared with you',
        title: '${photos.length} photos',
        action: photos.isEmpty ? null : 'See all',
        onAction: () => context.push('/trip/$id/photos'),
      ),
      if (photos.isEmpty)
        SafarActionTile(
          icon: Icons.add_photo_alternate_outlined,
          label: 'Upload trip photos',
          caption: 'Upload shots and confirm who can see each one',
          onTap: () => context.push('/trip/$id/photos'),
        )
      else
        GestureDetector(
          onTap: () => context.push('/trip/$id/photos'),
          child: GridView.count(
            crossAxisCount: 3,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 6,
            crossAxisSpacing: 6,
            children: [
              for (final p in photos.take(6)) NetImage('${p['thumb_url'] ?? ''}', borderRadius: BorderRadius.circular(12)),
            ],
          ),
        ),
      const SizedBox(height: 18),
      const SectionHeader(eyebrow: 'Yaadein', title: 'Your personal album'),
      SafarCard(
        onTap: () => context.push('/trip/$id/album'),
        color: context.safar.emberSoft.withValues(alpha: 0.5),
        borderColor: context.safar.ember.withValues(alpha: 0.3),
        padding: const EdgeInsets.all(14),
        radius: 18,
        child: Row(children: [
          IconBox(Icons.auto_stories_outlined, background: context.safar.surface),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(
                albumState == 'ready' ? '${album?['title'] ?? trip['title']}' : 'Open your Yaadein album',
                style: context.texts.titleSmall,
              ),
              Text(
                albumState == 'ready'
                    ? '$chapters chapters • Story, Gallery, presets & PDF export'
                    : '${album?['empty_reason'] ?? 'Built privately from photos shared with you'}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.texts.bodySmall,
              ),
            ]),
          ),
          Icon(Icons.chevron_right, size: 18, color: context.safar.ember),
        ]),
      ),
    ]);
  }
}

class _ToolTile extends StatelessWidget {
  const _ToolTile({required this.icon, required this.label, required this.onTap});
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => SafarCard(
        onTap: onTap,
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 4),
        radius: 18,
        child: Column(children: [
          IconBox(icon, size: 36),
          const SizedBox(height: 8),
          Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.texts.labelMedium),
        ]),
      );
}

/// Friend-style highlight card for solo trips.
class _SafetyHighlight extends StatelessWidget {
  const _SafetyHighlight({required this.tripId});
  final String tripId;

  @override
  Widget build(BuildContext context) {
    final palette = context.safar;
    return SafarCard(
      onTap: () => context.push('/trip/$tripId/safety'),
      padding: const EdgeInsets.all(14),
      radius: 18,
      color: palette.jadeSoft.withValues(alpha: 0.7),
      borderColor: palette.jade.withValues(alpha: 0.3),
      child: Row(children: [
        IconBox(Icons.verified_user_outlined, color: palette.jade, background: palette.surface),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Travelling solo?', style: context.texts.titleSmall),
            Text('One tap to tell family you\'re safe, with your location.', style: context.texts.bodySmall),
          ]),
        ),
        Icon(Icons.chevron_right, color: palette.jade),
      ]),
    );
  }
}

class _VotesTile extends ConsumerWidget {
  const _VotesTile({required this.tripId});
  final String tripId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = ref.watch(proposalsProvider(tripId)).valueOrNull ?? const [];
    final open = list.where((p) => p['status'] == 'open').length;
    return SafarActionTile(
      icon: Icons.how_to_vote_outlined,
      label: open > 0 ? '$open change${open == 1 ? '' : 's'} waiting for your vote' : 'Plan votes',
      caption: 'Ask AI for a change; the group decides',
      trailing: open > 0 ? StatusChip('$open open', tone: ChipTone.ember) : null,
      onTap: () => context.push('/trip/$tripId/proposals'),
    );
  }
}

/// Solo trips: safety first, then optional travel buddies.
/// Big "Start trip" / "Continue journey" card at the top of the trip page.
class _JourneyBanner extends StatelessWidget {
  const _JourneyBanner({required this.tripId, required this.live, required this.host, this.ended = false});
  final String tripId;
  final bool live;
  final bool host;
  final bool ended;

  @override
  Widget build(BuildContext context) {
    final palette = context.safar;
    final color = ended ? palette.jade : live ? palette.rose : palette.ember;
    return InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: () => context.push('/trip/$tripId/live'),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          gradient: LinearGradient(colors: [color.withValues(alpha: 0.25), palette.raised]),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: color.withValues(alpha: 0.5)),
        ),
        child: Row(children: [
          Text(ended ? '📖' : live ? '🧭' : '🚀', style: const TextStyle(fontSize: 34)),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(ended ? 'Trip ended · Your journey' : live ? "LIVE · You're on the trip" : "It's trip time!",
                  style: TextStyle(fontFamily: kSerif, fontSize: 18, fontWeight: FontWeight.w700, color: palette.ink)),
              const SizedBox(height: 2),
              Text(
                ended
                    ? 'See every place you stamped, your photos and notes.'
                    : live
                    ? 'Mark places as reached, add photos, get the route to the next one.'
                    : host
                        ? 'Start the trip and SAFAR follows the plan with you.'
                        : 'Preview the journey. The host starts the trip.',
                style: context.texts.bodySmall,
              ),
            ]),
          ),
          Icon(Icons.arrow_forward_rounded, color: color),
        ]),
      ),
    );
  }
}

class _SoloSection extends ConsumerWidget {
  const _SoloSection({required this.trip});
  final Json trip;

  Future<void> _set(BuildContext context, WidgetRef ref, Json data, String done) async {
    try {
      await ref.read(apiProvider).patch('/trips/${trip['id']}', data: data);
      ref.invalidate(tripProvider('${trip['id']}'));
      ref.invalidate(matchesProvider('${trip['id']}'));
      ref.invalidate(myTripsProvider);
      if (context.mounted) toast(context, done);
    } catch (e) {
      if (context.mounted) toast(context, e.toString(), error: true);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = trip['id'] as String;
    final palette = context.safar;
    final safety = ref.watch(safetyProvider).valueOrNull;
    final contacts = ((safety?['contacts'] as List?) ?? const []).length;
    final last = safety?['last_check_in'] as Map?;
    final matches = ref.watch(matchesProvider(id)).valueOrNull?.length;
    final isOwner = trip['my_role'] == 'owner';
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SafarCard(
        padding: const EdgeInsets.all(16),
        color: palette.jadeSoft.withValues(alpha: 0.5),
        borderColor: palette.jade.withValues(alpha: 0.35),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            IconBox(Icons.shield_outlined, size: 36, color: palette.jade, background: palette.surface),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Travelling solo, safely', style: context.texts.titleSmall),
                Text(
                  contacts == 0
                      ? 'Add someone at home who gets your check-ins.'
                      : '$contacts emergency contact${contacts == 1 ? '' : 's'} · '
                          '${last == null ? 'no check-in yet' : 'last check-in ${timeAgo(last['created_at'])}'}',
                  style: context.texts.bodySmall,
                ),
              ]),
            ),
          ]),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(
              child: ThreeTactileButton(
                height: 46,
                accent: palette.jade,
                onPressed: () => context.push('/trip/$id/safety'),
                icon: Icons.check_circle_outline,
                label: contacts == 0 ? 'Set up safety' : 'I\'m safe',
              ),
            ),
          ]),
        ]),
      ),
      const SizedBox(height: 20),
      const SectionHeader(eyebrow: 'Optional', title: 'Travel buddies'),
      SafarActionTile(
        icon: Icons.connect_without_contact,
        label: 'Travellers going your way',
        caption: matches == null ? 'Same place, overlapping dates' : '$matches matching trip(s) on overlapping dates',
        onTap: () => context.push('/trip/$id/people'),
      ),
      if (isOwner) ...[
        const SizedBox(height: 10),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: trip['discoverable'] == true,
          onChanged: (v) => _set(context, ref, {'discoverable': v},
              v ? 'Travellers going your way can now find you' : 'You are hidden from matches'),
          title: const Text('Let others going the same way find me'),
          subtitle: const Text('Only your name, place and dates. Nothing is shared without your OK.'),
        ),
        const SizedBox(height: 6),
        SafarActionTile(
          icon: Icons.public,
          label: 'Open this trip to travellers',
          caption: 'List it on Explore. You approve everyone who asks to join',
          onTap: () => _set(context, ref, {'trip_type': 'open'}, 'Your trip is now on Explore'),
        ),
        const SizedBox(height: 10),
        SafarActionTile(
          icon: Icons.person_add_alt_1_outlined,
          label: 'Bring a friend along',
          caption: 'Turns it into a trip with friends and shows the invite code',
          onTap: () async {
            await _set(context, ref, {'trip_type': 'friends'}, 'Now a trip with friends');
            if (context.mounted) await showInviteSheet(context, id);
          },
        ),
      ],
    ]);
  }
}

class _SpendSection extends ConsumerWidget {
  const _SpendSection({required this.trip});
  final Json trip;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = trip['id'] as String;
    final b = ref.watch(balancesProvider(id)).valueOrNull;
    final checklist = _over(trip)?const <Json>[]:ref.watch(checklistProvider(id)).valueOrNull ?? const <Json>[];
    final done = checklist.where((i) => i['done'] == true).length;
    final transfers = ((b?['transfers'] as List?) ?? const []).length;
    final planned = b?['planned_budget'] as num?;
    final total = b?['total'] as num? ?? 0;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Expanded(
          child: StatTile(
            label: 'Spent',
            value: money(total),
            hint: planned == null || planned == 0 ? (isSolo(trip) ? 'So far' : 'Shared costs') : 'of ${money(planned)} planned',
            icon: Icons.payments_outlined,
            onTap: () => context.push('/trip/$id/expenses'),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: isSolo(trip)
              ? StatTile(
                  label: 'Left',
                  value: planned == null || planned == 0 ? '—' : money((planned - total).clamp(0, double.infinity)),
                  hint: planned == null || planned == 0 ? (_over(trip)?'No budget set':'Set a budget in the plan') : 'of your budget',
                  icon: Icons.savings_outlined,
                  onTap: () => context.push('/trip/$id/expenses'),
                )
              : StatTile(
            label: 'Your share',
            value: money(b?['my_share'] as num? ?? 0),
            hint: transfers == 0 ? 'All settled' : '$transfers to settle',
            icon: Icons.person_outline,
            onTap: () => context.push('/trip/$id/expenses'),
          ),
        ),
      ]),
      const SizedBox(height: 14),
      SafarActionTile(
        icon: Icons.account_balance_wallet_outlined,
        label: isSolo(trip) ? 'My expenses' : 'Expenses & settle up',
        caption: isSolo(trip) ? 'Track what you spend, CSV export' : 'Who paid, who owes whom, CSV export',
        trailing: transfers > 0 ? StatusChip('$transfers due', tone: ChipTone.ember) : null,
        onTap: () => context.push('/trip/$id/expenses'),
      ),
      const SizedBox(height: 10),
      if(!_over(trip))SafarActionTile(
        icon: Icons.checklist_rounded,
        label: 'Checklist',
        caption: checklist.isEmpty ? 'Packing, bookings and to-dos, with AI suggestions' : '$done of ${checklist.length} done',
        onTap: () => context.push('/trip/$id/checklist'),
      ),
    ]);
  }
}

// ---------------------------------------------------------------- settings

class _TripSettingsSheet extends ConsumerStatefulWidget {
  const _TripSettingsSheet({required this.trip});
  final Json trip;

  @override
  ConsumerState<_TripSettingsSheet> createState() => _TripSettingsSheetState();
}

class _TripSettingsSheetState extends ConsumerState<_TripSettingsSheet> {
  late final _title = TextEditingController(text: '${widget.trip['title']}');
  late final _description = TextEditingController(text: '${widget.trip['description'] ?? ''}');
  late String _type = TripType.of(widget.trip['trip_type']).key;
  late bool _discoverable = widget.trip['discoverable'] == true;
  late int _max = (widget.trip['max_members'] as int?) ?? 6;
  bool _saving = false;

  @override
  void dispose() {
    _title.dispose();
    _description.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      await ref.read(apiProvider).patch('/trips/${widget.trip['id']}', data: {
        'title': _title.text.trim(),
        'description': _description.text.trim(),
        'trip_type': _type,
        'is_public': _type == 'open',
        'discoverable': _discoverable,
        'max_members': _type == 'solo' ? 1 : (_max < 2 ? 6 : _max),
      });
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        toast(context, e.toString(), error: true);
        setState(() => _saving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const SafarSheetHeader(title: 'Trip settings', subtitle: 'Visible to everyone in the trip.'),
          TextField(controller: _title, decoration: const InputDecoration(labelText: 'Trip name')),
          const SizedBox(height: 6),
          const SizedBox(height: 4),
          const Eyebrow('Trip type'),
          const SizedBox(height: 8),
          TripTypePicker(
            value: _type,
            onChanged: (v) => setState(() {
              _type = v;
              if (v != 'solo' && _max < 2) _max = 6;
            }),
          ),
          if (_type != 'open')
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _discoverable,
              onChanged: (v) => setState(() => _discoverable = v),
              title: Text(_type == 'solo' ? 'Find travel buddies going the same way' : 'Let travellers going the same way find me'),
              subtitle: const Text('Not listed on Explore. People with overlapping trips see your name and dates, and you can invite them.'),
            ),
          if (_type != 'solo')
            Row(children: [
              const Expanded(child: Text('Max people')),
              IconButton(onPressed: _max > 2 ? () => setState(() => _max--) : null, icon: const Icon(Icons.remove_circle_outline)),
              Text('$_max', style: context.texts.titleMedium),
              IconButton(onPressed: _max < 30 ? () => setState(() => _max++) : null, icon: const Icon(Icons.add_circle_outline)),
            ]),
          const SizedBox(height: 6),
          TextField(
            controller: _description,
            maxLines: 3,
            decoration: const InputDecoration(labelText: 'Description for travellers', hintText: 'Who are you looking for?'),
          ),
          const SizedBox(height: 16),
          FilledButton(onPressed: _saving ? null : _save, child: Text(_saving ? 'Saving…' : 'Save')),
        ]),
      );
}

// ---------------------------------------------------------------- public preview

/// What a non-member sees for an open trip: host, plan preview and "Request to join".
class _PublicPreview extends ConsumerWidget {
  const _PublicPreview({required this.trip});
  final Json trip;

  Future<void> _request(BuildContext context, WidgetRef ref) async {
    final message = await askText(
      context,
      title: 'Ask to join',
      subtitle: 'Say hi to ${trip['host']['name']}: who you are and why this trip.',
      hint: 'Hi! I\'m…',
      action: 'Send request',
      maxLines: 5,
    );
    if (message == null || !context.mounted) return;
    try {
      await ref.read(apiProvider).post('/trips/${trip['id']}/join-requests', data: {'message': message});
      ref.invalidate(tripProvider(trip['id'] as String));
      ref.invalidate(exploreProvider);
      ref.invalidate(myRequestsProvider);
      if (context.mounted) toast(context, 'Request sent! Track it in Profile → My join requests.');
    } catch (e) {
      if (context.mounted) toast(context, e.toString(), error: true);
    }
  }

  Future<void> _report(BuildContext context, WidgetRef ref) async {
    try {
      await ref.read(apiProvider).post('/users/${trip['host']['id']}/report', data: {'reason': 'Reported from trip ${trip['id']}'});
      if (context.mounted) toast(context, 'Thanks, the host has been reported.');
    } catch (e) {
      if (context.mounted) toast(context, e.toString(), error: true);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.safar;
    final plan = trip['plan'] as Map?;
    final host = Json.from(trip['host'] as Map);
    final status = trip['my_request_status'] as String?;
    final interests = (host['interests'] as List?)?.cast<String>() ?? const [];
    final seats = trip['seats_left'] as int? ?? 0;
    return Scaffold(
      appBar: AppBar(leading: const SafarBackButton(), title: const Text('Open trip'), actions: [
        PopupMenuButton<String>(
          onSelected: (_) => _report(context, ref),
          itemBuilder: (_) => const [PopupMenuItem(value: 'report', child: Text('Report host'))],
        ),
      ]),
      body: ThreeUiBackdrop(
        intensity: ThreeUiBackdropIntensity.subtle,
        child: ListView(padding: const EdgeInsets.fromLTRB(18, 4, 18, 28), children: [
        HeroPanel(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if ('${trip['cover_url'] ?? ''}'.isNotEmpty) ...[
              TripCover(trip: trip, height: 170),
              const SizedBox(height: 14),
            ],
            Row(children: [
              Expanded(child: Eyebrow('${trip['destination']}', color: palette.ember, maxLines: 1)),
              StatusChip('$seats seats left', tone: ChipTone.ember, icon: Icons.event_seat_outlined),
            ]),
            const SizedBox(height: 8),
            Text('${trip['title']}', style: context.texts.headlineLarge),
            const SizedBox(height: 6),
            Text('${dateRange(trip['start_date'], trip['end_date'])} · ${trip['member_count']}/${trip['max_members']} going',
                style: context.texts.bodySmall),
            if ('${trip['description'] ?? ''}'.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text('"${trip['description']}"', style: context.texts.bodyMedium?.copyWith(fontStyle: FontStyle.italic)),
            ],
          ]),
        ),
        const SizedBox(height: 14),
        SafarCard(
          padding: const EdgeInsets.all(14),
          radius: 18,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              SafarAvatar(name: '${host['name']}', size: 44, highlight: true),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Eyebrow('Your host'),
                  Text('${host['name']}', style: context.texts.titleMedium),
                  if ('${host['home_city'] ?? ''}'.isNotEmpty) Text('From ${host['home_city']}', style: context.texts.bodySmall),
                ]),
              ),
            ]),
            if ('${host['bio'] ?? ''}'.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text('${host['bio']}', style: context.texts.bodySmall?.copyWith(color: palette.ink)),
            ],
            if (interests.isNotEmpty) ...[
              const SizedBox(height: 10),
              Wrap(spacing: 6, runSpacing: 6, children: [for (final s in interests) StatusChip(s, tone: ChipTone.jade)]),
            ],
          ]),
        ),
        const SizedBox(height: 18),
        if (plan == null)
          const SafarEmpty(icon: Icons.map_outlined, title: 'No plan yet', message: 'The host hasn\'t added a plan.')
        else ...[
          const SectionHeader(eyebrow: 'Preview', title: 'The plan'),
          SafarActionTile(
            icon: Icons.calendar_month_outlined,
            label: '${(plan['days'] as List?)?.length ?? 0}-day plan',
            caption: '${plan['summary'] ?? ''}',
            onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
              builder: (_) => Scaffold(
                appBar: AppBar(title: Text('${trip['title']}')),
                body: PlanView(plan: Json.from(plan), bottomPadding: 32),
              ),
            )),
          ),
        ],
        const SizedBox(height: 14),
        if(!_over(trip))const InfoBanner(
          text: 'The host approves every request. Only members can see the trip\'s photos.',
          icon: Icons.shield_outlined,
        ),
      ])),
      bottomNavigationBar: _over(trip)?null:SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 12),
          child: status == 'pending'
              ? const ThreeGlassButton(expand: true, onPressed: null, label: 'Request sent · waiting for host')
              : status == 'declined'
                  ? const ThreeGlassButton(expand: true, onPressed: null, label: 'The host declined your request')
                  : ThreeGradientPillButton(
                      expand: true,
                      onPressed: seats > 0 ? () => _request(context, ref) : null,
                      icon: Icons.waving_hand_outlined,
                      label: seats > 0 ? 'Request to join' : 'Trip is full',
                    ),
        ),
      ),
    );
  }
}
