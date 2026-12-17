import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api.dart';
import '../../core/data.dart';
import '../../core/device.dart';
import '../../core/widgets.dart';
import '../planner/plan_view.dart';

/// Ask AI for a plan change as a group proposal (or apply directly when solo).
Future<bool> proposePlanChange(BuildContext context, WidgetRef ref, Json trip, {String? instruction, Json? plan}) async {
  final id = trip['id'] as String;
  final text = instruction ??
      await askText(
        context,
        title: 'What should change?',
        subtitle: ((trip['members'] as List?)?.length ?? 1) > 1
            ? 'AI rewrites the plan; the group votes before it\'s applied.'
            : 'AI rewrites the plan and keeps everything else.',
        hint: 'e.g. Make day 2 more relaxed, add a sunset spot, cheaper hotels',
        action: 'Ask AI',
      );
  if (text == null || text.length < 2 || !context.mounted) return false;
  final messenger = ScaffoldMessenger.of(context);
  final navigator = Navigator.of(context, rootNavigator: true);
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    useRootNavigator: true,
    builder: (_) => const AlertDialog(
      content: Row(children: [
        SizedBox(width: 26, height: 26, child: CircularProgressIndicator(strokeWidth: 3)),
        SizedBox(width: 16),
        Expanded(child: Text('AI is rewriting the plan…\nUsually 15–40 seconds')),
      ]),
    ),
  );
  try {
    final res = await ref.read(apiProvider).post('/trips/$id/proposals', data: {
      'instruction': text,
      if (plan != null) 'plan': plan,
    }) as Map;
    navigator.pop();
    ref.invalidate(tripProvider(id));
    ref.invalidate(proposalsProvider(id));
    ref.invalidate(myTripsProvider);
    final applied = (res['proposal'] as Map)['status'] == 'applied';
    messenger.showSnackBar(SnackBar(content: Text(applied ? 'Plan updated' : 'Proposal sent. The group can vote now.')));
    return true;
  } catch (e) {
    navigator.pop();
    messenger.showSnackBar(SnackBar(content: Text(e.toString())));
    return false;
  }
}

class ProposalsScreen extends ConsumerWidget {
  const ProposalsScreen({super.key, required this.tripId});
  final String tripId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final trip = ref.watch(tripProvider(tripId)).valueOrNull;
    if(trip?['is_over']==true||trip?['status']=='ended')return Scaffold(appBar:AppBar(leading:SafarBackButton(fallback:'/trip/$tripId'),title:const Text('Trip complete')),body:const Center(child:Text('Voting is closed for this trip.')));
    final proposals = ref.watch(proposalsProvider(tripId));
    return Scaffold(
      appBar: AppBar(leading: SafarBackButton(fallback: '/trip/$tripId'), title: const Text('Plan votes')),
      floatingActionButton: trip == null || trip['plan'] == null
          ? null
          : FloatingActionButton.extended(
              heroTag: 'propose',
              onPressed: () => proposePlanChange(context, ref, trip),
              icon: const Icon(Icons.edit_note),
              label: const Text('Propose a change'),
            ),
      body: AsyncView(
        value: proposals,
        onRetry: () => ref.invalidate(proposalsProvider(tripId)),
        builder: (list) {
          if (list.isEmpty) {
            return const SafarEmpty(
              icon: Icons.how_to_vote_outlined,
              title: 'No proposals yet',
              message: 'Ask AI to change the plan. Everyone in the trip votes, and the majority decides.',
            );
          }
          return RefreshIndicator(
            onRefresh: () async => ref.invalidate(proposalsProvider(tripId)),
            child: ListView.separated(
              padding: const EdgeInsets.fromLTRB(18, 4, 18, 100),
              itemCount: list.length,
              separatorBuilder: (_, __) => const SizedBox(height: 12),
              itemBuilder: (_, i) => ProposalCard(proposal: list[i], isOwner: trip?['my_role'] == 'owner'),
            ),
          );
        },
      ),
    );
  }
}

class ProposalCard extends ConsumerStatefulWidget {
  const ProposalCard({super.key, required this.proposal, required this.isOwner});
  final Json proposal;
  final bool isOwner;

  @override
  ConsumerState<ProposalCard> createState() => _ProposalCardState();
}

class _ProposalCardState extends ConsumerState<ProposalCard> {
  bool _busy = false;

  Json get p => widget.proposal;

