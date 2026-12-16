import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:printing/printing.dart';

import '../../core/api.dart';
import '../../core/data.dart';
import '../../core/widgets.dart';

class BookStylePalette {
  const BookStylePalette({
    required this.id,
    required this.name,
    required this.subtitle,
    required this.paper,
    required this.surface,
    required this.ink,
    required this.muted,
    required this.accent,
    required this.secondary,
  });

  final String id;
  final String name;
  final String subtitle;
  final Color paper;
  final Color surface;
  final Color ink;
  final Color muted;
  final Color accent;
  final Color secondary;

  static const pinePaper = BookStylePalette(
    id: 'pine_paper',
    name: 'Pine & Rust',
    subtitle: 'Hills, forests & quiet mornings',
    paper: Color(0xFFF5EFE2),
    surface: Color(0xFFFFFDF8),
    ink: Color(0xFF18362B),
    muted: Color(0xFF4F675C),
    accent: Color(0xFFB84A27),
    secondary: Color(0xFF2B6A56),
  );

  static const oceanSand = BookStylePalette(
    id: 'ocean_sand',
    name: 'Ocean & Coral',
    subtitle: 'Coastlines, backwaters & golden hour',
    paper: Color(0xFFFAF3E6),
    surface: Color(0xFFFFFFFF),
    ink: Color(0xFF0E3B52),
    muted: Color(0xFF4B6E80),
    accent: Color(0xFFE05A47),
    secondary: Color(0xFF0E8A8D),
  );

  static const inkAmber = BookStylePalette(
    id: 'ink_amber',
    name: 'Ink & Amber',
    subtitle: 'Road trips, heritage & dusk',
    paper: Color(0xFFF4EFE6),
    surface: Color(0xFFFFFDF9),
    ink: Color(0xFF16181F),
    muted: Color(0xFF5E5B55),
    accent: Color(0xFFC97A16),
    secondary: Color(0xFF384B66),
  );

  static const all = [pinePaper, oceanSand, inkAmber];

  static BookStylePalette fromId(String? id) => switch (id) {
        'pine_paper' => pinePaper,
        'ocean_sand' => oceanSand,
        _ => inkAmber,
      };
}

enum _AlbumSection { story, gallery, export }

/// Resolves an opaque personal locator `/a/:opaqueId` after authentication.
class AlbumLinkScreen extends ConsumerWidget {
  const AlbumLinkScreen({super.key, required this.opaqueId});
  final String opaqueId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final resolved = ref.watch(albumLinkResolveProvider(opaqueId));
    return resolved.when(
      loading: () => Scaffold(
        appBar: AppBar(leading: const SafarBackButton(), title: const Text('SAFAR Yaadein')),
        body: const SkeletonList(count: 3),
      ),
      error: (e, _) => Scaffold(
        appBar: AppBar(leading: const SafarBackButton(), title: const Text('Personal album')),
        body: SafarEmpty(
          icon: Icons.link_off_rounded,
          title: 'This link is unavailable',
          message: 'It may belong to another traveller, have been rotated, or been revoked.',
          action: FilledButton(
            onPressed: () => context.go('/trips'),
            child: const Text('Go to my trips'),
          ),
        ),
      ),
      data: (payload) => PersonalAlbumScreen(tripId: '${payload['trip_id']}'),
    );
  }
}

class PersonalAlbumScreen extends ConsumerStatefulWidget {
  const PersonalAlbumScreen({super.key, required this.tripId});
  final String tripId;

  @override
  ConsumerState<PersonalAlbumScreen> createState() => _PersonalAlbumScreenState();
}

class _PersonalAlbumScreenState extends ConsumerState<PersonalAlbumScreen> with WidgetsBindingObserver {
  _AlbumSection _section = _AlbumSection.story;
  String _galleryFilter = 'all';
  Timer? _poll;

