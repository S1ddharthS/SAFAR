import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/api.dart';
import '../../core/data.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import 'trip_screen.dart' show shareInvite;

class PeopleTab extends ConsumerWidget {
  const PeopleTab({super.key, required this.trip});
  final Json trip;

  String get _id => trip['id'] as String;

  Future<void> _decide(BuildContext context, WidgetRef ref, String requestId, bool approve) async {
    try {
      await ref.read(apiProvider).post('/join-requests/$requestId/${approve ? 'approve' : 'decline'}');
      ref.invalidate(joinRequestsProvider(_id));
      ref.invalidate(tripProvider(_id));
      if (context.mounted) toast(context, approve ? 'Added to the trip 🎉' : 'Request declined');
    } catch (e) {
      if (context.mounted) toast(context, e.toString(), error: true);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isOwner = trip['my_role'] == 'owner';
    final members = ((trip['members'] as List?) ?? const []).map((e) => Json.from(e as Map)).toList();
    final matches = ref.watch(matchesProvider(_id));
    final requests = isOwner ? ref.watch(joinRequestsProvider(_id)) : null;

    return RefreshIndicator(
      onRefresh: () async {
        ref.invalidate(tripProvider(_id));
        ref.invalidate(matchesProvider(_id));
        if (isOwner) ref.invalidate(joinRequestsProvider(_id));
      },
      child: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 40), children: [
        SectionTitle(
          'Travellers (${members.length}/${trip['max_members']})',
          trailing: TextButton.icon(
            onPressed: () => shareInvite(context, ref, _id),
            icon: const Icon(Icons.person_add_alt_1, size: 18),
            label: const Text('Invite'),
          ),
        ),
        for (final m in members)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Avatar('${m['name']}'),
            title: Text('${m['name']}', style: const TextStyle(fontWeight: FontWeight.w600)),
            subtitle: Text([
              if ('${m['home_city']}'.isNotEmpty) '${m['home_city']}',
              ...((m['interests'] as List?) ?? const []).take(3).map((e) => '$e'),
            ].join(' · ')),
            trailing: m['role'] == 'owner' ? const Pill('Host', icon: Icons.star_rounded, color: SafarColors.coral) : null,
          ),
        if (trip['is_public'] != true && isOwner)
          Card(
            color: const Color(0xFFEFF7F5),
            child: const Padding(
              padding: EdgeInsets.all(12),
              child: Row(children: [
                Icon(Icons.public, color: SafarColors.teal),
                SizedBox(width: 10),
                Expanded(child: Text('Want more people? Make it an Open trip from ⋮ → Trip settings, and travellers on Explore can ask to join.')),
              ]),
            ),
          ),
        if (requests != null) ...[
          const SectionTitle('Join requests'),
          requests.when(
            loading: () => const LinearProgressIndicator(),
            error: (e, _) => Text('$e'),
            data: (list) {
              final pending = list.where((r) => r['status'] == 'pending').toList();
              if (pending.isEmpty) {
                return const Text('No pending requests.', style: TextStyle(color: SafarColors.muted));
              }
              return Column(children: [
                for (final r in pending)
                  Card(
                    margin: const EdgeInsets.only(bottom: 8),
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Row(children: [
                          Avatar('${r['user']['name']}'),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text('${r['user']['name']}', style: const TextStyle(fontWeight: FontWeight.w700)),
                              Text('${r['user']['home_city']}', style: const TextStyle(color: SafarColors.muted, fontSize: 13)),
                            ]),
                          ),
                        ]),
                        if ('${r['message']}'.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          Text('"${r['message']}"', style: const TextStyle(fontStyle: FontStyle.italic)),
                        ],
                        if ('${r['user']['bio']}'.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text('${r['user']['bio']}', style: const TextStyle(color: SafarColors.muted, fontSize: 13)),
                        ],
                        const SizedBox(height: 10),
                        Row(children: [
                          Expanded(child: OutlinedButton(onPressed: () => _decide(context, ref, r['id'] as String, false), child: const Text('Decline'))),
                          const SizedBox(width: 10),
                          Expanded(child: FilledButton(onPressed: () => _decide(context, ref, r['id'] as String, true), child: const Text('Approve'))),
                        ]),
                      ]),
                    ),
                  ),
              ]);
            },
          ),
        ],
        const SectionTitle('Travellers going your way'),
        Text(
          'Open trips to ${trip['destination']} on overlapping dates. Meet up, share a cab, or join them.',
          style: const TextStyle(color: SafarColors.muted),
        ),
        const SizedBox(height: 10),
        matches.when(
          loading: () => const LinearProgressIndicator(),
          error: (e, _) => Text('$e'),
          data: (list) => list.isEmpty
              ? const Padding(
                  padding: EdgeInsets.symmetric(vertical: 12),
                  child: Text('No matching trips yet. Check back later!', style: TextStyle(color: SafarColors.muted)),
                )
              : Column(children: [
                  for (final m in list)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: TripCard(
                        trip: m,
                        onTap: () => context.push('/trip/${m['id']}'),
                        footer: Wrap(spacing: 6, runSpacing: 6, children: [
                          if ((m['overlap_days'] as int? ?? 0) > 0)
                            Pill('${m['overlap_days']} days overlap', icon: Icons.event_available, color: SafarColors.coral),
                          for (final s in (m['shared_interests'] as List? ?? const []))
                            Pill('$s', icon: Icons.favorite_border, color: Colors.pink),
                        ]),
                      ),
                    ),
                ]),
        ),
      ]),
    );
  }
}
