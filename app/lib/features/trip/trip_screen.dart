import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/api.dart';
import '../../core/data.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../planner/plan_view.dart';
import 'album_tab.dart';
import 'people_tab.dart';
import 'photos_tab.dart';
import 'plan_tab.dart';

class TripScreen extends ConsumerWidget {
  const TripScreen({super.key, required this.tripId});
  final String tripId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final trip = ref.watch(tripProvider(tripId));
    return trip.when(
      loading: () => const Scaffold(body: Center(child: CircularProgressIndicator())),
      error: (e, _) => Scaffold(
        appBar: AppBar(),
        body: EmptyState(icon: Icons.error_outline, title: 'Trip not available', message: e.toString()),
      ),
      data: (t) => t['my_role'] == null ? _PublicPreview(trip: t) : _MemberView(trip: t),
    );
  }
}

Future<void> shareInvite(BuildContext context, WidgetRef ref, String tripId) async {
  try {
    final res = await ref.read(apiProvider).post('/trips/$tripId/invites') as Map;
    await Share.share('${res['share_text']}\n\nOpen SAFAR → My trips → Join with code');
  } catch (e) {
    if (context.mounted) toast(context, e.toString(), error: true);
  }
}

class _MemberView extends ConsumerWidget {
  const _MemberView({required this.trip});
  final Json trip;

  Future<void> _editSettings(BuildContext context, WidgetRef ref) async {
    final changed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _TripSettingsSheet(trip: trip),
    );
    if (changed == true) {
      ref.invalidate(tripProvider(trip['id'] as String));
      ref.invalidate(myTripsProvider);
    }
  }

  Future<void> _leaveOrDelete(BuildContext context, WidgetRef ref, bool isOwner) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(isOwner ? 'Delete this trip?' : 'Leave this trip?'),
        content: Text(isOwner ? 'The plan, photos and albums will be deleted for everyone.' : 'You can rejoin with a new invite.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(isOwner ? 'Delete' : 'Leave')),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    final api = ref.read(apiProvider);
    try {
      if (isOwner) {
        await api.delete('/trips/${trip['id']}');
      } else {
        await api.delete('/trips/${trip['id']}/members/${ref.read(sessionProvider).userId}');
      }
      ref.invalidate(myTripsProvider);
      if (context.mounted) context.go('/');
    } catch (e) {
      if (context.mounted) toast(context, e.toString(), error: true);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isOwner = trip['my_role'] == 'owner';
    final id = trip['id'] as String;
    return DefaultTabController(
      length: 4,
      child: Scaffold(
        body: NestedScrollView(
          headerSliverBuilder: (context, _) => [
            SliverAppBar(
              pinned: true,
              expandedHeight: 210,
              foregroundColor: Colors.white,
              backgroundColor: SafarColors.tealDark,
              actions: [
                IconButton(tooltip: 'Invite friends', icon: const Icon(Icons.person_add_alt_1), onPressed: () => shareInvite(context, ref, id)),
                PopupMenuButton<String>(
                  onSelected: (v) {
                    if (v == 'settings') _editSettings(context, ref);
                    if (v == 'leave') _leaveOrDelete(context, ref, isOwner);
                  },
                  itemBuilder: (_) => [
                    if (isOwner) const PopupMenuItem(value: 'settings', child: Text('Trip settings')),
                    PopupMenuItem(value: 'leave', child: Text(isOwner ? 'Delete trip' : 'Leave trip')),
                  ],
                ),
              ],
              flexibleSpace: FlexibleSpaceBar(
                background: _TripHeader(trip: trip),
              ),
              bottom: const TabBar(
                labelColor: Colors.white,
                unselectedLabelColor: Colors.white70,
                indicatorColor: SafarColors.coral,
                tabs: [
                  Tab(text: 'Plan'),
                  Tab(text: 'People'),
                  Tab(text: 'Photos'),
                  Tab(text: 'Album'),
                ],
              ),
            ),
          ],
          body: TabBarView(children: [
            PlanTab(trip: trip),
            PeopleTab(trip: trip),
            PhotosTab(trip: trip),
            AlbumTab(trip: trip),
          ]),
        ),
      ),
    );
  }
}

class _TripHeader extends StatelessWidget {
  const _TripHeader({required this.trip});
  final Json trip;

  @override
  Widget build(BuildContext context) {
    final cover = trip['cover_url'] as String? ?? '';
    return Stack(fit: StackFit.expand, children: [
      if (cover.isNotEmpty)
        NetImage(cover)
      else
        Container(decoration: const BoxDecoration(gradient: LinearGradient(colors: [SafarColors.teal, SafarColors.tealDark]))),
      const DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Colors.black26, Colors.black54],
          ),
        ),
      ),
      Positioned(
        left: 16,
        right: 16,
        bottom: 60,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${trip['title']}', style: displayFont(size: 26, color: Colors.white), maxLines: 2),
          const SizedBox(height: 4),
          Text(
            '${trip['destination']}  ·  ${dateRange(trip['start_date'], trip['end_date'])}  ·  ${trip['member_count']} going',
            style: const TextStyle(color: Colors.white70),
          ),
        ]),
      ),
    ]);
  }
}

class _TripSettingsSheet extends ConsumerStatefulWidget {
  const _TripSettingsSheet({required this.trip});
  final Json trip;