  String get _id => widget.tripId;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    _poll?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refreshAll();
  }

  void _refreshAll() {
    ref.invalidate(myAlbumProvider(_id));
    ref.invalidate(myGalleryProvider((tripId: _id, filter: _galleryFilter)));
    ref.invalidate(tripProvider(_id));
  }

  void _syncPolling(String? state) {
    if (state == 'queued' || state == 'working') {
      _poll ??= Timer.periodic(const Duration(seconds: 2), (_) {
        if (mounted) ref.invalidate(myAlbumProvider(_id));
      });
    } else {
      _poll?.cancel();
      _poll = null;
    }
  }

  Future<void> _retryGeneration() async {
    try {
      await ref.read(apiProvider).post('/trips/$_id/album/me/retry');
      _refreshAll();
    } catch (e) {
      if (mounted) toast(context, e.toString(), error: true);
    }
  }

  Future<void> _openCustomize(Json albumData) async {
    final currentStyle = '${albumData['style'] ?? 'ink_amber'}';
    final gallery = await ref.read(myGalleryProvider((tripId: _id, filter: 'all')).future);
    if (!mounted) return;
    final items = ((gallery['items'] as List?) ?? const []).map((e) => Json.from(e as Map)).toList();
    String selectedStyle = currentStyle;
    String? coverId = albumData['cover_override_id'] as String?;

    final saved = await showSafarSheet<bool>(
      context,
      builder: (c) => StatefulBuilder(
        builder: (c, setLocal) => SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const SafarSheetHeader(
              title: 'Book style & cover',
              subtitle: 'Changes apply only to your personal album book.',
            ),
            const Eyebrow('Visual preset'),
            const SizedBox(height: 8),
            for (final preset in BookStylePalette.all)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () => setLocal(() => selectedStyle = preset.id),
                  child: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: preset.paper,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: selectedStyle == preset.id ? preset.accent : Colors.black12,
                        width: selectedStyle == preset.id ? 2 : 1,
                      ),
                    ),
                    child: Row(children: [
                      Container(
                        width: 26,
                        height: 26,
                        decoration: BoxDecoration(color: preset.accent, shape: BoxShape.circle),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(preset.name, style: TextStyle(fontWeight: FontWeight.w700, color: preset.ink)),
                          Text(preset.subtitle, style: TextStyle(fontSize: 12, color: preset.muted)),
                        ]),
                      ),
                      if (selectedStyle == preset.id) Icon(Icons.check_circle, color: preset.accent),
                    ]),
                  ),
                ),
              ),
            if (items.isNotEmpty) ...[
              const SizedBox(height: 10),
              const Eyebrow('Cover photo'),
              const SizedBox(height: 8),
              SizedBox(
                height: 74,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: items.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 8),
                  itemBuilder: (_, i) {
                    final ph = items[i];
                    final sel = coverId == ph['id'];
                    return GestureDetector(
                      onTap: () => setLocal(() => coverId = sel ? null : '${ph['id']}'),
                      child: Container(
                        width: 74,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: sel ? c.safar.ember : Colors.transparent, width: 2.5),
                        ),
                        child: NetImage('${ph['thumb_url']}', borderRadius: BorderRadius.circular(10)),
                      ),
                    );
                  },
                ),
              ),
            ],
            const SizedBox(height: 16),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Apply book style'),
            ),
          ]),
        ),
      ),
    );
    if (saved != true || !mounted) return;
    try {
      await ref.read(apiProvider).patch('/trips/$_id/album/me', data: {
        'style': selectedStyle,
        if (coverId != null) 'cover_photo_id': coverId else 'clear_cover': true,
      });
      _refreshAll();
      if (mounted) toast(context, 'Book style updated');
    } catch (e) {
      if (mounted) toast(context, e.toString(), error: true);
    }
  }

  Future<void> _openLinkSheet(Json albumData) async {
    await showSafarSheet<void>(
      context,
      builder: (_) => _PersonalLinkSheet(
        tripId: _id,
        initialLink: albumData['link'] as String?,
        onChanged: _refreshAll,
      ),
    );
  }

  Future<void> _openPhotoActions(Json photo) async {
    final isFav = photo['is_favorite'] == true;
    await showSafarSheet<void>(
      context,
      builder: (c) => SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(c).height * 0.45),
            child: InteractiveViewer(
              child: NetImage('${photo['url']}', fit: BoxFit.contain, borderRadius: BorderRadius.circular(16)),
            ),
          ),
          const SizedBox(height: 12),
          if ('${photo['caption'] ?? ''}'.isNotEmpty) ...[
            Text('${photo['caption']}', style: c.texts.titleMedium),
            const SizedBox(height: 4),
          ],
          Text(
            [
              if ('${photo['by'] ?? ''}'.isNotEmpty) 'by ${photo['by']}'
              else if (photo['user'] is Map) 'by ${(photo['user'] as Map)['name']}',
              if ('${photo['place_name'] ?? ''}'.isNotEmpty) '${photo['place_name']}',
            ].join(' · '),
            style: c.texts.bodySmall,
          ),
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 8, children: [
            OutlinedButton.icon(
              onPressed: () async {
                Navigator.pop(c);
                await _sendFeedback('${photo['id'] ?? photo['photo_id']}', isFav ? 'unfavorite' : 'favorite');
              },
              icon: Icon(isFav ? Icons.favorite : Icons.favorite_border, color: c.safar.rose),
              label: Text(isFav ? 'Favourited' : 'Favourite'),
            ),
            OutlinedButton.icon(
              onPressed: () async {
                Navigator.pop(c);
                await _sendFeedback('${photo['id'] ?? photo['photo_id']}', 'hide');
              },
              icon: const Icon(Icons.visibility_off_outlined),
              label: const Text('Hide for me'),
            ),
            OutlinedButton.icon(
              onPressed: () async {
                Navigator.pop(c);
                await _reportWrongTag('${photo['id'] ?? photo['photo_id']}');
              },
              icon: Icon(Icons.flag_outlined, color: c.safar.rose),
              label: Text('Wrong tag', style: TextStyle(color: c.safar.rose)),
            ),
          ]),
        ]),
      ),
    );
  }

  Future<void> _sendFeedback(String photoId, String action, {String note = ''}) async {
    try {
      await ref.read(apiProvider).post('/photos/$photoId/feedback', data: {'action': action, 'note': note});
      _refreshAll();
      if (mounted) {
        final msg = switch (action) {
          'hide' => 'Photo hidden from your personal album',
          'favorite' => 'Added to favourites',
          'unfavorite' => 'Removed from favourites',
          'wrong_tag' => 'Flagged & distribution paused pending uploader review',
          _ => 'Updated',
        };
        toast(context, msg);
      }
    } catch (e) {
      if (mounted) toast(context, e.toString(), error: true);
    }
  }

  Future<void> _reportWrongTag(String photoId) async {
    final note = await askText(
      context,
      title: 'Report a wrong tag',
      subtitle: 'Distribution stops immediately while the uploader reviews this photo.',
      hint: 'Optional note (e.g. wrong person tagged)',
      action: 'Pause & report',
      maxLines: 2,
    );
    if (note == null || !mounted) return;
    await _sendFeedback(photoId, 'wrong_tag', note: note);
  }

  @override
  Widget build(BuildContext context) {
    final albumAsync = ref.watch(myAlbumProvider(_id));
    final data = albumAsync.valueOrNull;
    _syncPolling(data?['state'] as String?);
    final book = BookStylePalette.fromId(data?['style'] as String?);
    final tripTitle = '${data?['trip_title'] ?? 'Personal album'}';

    return Scaffold(
      appBar: AppBar(
        leading: SafarBackButton(fallback: '/trip/$_id'),
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Personal album'),
          Text(tripTitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.texts.bodySmall),
        ]),
        actions: [
          IconButton(
            tooltip: 'My uploads',
            onPressed: () => context.push('/trip/$_id/review'),
            icon: const Icon(Icons.upload_file_outlined),
          ),
          if (data != null) ...[
            IconButton(
              tooltip: 'Book style & cover',
              onPressed: () => _openCustomize(data),
              icon: const Icon(Icons.palette_outlined),
            ),
            IconButton(
              tooltip: 'Personal link',
              onPressed: () => _openLinkSheet(data),
              icon: const Icon(Icons.link_rounded),
            ),
          ],
        ],
      ),
      body: AsyncView(
        value: albumAsync,
        onRetry: _refreshAll,
        builder: (res) => Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 840),
            child: Column(children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 6, 18, 10),
                child: Row(children: [
                  Expanded(
                    child: SafarSegmentedBar<_AlbumSection>(
                      selected: _section,
                      onSelected: (s) => setState(() => _section = s),
                      items: const [
                        SafarTabItem(value: _AlbumSection.story, label: 'Story', icon: Icons.auto_stories_outlined),
                        SafarTabItem(value: _AlbumSection.gallery, label: 'Gallery', icon: Icons.grid_view_rounded),
                        SafarTabItem(value: _AlbumSection.export, label: 'Export', icon: Icons.picture_as_pdf_outlined),
                      ],
                    ),
                  ),
                ]),
              ),
              Expanded(
                child: RefreshIndicator(
                  onRefresh: () async => _refreshAll(),
                  child: switch (_section) {
                    _AlbumSection.story => _StoryView(
                        albumData: res,
                        book: book,
                        onRetry: _retryGeneration,
                        onOpenPhoto: _openPhotoActions,
                        onOpenGallery: () => setState(() => _section = _AlbumSection.gallery),
                        onOpenExport: () => setState(() => _section = _AlbumSection.export),
                        onOpenReview: () => context.push('/trip/$_id/review'),
                      ),
                    _AlbumSection.gallery => _GalleryView(
                        tripId: _id,
                        filter: _galleryFilter,
                        onFilterChanged: (f) => setState(() => _galleryFilter = f),
                        onOpenPhoto: _openPhotoActions,
                      ),
                    _AlbumSection.export => _ExportView(
                        tripId: _id,
                        albumData: res,
                        book: book,
                      ),
                  },
                ),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

class _StoryView extends StatelessWidget {
  const _StoryView({
    required this.albumData,
    required this.book,
    required this.onRetry,
    required this.onOpenPhoto,
    required this.onOpenGallery,
    required this.onOpenExport,
    required this.onOpenReview,
  });

  final Json albumData;
  final BookStylePalette book;
  final VoidCallback onRetry;
  final ValueChanged<Json> onOpenPhoto;
  final VoidCallback onOpenGallery;
  final VoidCallback onOpenExport;
  final VoidCallback onOpenReview;

  @override
  Widget build(BuildContext context) {
    final state = '${albumData['state']}';
    final manifest = albumData['manifest'] == null ? null : Json.from(albumData['manifest'] as Map);

    if (state == 'not_started') {
      return ListView(padding: const EdgeInsets.all(20), children: [
        SafarEmpty(
          icon: Icons.auto_stories_outlined,
          title: 'Your personal book starts when the trip ends',
          message: 'When the host ends the trip, SAFAR builds a private photo book for each traveller. '
              'Meanwhile, you can review your uploads or browse permitted shots in Gallery.',
          action: Wrap(spacing: 10, runSpacing: 10, alignment: WrapAlignment.center, children: [
            FilledButton(onPressed: onOpenReview, child: const Text('My uploads & review')),
            OutlinedButton(onPressed: onOpenGallery, child: const Text('Browse gallery')),
          ]),
        ),
      ]);
    }

    if (state == 'queued' || state == 'working') {
      final progress = ((albumData['progress'] as int? ?? 10) / 100).clamp(0.05, 1.0);
      return ListView(padding: const EdgeInsets.all(24), children: [
        SafarCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Eyebrow('Building your edition'),
            const SizedBox(height: 8),
            Text('${albumData['stage'] ?? 'Working…'}', style: context.texts.headlineSmall),
            const SizedBox(height: 12),
            ClipRRect(
              borderRadius: BorderRadius.circular(99),
              child: LinearProgressIndicator(value: progress, minHeight: 8),
            ),
          ]),
        ),
      ]);
    }

    if (state == 'failed') {
      return ListView(padding: const EdgeInsets.all(24), children: [
        SafarEmpty(
          icon: Icons.error_outline,
          title: 'Could not finish your album',
          message: '${albumData['error'] ?? 'Something interrupted the worker.'}',
          action: FilledButton.icon(
            onPressed: onRetry,
            icon: const Icon(Icons.refresh),
            label: const Text('Retry generation'),
          ),
        ),
      ]);
    }

    if (state == 'empty' || manifest == null || manifest['empty'] == true) {
      return ListView(padding: const EdgeInsets.all(24), children: [
        SafarEmpty(
          icon: Icons.photo_library_outlined,
          title: 'No shared photos yet',
          message: 'Your personal link is ready. Photos confirmed for you or shared trip scenery will appear here automatically.',
          action: FilledButton(onPressed: onOpenReview, child: const Text('Check My Uploads')),
        ),
      ]);
    }

    final cover = Json.from((manifest['cover'] as Map?) ?? const {});
    final chapters = ((manifest['chapters'] as List?) ?? const []).map((e) => Json.from(e as Map)).toList();
    final postcard = manifest['postcard'] == null ? null : Json.from(manifest['postcard'] as Map);
    final stops = ((postcard?['stops'] as List?) ?? const []).map((e) => '$e').toList();

    return Container(
      color: book.paper,
      child: ListView.builder(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 48),
        itemCount: chapters.length + 3,
        itemBuilder: (context, index) {
          if (index == 0) {
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (state == 'stale')
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: InfoBanner(
                    text: 'Updating your book with the latest photo permissions…',
                    icon: Icons.sync,
                    tone: ChipTone.ember,
                  ),
                ),
              _BookCoverCard(cover: cover, book: book),
              if (stops.isNotEmpty) ...[
                const SizedBox(height: 16),
                _DecorativeRouteLine(stops: stops, book: book),
              ],
            ]);
          }
          if (index <= chapters.length) {
            return Padding(
              padding: const EdgeInsets.only(top: 22),
              child: _BookChapterCard(
                index: index,
                chapter: chapters[index - 1],
                book: book,
                onOpenPhoto: onOpenPhoto,
              ),
            );
          }
          if (index == chapters.length + 1 && postcard != null) {
            return Padding(
              padding: const EdgeInsets.only(top: 26),
              child: _PostcardBlock(
                postcard: postcard,
                book: book,
                onExport: onOpenExport,
              ),
            );
          }
          return const SizedBox(height: 24);
        },
      ),
    );
  }
}

