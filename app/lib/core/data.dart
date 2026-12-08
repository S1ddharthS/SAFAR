import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'api.dart';

typedef Json = Map<String, dynamic>;

List<Json> _list(dynamic data) => (data as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();

final myTripsProvider = FutureProvider.autoDispose<List<Json>>((ref) async {
  return _list(await ref.watch(apiProvider).get('/trips'));
});

final exploreQueryProvider = StateProvider<String>((ref) => '');

final exploreProvider = FutureProvider.autoDispose<List<Json>>((ref) async {
  final q = ref.watch(exploreQueryProvider);
  return _list(await ref.watch(apiProvider).get('/explore', query: {if (q.isNotEmpty) 'q': q}));
});

final tripProvider = FutureProvider.autoDispose.family<Json, String>((ref, id) async {
  return Map<String, dynamic>.from(await ref.watch(apiProvider).get('/trips/$id') as Map);
});

final photosProvider = FutureProvider.autoDispose.family<List<Json>, String>((ref, tripId) async {
  return _list(await ref.watch(apiProvider).get('/trips/$tripId/photos'));
});

final albumsProvider = FutureProvider.autoDispose.family<List<Json>, String>((ref, tripId) async {
  return _list(await ref.watch(apiProvider).get('/trips/$tripId/albums'));
});

final joinRequestsProvider = FutureProvider.autoDispose.family<List<Json>, String>((ref, tripId) async {
  return _list(await ref.watch(apiProvider).get('/trips/$tripId/join-requests'));
});

final matchesProvider = FutureProvider.autoDispose.family<List<Json>, String>((ref, tripId) async {
  return _list(await ref.watch(apiProvider).get('/trips/$tripId/matches'));
});

final myRequestsProvider = FutureProvider.autoDispose<Json>((ref) async {
  return Map<String, dynamic>.from(await ref.watch(apiProvider).get('/me/join-requests') as Map);
});

final healthProvider = FutureProvider.autoDispose<Json>((ref) async {
  return Map<String, dynamic>.from(await ref.watch(apiProvider).get('/health') as Map);
});

final albumProvider = FutureProvider.autoDispose.family<Json, String>((ref, id) async {
  return Map<String, dynamic>.from(await ref.watch(apiProvider).get('/albums/$id') as Map);
});

Json _map(dynamic data) => Map<String, dynamic>.from(data as Map);

// ---------------------------------------------------------------- notifications

final notificationsProvider = FutureProvider.autoDispose<Json>((ref) async {
  return _map(await ref.watch(apiProvider).get('/me/notifications'));
});

/// Unread notification count, refreshed by the app shell every 30 s.
final unreadNotificationsProvider = StateProvider<int>((ref) => 0);

// ---------------------------------------------------------------- trip tools

final checklistProvider = FutureProvider.autoDispose.family<List<Json>, String>((ref, tripId) async {
  return _list(await ref.watch(apiProvider).get('/trips/$tripId/checklist'));
});

final expensesProvider = FutureProvider.autoDispose.family<List<Json>, String>((ref, tripId) async {
  final res = _map(await ref.watch(apiProvider).get('/trips/$tripId/expenses'));
  return _list(res['items']);
});

final balancesProvider = FutureProvider.autoDispose.family<Json, String>((ref, tripId) async {
  return _map(await ref.watch(apiProvider).get('/trips/$tripId/expenses/balances'));
});

final proposalsProvider = FutureProvider.autoDispose.family<List<Json>, String>((ref, tripId) async {
  return _list(await ref.watch(apiProvider).get('/trips/$tripId/proposals'));
});

final weatherProvider = FutureProvider.autoDispose.family<List<Json>, String>((ref, tripId) async {
  return _list(await ref.watch(apiProvider).get('/trips/$tripId/weather'));
});

final checkInsProvider = FutureProvider.autoDispose.family<List<Json>, String>((ref, tripId) async {
  return _list(await ref.watch(apiProvider).get('/trips/$tripId/check-ins'));
});

// ---------------------------------------------------------------- me

final invitationsProvider = FutureProvider.autoDispose<List<Json>>((ref) async {
  return _list(await ref.watch(apiProvider).get('/me/invitations'));
});

final safetyProvider = FutureProvider.autoDispose<Json>((ref) async {
  return _map(await ref.watch(apiProvider).get('/me/safety'));
});
