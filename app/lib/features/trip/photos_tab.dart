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
import '../../core/theme.dart';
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
    showDialog(
      context: context,
      builder: (c) => Dialog(
        insetPadding: const EdgeInsets.all(12),
        clipBehavior: Clip.antiAlias,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Flexible(child: InteractiveViewer(child: NetImage('${photo['url']}', fit: BoxFit.contain))),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              if ('${photo['caption']}'.isNotEmpty) Text('${photo['caption']}', style: const TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 4),
              Text(
                [
                  'by ${photo['user']['name']}',
                  DateFormat('d MMM, HH:mm').format(DateTime.parse('${photo['taken_at']}')),
                  if ('${photo['place_name']}'.isNotEmpty) '${photo['place_name']}',
                ].join(' · '),
                style: const TextStyle(color: SafarColors.muted, fontSize: 13),
              ),
              const SizedBox(height: 6),
              Wrap(spacing: 6, runSpacing: 6, children: [
                if (photo['analyzed'] == true) Pill('Score ${photo['aesthetic']}/10', icon: Icons.auto_awesome),
                if (photo['is_blurry'] == true) const Pill('Blurry', icon: Icons.blur_on, color: Colors.orange),
                Pill('Location: ${photo['location_source']}', icon: Icons.place_outlined, color: Colors.indigo),
                for (final t in (photo['tags'] as List? ?? const [])) Pill('$t', color: SafarColors.coral),
              ]),
              if (canDelete)
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton.icon(
                    onPressed: () {
                      Navigator.pop(c);
                      _delete(photo);
                    },
                    icon: const Icon(Icons.delete_outline),
                    label: const Text('Delete'),
                  ),
                ),
            ]),
          ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final photos = ref.watch(photosProvider(_id));
    return Stack(children: [
      RefreshIndicator(
        onRefresh: () => ref.refresh(photosProvider(_id).future),
        child: AsyncBody(
          value: photos,
          onRetry: () => ref.invalidate(photosProvider(_id)),
          data: (list) {
            if (list.isEmpty) {
              return ListView(children: const [
                SizedBox(height: 40),
                EmptyState(
                  icon: Icons.add_photo_alternate_outlined,
                  title: 'Add your trip photos',
                  message: 'Everyone in the trip can upload. Photo time and GPS are read automatically, then AI turns them into an album.',
                ),
              ]);
            }
            final contributors = list.map((p) => p['user']['name']).toSet();
            final withGps = list.where((p) => p['location_source'] == 'exif' || p['location_source'] == 'gallery').length;
            return CustomScrollView(slivers: [
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                sliver: SliverToBoxAdapter(
                  child: Wrap(spacing: 6, runSpacing: 6, children: [
                    Pill('${list.length} photos', icon: Icons.photo_library_outlined),
                    Pill('${contributors.length} contributor(s)', icon: Icons.group_outlined),
                    Pill('$withGps with GPS', icon: Icons.gps_fixed, color: Colors.indigo),
                  ]),
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 110),
                sliver: SliverGrid.builder(
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 140,
                    mainAxisSpacing: 4,
                    crossAxisSpacing: 4,
                  ),
                  itemCount: list.length,
                  itemBuilder: (context, i) {
                    final p = list[i];
                    return GestureDetector(
                      onTap: () => _open(p),
                      child: Stack(fit: StackFit.expand, children: [
                        NetImage('${p['thumb_url']}', borderRadius: BorderRadius.circular(8)),
                        if (p['is_blurry'] == true)
                          const Positioned(right: 4, top: 4, child: Icon(Icons.blur_on, color: Colors.white, size: 18)),
                      ]),
                    );
                  },
                ),
              ),
            ]);
          },
        ),
      ),
      if (_progress != null)
        Positioned(
          left: 16,
          right: 16,
          bottom: 90,
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(_status),
                    const SizedBox(height: 6),
                    LinearProgressIndicator(value: _progress == 0 ? null : _progress),
                  ]),
                ),
                IconButton(icon: const Icon(Icons.close), onPressed: () => _cancel?.cancel()),
              ]),
            ),
          ),
        ),
      Positioned(
        right: 16,
        bottom: 16,
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          FloatingActionButton(
            heroTag: 'camera',
            onPressed: _progress != null ? null : () => _pick(camera: true),
            child: const Icon(Icons.photo_camera_outlined),
          ),
          const SizedBox(width: 10),
          FloatingActionButton.extended(
            heroTag: 'upload',
            onPressed: _progress != null ? null : () => _pick(camera: false),
            icon: const Icon(Icons.add_photo_alternate_outlined),
            label: const Text('Upload photos'),
          ),
        ]),
      ),
    ]);
  }
}
