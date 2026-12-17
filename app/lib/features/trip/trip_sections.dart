import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/data.dart';
import '../../core/travel_sync.dart';
import '../../core/widgets.dart';
import 'album_tab.dart';
import 'people_tab.dart';
import 'photos_tab.dart';
import 'plan_tab.dart';

/// Full screen for one part of a trip, opened from the trip workspace.
class _TripSectionScaffold extends ConsumerWidget {
  const _TripSectionScaffold({required this.tripId, required this.title, required this.builder});
  final String tripId;
  final String title;
  final Widget Function(Json trip) builder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final trip = ref.watch(tripProvider(tripId));
    final tripData = trip.valueOrNull;
    ref.listen(updatesProvider(tripId),(_,event){if(event.hasValue)ref.invalidate(tripProvider(tripId));});
    return Scaffold(
      appBar: AppBar(
        leading: SafarBackButton(fallback: '/trip/$tripId'),
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title),
          if (tripData != null)
            Text('${tripData['title']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: context.texts.bodySmall),
        ]),
      ),
      body: AsyncView(
        value: trip,
        onRetry: () => ref.invalidate(tripProvider(tripId)),
        builder: (t) => t['my_role'] == null
            ? const SafarEmpty(icon: Icons.lock_outline, title: 'Members only', message: 'Join this trip to see this.')
            : builder(t),
      ),
    );
  }
}

class TripPlanScreen extends StatelessWidget {
  const TripPlanScreen({super.key, required this.tripId});
  final String tripId;

  @override
  Widget build(BuildContext context) =>
      _TripSectionScaffold(tripId: tripId, title: 'Plan', builder: (t) => PlanTab(trip: t));
}

class TripPeopleScreen extends StatelessWidget {
  const TripPeopleScreen({super.key, required this.tripId});
  final String tripId;

  @override
  Widget build(BuildContext context) =>
      _TripSectionScaffold(tripId: tripId, title: 'Travellers', builder: (t) => PeopleTab(trip: t));
}

class TripPhotosScreen extends StatelessWidget {
  const TripPhotosScreen({super.key, required this.tripId});
  final String tripId;

  @override
  Widget build(BuildContext context) =>
      _TripSectionScaffold(tripId: tripId, title: 'Photos', builder: (t) => PhotosTab(trip: t));
}

class TripAlbumsScreen extends StatelessWidget {
  const TripAlbumsScreen({super.key, required this.tripId});
  final String tripId;

  @override
  Widget build(BuildContext context) =>
      _TripSectionScaffold(tripId: tripId, title: 'AI albums', builder: (t) => AlbumTab(trip: t));
}
