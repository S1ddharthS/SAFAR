import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../core/api.dart';
import '../../core/data.dart';
import '../../core/device.dart';
import '../../core/widgets.dart';

class AlbumTab extends ConsumerStatefulWidget {
  const AlbumTab({super.key, required this.trip});
  final Json trip;

  @override
  ConsumerState<AlbumTab> createState() => _AlbumTabState();
}

class _AlbumTabState extends ConsumerState<AlbumTab> {
  Timer? _poll;
  Json? _running;

  String get _id => widget.trip['id'] as String;

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _generate() async {
    try {
      final album = Json.from(await ref.read(apiProvider).post('/trips/$_id/albums') as Map);
      setState(() => _running = album);
      _startPolling(album['id'] as String);
    } catch (e) {
      if (mounted) toast(context, e.toString(), error: true);
    }
  }

  void _startPolling(String albumId) {
    _poll?.cancel();
    _poll = Timer.periodic(const Duration(seconds: 2), (_) async {
      try {
        final album = Json.from(await ref.read(apiProvider).get('/albums/$albumId') as Map);
        if (!mounted) return;
        setState(() => _running = album);
        if (album['status'] == 'ready' || album['status'] == 'failed') {
          _poll?.cancel();
          ref.invalidate(albumsProvider(_id));
          if (album['status'] == 'ready') {
            setState(() => _running = null);
            context.push('/album/$albumId');
          }
        }
      } catch (_) {/* keep polling */}
    });
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.safar;
    final albums = ref.watch(albumsProvider(_id));
    final photoCount = widget.trip['photo_count'] as int? ?? 0;
    final running = _running != null && _running!['status'] != 'failed';
    return RefreshIndicator(
      onRefresh: () => ref.refresh(albumsProvider(_id).future),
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
                    Eyebrow('AI album', color: palette.ember),
                    Text('Turn photos into a story', style: context.texts.headlineSmall),
                  ]),
                ),
              ]),
              const SizedBox(height: 12),
              Text(
                'Photos from everyone in the trip are grouped by day and place. Blurry shots and duplicates are removed '
                'on the laptop GPU, the best ones are picked, and AI writes chapter stories and captions.',
                style: context.texts.bodySmall?.copyWith(height: 1.5),
              ),
              const SizedBox(height: 16),
              if (running) ...[
                Row(children: [
                  Expanded(child: Text('${_running!['stage']}', style: context.texts.titleSmall)),
                  Text('${_running!['progress'] ?? 0}%', style: context.texts.labelMedium),
                ]),
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(99),
                  child: LinearProgressIndicator(
                    value: ((_running!['progress'] as int? ?? 0) / 100).clamp(0.02, 1.0),
                    minHeight: 7,
                  ),
                ),
              ] else ...[
                if (_running?['status'] == 'failed') ...[
                  InfoBanner(text: 'Album failed: ${_running!['error']}', icon: Icons.error_outline, tone: ChipTone.rose),
                  const SizedBox(height: 12),
                ],
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: photoCount == 0 ? null : _generate,
                    icon: const Icon(Icons.auto_awesome, size: 17),
                    label: Text(photoCount == 0 ? 'Upload photos first' : 'Generate album from $photoCount photos'),
                  ),
                ),
              ],
            ]),
          ),
          const SizedBox(height: 22),
          const SectionHeader(eyebrow: 'Ready to share', title: 'Albums'),
          albums.when(
            loading: () => const SkeletonBox(height: 100, radius: 22),
            error: (e, _) => InfoBanner(text: '$e', tone: ChipTone.rose),
            data: (list) {
              final ready = list.where((a) => a['status'] == 'ready').toList();
              if (ready.isEmpty) return Text('No albums yet.', style: context.texts.bodySmall);
              return Column(children: [
                for (final a in ready)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: SafarCard(
                      onTap: () => context.push('/album/${a['id']}'),
                      padding: const EdgeInsets.all(10),
                      radius: 20,
                      child: Row(children: [
                        SizedBox(
                          width: 84,
                          height: 84,
                          child: NetImage((a['cover'] as Map?)?['thumb_url'] as String?, borderRadius: BorderRadius.circular(14)),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text('${a['title']}', maxLines: 2, overflow: TextOverflow.ellipsis, style: context.texts.titleLarge),
                            const SizedBox(height: 4),
                            Text(
                              [
                                '${a['chapter_count']} chapters',
                                if (serverTime(a['created_at']) case final created?) DateFormat('d MMM, HH:mm').format(created),
                              ].join(' · '),
                              style: context.texts.bodySmall,
                            ),
                          ]),
                        ),
                        Icon(Icons.chevron_right, size: 18, color: palette.faint),
                      ]),
                    ),
                  ),
              ]);
            },
          ),
        ],
      ),
    );
  }
}
