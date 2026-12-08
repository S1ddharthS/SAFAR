import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/api.dart';
import '../../core/data.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';

class MyTripsScreen extends ConsumerWidget {
  const MyTripsScreen({super.key});

  Future<void> _joinWithCode(BuildContext context, WidgetRef ref) async {
    final controller = TextEditingController();
    final code = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Join a friend\'s trip'),
        content: TextField(
          controller: controller,
          autofocus: true,
          textCapitalization: TextCapitalization.characters,
          decoration: const InputDecoration(labelText: 'Invite code', hintText: 'e.g. K7P2QX'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, controller.text.trim()), child: const Text('Join')),
        ],
      ),
    );
    if (code == null || code.isEmpty || !context.mounted) return;
    try {
      final trip = await ref.read(apiProvider).post('/invites/$code/accept') as Map;
      ref.invalidate(myTripsProvider);
      if (context.mounted) context.push('/trip/${trip['id']}');
    } catch (e) {
      if (context.mounted) toast(context, e.toString(), error: true);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final trips = ref.watch(myTripsProvider);
    final name = ref.watch(sessionProvider).userName.split(' ').first;
    return Scaffold(
      appBar: AppBar(
        title: Text('Hi $name 👋'),
        actions: [
          TextButton.icon(
            onPressed: () => _joinWithCode(context, ref),
            icon: const Icon(Icons.vpn_key_outlined, size: 18),
            label: const Text('Join with code'),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () => ref.refresh(myTripsProvider.future),
        child: AsyncBody(
          value: trips,
          onRetry: () => ref.invalidate(myTripsProvider),
          data: (list) {
            if (list.isEmpty) {
              return ListView(children: [
                const SizedBox(height: 80),
                EmptyState(
                  icon: Icons.map_outlined,
                  title: 'No trips yet',
                  message: 'Tell the AI where you want to go and get a full plan in seconds, or join an open trip on Explore.',
                  action: FilledButton.icon(
                    onPressed: () => context.push('/plan'),
                    icon: const Icon(Icons.auto_awesome),
                    label: const Text('Plan my first trip'),
                  ),
                ),
              ]);
            }
            final today = DateTime.now();
            final upcoming = list.where((t) {
              final end = parseDate(t['end_date']) ?? parseDate(t['start_date']);
              return end == null || !end.isBefore(DateTime(today.year, today.month, today.day));
            }).toList();
            final past = list.where((t) => !upcoming.contains(t)).toList();
            return ListView(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
              children: [
                const _PromptBanner(),
                if (upcoming.isNotEmpty) const SectionTitle('Upcoming'),
                for (final t in upcoming) ...[
                  TripCard(trip: t, onTap: () => context.push('/trip/${t['id']}')),
                  const SizedBox(height: 12),
                ],
                if (past.isNotEmpty) const SectionTitle('Past trips'),
                for (final t in past) ...[
                  TripCard(trip: t, onTap: () => context.push('/trip/${t['id']}')),
                  const SizedBox(height: 12),
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}

class _PromptBanner extends StatelessWidget {
  const _PromptBanner();

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: () => context.push('/plan'),
        borderRadius: BorderRadius.circular(18),
        child: Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            gradient: const LinearGradient(colors: [SafarColors.teal, SafarColors.tealDark]),
          ),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Where to next?', style: displayFont(size: 22, color: Colors.white)),
                const SizedBox(height: 6),
                Text(
                  '"Plan 4 days in Kerala for 2, ₹30k, love nature and food"',
                  style: TextStyle(color: Colors.white.withValues(alpha: 0.85), fontStyle: FontStyle.italic),
                ),
              ]),
            ),
            const Icon(Icons.auto_awesome, color: Colors.white, size: 32),
          ]),
        ),
      );
}
