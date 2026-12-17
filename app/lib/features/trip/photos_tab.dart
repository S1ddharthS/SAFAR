import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';

import '../../core/api.dart';
import '../../core/data.dart';
import '../../core/session.dart';
import '../../core/widgets.dart';

class PhotosTab extends ConsumerStatefulWidget {
  const PhotosTab({super.key, required this.trip});
  final Json trip;

  @override
  ConsumerState<PhotosTab> createState() => _PhotosTabState();
}

class _PhotosTabState extends ConsumerState<PhotosTab> {
  final _picker = ImagePicker();
  double? _progress;
  String _status = '';
  CancelToken? _cancel;
  String _filter = 'all';

  String get _id => widget.trip['id'] as String;

  ({String tripId, String filter}) get _galleryKey => (tripId: _id, filter: _filter);

  void _invalidateAll() {
    ref.invalidate(myGalleryProvider(_galleryKey));
    ref.invalidate(myGalleryProvider((tripId: _id, filter: 'all')));
    ref.invalidate(photosProvider(_id));
    ref.invalidate(photoReviewProvider((tripId: _id, status: 'pending')));
    ref.invalidate(photoReviewProvider((tripId: _id, status: 'all')));
    ref.invalidate(tripProvider(_id));
    ref.invalidate(myAlbumProvider(_id));
  }

