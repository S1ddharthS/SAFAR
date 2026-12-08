import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../core/api.dart';
import '../../core/data.dart';
import '../../core/theme.dart';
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
    final albums = ref.watch(albumsProvider(_id));
    final photoCount = widget.trip['photo_count'] as int? ?? 0;
    return RefreshIndicator(
      onRefresh: () => ref.refresh(albumsProvider(_id).future),
      child: ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 40), children: [
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            gradient: const LinearGradient(colors: [Color(0xFF2B1B3D), Color(0xFF5B2A86)]),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              const Icon(Icons.auto_stories, color: Colors.white),
              const SizedBox(width: 8),
              Text('AI album', style: displayFont(size: 22, color: Colors.white)),
            ]),
            const SizedBox(height: 8),
            const Text(
              'Your photos from everyone in the trip are grouped by day and place. Blurry shots and duplicates are removed on the GPU, '
              'the best ones are picked, and AI writes the chapter stories and captions.',
              style: TextStyle(color: Colors.white70, height: 1.4),
            ),
            const SizedBox(height: 14),
            if (_running != null && _running!['status'] != 'failed') ...[
              Text('${_running!['stage']}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
              const SizedBox(height: 8),
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: LinearProgressIndicator(
                  value: ((_running!['progress'] as int? ?? 0) / 100).clamp(0.02, 1.0),
                  minHeight: 8,
                  backgroundColor: Colors.white24,
                  color: SafarColors.coral,
                ),
              ),
            ] else ...[
              if (_running?['status'] == 'failed')
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Text('Failed: ${_running!['error']}', style: const TextStyle(color: Colors.orangeAccent)),
                ),
              FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: SafarColors.coral),
                onPressed: photoCount == 0 ? null : _generate,
                icon: const Icon(Icons.auto_awesome),
                label: Text(photoCount == 0 ? 'Upload photos first' : 'Generate album from $photoCount photos'),
              ),
            ],
          ]),
        ),
        const SectionTitle('Albums'),
        albums.when(
          loading: () => const LinearProgressIndicator(),
          error: (e, _) => Text('$e'),
          data: (list) {
            final ready = list.where((a) => a['status'] == 'ready').toList();
            if (ready.isEmpty) {
              return const Text('No albums yet.', style: TextStyle(color: SafarColors.muted));
            }
            return Column(children: [
              for (final a in ready)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Card(
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () => context.push('/album/${a['id']}'),
                      child: Row(children: [
                        SizedBox(
                          width: 110,
                          height: 110,
                          child: NetImage((a['cover'] as Map?)?['thumb_url'] as String?),
                        ),
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text('${a['title']}', style: displayFont(size: 18), maxLines: 2),
                              const SizedBox(height: 4),
                              Text('${a['chapter_count']} chapters · ${DateFormat('d MMM, HH:mm').format(DateTime.parse('${a['created_at']}'))}',
                                  style: const TextStyle(color: SafarColors.muted, fontSize: 13)),
                            ]),
                          ),
                        ),
                        const Padding(padding: EdgeInsets.only(right: 12), child: Icon(Icons.chevron_right)),
                      ]),
                    ),
                  ),
                ),
            ]);
          },
        ),
      ]),
    );
  }
}