  Future<void> _post(String path, Object data, String done) async {
    setState(() => _busy = true);
    try {
      final res = await ref.read(apiProvider).post(path, data: data) as Map;
      final tripId = p['trip_id'] as String;
      ref.invalidate(proposalsProvider(tripId));
      ref.invalidate(tripProvider(tripId));
      if (mounted) {
        toast(context, res['status'] == 'applied' ? 'Majority says yes: plan updated' : res['status'] == 'rejected' ? 'Proposal closed' : done);
      }
    } catch (e) {
      if (mounted) toast(context, e.toString(), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _preview() async {
    try {
      final full = await ref.read(apiProvider).get('/proposals/${p['id']}') as Map;
      if (!mounted) return;
      await Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => Scaffold(
          appBar: AppBar(title: const Text('Proposed plan')),
          body: PlanView(plan: Json.from(full['proposed_plan'] as Map), bottomPadding: 32),
        ),
      ));
    } catch (e) {
      if (mounted) toast(context, e.toString(), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.safar;
    final votes = Json.from(p['votes'] as Map);
    final status = '${p['status']}';
    final open = status == 'open';
    final myVote = p['my_vote'] as bool?;
    final changes = ((p['change_summary'] as List?) ?? const []).cast<String>();
    final yes = votes['yes'] as int? ?? 0;
    final needed = votes['needed'] as int? ?? 1;
    return SafarCard(
      padding: const EdgeInsets.all(16),
      color: open ? palette.emberSoft.withValues(alpha: 0.45) : null,
      borderColor: open ? palette.ember.withValues(alpha: 0.3) : null,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          SafarAvatar(name: '${(p['author'] as Map)['name']}', size: 28),
          const SizedBox(width: 8),
          Expanded(
            child: Text('${(p['author'] as Map)['name']} · ${timeAgo(p['created_at'])}', style: context.texts.labelSmall),
          ),
          StatusChip(
            open ? 'Voting' : status == 'applied' ? 'Applied' : 'Not accepted',
            tone: open ? ChipTone.ember : status == 'applied' ? ChipTone.jade : ChipTone.neutral,
          ),
        ]),
        const SizedBox(height: 10),
        Text('"${p['instruction']}"', style: context.texts.titleMedium),
        const SizedBox(height: 8),
        for (final c in changes.take(6))
          Padding(
            padding: const EdgeInsets.only(bottom: 3),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Padding(padding: const EdgeInsets.only(top: 6), child: Icon(Icons.circle, size: 5, color: palette.faint)),
              const SizedBox(width: 8),
              Expanded(child: Text(c, style: context.texts.bodySmall)),
            ]),
          ),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(
                value: (yes / needed).clamp(0, 1).toDouble(),
                minHeight: 6,
                backgroundColor: palette.raised,
                color: palette.jade,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Text('$yes yes · ${votes['no']} no · needs $needed', style: context.texts.labelSmall),
        ]),
        const SizedBox(height: 12),
        Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
          if (open) ...[
            FilledButton.icon(
              style: FilledButton.styleFrom(
                minimumSize: const Size(0, 38),
                backgroundColor: myVote == true ? palette.jade : null,
              ),
              onPressed: _busy || myVote == true ? null : () => _post('/proposals/${p['id']}/vote', {'yes': true}, 'Voted yes'),
              icon: const Icon(Icons.thumb_up_alt_outlined, size: 16),
              label: Text(myVote == true ? 'You voted yes' : 'Yes'),
            ),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(minimumSize: const Size(0, 38)),
              onPressed: _busy || myVote == false ? null : () => _post('/proposals/${p['id']}/vote', {'yes': false}, 'Voted no'),
              icon: const Icon(Icons.thumb_down_alt_outlined, size: 16),
              label: Text(myVote == false ? 'You voted no' : 'No'),
            ),
          ],
          TextButton(onPressed: _preview, child: const Text('Preview plan')),
          if (open && widget.isOwner)
            PopupMenuButton<bool>(
              tooltip: 'Host decides',
              onSelected: (apply) => _post('/proposals/${p['id']}/decide', {'apply': apply}, 'Done'),
              itemBuilder: (_) => const [
                PopupMenuItem(value: true, child: Text('Apply now (host)')),
                PopupMenuItem(value: false, child: Text('Close proposal')),
              ],
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: Text('Host…', style: context.texts.labelMedium?.copyWith(color: palette.muted)),
              ),
            ),
        ]),
      ]),
    );
  }
}
