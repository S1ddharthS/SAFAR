import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'api.dart';
import 'session.dart';

typedef Json = Map<String, dynamic>;

List<Json> _list(dynamic data) => (data as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();

Json _map(dynamic data) => Map<String, dynamic>.from(data as Map);

String _uid(Ref ref) => ref.watch(sessionProvider.select((s) => s.userId));

final myTripsProvider = FutureProvider.autoDispose<List<Json>>((ref) async {
  _uid(ref);
  return _list(await ref.watch(apiProvider).get('/trips'));
});

final exploreQueryProvider = StateProvider<String>((ref) => '');

final exploreProvider = FutureProvider.autoDispose<List<Json>>((ref) async {
  _uid(ref);
  final q = ref.watch(exploreQueryProvider);
  return _list(await ref.watch(apiProvider).get('/explore', query: {if (q.isNotEmpty) 'q': q}));
});

final tripProvider = FutureProvider.autoDispose.family<Json, String>((ref, id) async {
  _uid(ref);
  return _map(await ref.watch(apiProvider).get('/trips/$id'));
});

final photosProvider = FutureProvider.autoDispose.family<List<Json>, String>((ref, tripId) async {
  _uid(ref);
  return _list(await ref.watch(apiProvider).get('/trips/$tripId/photos'));
});

final photoReviewProvider = FutureProvider.autoDispose.family<Json, ({String tripId, String status})>((ref, arg) async {
  _uid(ref);
  return _map(await ref.watch(apiProvider).get('/trips/${arg.tripId}/photos/review', query: {'status': arg.status, 'limit': 100}));
});

final myAlbumProvider = FutureProvider.autoDispose.family<Json, String>((ref, tripId) async {
  _uid(ref);
  return _map(await ref.watch(apiProvider).get('/trips/$tripId/album/me'));
});

final myGalleryProvider = FutureProvider.autoDispose.family<Json, ({String tripId, String filter})>((ref, arg) async {
  _uid(ref);
  return _map(await ref.watch(apiProvider).get(
        '/trips/${arg.tripId}/album/me/gallery',
        query: {'filter': arg.filter, 'limit': 60},
      ));
});

final faceProfileProvider = FutureProvider.autoDispose.family<Json, String>((ref, tripId) async {
  _uid(ref);
  return _map(await ref.watch(apiProvider).get('/trips/$tripId/album/me/face-profile'));
});

final albumLinkResolveProvider = FutureProvider.autoDispose.family<Json, String>((ref, opaqueId) async {
  _uid(ref);
  return _map(await ref.watch(apiProvider).get('/album-links/$opaqueId'));
});

final joinRequestsProvider = FutureProvider.autoDispose.family<List<Json>, String>((ref, tripId) async {
  _uid(ref);
  return _list(await ref.watch(apiProvider).get('/trips/$tripId/join-requests'));
});

final matchesProvider = FutureProvider.autoDispose.family<List<Json>, String>((ref, tripId) async {
  _uid(ref);
  return _list(await ref.watch(apiProvider).get('/trips/$tripId/matches'));
});

final myRequestsProvider = FutureProvider.autoDispose<Json>((ref) async {
  _uid(ref);
  return _map(await ref.watch(apiProvider).get('/me/join-requests'));
});

final healthProvider = FutureProvider.autoDispose<Json>((ref) async {
  return _map(await ref.watch(apiProvider).get('/health'));
});

// ---------------------------------------------------------------- notifications

final notificationsProvider = FutureProvider.autoDispose<Json>((ref) async {
  _uid(ref);
  return _map(await ref.watch(apiProvider).get('/me/notifications'));
});

/// Unread notification count, refreshed by the app shell every 30 s.
final unreadNotificationsProvider = StateProvider<int>((ref) => 0);

// ---------------------------------------------------------------- trip tools

final checklistProvider = FutureProvider.autoDispose.family<List<Json>, String>((ref, tripId) async {
  _uid(ref);
  return _list(await ref.watch(apiProvider).get('/trips/$tripId/checklist'));
});

final expensesProvider = FutureProvider.autoDispose.family<List<Json>, String>((ref, tripId) async {
  _uid(ref);
  final res = _map(await ref.watch(apiProvider).get('/trips/$tripId/expenses'));
  return _list(res['items']);
});

final balancesProvider = FutureProvider.autoDispose.family<Json, String>((ref, tripId) async {
  _uid(ref);
  return _map(await ref.watch(apiProvider).get('/trips/$tripId/expenses/balances'));
});

final proposalsProvider = FutureProvider.autoDispose.family<List<Json>, String>((ref, tripId) async {
  _uid(ref);
  return _list(await ref.watch(apiProvider).get('/trips/$tripId/proposals'));
});

final weatherProvider = FutureProvider.autoDispose.family<List<Json>, String>((ref, tripId) async {
  _uid(ref);
  return _list(await ref.watch(apiProvider).get('/trips/$tripId/weather'));
});

final checkInsProvider = FutureProvider.autoDispose.family<List<Json>, String>((ref, tripId) async {
  _uid(ref);
  return _list(await ref.watch(apiProvider).get('/trips/$tripId/check-ins'));
});

// ---------------------------------------------------------------- me

final invitationsProvider = FutureProvider.autoDispose<List<Json>>((ref) async {
  _uid(ref);
  return _list(await ref.watch(apiProvider).get('/me/invitations'));
});

final safetyProvider = FutureProvider.autoDispose<Json>((ref) async {
  _uid(ref);
  return _map(await ref.watch(apiProvider).get('/me/safety'));
});