class _BookCoverCard extends StatelessWidget {
  const _BookCoverCard({required this.cover, required this.book});
  final Json cover;
  final BookStylePalette book;

  @override
  Widget build(BuildContext context) {
    final url = '${cover['url'] ?? ''}';
    return Container(
      decoration: BoxDecoration(
        color: book.surface,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: book.accent.withValues(alpha: 0.3)),
        boxShadow: [BoxShadow(color: book.ink.withValues(alpha: 0.1), blurRadius: 20, offset: const Offset(0, 8))],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (url.isNotEmpty)
          SizedBox(
            height: 260,
            child: Stack(fit: StackFit.expand, children: [
              NetImage(url),
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Colors.transparent, Color(0xCC000000)],
                  ),
                ),
              ),
              Positioned(
                left: 20,
                right: 20,
                bottom: 20,
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${cover['dates'] ?? ''}'.toUpperCase(),
                      style: const TextStyle(color: Colors.white70, fontSize: 11, letterSpacing: 1.5, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 4),
                  Text('${cover['title'] ?? ''}',
                      style: const TextStyle(fontFamily: kSerif, fontSize: 30, color: Colors.white, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 4),
                  Text('${cover['subtitle'] ?? ''}',
                      style: const TextStyle(color: Colors.white, fontSize: 14, fontStyle: FontStyle.italic)),
                ]),
              ),
            ]),
          )
        else
          Padding(
            padding: const EdgeInsets.all(24),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('SAFAR YAADEIN', style: TextStyle(color: book.accent, fontSize: 11, letterSpacing: 2, fontWeight: FontWeight.w800)),
              const SizedBox(height: 8),
              Text('${cover['title'] ?? ''}', style: TextStyle(fontFamily: kSerif, fontSize: 28, color: book.ink, fontWeight: FontWeight.w700)),
              const SizedBox(height: 6),
              Text('${cover['subtitle'] ?? ''}', style: TextStyle(color: book.secondary, fontSize: 14, fontStyle: FontStyle.italic)),
            ]),
          ),
      ]),
    );
  }
}

