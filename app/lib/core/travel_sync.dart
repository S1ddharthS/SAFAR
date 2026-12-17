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
  WebSocketChannel? socket;
  int count = 0;
  void connect() async {
    if (disposed || !session.signedIn) return;
    try {
      final http = Uri.parse(ref.read(apiProvider).url('/trips/$id/updates'));
      final channel = WebSocketChannel.connect(
          http.replace(scheme: http.scheme == 'https' ? 'wss' : 'ws'));
      socket = channel;
      await channel.ready.timeout(const Duration(seconds: 8));
      if (disposed) return;
      channel.sink.add(session.token);
      await for (final message in channel.stream) {
        if (disposed) return;
        if (message == 'refresh') controller.add(++count);
      }
    } catch (_) {
      // Foreground polling continues if WebSockets are unavailable.
    } finally {
      socket?.sink.close();
      if (!disposed) retry = Timer(const Duration(seconds: 15), connect);
    }
  }

  ref.onDispose(() {
    disposed = true;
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
  Future<void> save(String id, Json trip) async {
    final old = await store.read(key: '${prefix}pack.$id');
    final pack = {
      'notes': old == null ? [] : jsonDecode(old)['notes'] ?? [],
      'id': id,
      'title': trip['title'],
      'plan': trip['plan'],
      'members': (trip['members'] as List)
          .map((m) => {'id': m['id'], 'name': m['name']})
          .toList(),
      'saved': DateTime.now().toIso8601String()
    };
    await store.write(key: '${prefix}pack.$id', value: jsonEncode(pack));
  }

  Future<void> saveNotes(String id, List notes) async {
    final key = '${prefix}pack.$id';
    final raw = await store.read(key: key);
    if (raw == null) throw StateError('Offline copy missing');
    await store.write(
        key: key,
        value: jsonEncode({...jsonDecode(raw) as Map, 'notes': notes}));
  }

  Future<void> remove(String id) => store.delete(key: '${prefix}pack.$id');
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
