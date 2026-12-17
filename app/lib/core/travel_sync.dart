import 'dart:io';
import 'package:flutter/foundation.dart' show ValueNotifier;
import 'package:path_provider/path_provider.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:web_socket_channel/web_socket_channel.dart';
import 'api.dart';
import 'data.dart';
import 'session.dart';

/// The socket carries invalidations only. Fetch each payload with normal member permissions.
final updatesProvider =
    StreamProvider.autoDispose.family<int, String>((ref, id) {
  final session = ref.watch(sessionProvider);
  final controller = StreamController<int>();
  bool disposed = false;
  Timer? retry;
  Timer? handshake;
  WebSocketChannel? socket;
  int count = 0;
  void connect() async {
    if (disposed || !session.signedIn) return;
    try {
      final http = Uri.parse(ref.read(apiProvider).url('/trips/$id/updates'));
      final channel = WebSocketChannel.connect(
          http.replace(scheme: http.scheme == 'https' ? 'wss' : 'ws'));
      socket = channel;
      final timeout = Completer<void>();
      handshake = Timer(
          const Duration(seconds: 8),
          () =>
              timeout.completeError(TimeoutException("Connection timed out")));
      await Future.any([channel.ready, timeout.future]);
      handshake?.cancel();
      if (disposed) return;
      channel.sink.add(session.token);
      await for (final message in channel.stream) {
        if (disposed) return;
        if (message == 'refresh') controller.add(++count);
      }
    } catch (_) {
      // Foreground polling continues if WebSockets are unavailable.
    } finally {
      handshake?.cancel();
      socket?.sink.close();
      if (!disposed) retry = Timer(const Duration(seconds: 15), connect);
    }
  }

  ref.onDispose(() {
    disposed = true;
    handshake?.cancel();
    retry?.cancel();
    socket?.sink.close();
    controller.close();
  });
  connect();
  return controller.stream;
});

class TravelCache {
  static const store = FlutterSecureStorage();
  final String prefix;
  TravelCache(SessionState user)
      : prefix =
            'travel.${base64Url.encode(utf8.encode(user.serverUrl))}.${user.userId}.';
  static final changed = ValueNotifier<int>(0);
  static Completer<void>? _writes;
  static final _syncing = <String>{};

  // Serialize read-modify-write operations even across different screens.
  Future<T> _local<T>(Future<T> Function() work) async {
    final previous = _writes;
    final current = _writes = Completer<void>();
    try {
      if (previous != null) await previous.future;
      return await work();
    } finally {
      if (identical(_writes, current)) _writes = null;
      current.complete();
    }
  }

  Future<Json> _read(String id) async {
    final raw = await store.read(key: '${prefix}pack.$id');
    if (raw == null) throw StateError('Offline copy missing');
    return jsonDecode(raw) as Json;
  }

  Future<void> _put(String id, Json data) async {
    await store.write(key: '${prefix}pack.$id', value: jsonEncode(data));
    changed.value++;
  }

  Json _merge(Json trip, Json? old) => {
        ...trip,
        'maps': old?['maps'] ?? {},
        'bookings': old?['bookings'] ?? {},
        'notes': old?['notes'] ?? [],
        'saved': DateTime.now().toIso8601String(),
        'changes': []
      };

  Future<void> download(Api api, String id, {bool replace = false}) async {
    final trip = await api.get('/trips/$id/offline') as Json;
    await save(id, trip, replace: replace);
  }

  Future<void> save(String id, Json trip, {bool replace = false}) =>
      _local(() async {
        final raw = await store.read(key: '${prefix}pack.$id');
        final Json? old = raw == null ? null : jsonDecode(raw);
        if ((old?['changes'] as List? ?? []).isNotEmpty &&
            !(replace && old?['problem'] != null)) {
          throw StateError('Sync your changes in Offline trips first.');
        }
        await _put(id, _merge({...trip, 'id': id}, old));
      });

  Future<void> saveNotes(String id, List notes) => _local(() async {
        await _put(id, {...await _read(id), 'notes': notes});
      });

  Future<void> record(String id, Json event) => _local(() async {
        final t = await _read(id);
        if (t['problem'] != null)
          throw StateError('Review the sync problem first.');
        final changes = t['changes'] as List;
        if (changes.length >= 200)
          throw StateError('Sync your 200 pending changes first.');
        changes.add({...event, 'at': DateTime.now().toUtc().toIso8601String()});
        await _put(id, t);
      });

  Future<void> syncChanges(Api api) async {
    for (final entry in await list('pack')) {
      final String id = entry['id'];
      final key = prefix + id;
      if ((entry['changes'] as List? ?? []).isEmpty ||
          entry['problem'] != null ||
          !_syncing.add(key)) continue;
      try {
        // Freeze the request across uncertain responses. New edits stay behind it.
        final batch = await _local(() async {
          final t = await _read(id);
          if (t['problem'] != null || (t['changes'] as List).isEmpty)
            return null;
          t['sending'] ??=
              withId({'version': t['version'], 'changes': t['changes']});
          await _put(id, t);
          return t['sending'] as Json;
        });
        if (batch == null) continue;
        final result =
            await api.post('/trips/$id/offline', data: batch) as Json;
        await _local(() async {
          final old = await _read(id);
          final remaining = (old['changes'] as List)
              .skip((batch['changes'] as List).length)
              .toList();
          final moved = remaining.any(
              (e) => const {'reach', 'leave', 'skip'}.contains(e['action']));
          final stale = moved &&
              (result['applied_version'] != result['version'] ||
                  (batch['version'] != result['applied_version'] &&
                      !(batch['changes'] as List).any((e) => const {
                            'reach',
                            'leave',
                            'skip'
                          }.contains(e['action']))));
          await _put(id, {
            ..._merge(result, old),
            'changes': remaining,
            if (stale)
              'problem':
                  'The group moved while these updates were pending. Check your saved changes.'
          });
        });
      } on ApiError catch (e) {
        if (!{400, 403, 404, 409, 422}.contains(e.status)) break;
        await _local(
            () async => _put(id, {...await _read(id), 'problem': e.message}));
      } finally {
        _syncing.remove(key);
      }
    }
  }

