import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/api.dart';
import '../../core/data.dart';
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
      ref.invalidate(myRequestsProvider);
      if (context.mounted) toast(context, approve ? 'Added to the trip' : 'Request declined');
    } catch (e) {
      if (context.mounted) toast(context, e.toString(), error: true);
    }
  }

  Future<void> _invite(BuildContext context, WidgetRef ref, Json match) async {
    final host = Json.from((match['host'] as Map?) ?? const {});
    final message = await askText(
      context,
      title: 'Invite ${host['name'] ?? 'them'}',
      subtitle: 'They\'ll get a notification and can join ${trip['title']} with one tap.',
      hint: 'Hi! We\'re in ${trip['destination']} the same days, want to join us?',
      action: 'Send invite',
    );
    if (message == null || !context.mounted) return;
    try {
      await ref.read(apiProvider).post('/trips/$_id/invitations', data: {'user_id': match['host_id'] ?? host['id'], 'message': message});
      if (context.mounted) toast(context, 'Invite sent to ${host['name']}');
    } catch (e) {
      if (context.mounted) toast(context, e.toString(), error: true);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.safar;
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
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(18, 8, 18, 40),
        children: [
          SectionHeader(
            eyebrow: 'Travellers',
            title: '${members.length} of ${trip['max_members']} going',
            action: 'Invite',
            onAction: () => shareInvite(context, ref, _id),
          ),
          SafarCard(
            padding: EdgeInsets.zero,
            child: Column(children: [
              for (var i = 0; i < members.length; i++) ...[
                if (i > 0) const Divider(height: 1),
                ListTile(
                  leading: SafarAvatar(name: '${members[i]['name']}', size: 38, highlight: members[i]['role'] == 'owner'),
                  title: Text('${members[i]['name']}', style: context.texts.titleSmall),
                  subtitle: Text(
                    [
                      if ('${members[i]['home_city'] ?? ''}'.isNotEmpty) '${members[i]['home_city']}',
                      ...((members[i]['interests'] as List?) ?? const []).take(3).map((e) => '$e'),
                    ].join(' · '),
                    style: context.texts.bodySmall,
                  ),
                  trailing: members[i]['role'] == 'owner'
                      ? const StatusChip('Host', tone: ChipTone.ember, icon: Icons.star_rounded)
                      : null,
                ),
              ],
            ]),
          ),
          if (trip['is_public'] != true && isOwner) ...[
            const SizedBox(height: 12),
            const InfoBanner(
              text: 'Want more people? Make it an Open trip from ⋮ → Trip settings, and travellers on Explore can ask to join.',
              icon: Icons.public,
              tone: ChipTone.jade,
            ),
          ],
          if (requests != null) ...[
            const SizedBox(height: 22),
            const SectionHeader(eyebrow: 'Waiting for you', title: 'Join requests'),
            requests.when(
              loading: () => const SkeletonBox(height: 80, radius: 18),
              error: (e, _) => InfoBanner(text: '$e', tone: ChipTone.rose),
              data: (list) {
                final pending = list.where((r) => r['status'] == 'pending').toList();
                if (pending.isEmpty) {
                  return Text('No pending requests.', style: context.texts.bodySmall);
                }
                return Column(children: [
                  for (final r in pending)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: SafarCard(
                        padding: const EdgeInsets.all(14),
                        radius: 18,
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Row(children: [
                            SafarAvatar(name: '${r['user']['name']}', size: 40),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Text('${r['user']['name']}', style: context.texts.titleSmall),
                                Text('${r['user']['home_city'] ?? ''}', style: context.texts.bodySmall),
                              ]),
                            ),
                          ]),
                          if ('${r['message']}'.isNotEmpty) ...[
                            const SizedBox(height: 10),
                            Text('"${r['message']}"', style: context.texts.bodyMedium?.copyWith(fontStyle: FontStyle.italic)),
                          ],
                          if ('${r['user']['bio'] ?? ''}'.isNotEmpty) ...[
                            const SizedBox(height: 4),
                            Text('${r['user']['bio']}', style: context.texts.bodySmall),
                          ],
                          const SizedBox(height: 12),
                          Row(children: [
                            Expanded(
                              child: OutlinedButton(
                                onPressed: () => _decide(context, ref, r['id'] as String, false),
                                child: const Text('Decline'),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: FilledButton(
                                onPressed: () => _decide(context, ref, r['id'] as String, true),
                                child: const Text('Approve'),
                              ),
                            ),
                          ]),
                        ]),
                      ),
                    ),
                ]);
              },
            ),
          ],
          const SizedBox(height: 22),
          const SectionHeader(eyebrow: 'Matches', title: 'Travellers going your way'),
          Text(
            'Trips to ${trip['destination']} on overlapping dates. Join an open trip, or invite them to yours.',
            style: context.texts.bodySmall,
          ),
          const SizedBox(height: 12),
          matches.when(
            loading: () => const SkeletonBox(height: 120, radius: 22),
            error: (e, _) => InfoBanner(text: '$e', tone: ChipTone.rose),
            data: (list) => list.isEmpty
                ? SafarCard(
                    padding: const EdgeInsets.all(14),
                    radius: 18,
                    child: Row(children: [
                      IconBox(Icons.connect_without_contact, color: palette.muted, background: palette.raised),
                      const SizedBox(width: 12),
                      Expanded(child: Text('No matching trips yet. Check back later!', style: context.texts.bodySmall)),
                    ]),
                  )
                : Column(children: [
                    for (final m in list)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: TripCard(
                          trip: m,
                          onTap: () => m['joinable'] == false
                              ? toast(context, 'This traveller keeps their trip private. Invite them to yours instead.')
                              : context.push('/trip/${m['id']}'),
                          footer: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                            Wrap(spacing: 6, runSpacing: 6, children: [
                              if ((m['overlap_days'] as int? ?? 0) > 0)
                                StatusChip('${m['overlap_days']} days overlap', tone: ChipTone.ember, icon: Icons.event_available),
                              for (final s in (m['shared_interests'] as List? ?? const []))
                                StatusChip('$s', tone: ChipTone.jade, icon: Icons.favorite_border),
                            ]),
                            const SizedBox(height: 10),
                            OutlinedButton.icon(
                              onPressed: () => _invite(context, ref, m),
                              icon: const Icon(Icons.person_add_alt_1_outlined, size: 17),
                              label: Text('Invite ${'${(m['host'] as Map?)?['name'] ?? 'host'}'.split(' ').first} to my trip'),
                            ),
                          ]),
                        ),
                      ),
                  ]),
          ),
        ],
      ),
    );
  }
}
