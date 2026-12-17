import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/api.dart';
import '../../core/data.dart';
import '../../core/device.dart';
import '../../core/widgets.dart';

IconData notificationIcon(String kind) => switch (kind) {
      'join_request' => Icons.waving_hand_outlined,
      'join_approved' || 'invitation_accepted' || 'member_joined' => Icons.how_to_reg_outlined,
      'join_declined' => Icons.do_not_disturb_on_outlined,
      'invitation' => Icons.mail_outline,
      'match' => Icons.connect_without_contact,
      'expense' || 'settlement' => Icons.account_balance_wallet_outlined,
      'proposal' || 'proposal_applied' => Icons.how_to_vote_outlined,
      'photo_review_needed' => Icons.fact_check_outlined,
      'album_ready' => Icons.auto_stories_outlined,
      'check_in' => Icons.verified_user_outlined,
      'sos' => Icons.sos_outlined,
      _ => Icons.notifications_none,
    };

/// Bell with unread badge; opens the inbox.
class NotificationBell extends ConsumerWidget {
  const NotificationBell({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final unread = ref.watch(unreadNotificationsProvider);
    return IconButton(
      tooltip: 'Notifications',
      onPressed: () => context.push('/notifications'),
      icon: Badge(
        isLabelVisible: unread > 0,
        label: Text(unread > 9 ? '9+' : '$unread'),
        backgroundColor: context.safar.ember,
        child: const Icon(Icons.notifications_none_rounded),
      ),
    );
  }
}

/// Small count badge used on icons (chat unread etc.).
class CountBadge extends StatelessWidget {
  const CountBadge({super.key, required this.count, required this.child});
  final int count;
  final Widget child;

  @override
  Widget build(BuildContext context) => Badge(
        isLabelVisible: count > 0,
        label: Text(count > 9 ? '9+' : '$count'),
        backgroundColor: context.safar.ember,
        child: child,
      );
}

class NotificationsScreen extends ConsumerWidget {
  const NotificationsScreen({super.key});

  static const _shellRoots = {'/home', '/explore', '/plan', '/trips', '/profile'};

  Future<void> _open(BuildContext context, WidgetRef ref, Json n) async {
    if (n['read'] != true) {
      ref.read(apiProvider).post('/notifications/${n['id']}/read').ignore();
      ref.read(unreadNotificationsProvider.notifier).update((c) => c > 0 ? c - 1 : 0);
    }
    final link = '${n['link'] ?? ''}';
    if (_shellRoots.contains(link)) {
      context.go(link);
    } else if (link.startsWith('/')) {
      await context.push(link);
    }
    ref.invalidate(notificationsProvider);
  }

  Future<void> _readAll(BuildContext context, WidgetRef ref) async {
    try {
      await ref.read(apiProvider).post('/me/notifications/read-all');
      ref.read(unreadNotificationsProvider.notifier).state = 0;
      ref.invalidate(notificationsProvider);
    } catch (e) {
      if (context.mounted) toast(context, e.toString(), error: true);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(notificationsProvider);
    ref.listen(notificationsProvider, (_, next) {
      final unread = next.valueOrNull?['unread'];
      if (unread is int) ref.read(unreadNotificationsProvider.notifier).state = unread;
    });
    final palette = context.safar;
    return Scaffold(
      appBar: AppBar(
        leading: const SafarBackButton(),
        title: const Text('Notifications'),
        actions: [
          TextButton(onPressed: () => _readAll(context, ref), child: const Text('Mark all read')),
          const SizedBox(width: 6),
        ],
      ),
      body: AsyncView(
        value: data,
        onRetry: () => ref.invalidate(notificationsProvider),
        builder: (res) {
          final items = (res['items'] as List).map((e) => Json.from(e as Map)).toList();
          if (items.isEmpty) {
            return const SafarEmpty(
              icon: Icons.notifications_none_rounded,
              title: 'All quiet',
              message: 'Join requests, expenses, votes and album alerts will show up here.',
            );
          }
          return RefreshIndicator(
            onRefresh: () async => ref.invalidate(notificationsProvider),
            child: ListView.separated(
              padding: const EdgeInsets.fromLTRB(18, 6, 18, 28),
              itemCount: items.length,
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (context, i) {
                final n = items[i];
                final unread = n['read'] != true;
                final sos = n['kind'] == 'sos';
                return SafarCard(
                  onTap: () => _open(context, ref, n),
                  padding: const EdgeInsets.all(14),
                  radius: 18,
                  color: sos ? palette.rose.withValues(alpha: 0.08) : unread ? palette.emberSoft.withValues(alpha: 0.55) : null,
                  borderColor: sos ? palette.rose.withValues(alpha: 0.4) : unread ? palette.ember.withValues(alpha: 0.25) : null,
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    IconBox(notificationIcon('${n['kind']}'), size: 36, color: sos ? palette.rose : null),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('${n['title']}', style: context.texts.titleSmall),
                        if ('${n['body'] ?? ''}'.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text('${n['body']}', maxLines: 2, overflow: TextOverflow.ellipsis, style: context.texts.bodySmall),
                        ],
                      ]),
                    ),
                    const SizedBox(width: 8),
                    Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                      Text(timeAgo(n['created_at']), style: context.texts.labelSmall),
                      if (unread) ...[
                        const SizedBox(height: 6),
                        Container(width: 8, height: 8, decoration: BoxDecoration(color: palette.ember, shape: BoxShape.circle)),
                      ],
                    ]),
                  ]),
                );
              },
            ),
          );
        },
      ),
    );
  }
}