  @override
  ConsumerState<_TripSettingsSheet> createState() => _TripSettingsSheetState();
}

class _TripSettingsSheetState extends ConsumerState<_TripSettingsSheet> {
  late final _title = TextEditingController(text: '${widget.trip['title']}');
  late final _description = TextEditingController(text: '${widget.trip['description'] ?? ''}');
  late bool _public = widget.trip['is_public'] == true;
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
        'is_public': _public,
        'max_members': _max,
      });
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) toast(context, e.toString(), error: true);
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.fromLTRB(20, 0, 20, MediaQuery.viewInsetsOf(context).bottom + 20),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Trip settings', style: displayFont(size: 22)),
          const SizedBox(height: 12),
          TextField(controller: _title, decoration: const InputDecoration(labelText: 'Trip name')),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: _public,
            onChanged: (v) => setState(() => _public = v),
            title: const Text('Open trip'),
            subtitle: const Text('Listed on Explore; travellers can request to join.'),
          ),
          Row(children: [
            const Expanded(child: Text('Max people')),
            IconButton(onPressed: _max > 1 ? () => setState(() => _max--) : null, icon: const Icon(Icons.remove)),
            Text('$_max', style: const TextStyle(fontWeight: FontWeight.w700)),
            IconButton(onPressed: _max < 30 ? () => setState(() => _max++) : null, icon: const Icon(Icons.add)),
          ]),
          TextField(controller: _description, maxLines: 3, decoration: const InputDecoration(labelText: 'Description for travellers')),
          const SizedBox(height: 14),
          FilledButton(onPressed: _saving ? null : _save, child: const Text('Save')),
        ]),
      );
}

/// What a non-member sees for an open trip: plan preview, host, and "Request to join".
class _PublicPreview extends ConsumerWidget {
  const _PublicPreview({required this.trip});
  final Json trip;

  Future<void> _request(BuildContext context, WidgetRef ref) async {
    final controller = TextEditingController();
    final message = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Ask to join'),
        content: TextField(
          controller: controller,
          maxLines: 4,
          decoration: InputDecoration(hintText: 'Say hi to ${trip['host']['name']}: who you are, why this trip…'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, controller.text), child: const Text('Send request')),
        ],
      ),
    );
    if (message == null || !context.mounted) return;
    try {
      await ref.read(apiProvider).post('/trips/${trip['id']}/join-requests', data: {'message': message});
      ref.invalidate(tripProvider(trip['id'] as String));
      ref.invalidate(exploreProvider);
      if (context.mounted) toast(context, 'Request sent! You\'ll see the answer in Profile.');
    } catch (e) {
      if (context.mounted) toast(context, e.toString(), error: true);
    }
  }

  Future<void> _report(BuildContext context, WidgetRef ref) async {
    await ref.read(apiProvider).post('/users/${trip['host']['id']}/report', data: {'reason': 'Reported from trip ${trip['id']}'});
    if (context.mounted) toast(context, 'Thanks, the host has been reported.');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final plan = trip['plan'] as Map?;
    final host = Json.from(trip['host'] as Map);
    final status = trip['my_request_status'] as String?;
    final shared = (host['interests'] as List?)?.cast<String>() ?? const [];
    return Scaffold(
      appBar: AppBar(title: Text('${trip['title']}'), actions: [
        PopupMenuButton<String>(
          onSelected: (_) => _report(context, ref),
          itemBuilder: (_) => const [PopupMenuItem(value: 'report', child: Text('Report host'))],
        ),
      ]),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Avatar('${host['name']}', radius: 22),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('Hosted by ${host['name']}', style: const TextStyle(fontWeight: FontWeight.w700)),
                      if ('${host['home_city']}'.isNotEmpty)
                        Text('From ${host['home_city']}', style: const TextStyle(color: SafarColors.muted, fontSize: 13)),
                    ]),
                  ),
                  Pill('${trip['seats_left']} seats left', color: SafarColors.coral),
                ]),
                if ('${host['bio']}'.isNotEmpty) ...[const SizedBox(height: 8), Text('${host['bio']}')],
                if ('${trip['description']}'.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text('"${trip['description']}"', style: const TextStyle(fontStyle: FontStyle.italic)),
                ],
                const SizedBox(height: 8),
                Wrap(spacing: 6, runSpacing: 6, children: [
                  Pill(dateRange(trip['start_date'], trip['end_date']), icon: Icons.calendar_today_outlined),
                  for (final s in shared) Pill(s, color: Colors.pink),
                ]),
              ]),
            ),
          ),
        ),
        Expanded(
          child: plan == null
              ? const EmptyState(icon: Icons.map_outlined, title: 'No plan yet', message: 'The host hasn\'t added a plan.')
              : PlanView(plan: Json.from(plan)),
        ),
      ]),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: status == 'pending'
              ? const FilledButton(onPressed: null, child: Text('Request sent · waiting for host'))
              : status == 'declined'
                  ? const FilledButton(onPressed: null, child: Text('The host declined your request'))
                  : FilledButton.icon(
                      onPressed: (trip['seats_left'] as int? ?? 0) > 0 ? () => _request(context, ref) : null,
                      icon: const Icon(Icons.waving_hand_outlined),
                      label: const Text('Request to join'),
                    ),
        ),
      ),
    );
  }
}