class _DecorativeRouteLine extends StatelessWidget {
  const _DecorativeRouteLine({required this.stops, required this.book});
  final List<String> stops;
  final BookStylePalette book;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: book.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: book.muted.withValues(alpha: 0.2)),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(children: [
          for (var i = 0; i < stops.length; i++) ...[
            if (i > 0)
              Container(width: 24, height: 2, margin: const EdgeInsets.symmetric(horizontal: 6), color: book.accent.withValues(alpha: 0.45)),
            Row(mainAxisSize: MainAxisSize.min, children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(color: book.accent, shape: BoxShape.circle),
              ),
              const SizedBox(width: 6),
              Text(stops[i], style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: book.ink)),
            ]),
          ],
        ]),
      ),
    );
  }
}

class _BookChapterCard extends StatelessWidget {
  const _BookChapterCard({
    required this.index,
    required this.chapter,
    required this.book,
    required this.onOpenPhoto,
  });

  final int index;
  final Json chapter;
  final BookStylePalette book;
  final ValueChanged<Json> onOpenPhoto;

  @override
  Widget build(BuildContext context) {
    final photos = ((chapter['photos'] as List?) ?? const []).map((e) => Json.from(e as Map)).toList();
    final layout = '${chapter['layout'] ?? 'hero'}';
    final shared = chapter['is_shared_section'] == true;
    final note = '${chapter['note'] ?? ''}';

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: book.surface,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: book.muted.withValues(alpha: 0.18)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Text(
            shared ? 'SHARED MOMENTS' : 'STOP $index  ·  ${chapter['caption'] ?? ''}'.toUpperCase(),
            style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, letterSpacing: 1.4, color: book.accent),
          ),
        ]),
        const SizedBox(height: 6),
        Text('${chapter['title'] ?? ''}',
            style: TextStyle(fontFamily: kSerif, fontSize: 22, fontWeight: FontWeight.w700, color: book.ink)),
        if ('${chapter['place'] ?? ''}'.isNotEmpty) ...[
          const SizedBox(height: 2),
          Text('${chapter['place']}', style: TextStyle(fontSize: 12.5, color: book.secondary, fontWeight: FontWeight.w600)),
        ],
        if ('${chapter['story'] ?? ''}'.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text('${chapter['story']}', style: TextStyle(fontSize: 14.5, height: 1.5, color: book.muted)),
        ],
        if (note.isNotEmpty) ...[
          const SizedBox(height: 10),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: book.paper,
              borderRadius: BorderRadius.circular(10),
              border: Border(left: BorderSide(color: book.accent, width: 3)),
            ),
            child: Text('“$note”',
                style: TextStyle(fontFamily: kSerif, fontStyle: FontStyle.italic, fontSize: 13.5, color: book.ink)),
          ),
        ],
        const SizedBox(height: 14),
        _ChapterPhotos(layout: layout, photos: photos, book: book, onOpenPhoto: onOpenPhoto),
      ]),
    );
  }
}