  Future<File> bookingFile(String id, String doc) async {
    final dir = await getApplicationSupportDirectory();
    final key = base64Url.encode(utf8.encode('$prefix$id.$doc'));
    return File('${dir.path}/booking-$key.bin');
  }

  Future<void> keepBooking(Api api, String id, Json doc) async {
    if (!await store.containsKey(key: '${prefix}pack.$id'))
      await download(api, id);
    final String key = doc['id'];
    final bytes = await api.downloadBytes('/trips/$id/documents/$key');
    await _local(() async {
      final pack = await _read(id);
      final file = await bookingFile(id, key);
      final tmp = File('${file.path}.part');
      try {
        await tmp.writeAsBytes(bytes, flush: true);
        await tmp.rename(file.path);
        (pack['bookings'] ??= {})[key] = doc;
        await _put(id, pack);
      } finally {
        if (await tmp.exists()) await tmp.delete();
      }
    });
  }

  Future<void> forgetBooking(String id, String key) => _local(() async {
        final file = await bookingFile(id, key);
        if (await file.exists()) await file.delete();
        if (!await store.containsKey(key: '${prefix}pack.$id')) return;
        final pack = await _read(id);
        pack['bookings']?.remove(key);
        await _put(id, pack);
      });

  Future<File> dayFile(String id, int day) async {
    final dir = await getApplicationSupportDirectory();
    final filename = base64Url.encode(utf8.encode('$prefix$id.$day'));
    return File('${dir.path}/map-$filename.png');
  }

  Future<String> saveMap(String id, int day, Json data) => _local(() async {
        final key = '${prefix}pack.$id';
        final raw = await store.read(key: key);
        if (raw == null) throw StateError('Save the trip first');
        final pack = jsonDecode(raw) as Json;
        final file = await dayFile(id, day);
        final tmp = File('${file.path}.part');
        await tmp.writeAsBytes(base64Decode(data['png']), flush: true);
        await tmp.rename(file.path);
        final label =
            "${data['covered']}/${data['count']} stops · ${DateTime.now().toString().substring(0, 16)}";
        pack['maps']['$day'] = label;
        await store.write(key: key, value: jsonEncode(pack));
        return label;
      });

  Future<void> remove(String id) => _local(() async {
        final key = '${prefix}pack.$id';
        final raw = await store.read(key: key);
        if (raw != null) {
          if ((jsonDecode(raw)['changes'] as List? ?? []).isNotEmpty)
            throw StateError('Sync pending changes first');
          for (final key in (jsonDecode(raw)['bookings'] as Map? ?? {}).keys) {
            final file = await bookingFile(id, key);
            if (await file.exists()) await file.delete();
          }
          for (final d in (jsonDecode(raw)['maps'] as Map? ?? {}).keys) {
            final file = await dayFile(id, int.parse(d));
            if (await file.exists()) await file.delete();
          }
        }
        await store.delete(key: key);
        changed.value++;
      });

  Future<List<Json>> list(String kind) async {
    final all = await store.readAll();
    return [
      for (final e in all.entries)
        if (e.key.startsWith('$prefix$kind.'))
          Json.from(jsonDecode(e.value) as Map)
    ];
  }

  Future<bool> submit(Api api, String id, Json expense) async {
    final body = withId(expense);
    try {
      await api.post('/trips/$id/expenses', data: body);
      return true;
    } on ApiError catch (e) {
      if (e.status != null && e.status! < 500) rethrow;
      await enqueue(id, body);
      return false;
    }
  }

  Json withId(Json expense) {
    final rid = DateTime.now().microsecondsSinceEpoch.toString() +
        Random.secure().nextInt(100000000).toString();
    return {...expense, 'request_id': rid};
  }

  Future<void> discard(String rid) =>
      store.delete(key: '${prefix}rejected.$rid');
  Future<void> enqueue(String id, Json expense) async {
    final body = expense.containsKey('request_id') ? expense : withId(expense);
    await store.write(
        key: '${prefix}outbox.${body['request_id']}',
        value: jsonEncode({'trip': id, 'body': body}));
  }

  Future<int> flush(Api api) async {
    int pending = 0;
    for (final item in await list('outbox')) {
      final body = item['body'];
      try {
        await api.post('/trips/${item['trip']}/expenses', data: body);
        await store.delete(key: '${prefix}outbox.${body['request_id']}');
      } on ApiError catch (e) {
        if (const {400, 403, 404, 409, 422}.contains(e.status)) {
          final rid = body['request_id'];
          await store.write(
              key: '${prefix}rejected.$rid',
              value: jsonEncode({...item, 'error': e.message}));
          await store.delete(key: '${prefix}outbox.$rid');
        }
        pending++;
      }
    }
    return pending;
  }
}
