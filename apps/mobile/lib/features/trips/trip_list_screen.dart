import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/models/trip.dart';
import '../../core/providers.dart';
import '../../core/theme/safar_theme.dart';
import '../../core/utils/format.dart';
import '../../core/widgets/safar_widgets.dart';

class TripListScreen extends ConsumerStatefulWidget {
  const TripListScreen({super.key});

  @override
  ConsumerState<TripListScreen> createState() => _TripListScreenState();
}

class _TripListScreenState extends ConsumerState<TripListScreen> {
  String _filter = 'all';

  Future<void> _refresh() async {
    ref.invalidate(tripsProvider);
    try {
      await ref.read(tripsProvider.future);
    } on Object {
      // Handled by AsyncView.
    }
  }

  @override
  Widget build(BuildContext context) {
    final trips = ref.watch(tripsProvider);
    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => context.push('/trips/new'),
        icon: const Icon(Icons.add),
        label: const Text('New trip'),
      ),
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          onRefresh: _refresh,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 96),
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Eyebrow('Journeys'),
                        const SizedBox(height: 4),
                        Text('Your Trips', style: context.texts.displaySmall),
                      ],
                    ),
                  ),
                  if (trips.valueOrNull != null)
                    StatusChip(
                      '${trips.valueOrNull!.length} total',
                      tone: ChipTone.ember,
                    ),
                ],
              ),
              const SizedBox(height: 14),
              AsyncView(
                value: trips,
                onRetry: () => ref.invalidate(tripsProvider),
                builder: (items) {
                  if (items.isEmpty) {
                    return SafarEmpty(
                      title: 'No trips yet',
                      message:
                          'Start with dates and a destination. Plan solo or invite friends anytime.',
                      icon: Icons.luggage_outlined,
                      action: FilledButton(
                        onPressed: () => context.push('/trips/new'),
                        child: const Text('Create your first trip'),
                      ),
                    );
                  }
                  final filtered = switch (_filter) {
                    'active' => items
                        .where((trip) => trip.status != 'completed')
                        .toList(),
                    'group' => items.where((trip) => trip.isGroup).toList(),
                    'solo' => items.where((trip) => trip.isSolo).toList(),
                    'past' => items
                        .where((trip) => trip.status == 'completed')
                        .toList(),
                    _ => [...items],
                  }..sort((a, b) => a.startDate.compareTo(b.startDate));
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SafarSegmentedBar<String>(
                        selected: _filter,
                        onSelected: (value) => setState(() => _filter = value),
                        items: const [
                          SafarTabItem(value: 'all', label: 'All'),
                          SafarTabItem(value: 'active', label: 'Active'),
                          SafarTabItem(
                            value: 'group',
                            label: 'Group',
                            icon: Icons.group_outlined,
                          ),
                          SafarTabItem(
                            value: 'solo',
                            label: 'Solo',
                            icon: Icons.person_outline,
                          ),
                          SafarTabItem(value: 'past', label: 'Completed'),
                        ],
                      ),
                      const SizedBox(height: 14),
                      if (filtered.isEmpty)
                        const SafarEmpty(
                          title: 'No matching trips',
                          message: 'Switch the filter above to see your other trips.',
                          icon: Icons.filter_alt_off_outlined,
                        )
                      else
                        for (final trip in filtered)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                            child: _TripCard(trip: trip),
                          ),
                    ],
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TripCard extends StatelessWidget {
  const _TripCard({required this.trip});

  final Trip trip;

  @override
  Widget build(BuildContext context) {
    final palette = context.safar;
    return SafarCard(
      onTap: () => context.push('/trips/${trip.id}'),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Eyebrow(
                  trip.destinationName,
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
          const SizedBox(height: 8),
          Text(trip.name, style: context.texts.headlineSmall),
          const SizedBox(height: 6),
          Text(
            trip.isSolo
                ? '${trip.dateRangeLabel} · ${trip.dayCount} days · Solo journey'
                : '${trip.dateRangeLabel} · ${trip.dayCount} days',
            style: context.texts.bodySmall,
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: palette.raised,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                Icon(
                  trip.isSolo ? Icons.person_outline : Icons.group_outlined,
                  size: 16,
                  color: palette.muted,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    trip.isSolo
                        ? 'Personal itinerary'
                        : '${trip.memberCount} travellers',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.texts.labelSmall?.copyWith(color: palette.ink),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  trip.isOwner ? 'Organizer' : titleCase(trip.myRole),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.texts.labelSmall,
                ),
                const SizedBox(width: 4),
                Icon(Icons.chevron_right, size: 17, color: palette.faint),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
