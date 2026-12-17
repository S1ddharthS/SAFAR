import 'dart:convert';
import 'dart:io';
import 'package:dio/dio.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'api.dart';
import 'data.dart';
import 'travel_sync.dart';

extension OfflinePhotos on TravelCache {
  static final _busy = <String>{};
  String _key(String rid) => '${prefix}photo.$rid';

  Future<File> photoFile(Json row, {Directory? directory}) async {
    final dir = directory ?? await getApplicationSupportDirectory();
    return File('${dir.path}/pending-${row['request_id']}.img');
  }

  Future<void> _writePhoto(Json row) async {
    await TravelCache.store
        .write(key: _key(row['request_id']), value: jsonEncode(row));
    TravelCache.changed.value++;
  }

  Future<Set<String>> stagePhotos(String trip, String title, List<XFile> files,
      {Json stop = const {},
      bool camera = false,
      double? lat,
      double? lon,
      Directory? directory}) async {
    final ids = <String>{};
    final time = DateTime.now().toUtc().toIso8601String();
    for (final source in files) {
      final row = withId({
        'trip': trip,
        'title': title,
        'name': source.name,
        'stop': stop,
        'meta': {
          if (camera) 'taken_at': time,
          if (camera && lat != null) 'lat': lat,
          if (camera && lon != null) 'lon': lon
        },
        if (lat != null) 'device_lat': lat,
        if (lon != null) 'device_lon': lon
      });
      final file = await photoFile(row, directory: directory);
      try {
        final size = await source.length();
        if (size == 0 || size > 25 * 1024 * 1024) continue;
        await source.saveTo(file.path);
        if (await file.length() != size)
          throw const FileSystemException('Incomplete copy');
        await _writePhoto(row);
        ids.add(row['request_id']);
      } catch (_) {
        if (await file.exists()) await file.delete();
      }
    }
    return ids;
  }

  Future<void> _erasePhoto(Json row, Directory? directory) async {
    final file = await photoFile(row, directory: directory);
    if (await file.exists()) await file.delete();
    await TravelCache.store.delete(key: _key(row['request_id']));
    TravelCache.changed.value++;
  }

  Future<void> updatePhoto(Json row,
      {bool discard = false, bool untag = false, Directory? directory}) async {
    final key = _key(row['request_id']);
    if (!_busy.add(key)) throw StateError('Upload in progress');
    try {
      if (!await TravelCache.store.containsKey(key: key)) return;
      if (discard) {
        await _erasePhoto(row, directory);
        return;
      }
      await _writePhoto(
          {...row, 'error': null, 'untag': false, if (untag) 'stop': {}});
    } finally {
      _busy.remove(key);
    }
  }

  Future<int> sendPhotos(Api api,
      {Set<String>? only,
      Directory? directory,
      void Function(double)? progress,
      CancelToken? cancel}) async {
    int count = 0;
    final rows = (await list('photo'))
        .where((r) => only == null || only.contains(r['request_id']))
        .toList();
    for (final row in rows) {
      final String rid = row['request_id'];
      final key = _key(rid);
      if (cancel?.isCancelled == true) break;
      if (row['error'] != null || !_busy.add(key)) continue;
      try {
        if (await TravelCache.store.read(key: key) != jsonEncode(row)) continue;
        final file = await photoFile(row, directory: directory);
        if (!await file.exists()) {
          await _writePhoto({
            ...row,
            'error': 'Local copy missing. Select the original again.'
          });
          continue;
        }
        final form = FormData.fromMap({
          'request_id': rid,
          'meta': jsonEncode([row['meta']]),
          ...Map<String, dynamic>.from(row['stop']),
          for (final k in ['device_lat', 'device_lon'])
            if (row[k] != null) k: row[k]
        });
        form.files.add(MapEntry('files',
            await MultipartFile.fromFile(file.path, filename: row['name'])));
        final result = await api.upload('/trips/${row['trip']}/photos', form,
            cancel: cancel, onProgress: (n, total) {
          if (total > 0) progress?.call((count + n / total) / rows.length);
        }) as Map;
        if (result['replayed'] == true ||
            (result['uploaded'] as List).isNotEmpty) {
          await _erasePhoto(row, directory);
          count++;
        } else {
          final skipped = result['skipped'] as List;
          if (skipped.isEmpty || skipped.first['retryable'] == true) break;
          await _writePhoto({
            ...row,
            'error': skipped.first['reason'] ?? 'Unsupported photo'
          });
        }
      } on ApiError catch (e) {
        if (!{400, 403, 404, 409, 413, 415, 422}.contains(e.status)) break;
        await _writePhoto(
            {...row, 'error': e.message, 'untag': e.status == 409});
      } finally {
        _busy.remove(key);
      }
    }
    return count;
  }
}

String photoSummary(int selected, int saved, int sent) => [
      if (sent > 0) '$sent uploaded for private review',
      if (saved > sent) '${saved - sent} saved in Offline trips for sync',
      if (selected > saved)
        '${selected - saved} not saved. Check storage and 25 MB limit.'
    ].join(' · ');