  Future<Position?> _currentPosition() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) return null;
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
      if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) return null;
      return await Geolocator.getCurrentPosition().timeout(const Duration(seconds: 6));
    } catch (_) {
      return null;
    }
  }

  Future<void> _pick({required bool camera}) async {
    List<XFile> files;
    try {
      if (camera) {
        final shot = await _picker.pickImage(source: ImageSource.camera, imageQuality: 92);
        files = shot == null ? [] : [shot];
      } else {
        files = await _picker.pickMultiImage(requestFullMetadata: true);
      }
    } catch (e) {
      if (mounted) toast(context, 'Could not open photos: $e', error: true);
      return;
    }
    if (files.isEmpty) return;
    await _upload(files, fromCamera: camera);
  }

  Future<void> _upload(List<XFile> files, {required bool fromCamera}) async {
    setState(() {
      _progress = 0;
      _status = 'Preparing ${files.length} photo(s)…';
    });
    final position = await _currentPosition();
    final now = DateTime.now();
    final form = FormData();
    final meta = <Map<String, dynamic>>[];
    for (final f in files) {
      form.files.add(MapEntry('files', MultipartFile.fromBytes(await f.readAsBytes(), filename: f.name)));
      meta.add(fromCamera && position != null
          ? {'lat': position.latitude, 'lon': position.longitude, 'taken_at': now.toIso8601String()}
          : {});
    }
    form.fields.add(MapEntry('meta', jsonEncode(meta)));
    if (position != null) {
      form.fields
        ..add(MapEntry('device_lat', '${position.latitude}'))
        ..add(MapEntry('device_lon', '${position.longitude}'));
    }
    _cancel = CancelToken();
    try {
      final res = await ref.read(apiProvider).upload(
        '/trips/$_id/photos',
        form,
        cancel: _cancel,
        onProgress: (sent, total) {
          if (total > 0 && mounted) {
            setState(() {
              _progress = sent / total;
              _status = 'Uploading… ${(sent / total * 100).round()}%';
            });
          }
        },
      ) as Map;
      final uploaded = (res['uploaded'] as List).length;
      final skipped = (res['skipped'] as List);
      _invalidateAll();
      if (!mounted) return;
      toast(
        context,
        '$uploaded uploaded · review who can see them'
        '${skipped.isNotEmpty ? ' · ${skipped.length} skipped (${(skipped.first as Map)['reason']})' : ''}',
      );
      if (uploaded > 0) {
        await context.push('/trip/$_id/review');
      }
    } catch (e) {
      if (mounted) toast(context, e.toString(), error: true);
    } finally {
      if (mounted) setState(() => _progress = null);
    }
  }

  Future<void> _delete(Json photo) async {
    try {
      await ref.read(apiProvider).delete('/photos/${photo['id']}');
      _invalidateAll();
      if (mounted) toast(context, 'Photo deleted');
    } catch (e) {
      if (mounted) toast(context, e.toString(), error: true);
    }
  }

  Future<void> _sendFeedback(Json photo, String action) async {
    try {
      await ref.read(apiProvider).post('/photos/${photo['id']}/feedback', data: {'action': action});
      _invalidateAll();
      if (!mounted) return;
      final msg = switch (action) {
        'favorite' => 'Added to favorites',
        'unfavorite' => 'Removed from favorites',
        'hide' => 'Hidden from your personal view',
        'unhide' => 'Restored to your gallery',
        'wrong_tag' => 'Photo paused and sent back to uploader',
        _ => 'Updated',
      };
      toast(context, msg);
    } catch (e) {
      if (mounted) toast(context, e.toString(), error: true);
    }
  }

  void _open(Json photo) {
    final myId = ref.read(sessionProvider).userId;
    final uploader = (photo['uploader'] ?? photo['user']) as Map?;
    final uploaderId = '${uploader?['id'] ?? ''}';
    final canDelete = uploaderId.isNotEmpty && uploaderId == myId;
    final isFav = photo['favorite'] == true;
    final isHidden = photo['hidden'] == true;
    final imageUrl = '${photo['media_url'] ?? photo['url'] ?? ''}';

    showSafarSheet<void>(
      context,
      builder: (c) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(c).height * 0.45),
          child: InteractiveViewer(
            child: NetImage(imageUrl, fit: BoxFit.contain, borderRadius: BorderRadius.circular(18)),
          ),
        ),
        const SizedBox(height: 14),
        if ('${photo['caption'] ?? ''}'.isNotEmpty) ...[
          Text('${photo['caption']}', style: c.texts.titleMedium),
          const SizedBox(height: 4),
        ],
        Text(
          [
            if ('${uploader?['name'] ?? ''}'.isNotEmpty) 'by ${uploader!['name']}',
            if (DateTime.tryParse('${photo['taken_at'] ?? ''}') case final taken?) DateFormat('d MMM, HH:mm').format(taken),
            if ('${photo['place_name'] ?? ''}'.isNotEmpty) '${photo['place_name']}',
          ].join(' · '),
          style: c.texts.bodySmall,
        ),
        const SizedBox(height: 10),
        Wrap(spacing: 6, runSpacing: 6, children: [
          if ('${photo['category'] ?? ''}'.isNotEmpty)
            StatusChip('${photo['category']}', icon: Icons.sell_outlined),
          if (photo['export_allowed'] == false)
            const StatusChip('View only (no export)', tone: ChipTone.ember, icon: Icons.visibility_outlined),
          if (photo['is_blurry'] == true) const StatusChip('Blurry', tone: ChipTone.rose, icon: Icons.blur_on),
          for (final t in (photo['tags'] as List? ?? const [])) StatusChip('$t', tone: ChipTone.ember),
        ]),
        const SizedBox(height: 12),
        Wrap(spacing: 8, runSpacing: 8, children: [
          ActionChip(
            avatar: Icon(isFav ? Icons.favorite : Icons.favorite_border, size: 18, color: isFav ? c.safar.rose : null),
            label: Text(isFav ? 'Favorited' : 'Favorite'),
            onPressed: () {
              Navigator.pop(c);
              _sendFeedback(photo, isFav ? 'unfavorite' : 'favorite');
            },
          ),
          ActionChip(
            avatar: Icon(isHidden ? Icons.visibility_outlined : Icons.visibility_off_outlined, size: 18),
            label: Text(isHidden ? 'Unhide' : 'Hide for me'),
            onPressed: () {
              Navigator.pop(c);
              _sendFeedback(photo, isHidden ? 'unhide' : 'hide');
            },
          ),
          if (!canDelete)
            ActionChip(
              avatar: Icon(Icons.flag_outlined, size: 18, color: c.safar.ember),
              label: const Text('Wrong tag'),
              onPressed: () {
                Navigator.pop(c);
                _sendFeedback(photo, 'wrong_tag');
              },
            ),
          if (canDelete)
            TextButton.icon(
              onPressed: () {
                Navigator.pop(c);
                _delete(photo);
              },
              icon: Icon(Icons.delete_outline, color: c.safar.rose),
              label: Text('Delete my photo', style: TextStyle(color: c.safar.rose)),
            ),
        ]),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final gallery = ref.watch(myGalleryProvider(_galleryKey));
    final reviewData = ref.watch(photoReviewProvider((tripId: _id, status: 'all'))).valueOrNull;
    final pendingCount = reviewData?['pending_count'] as int? ?? widget.trip['pending_review_count'] as int? ?? 0;
    final flaggedCount = reviewData?['suspended_count'] as int? ?? widget.trip['flagged_review_count'] as int? ?? 0;
    final needReview = pendingCount + flaggedCount;
    final busy = _progress != null;
    final palette = context.safar;

    const filters = [
      ('all', 'All'),
      ('favorites', 'Favorites'),
      ('scenery', 'Scenery'),
      ('with_me', 'With me'),
      ('hidden', 'Hidden'),
    ];

    return Scaffold(
      body: RefreshIndicator(
        onRefresh: () => ref.refresh(myGalleryProvider(_galleryKey).future),
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(18, 12, 18, 8),
              sliver: SliverToBoxAdapter(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  SafarActionTile(
                    icon: Icons.fact_check_outlined,
                    label: 'My Uploads & Review',
                    caption: needReview > 0
                        ? '$needReview photo${needReview == 1 ? '' : 's'} waiting for your audience confirmation'
                        : 'Manage who sees each photo you uploaded',
                    trailing: needReview > 0
                        ? StatusChip('$needReview', tone: flaggedCount > 0 ? ChipTone.rose : ChipTone.ember)
                        : const Icon(Icons.chevron_right),
                    onTap: () => context.push('/trip/$_id/review'),
                  ),
                  const SizedBox(height: 10),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (final (key, label) in filters) ...[
                          ChoiceChip(
                            label: Text(label),
                            selected: _filter == key,
                            onSelected: (_) => setState(() => _filter = key),
                          ),
                          const SizedBox(width: 8),
                        ],
                      ],
                    ),
                  ),
                ]),
              ),
            ),
            ...gallery.when(
              loading: () => const [
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: Center(child: CircularProgressIndicator()),
                ),
              ],
              error: (err, _) => [
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: Center(
                    child: SafarEmpty(
                      icon: Icons.cloud_off_outlined,
                      title: 'Could not load photos',
                      message: '$err',
                      action: OutlinedButton(
                        onPressed: () => ref.invalidate(myGalleryProvider(_galleryKey)),
                        child: const Text('Retry'),
                      ),
                    ),
                  ),
                ),
              ],
              data: (res) {
                final list = ((res['items'] as List?) ?? const []).map((e) => Json.from(e as Map)).toList();
                if (list.isEmpty) {
                  return [
                    SliverFillRemaining(
                      hasScrollBody: false,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 24),
                        child: SafarEmpty(
                          icon: Icons.add_photo_alternate_outlined,
                          title: _filter == 'all' ? 'No shared photos yet' : 'No photos in $_filter',
                          message: _filter == 'all'
                              ? 'Upload photos from your trip, then review who should see them. Nothing is shared until you confirm.'
                              : 'Switch filters or upload and share new photos.',
                        ),
                      ),
                    ),
                  ];
                }
                final contributors = list.map((p) => (p['uploader'] ?? p['user'])?['name']).whereType<String>().toSet();
                return [
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(18, 4, 18, 12),
                    sliver: SliverToBoxAdapter(
                      child: Row(children: [
                        Expanded(child: StatTile(label: 'Visible', value: '${list.length}', icon: Icons.photo_library_outlined)),
                        const SizedBox(width: 10),
                        Expanded(child: StatTile(label: 'Sharers', value: '${contributors.length}', icon: Icons.group_outlined)),
                      ]),
                    ),
                  ),
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(18, 0, 18, 120),
                    sliver: SliverGrid.builder(
                      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                        maxCrossAxisExtent: 130,
                        mainAxisSpacing: 6,
                        crossAxisSpacing: 6,
                      ),
                      itemCount: list.length,
                      itemBuilder: (context, i) {
                        final p = list[i];
                        final thumbUrl = '${p['thumb_url'] ?? ''}';
                        return GestureDetector(
                          onTap: () => _open(p),
                          child: Stack(fit: StackFit.expand, children: [
                            NetImage(thumbUrl, borderRadius: BorderRadius.circular(12)),
                            if (p['favorite'] == true)
                              Positioned(left: 6, top: 6, child: Icon(Icons.favorite, color: palette.rose, size: 16)),
                            if (p['export_allowed'] == false)
                              const Positioned(
                                right: 5,
                                bottom: 5,
                                child: Icon(Icons.visibility_outlined, color: Colors.white, size: 16),
                              ),
                          ]),
                        );
                      },
                    ),
                  ),
                ];
              },
            ),
          ],
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 12),
          child: busy
              ? SafarCard(
                  padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
                  radius: 18,
                  child: Row(children: [
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                        Text(_status, style: context.texts.titleSmall),
                        const SizedBox(height: 8),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(99),
                          child: LinearProgressIndicator(value: _progress == 0 ? null : _progress, minHeight: 6),
                        ),
                      ]),
                    ),
                    IconButton(icon: const Icon(Icons.close), onPressed: () => _cancel?.cancel()),
                  ]),
                )
              : Row(children: [
                  IconButton.filledTonal(
                    tooltip: 'Take a photo',
                    onPressed: () => _pick(camera: true),
                    icon: const Icon(Icons.photo_camera_outlined),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: () => _pick(camera: false),
                      icon: const Icon(Icons.add_photo_alternate_outlined, size: 18),
                      label: const Text('Upload photos'),
                    ),
                  ),
                ]),
        ),
      ),
    );
  }
}
