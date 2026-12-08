import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../features/album/album_screen.dart';
import '../features/auth/login_screen.dart';
import '../features/home/home_shell.dart';
import '../features/planner/planner_screen.dart';
import '../features/trip/trip_screen.dart';
import 'session.dart';

class _AuthRefresh extends ChangeNotifier {
  void ping() => notifyListeners();
}

final routerProvider = Provider<GoRouter>((ref) {
  final refresh = _AuthRefresh();
  ref.listen(sessionProvider, (prev, next) {
    if (prev?.signedIn != next.signedIn) refresh.ping();
  });
  ref.onDispose(refresh.dispose);

  return GoRouter(
    initialLocation: '/',
    refreshListenable: refresh,
    redirect: (context, state) {
      final signedIn = ref.read(sessionProvider).signedIn;
      final atLogin = state.matchedLocation == '/login';
      if (!signedIn && !atLogin) return '/login';
      if (signedIn && atLogin) return '/';
      return null;
    },
    routes: [
      GoRoute(path: '/login', builder: (_, __) => const LoginScreen()),
      GoRoute(path: '/', builder: (_, __) => const HomeShell()),
      GoRoute(path: '/plan', builder: (_, __) => const PlannerScreen()),
      GoRoute(
        path: '/trip/:id',
        builder: (_, state) => TripScreen(tripId: state.pathParameters['id']!),
      ),
      GoRoute(
        path: '/album/:id',
        builder: (_, state) => AlbumScreen(albumId: state.pathParameters['id']!),
      ),
    ],
  );
});
