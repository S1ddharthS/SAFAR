import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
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

  String get _id => widget.trip['id'] as String;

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
      // Camera shots: we know exactly when and where they were taken.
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
      ref.invalidate(photosProvider(_id));
      ref.invalidate(tripProvider(_id));
      if (mounted) {
        toast(
          context,
          '$uploaded uploaded · ${res['with_gps']} with location'
          '${skipped.isNotEmpty ? ' · ${skipped.length} skipped (${(skipped.first as Map)['reason']})' : ''}',
        );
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
      ref.invalidate(photosProvider(_id));
    } catch (e) {
      if (mounted) toast(context, e.toString(), error: true);
    }
  }

  void _open(Json photo) {
    final myId = ref.read(sessionProvider).userId;
    final canDelete = photo['user']['id'] == myId || widget.trip['my_role'] == 'owner';
    showSafarSheet<void>(
      context,
      builder: (c) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(c).height * 0.5),
          child: InteractiveViewer(
            child: NetImage('${photo['url']}', fit: BoxFit.contain, borderRadius: BorderRadius.circular(18)),
          ),
        ),
        const SizedBox(height: 14),
        if ('${photo['caption'] ?? ''}'.isNotEmpty) ...[
          Text('${photo['caption']}', style: c.texts.titleMedium),
          const SizedBox(height: 4),
        ],
        Text(
          [
            'by ${photo['user']['name']}',
            if (DateTime.tryParse('${photo['taken_at'] ?? ''}') case final taken?) DateFormat('d MMM, HH:mm').format(taken),
            if ('${photo['place_name'] ?? ''}'.isNotEmpty) '${photo['place_name']}',
          ].join(' · '),
          style: c.texts.bodySmall,
        ),
        const SizedBox(height: 10),
        Wrap(spacing: 6, runSpacing: 6, children: [
          if (photo['analyzed'] == true) StatusChip('Score ${photo['aesthetic']}/10', tone: ChipTone.jade, icon: Icons.auto_awesome),
          if (photo['is_blurry'] == true) const StatusChip('Blurry', tone: ChipTone.rose, icon: Icons.blur_on),
          StatusChip('Location: ${photo['location_source']}', icon: Icons.place_outlined),
          for (final t in (photo['tags'] as List? ?? const [])) StatusChip('$t', tone: ChipTone.ember),
        ]),
        if (canDelete) ...[
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: () {
                Navigator.pop(c);
                _delete(photo);
              },
              icon: Icon(Icons.delete_outline, color: c.safar.rose),
              label: Text('Delete photo', style: TextStyle(color: c.safar.rose)),
            ),
          ),
        ],
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final photos = ref.watch(photosProvider(_id));
    final busy = _progress != null;
    return Scaffold(
      body: RefreshIndicator(
        onRefresh: () => ref.refresh(photosProvider(_id).future),
        child: AsyncView(
          value: photos,
          onRetry: () => ref.invalidate(photosProvider(_id)),
          builder: (list) {
            if (list.isEmpty) {
              return ListView(children: const [
                SizedBox(height: 40),
                SafarEmpty(
                  icon: Icons.add_photo_alternate_outlined,
                  title: 'Add your trip photos',
                  message: 'Everyone in the trip can upload. Photo time and GPS are read automatically, '
                      'then AI turns them into an album.',
                ),
              ]);
            }
            final contributors = list.map((p) => p['user']['name']).toSet();
            final withGps = list.where((p) => p['location_source'] == 'exif' || p['location_source'] == 'gallery').length;
            return CustomScrollView(physics: const AlwaysScrollableScrollPhysics(), slivers: [
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(18, 12, 18, 12),
                sliver: SliverToBoxAdapter(
                  child: Row(children: [
                    Expanded(child: StatTile(label: 'Photos', value: '${list.length}', icon: Icons.photo_library_outlined)),
                    const SizedBox(width: 10),
                    Expanded(child: StatTile(label: 'People', value: '${contributors.length}', icon: Icons.group_outlined)),
                    const SizedBox(width: 10),
                    Expanded(child: StatTile(label: 'With GPS', value: '$withGps', icon: Icons.gps_fixed)),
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
                    return GestureDetector(
                      onTap: () => _open(p),
                      child: Stack(fit: StackFit.expand, children: [
                        NetImage('${p['thumb_url']}', borderRadius: BorderRadius.circular(12)),
                        if (p['is_blurry'] == true)
                          const Positioned(right: 5, top: 5, child: Icon(Icons.blur_on, color: Colors.white, size: 18)),
                      ]),
                    );
                  },
                ),
              ),
            ]);
          },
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
