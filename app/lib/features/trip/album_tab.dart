import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/data.dart';
import '../../core/widgets.dart';

class AlbumTab extends ConsumerWidget {
  const AlbumTab({super.key, required this.trip});
  final Json trip;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = trip['id'] as String;
    final palette = context.safar;
    final albumAsync = ref.watch(myAlbumProvider(id));
    final pending = trip['pending_review_count'] as int? ?? 0;

    return RefreshIndicator(
      onRefresh: () => ref.refresh(myAlbumProvider(id).future),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(18, 8, 18, 40),
        children: [
          HeroPanel(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                IconBox(Icons.auto_stories_outlined, background: palette.surface),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Eyebrow('Yaadein', color: palette.ember),
                    Text('Your personal trip book', style: context.texts.headlineSmall),
                  ]),
                ),
              ]),
              const SizedBox(height: 12),
              Text(
                'Built from only the photos shared with you, excluding private uploads, hidden photos, and unconfirmed picks.',
                style: context.texts.bodySmall?.copyWith(height: 1.5),
              ),
              const SizedBox(height: 16),
              Wrap(spacing: 10, runSpacing: 10, children: [
                FilledButton.icon(
                  onPressed: () => context.push('/trip/$id/album'),
                  icon: const Icon(Icons.menu_book_outlined),
                  label: const Text('Open my album'),
                ),
                if (pending > 0)
                  OutlinedButton.icon(
                    onPressed: () => context.push('/trip/$id/review'),
                    icon: const Icon(Icons.fact_check_outlined),
                    label: Text('Review $pending upload${pending == 1 ? '' : 's'}'),
                  ),
              ]),
            ]),
          ),
          const SizedBox(height: 14),
          AsyncView(
            value: albumAsync,
            onRetry: () => ref.invalidate(myAlbumProvider(id)),
            builder: (ed) {
              final state = '${ed['state'] ?? 'empty'}';
              final chapters = ((ed['manifest'] as Map?)?['chapters'] as List?)?.length ?? 0;
              return SafarActionTile(
                icon: Icons.auto_stories_outlined,
                label: state == 'ready' ? '${ed['title'] ?? trip['title']}' : 'Album status: $state',
                caption: state == 'ready'
                    ? '$chapters chapters • Tap to read Story, Gallery or Export PDF'
                    : '${ed['empty_reason'] ?? 'Confirm shared photos or end trip to generate.'}',
                onTap: () => context.push('/trip/$id/album'),
              );
            },
          ),
        ],
      ),
    );
  }
}
