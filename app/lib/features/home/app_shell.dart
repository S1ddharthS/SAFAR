import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/api.dart';
import '../../core/data.dart';
import '../../core/widgets.dart';

/// Bottom-navigation shell: Home · Explore · Plan (AI) · Trips · Profile.
/// Also polls the notification count every 30 seconds.
class AppShell extends ConsumerStatefulWidget {
  const AppShell({super.key, required this.shell});
  final StatefulNavigationShell shell;

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell> with WidgetsBindingObserver {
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

  Future<void> _poll() async {
    try {
      final res = await ref.read(apiProvider).get('/me/notifications') as Map;
      if (!mounted) return;
      final unread = res['unread'] as int? ?? 0;
      final before = ref.read(unreadNotificationsProvider);
      ref.read(unreadNotificationsProvider.notifier).state = unread;
      if (unread > before) {
        // Something happened: refresh lists that may show it.
        ref.invalidate(myTripsProvider);
        ref.invalidate(myRequestsProvider);
      }
    } catch (_) {}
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
    return Scaffold(
      extendBody: true,
      body: ThreeUiBackdrop(
        intensity: ThreeUiBackdropIntensity.rich,
        child: shell,
      ),
      bottomNavigationBar: ThreeFloatingDock(
        currentIndex: shell.currentIndex,
        onSelected: (i) => shell.goBranch(i, initialLocation: i == shell.currentIndex),
        items: const [
          ThreeDockItem(icon: Icons.home_outlined, selectedIcon: Icons.home_rounded, label: 'Home'),
          ThreeDockItem(icon: Icons.explore_outlined, selectedIcon: Icons.explore, label: 'Explore'),
          ThreeDockItem(icon: Icons.auto_awesome_outlined, selectedIcon: Icons.auto_awesome, label: 'Plan'),
          ThreeDockItem(icon: Icons.luggage_outlined, selectedIcon: Icons.luggage, label: 'Trips'),
          ThreeDockItem(icon: Icons.person_outline, selectedIcon: Icons.person, label: 'Profile'),
        ],
      ),
    );
  }
}