class _ChapterPhotos extends StatelessWidget {
  const _ChapterPhotos({
    required this.layout,
    required this.photos,
    required this.book,
    required this.onOpenPhoto,
  });

  final String layout;
  final List<Json> photos;
  final BookStylePalette book;
  final ValueChanged<Json> onOpenPhoto;

  @override
  Widget build(BuildContext context) {
    if (photos.isEmpty) return const SizedBox.shrink();
    if (layout == 'comparison' && photos.length >= 2) {
      return _SwipeComparisonCard(first: photos[0], second: photos[1], book: book, onOpenPhoto: onOpenPhoto);
    }
    if (layout == 'together_frame') {
      return Column(children: [
        for (final p in photos)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: GestureDetector(
              onTap: () => onOpenPhoto(p),
              child: Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: book.paper,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: book.muted.withValues(alpha: 0.2)),
                ),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  AspectRatio(
                    aspectRatio: 4 / 3,
                    child: NetImage('${p['url']}', fit: BoxFit.contain, borderRadius: BorderRadius.circular(8)),
                  ),
                  if ('${p['caption'] ?? ''}'.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text('${p['caption']}', style: TextStyle(fontSize: 12, fontStyle: FontStyle.italic, color: book.muted)),
                  ],
                ]),
              ),
            ),
          ),
      ]);
    }
    if ((layout == 'film_strip' || layout == 'curated_strip') && photos.length >= 3) {
      return SizedBox(
        height: 190,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: photos.length,
          separatorBuilder: (_, __) => const SizedBox(width: 10),
          itemBuilder: (_, i) {
            final p = photos[i];
            return GestureDetector(
              onTap: () => onOpenPhoto(p),
              child: SizedBox(
                width: 175,
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(child: NetImage('${p['url']}', borderRadius: BorderRadius.circular(12))),
                  const SizedBox(height: 5),
                  Text('${p['caption'] ?? ''}',
                      maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, color: book.muted)),
                ]),
              ),
            );
          },
        ),
      );
    }
    if (layout == 'diptych' && photos.length >= 2) {
      return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(child: _PhotoTile(photo: photos[0], aspect: 0.85, book: book, onTap: () => onOpenPhoto(photos[0]))),
        const SizedBox(width: 10),
        Expanded(child: _PhotoTile(photo: photos[1], aspect: 0.85, book: book, onTap: () => onOpenPhoto(photos[1]))),
      ]);
    }
    if ((layout == 'hero_details' || layout == 'trio') && photos.length >= 3) {
      return Column(children: [
        _PhotoTile(photo: photos[0], aspect: 4 / 3, book: book, onTap: () => onOpenPhoto(photos[0])),
        const SizedBox(height: 10),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: _PhotoTile(photo: photos[1], aspect: 1.0, book: book, onTap: () => onOpenPhoto(photos[1]))),
          const SizedBox(width: 10),
          Expanded(child: _PhotoTile(photo: photos[2], aspect: 1.0, book: book, onTap: () => onOpenPhoto(photos[2]))),
        ]),
      ]);
    }
    return Column(children: [
      for (final p in photos)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: _PhotoTile(photo: p, aspect: layout == 'wide' ? 16 / 9 : 4 / 3, book: book, onTap: () => onOpenPhoto(p)),
        ),
    ]);
  }
}

