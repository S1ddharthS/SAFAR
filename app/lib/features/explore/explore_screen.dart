import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/data.dart';
import '../../core/theme.dart';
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
    final trips = ref.watch(exploreProvider);
    final query = ref.watch(exploreQueryProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Find travel buddies')),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: TextField(
            controller: _search,
            textInputAction: TextInputAction.search,
            onSubmitted: _setQuery,
            decoration: InputDecoration(
              hintText: 'Where do you want to go?',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: query.isEmpty
                  ? null
                  : IconButton(icon: const Icon(Icons.close), onPressed: () => _setQuery('')),
            ),
          ),
        ),
        SizedBox(
          height: 40,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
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
        Expanded(
          child: RefreshIndicator(
            onRefresh: () => ref.refresh(exploreProvider.future),
            child: AsyncBody(
              value: trips,
              onRetry: () => ref.invalidate(exploreProvider),
              data: (list) => list.isEmpty
                  ? ListView(children: [
                      const SizedBox(height: 60),
                      EmptyState(
                        icon: Icons.group_add_outlined,
                        title: query.isEmpty ? 'No open trips right now' : 'No open trips to $query yet',
                        message: 'Be the first! Plan a trip and switch on "Open trip" so other travellers can ask to join you.',
                      ),
                    ])
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
                      itemCount: list.length + 1,
                      separatorBuilder: (_, __) => const SizedBox(height: 12),
                      itemBuilder: (context, i) {
                        if (i == 0) {
                          return Text(
                            '${list.length} open ${list.length == 1 ? 'trip' : 'trips'} looking for people',
                            style: const TextStyle(color: SafarColors.muted),
                          );
                        }
                        final t = list[i - 1];
                        final shared = (t['shared_interests'] as List?)?.cast<String>() ?? const [];
                        return TripCard(
                          trip: t,
                          onTap: () => context.push('/trip/${t['id']}'),
                          footer: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            if ((t['description'] as String? ?? '').isNotEmpty)
                              Text(t['description'] as String,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(color: SafarColors.muted, fontSize: 13)),
                            const SizedBox(height: 8),
                            Wrap(spacing: 6, runSpacing: 6, children: [
                              Pill('${t['seats_left']} seats left', icon: Icons.event_seat_outlined, color: SafarColors.coral),
                              if (t['budget'] != null) Pill(money(t['budget'] as num), icon: Icons.payments_outlined),
                              for (final s in shared) Pill('You both like $s', icon: Icons.favorite_border, color: Colors.pink),
                              if (t['my_request_status'] != null)
                                Pill('Request ${t['my_request_status']}', icon: Icons.hourglass_top, color: Colors.indigo),
                            ]),
                          ]),
                        );
                      },
                    ),
            ),
          ),
        ),
      ]),
    );
  }
}
