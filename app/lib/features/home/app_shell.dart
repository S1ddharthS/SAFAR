import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/api.dart';
import '../../core/data.dart';
import '../../core/session.dart';
import '../../core/travel_sync.dart';
import '../../core/widgets.dart';

/// Bottom-navigation shell: Home · Explore · Plan (AI) · Trips · Profile.
/// Also polls the notification count every 30 seconds.
class AppShell extends ConsumerStatefulWidget {
  const AppShell({super.key, required this.shell});
  final StatefulNavigationShell shell;

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell>
    with WidgetsBindingObserver {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _poll();
    _timer = Timer.periodic(const Duration(seconds: 30), (_) => _poll());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _poll();
  }

  bool _syncing = false;
  Future<void> _poll() async {
    if (_syncing ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.paused)
      return;
    _syncing = true;
    try {
      final res = await ref.read(apiProvider).get('/me/notifications') as Map;
      if (!mounted) return;
      final user = ref.read(sessionProvider);
      if (user.signedIn) {
        final cache = TravelCache(user);
        final queued = await cache.list('outbox');
        if (queued.isNotEmpty &&
            mounted &&
            ref.read(sessionProvider).userId == user.userId) {
          await cache.flush(ref.read(apiProvider));
          if (!mounted) return;
          for (final entry in queued) {
            ref.invalidate(expensesProvider(entry['trip']));
            ref.invalidate(balancesProvider(entry['trip']));
          }
        }
      }
      final unread = res['unread'] as int? ?? 0;
      final before = ref.read(unreadNotificationsProvider);
      ref.read(unreadNotificationsProvider.notifier).state = unread;
      if (unread > before) {
        // Something happened: refresh lists that may show it.
        ref.invalidate(myTripsProvider);
        ref.invalidate(myRequestsProvider);
      }
    } catch (_) {
    } finally {
      _syncing = false;
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final shell = widget.shell;
    final palette = context.safar;
    if (palette.isClassic) {
      return Scaffold(
        body: shell,
        bottomNavigationBar: Container(
          decoration: BoxDecoration(
            color: palette.surface,
            border: Border(top: BorderSide(color: palette.line, width: 0.8)),
            boxShadow: [
              BoxShadow(
                  color: palette.shadow.withValues(alpha: 0.05),
                  blurRadius: 18,
                  offset: const Offset(0, -4))
            ],
          ),
          child: NavigationBar(
            selectedIndex: shell.currentIndex,
            onDestinationSelected: (i) =>
                shell.goBranch(i, initialLocation: i == shell.currentIndex),
            destinations: const [
              NavigationDestination(
                  icon: Icon(Icons.home_outlined),
                  selectedIcon: Icon(Icons.home_rounded),
                  label: 'Home'),
              NavigationDestination(
                  icon: Icon(Icons.explore_outlined),
                  selectedIcon: Icon(Icons.explore),
                  label: 'Explore'),
              NavigationDestination(
                  icon: Icon(Icons.auto_awesome_outlined),
                  selectedIcon: Icon(Icons.auto_awesome),
                  label: 'Plan'),
              NavigationDestination(
                  icon: Icon(Icons.luggage_outlined),
                  selectedIcon: Icon(Icons.luggage),
                  label: 'Trips'),
              NavigationDestination(
                  icon: Icon(Icons.person_outline),
                  selectedIcon: Icon(Icons.person),
                  label: 'Profile'),
            ],
          ),
        ),
      );
    }
    return Scaffold(
      extendBody: true,
      body: ThreeUiBackdrop(
        intensity: ThreeUiBackdropIntensity.rich,
        child: shell,
      ),
      bottomNavigationBar: ThreeFloatingDock(
        currentIndex: shell.currentIndex,
        onSelected: (i) =>
            shell.goBranch(i, initialLocation: i == shell.currentIndex),
        items: const [
          ThreeDockItem(
              icon: Icons.home_outlined,
              selectedIcon: Icons.home_rounded,
              label: 'Home'),
          ThreeDockItem(
              icon: Icons.explore_outlined,
              selectedIcon: Icons.explore,
              label: 'Explore'),
          ThreeDockItem(
              icon: Icons.auto_awesome_outlined,
              selectedIcon: Icons.auto_awesome,
              label: 'Plan'),
          ThreeDockItem(
              icon: Icons.luggage_outlined,
              selectedIcon: Icons.luggage,
              label: 'Trips'),
          ThreeDockItem(
              icon: Icons.person_outline,
              selectedIcon: Icons.person,
              label: 'Profile'),
        ],
      ),
    );
  }
}