class _PhotoTile extends StatelessWidget {
  const _PhotoTile({required this.photo, required this.aspect, required this.book, required this.onTap});
  final Json photo;
  final double aspect;
  final BookStylePalette book;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        AspectRatio(
          aspectRatio: aspect,
          child: NetImage('${photo['url']}', borderRadius: BorderRadius.circular(12)),
        ),
        if ('${photo['caption'] ?? ''}'.isNotEmpty) ...[
          const SizedBox(height: 5),
          Text('${photo['caption']}',
              maxLines: 3, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, fontStyle: FontStyle.italic, color: book.muted)),
        ],
      ]),
    );
  }
}

class _SwipeComparisonCard extends StatefulWidget {
  const _SwipeComparisonCard({
    required this.first,
    required this.second,
    required this.book,
    required this.onOpenPhoto,
  });

  final Json first;
  final Json second;
  final BookStylePalette book;
  final ValueChanged<Json> onOpenPhoto;

  @override
  State<_SwipeComparisonCard> createState() => _SwipeComparisonCardState();
}

class _SwipeComparisonCardState extends State<_SwipeComparisonCard> {
  double _split = 0.5;

  @override
  Widget build(BuildContext context) {
    final reducedMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (reducedMotion)
        Row(children: [
          Expanded(child: _PhotoTile(photo: widget.first, aspect: 1.0, book: widget.book, onTap: () => widget.onOpenPhoto(widget.first))),
          const SizedBox(width: 10),
          Expanded(child: _PhotoTile(photo: widget.second, aspect: 1.0, book: widget.book, onTap: () => widget.onOpenPhoto(widget.second))),
        ])
      else
        LayoutBuilder(builder: (context, constraints) {
          final w = constraints.maxWidth;
          return GestureDetector(
            onHorizontalDragUpdate: (d) => setState(() => _split = (_split + d.delta.dx / w).clamp(0.1, 0.9)),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: SizedBox(
                height: 230,
                child: Stack(fit: StackFit.expand, children: [
                  NetImage('${widget.second['url']}'),
                  ClipRect(
                    clipper: _WidthClipper(_split),
                    child: NetImage('${widget.first['url']}'),
                  ),
                  Positioned(
                    left: w * _split - 1,
                    top: 0,
                    bottom: 0,
                    child: Container(width: 2, color: Colors.white),
                  ),
                  Positioned(
                    left: 10,
                    bottom: 10,
                    child: Chip(label: Text('by ${widget.first['by']}')),
                  ),
                  Positioned(
                    right: 10,
                    bottom: 10,
                    child: Chip(label: Text('by ${widget.second['by']}')),
                  ),
                ]),
              ),
            ),
          );
        }),
      const SizedBox(height: 6),
      Wrap(
        alignment: WrapAlignment.spaceBetween,
        spacing: 8,
        runSpacing: 4,
        children: [
          TextButton(onPressed: () => widget.onOpenPhoto(widget.first), child: Text('View ${widget.first['by']}\'s shot')),
          TextButton(onPressed: () => widget.onOpenPhoto(widget.second), child: Text('View ${widget.second['by']}\'s shot')),
        ],
      ),
    ]);
  }
}

class _WidthClipper extends CustomClipper<Rect> {
  _WidthClipper(this.fraction);
  final double fraction;

