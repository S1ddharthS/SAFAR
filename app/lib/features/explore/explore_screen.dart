import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/data.dart';
import '../../core/widgets.dart';

class ExploreScreen extends ConsumerStatefulWidget {
  const ExploreScreen({super.key});

  @override
  ConsumerState<ExploreScreen> createState() => _ExploreScreenState();
}

class _ExploreScreenState extends ConsumerState<ExploreScreen> {
  final _search = TextEditingController();

  static const _quick = ['Kerala', 'Goa', 'Manali', 'Rajasthan', 'Ladakh', 'Rishikesh'];

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _setQuery(String q) {
    _search.text = q;
    ref.read(exploreQueryProvider.notifier).state = q.trim();
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.safar;
    final trips = ref.watch(exploreProvider);
    final query = ref.watch(exploreQueryProvider);
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          onRefresh: () => ref.refresh(exploreProvider.future),
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(18, 14, 18, 0),
                sliver: SliverList.list(children: [
                  const Eyebrow('Travel together'),
                  const SizedBox(height: 6),
                  Text('Find travel buddies', style: context.texts.displaySmall),
                  const SizedBox(height: 6),
                  Text('Open trips by travellers who are happy to have company. The host approves every request.',
                      style: context.texts.bodySmall),
                  const SizedBox(height: 16),
                  TextField(
                    controller: _search,
                    textInputAction: TextInputAction.search,
                    onSubmitted: _setQuery,
                    decoration: InputDecoration(
                      hintText: 'Where do you want to go?',
                      prefixIcon: Icon(Icons.search, color: palette.muted),
                      suffixIcon: query.isEmpty
                          ? null
                          : IconButton(icon: const Icon(Icons.close), onPressed: () => _setQuery('')),
                    ),
                  ),
                  const SizedBox(height: 12),
                ]),
              ),
              SliverToBoxAdapter(
                child: SizedBox(
                  height: 40,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 18),
                    children: [
                      for (final q in _quick)
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: ChoiceChip(
                            label: Text(q),
                            selected: query.toLowerCase() == q.toLowerCase(),
                            onSelected: (sel) => _setQuery(sel ? q : ''),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              ...trips.when(
                skipLoadingOnRefresh: true,
                loading: () => [const SliverToBoxAdapter(child: SkeletonList(count: 2))],
                error: (e, _) => [
                  SliverToBoxAdapter(
                    child: SafarErrorView(message: e.toString(), onRetry: () => ref.invalidate(exploreProvider)),
                  ),
                ],
                data: (list) => list.isEmpty
                    ? [
                        SliverToBoxAdapter(
                          child: SafarEmpty(
                            icon: Icons.group_add_outlined,
                            title: query.isEmpty ? 'No open trips right now' : 'No open trips to $query yet',
                            message: 'Be the first: plan a trip and switch on "Open trip" so travellers can ask to join.',
                            action: ThreeGradientPillButton(onPressed: () => context.go('/plan'), icon: Icons.auto_awesome, label: 'Plan a trip'),
                          ),
                        ),
                      ]
                    : [
                        SliverPadding(
                          padding: const EdgeInsets.fromLTRB(18, 16, 18, 8),
                          sliver: SliverToBoxAdapter(
                            child: Eyebrow('${list.length} open ${list.length == 1 ? 'trip' : 'trips'}'
                                '${query.isEmpty ? '' : ' · $query'}'),
                          ),
                        ),
                        SliverPadding(
                          padding: const EdgeInsets.fromLTRB(18, 0, 18, 108),
                          sliver: SliverList.separated(
                            itemCount: list.length,
                            separatorBuilder: (_, __) => const SizedBox(height: 14),
                            itemBuilder: (context, i) => _OpenTripCard(trip: list[i]),
                          ),
                        ),
                      ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _OpenTripCard extends StatelessWidget {
  const _OpenTripCard({required this.trip});
  final Json trip;

  @override
  Widget build(BuildContext context) {
    final shared = (trip['shared_interests'] as List?)?.cast<String>() ?? const [];
    final status = trip['my_request_status'] as String?;
    final description = '${trip['description'] ?? ''}';
    return TripCard(
      trip: trip,
      onTap: () => context.push('/trip/${trip['id']}'),
      footer: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (description.isNotEmpty) ...[
          Text('"$description"', maxLines: 2, overflow: TextOverflow.ellipsis, style: context.texts.bodySmall),
          const SizedBox(height: 10),
        ],
        Wrap(spacing: 6, runSpacing: 6, children: [
          StatusChip('${trip['seats_left']} seats left', tone: ChipTone.ember, icon: Icons.event_seat_outlined),
          if (trip['budget'] != null) StatusChip(money(trip['budget'] as num), icon: Icons.payments_outlined),
          for (final s in shared) StatusChip('You both like $s', tone: ChipTone.jade, icon: Icons.favorite_border),
          if (status != null)
            StatusChip('Request $status',
                tone: status == 'approved' ? ChipTone.jade : (status == 'declined' ? ChipTone.rose : ChipTone.neutral),
                icon: Icons.hourglass_top),
        ]),
      ]),
    );
  }
}
