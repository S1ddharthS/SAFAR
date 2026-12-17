import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/api.dart';
import '../../core/data.dart';
import '../../core/widgets.dart';
import '../trip/face_match_sheet.dart';

/// A trip is a memory once the host ended it (or it auto-ended), or its dates are over.
bool tripIsOver(Json t) {
  if (t['is_over'] == true || t['status'] == 'ended') return true;
  if (t['status'] == 'live') return false;
  final now = DateTime.now();
  final end = parseDate(t['end_date']) ?? parseDate(t['start_date']);
  return end != null && end.isBefore(DateTime(now.year, now.month, now.day));
}

/// Splits trips into (upcoming, memories). Live trips come first, then soonest.
(List<Json>, List<Json>) splitTrips(List<Json> list) {
  final upcoming = <Json>[];
  final past = <Json>[];
  for (final t in list) {
    (tripIsOver(t) ? past : upcoming).add(t);
  }
  int byStart(Json a, Json b) =>
      (parseDate(a['start_date']) ?? DateTime(2100)).compareTo(parseDate(b['start_date']) ?? DateTime(2100));
  upcoming.sort((a, b) {
    final live = (b['status'] == 'live' ? 1 : 0) - (a['status'] == 'live' ? 1 : 0);
    return live != 0 ? live : byStart(a, b);
  });
  int byEnd(Json a, Json b) => (serverDate(b['ended_at']) ?? parseDate(b['end_date']) ?? DateTime(1900))
      .compareTo(serverDate(a['ended_at']) ?? parseDate(a['end_date']) ?? DateTime(1900));
  past.sort(byEnd);
  return (upcoming, past);
}

DateTime? serverDate(dynamic iso) =>
    iso is String && iso.isNotEmpty ? DateTime.tryParse(iso.endsWith('Z') || iso.contains('+') ? iso : '${iso}Z') : null;

Future<void> joinWithCode(BuildContext context, WidgetRef ref) async {
  final code = await askText(
    context,
    title: 'Join a friend\'s trip',
    subtitle: 'Enter the 6-letter invite code your friend shared.',
    hint: 'e.g. K7P2QX',
    action: 'Join trip',
    maxLines: 1,
    capitalization: TextCapitalization.characters,
  );
  if (code == null || code.isEmpty || !context.mounted) return;
  final clean = code.replaceAll(RegExp(r'[^A-Za-z0-9]'), '').toUpperCase();
  Map preview;
  try {
    preview = await ref.read(apiProvider).get('/invites/$clean') as Map;
  } catch (e) {
    if (context.mounted) toast(context, e.toString(), error: true);
    return;
  }
  if (!context.mounted) return;
  if (preview['my_role'] != null) {
    context.push('/trip/${preview['id']}');
    return;
  }
  final ok = await showSafarSheet<bool>(
    context,
    builder: (c) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const SafarSheetHeader(title: 'Join this trip?'),
      TripCard(trip: Map<String, dynamic>.from(preview), onTap: () {}),
      const SizedBox(height: 16),
      FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Join trip')),
      TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
    ]),
  );
  if (ok != true || !context.mounted) return;
  try {
    final trip = await ref.read(apiProvider).post('/invites/$clean/accept') as Map;
    ref.invalidate(myTripsProvider);
    if (!context.mounted) return;
    final tripId = '${trip['id']}';
    final tripTitle = '${trip['title'] ?? 'this trip'}';
    await showJoinAlbumPrivacySheet(context, ref, tripId: tripId, tripTitle: tripTitle);
    if (context.mounted) context.push('/trip/$tripId');
  } catch (e) {
    if (context.mounted) toast(context, e.toString(), error: true);
  }
}

enum _Filter { upcoming, past, hosting }

class MyTripsScreen extends ConsumerStatefulWidget {
  const MyTripsScreen({super.key});

  @override
  ConsumerState<MyTripsScreen> createState() => _MyTripsScreenState();
}

class _MyTripsScreenState extends ConsumerState<MyTripsScreen> {
  _Filter _filter = _Filter.upcoming;

  @override
  Widget build(BuildContext context) {
    final trips = ref.watch(myTripsProvider);
    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        title: const Text('Trips'),
        actions: [
          if(_filter!=_Filter.past) IconButton(
            tooltip: 'Join with code',
            onPressed: () => joinWithCode(context, ref),
            icon: const Icon(Icons.vpn_key_outlined),
          ),
          IconButton(
            tooltip: 'Plan a new trip',
            onPressed: () => context.go('/plan'),
            icon: const Icon(Icons.add_rounded),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () => ref.refresh(myTripsProvider.future),
        child: AsyncView(
          value: trips,
          onRetry: () => ref.invalidate(myTripsProvider),
          builder: (list) {
            final (upcoming, past) = splitTrips(list);
            final hosting = list.where((t) => t['my_role'] == 'owner').toList();
            final shown = switch (_filter) {
              _Filter.upcoming => upcoming,
              _Filter.past => past,
              _Filter.hosting => hosting,
            };
            return ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(18, 4, 18, 108),
              children: [
                SafarSegmentedBar<_Filter>(
                  selected: _filter,
                  onSelected: (f) => setState(() => _filter = f),
                  items: [
                    SafarTabItem(value: _Filter.upcoming, label: 'Upcoming (${upcoming.length})', icon: Icons.flight_takeoff),
                    SafarTabItem(value: _Filter.past, label: 'Memories (${past.length})', icon: Icons.auto_stories_outlined),
                    SafarTabItem(value: _Filter.hosting, label: 'Hosting (${hosting.length})', icon: Icons.star_outline),
                  ],
                ),
                const SizedBox(height: 16),
                if(shown.isEmpty&&_filter==_Filter.past)
                  const SafarEmpty(icon:Icons.auto_stories_outlined,title:'No memories yet',message:'Completed trips appear here.')
                else if (shown.isEmpty)
                  SafarEmpty(
                    icon: Icons.luggage_outlined,
                    title: list.isEmpty ? 'No trips yet' : 'Nothing here',
                    message: list.isEmpty
                        ? 'Plan a trip with AI, join an open trip, or enter a friend\'s invite code.'
                        : 'Trips you ${_filter == _Filter.hosting ? 'host' : 'have'} will show up here.',
                    action: ThreeGradientPillButton(
                      onPressed: () => context.go('/plan'),
                      icon: Icons.auto_awesome,
                      label: 'Plan with AI',
                    ),
                  )
                else
                  for (final t in shown)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: TripRow(trip: t, onTap: () => context.push('/trip/${t['id']}')),
                    ),
                const SizedBox(height: 8),
                if(_filter!=_Filter.past) SafarActionTile(
                  icon: Icons.vpn_key_outlined,
                  label: 'Have an invite code?',
                  caption: 'Join a friend\'s trip in one tap',
                  onTap: () => joinWithCode(context, ref),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