  @override
  Rect getClip(Size size) => Rect.fromLTWH(0, 0, size.width * fraction, size.height);

  @override
  bool shouldReclip(covariant _WidthClipper old) => old.fraction != fraction;
}

class _PostcardBlock extends StatelessWidget {
  const _PostcardBlock({required this.postcard, required this.book, required this.onExport});
  final Json postcard;
  final BookStylePalette book;
  final VoidCallback onExport;

  @override
  Widget build(BuildContext context) {
    final stops = ((postcard['stops'] as List?) ?? const []).map((e) => '$e').toList();
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: book.surface,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: book.accent.withValues(alpha: 0.35)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('POSTCARD FROM THE ROAD',
            style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, letterSpacing: 1.6, color: book.accent)),
        const SizedBox(height: 10),
        if ('${postcard['url'] ?? ''}'.isNotEmpty) ...[
          AspectRatio(
            aspectRatio: 16 / 10,
            child: NetImage('${postcard['url']}', borderRadius: BorderRadius.circular(14)),
          ),
          const SizedBox(height: 14),
        ],
        if (stops.isNotEmpty) ...[
          _DecorativeRouteLine(stops: stops, book: book),
          const SizedBox(height: 12),
        ],
        Text('${postcard['closing_line'] ?? ''}',
            style: TextStyle(fontFamily: kSerif, fontSize: 18, fontStyle: FontStyle.italic, color: book.ink)),
        const SizedBox(height: 14),
        FilledButton.icon(
          onPressed: onExport,
          icon: const Icon(Icons.picture_as_pdf_outlined, size: 18),
          label: const Text('Open PDF export preview'),
        ),
      ]),
    );
  }
}

class _GalleryView extends ConsumerWidget {
  const _GalleryView({
    required this.tripId,
    required this.filter,
    required this.onFilterChanged,
    required this.onOpenPhoto,
  });

  final String tripId;
  final String filter;
  final ValueChanged<String> onFilterChanged;
  final ValueChanged<Json> onOpenPhoto;

  static const _filters = [
    ('all', 'All'),
    ('personal', 'Personal'),
    ('group', 'Group'),
    ('scenery', 'Scenery'),
    ('favorites', 'Favourites'),
    ('by_others', 'By others'),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final gallery = ref.watch(myGalleryProvider((tripId: tripId, filter: filter)));
    return AsyncView(
      value: gallery,
      onRetry: () => ref.invalidate(myGalleryProvider((tripId: tripId, filter: filter))),
      builder: (data) {
        final items = ((data['items'] as List?) ?? const []).map((e) => Json.from(e as Map)).toList();
        return CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverToBoxAdapter(
              child: SizedBox(
                height: 44,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  children: [
                    for (final (key, label) in _filters)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          label: Text(label),
                          selected: filter == key,
                          onSelected: (_) => onFilterChanged(key),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            if (items.isEmpty)
              const SliverFillRemaining(
                hasScrollBody: false,
                child: SafarEmpty(
                  icon: Icons.photo_library_outlined,
                  title: 'No photos in this view',
                  message: 'Only photos confirmed for you or approved trip scenery appear here.',
                ),
              )
            else
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(18, 12, 18, 40),
                sliver: SliverGrid.builder(
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 170,
                    mainAxisSpacing: 8,
                    crossAxisSpacing: 8,
                  ),
                  itemCount: items.length,
                  itemBuilder: (context, i) {
                    final ph = items[i];
                    return GestureDetector(
                      onTap: () => onOpenPhoto(ph),
                      child: Stack(fit: StackFit.expand, children: [
                        NetImage('${ph['thumb_url']}', borderRadius: BorderRadius.circular(14)),
                        if (ph['is_favorite'] == true)
                          const Positioned(right: 6, top: 6, child: Icon(Icons.favorite, color: Colors.white, size: 18)),
                        if (ph['export_allowed'] != true)
                          Positioned(
                            left: 6,
                            bottom: 6,
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(6)),
                              child: const Text('View only', style: TextStyle(color: Colors.white, fontSize: 10)),
                            ),
                          ),
                      ]),
                    );
                  },
                ),
              ),
          ],
        );
      },
    );
  }
}

class _ExportView extends ConsumerStatefulWidget {
  const _ExportView({required this.tripId, required this.albumData, required this.book});
  final String tripId;
  final Json albumData;
  final BookStylePalette book;

  @override
  ConsumerState<_ExportView> createState() => _ExportViewState();
}

class _ExportViewState extends ConsumerState<_ExportView> {
  bool _busy = false;
  String _stage = '';

