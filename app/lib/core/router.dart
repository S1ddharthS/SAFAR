import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../features/album/album_screen.dart';
import '../features/auth/login_screen.dart';
import '../features/auth/welcome_screen.dart';
import '../features/explore/explore_screen.dart';
import '../features/home/app_shell.dart';
import '../features/home/dashboard_screen.dart';
import '../features/home/my_trips_screen.dart';
import '../features/nearby/nearby_screen.dart';
import '../features/notifications/notifications_screen.dart';
import '../features/planner/planner_screen.dart';
import '../features/profile/profile_screen.dart';
import '../features/safety/safety_screen.dart';
import '../features/live/journey_screen.dart';
import '../features/live/next_place_sheet.dart' show NextPlaceScreen;
import '../features/trip/assistant_screen.dart';
import '../features/trip/chat_screen.dart';
import '../features/trip/checklist_screen.dart';
import '../features/trip/expenses_screen.dart';
import '../features/trip/proposals_screen.dart';
import '../features/trip/trip_screen.dart';
import '../features/trip/trip_sections.dart';
import 'session.dart';

class _AuthRefresh extends ChangeNotifier {
  void ping() => notifyListeners();
}

final _rootKey = GlobalKey<NavigatorState>(debugLabel: 'root');

const _publicPaths = {'/welcome', '/login', '/register'};

final routerProvider = Provider<GoRouter>((ref) {
  final refresh = _AuthRefresh();
  ref.listen(sessionProvider, (prev, next) {
    if (prev?.signedIn != next.signedIn) refresh.ping();
  });
  ref.listen(onboardingSeenProvider, (_, __) => refresh.ping());
  ref.onDispose(refresh.dispose);

  GoRoute full(String path, Widget Function(GoRouterState s) build) =>
      GoRoute(path: path, parentNavigatorKey: _rootKey, builder: (_, s) => build(s));

  return GoRouter(
    navigatorKey: _rootKey,
    initialLocation: '/home',
    refreshListenable: refresh,
    redirect: (context, state) {
      final signedIn = ref.read(sessionProvider).signedIn;
      final seen = ref.read(onboardingSeenProvider);
      final loc = state.matchedLocation;
      final public = _publicPaths.contains(loc);
      if (!signedIn) {
        if (public) return null;
        return seen ? '/login' : '/welcome';
      }
      if (public) return '/home';
      return null;
    },
    routes: [
      GoRoute(path: '/welcome', builder: (_, __) => const WelcomeScreen()),
      GoRoute(path: '/login', builder: (_, __) => const LoginScreen()),
      GoRoute(path: '/register', builder: (_, __) => const RegisterScreen()),
      StatefulShellRoute.indexedStack(
        builder: (_, __, shell) => AppShell(shell: shell),
        branches: [
          StatefulShellBranch(routes: [GoRoute(path: '/home', builder: (_, __) => const DashboardScreen())]),
          StatefulShellBranch(routes: [GoRoute(path: '/explore', builder: (_, __) => const ExploreScreen())]),
          StatefulShellBranch(routes: [GoRoute(path: '/plan', builder: (_, __) => const PlannerScreen())]),
          StatefulShellBranch(routes: [GoRoute(path: '/trips', builder: (_, __) => const MyTripsScreen())]),
          StatefulShellBranch(routes: [GoRoute(path: '/profile', builder: (_, __) => const ProfileScreen())]),
        ],
      ),
      full('/profile/edit', (_) => const EditProfileScreen()),
      full('/profile/requests', (_) => const MyRequestsScreen()),
      full('/profile/invitations', (_) => const InvitationsScreen()),
      full('/notifications', (_) => const NotificationsScreen()),
      full('/safety', (_) => const SafetyScreen()),
      full('/nearby', (_) => const NearbyScreen()),
      full('/trip/:id', (s) => TripScreen(tripId: s.pathParameters['id']!)),
      full('/trip/:id/plan', (s) => TripPlanScreen(tripId: s.pathParameters['id']!)),
      full('/trip/:id/people', (s) => TripPeopleScreen(tripId: s.pathParameters['id']!)),
      full('/trip/:id/photos', (s) => TripPhotosScreen(tripId: s.pathParameters['id']!)),
      full('/trip/:id/albums', (s) => TripAlbumsScreen(tripId: s.pathParameters['id']!)),
      full('/trip/:id/expenses', (s) => ExpensesScreen(tripId: s.pathParameters['id']!)),
      full('/trip/:id/checklist', (s) => ChecklistScreen(tripId: s.pathParameters['id']!)),
      full('/trip/:id/chat', (s) => ChatScreen(tripId: s.pathParameters['id']!)),
      full('/trip/:id/proposals', (s) => ProposalsScreen(tripId: s.pathParameters['id']!)),
      full('/trip/:id/assistant', (s) => AssistantScreen(tripId: s.pathParameters['id']!)),
      full('/trip/:id/safety', (s) => SafetyScreen(tripId: s.pathParameters['id']!)),
      full('/trip/:id/nearby', (s) => NearbyScreen(tripId: s.pathParameters['id']!)),
      full('/trip/:id/live', (s) => JourneyScreen(tripId: s.pathParameters['id']!)),
      full('/trip/:id/next/:day/:from/:to', (s) => NextPlaceScreen(
            tripId: s.pathParameters['id']!,
            day: int.tryParse(s.pathParameters['day']!) ?? 1,
            from: int.tryParse(s.pathParameters['from']!) ?? 0,
            to: int.tryParse(s.pathParameters['to']!) ?? 1,
          )),
      full('/album/:id', (s) => AlbumScreen(albumId: s.pathParameters['id']!)),
    ],
  );
});