  Future<void> _exportPdf() async {
    setState(() {
      _busy = true;
      _stage = 'Queueing export…';
    });
    final api = ref.read(apiProvider);
    try {
      final created = Json.from(await api.post('/trips/${widget.tripId}/album/me/export') as Map);
      final exportId = '${created['id']}';
      Json status = created;
      for (var i = 0; i < 60; i++) {
        if (status['status'] == 'ready') break;
        if (status['status'] == 'failed' || status['status'] == 'revoked') {
          throw ApiError('${status['error'] ?? 'Export unavailable'}');
        }
        if (mounted) setState(() => _stage = 'Rendering your exportable PDF…');
        await Future<void>.delayed(const Duration(seconds: 1));
        status = Json.from(await api.get('/album-exports/$exportId') as Map);
      }
      if (status['status'] != 'ready') {
        throw ApiError('Export is taking longer than expected. Try again shortly.');
      }
      final bytes = await api.downloadBytes('/album-exports/$exportId/pdf');
      final title = '${widget.albumData['destination'] ?? 'safar'}'.replaceAll(RegExp(r'[^A-Za-z0-9]+'), '_');
      await Printing.sharePdf(bytes: Uint8List.fromList(bytes), filename: '${title}_yaadein.pdf');
    } catch (e) {
      if (mounted) toast(context, e.toString(), error: true);
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _stage = '';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final visible = widget.albumData['visible_count'] as int? ?? 0;
    final exportable = widget.albumData['exportable_count'] as int? ?? 0;
    final excluded = visible - exportable;
    return ListView(padding: const EdgeInsets.fromLTRB(18, 10, 18, 40), children: [
      SafarCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Eyebrow('PDF export'),
          const SizedBox(height: 6),
          Text('$exportable of $visible permitted photos can be exported', style: context.texts.headlineSmall),
          const SizedBox(height: 8),
          Text(
            excluded > 0
                ? '$excluded view-only photo(s) are omitted from the PDF along with any copy derived from them.'
                : 'All permitted photos in your personal album are cleared for PDF export.',
            style: context.texts.bodySmall?.copyWith(height: 1.45),
          ),
          const SizedBox(height: 14),
          StatusChip('Book style: ${widget.book.name}', icon: Icons.palette_outlined),
          const SizedBox(height: 16),
          if (exportable == 0)
            const InfoBanner(
              text: 'No exportable photos qualify yet. Ask contributors to enable PDF export when sharing.',
              tone: ChipTone.ember,
            )
          else
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _busy ? null : _exportPdf,
                icon: const Icon(Icons.picture_as_pdf_outlined, size: 18),
                label: Text(_busy ? _stage : 'Generate & share PDF'),
              ),
            ),
        ]),
      ),
    ]);
  }
}

class _PersonalLinkSheet extends ConsumerStatefulWidget {
  const _PersonalLinkSheet({required this.tripId, required this.initialLink, required this.onChanged});
  final String tripId;
  final String? initialLink;
  final VoidCallback onChanged;

  @override
  ConsumerState<_PersonalLinkSheet> createState() => _PersonalLinkSheetState();
}

class _PersonalLinkSheetState extends ConsumerState<_PersonalLinkSheet> {
  late String? _link = widget.initialLink;
  bool _busy = false;

  Future<void> _ensureOrRotate(bool rotate) async {
    setState(() => _busy = true);
    try {
      final res = Json.from(await ref.read(apiProvider).post('/trips/${widget.tripId}/album/me/link', data: {'rotate': rotate}) as Map);
      setState(() => _link = '${res['url']}');
      widget.onChanged();
      if (mounted) toast(context, rotate ? 'New personal link generated; old link disabled' : 'Personal link ready');
    } catch (e) {
      if (mounted) toast(context, e.toString(), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _revoke() async {
    setState(() => _busy = true);
    try {
      await ref.read(apiProvider).delete('/trips/${widget.tripId}/album/me/link');
      setState(() => _link = null);
      widget.onChanged();
      if (mounted) toast(context, 'Link revoked (you still have access inside the app)');
    } catch (e) {
      if (mounted) toast(context, e.toString(), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final fullUrl = _link == null ? '' : ref.read(apiProvider).url(_link);
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const SafarSheetHeader(
        title: 'Your personal album link',
        subtitle: 'Only opens your own edition after signing in with your account.',
      ),
      if (_link == null) ...[
        const InfoBanner(text: 'No active share link. Create one if you want a direct bookmark.', tone: ChipTone.neutral),
        const SizedBox(height: 12),
        FilledButton(onPressed: _busy ? null : () => _ensureOrRotate(false), child: const Text('Create personal link')),
      ] else ...[
        SafarCard(
          padding: const EdgeInsets.all(12),
          radius: 14,
          child: SelectableText(fullUrl, style: context.texts.bodySmall),
        ),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(
            child: FilledButton.icon(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: fullUrl));
                if (context.mounted) toast(context, 'Personal link copied');
              },
              icon: const Icon(Icons.copy, size: 17),
              label: const Text('Copy'),
            ),
          ),
          const SizedBox(width: 8),
          OutlinedButton.icon(
            onPressed: _busy ? null : () => _ensureOrRotate(true),
            icon: const Icon(Icons.refresh, size: 17),
            label: const Text('Rotate'),
          ),
          const SizedBox(width: 8),
          IconButton(
            tooltip: 'Revoke link',
            onPressed: _busy ? null : _revoke,
            icon: Icon(Icons.link_off, color: context.safar.rose),
          ),
        ]),
      ],
    ]);
  }
}
