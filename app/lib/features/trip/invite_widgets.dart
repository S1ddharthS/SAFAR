import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/api.dart';
import '../../core/data.dart';
import '../../core/widgets.dart';

/// The trip's current invite code (one shared code, valid 7 days).
final inviteProvider = FutureProvider.autoDispose.family<Json, String>((ref, tripId) async {
  return Map<String, dynamic>.from(await ref.watch(apiProvider).get('/trips/$tripId/invite') as Map);
});

String _validTill(dynamic iso) {
  final t = DateTime.tryParse('$iso');
  if (t == null) return '';
  final days = t.difference(DateTime.now().toUtc()).inDays;
  return days >= 1 ? 'Valid for $days more day${days == 1 ? '' : 's'}' : 'Expires today';
}

/// Big, readable invite code with Copy and Share. Shown on the trip page.
class InviteCodeCard extends ConsumerWidget {
  const InviteCodeCard({super.key, required this.tripId, this.compact = false});
  final String tripId;
  final bool compact;

  Future<void> _newCode(BuildContext context, WidgetRef ref) async {
    try {
      await ref.read(apiProvider).post('/trips/$tripId/invites?fresh=true');
      ref.invalidate(inviteProvider(tripId));
      if (context.mounted) toast(context, 'New code created. The old one still works until it expires.');
    } catch (e) {
      if (context.mounted) toast(context, e.toString(), error: true);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.safar;
    final invite = ref.watch(inviteProvider(tripId));
    return SafarCard(
      padding: const EdgeInsets.all(16),
      color: palette.emberSoft.withValues(alpha: 0.5),
      borderColor: palette.ember.withValues(alpha: 0.3),
      child: invite.when(
        loading: () => const SizedBox(height: 90, child: Center(child: CircularProgressIndicator(strokeWidth: 2))),
        error: (e, _) => Text('$e', style: context.texts.bodySmall),
        data: (inv) {
          final code = '${inv['code']}';
          return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Icon(Icons.vpn_key_outlined, size: 16, color: palette.ember),
              const SizedBox(width: 6),
              const Expanded(child: Eyebrow('Invite code')),
              Text(_validTill(inv['expires_at']), style: context.texts.labelSmall),
            ]),
            const SizedBox(height: 10),
            GestureDetector(
              onTap: () async {
                await Clipboard.setData(ClipboardData(text: code));
                if (context.mounted) toast(context, 'Code $code copied');
              },
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                for (final ch in code.split(''))
                  Container(
                    width: compact ? 36 : 42,
                    height: compact ? 44 : 52,
                    margin: const EdgeInsets.symmetric(horizontal: 3),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: palette.surface,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: palette.line),
                    ),
                    child: Text(ch, style: TextStyle(fontFamily: kSerif, fontSize: compact ? 22 : 26, fontWeight: FontWeight.w700, color: palette.ink)),
                  ),
              ]),
            ),
            const SizedBox(height: 10),
            Text('Friends open SAFAR → Trips → Join with code, and type this.',
                textAlign: TextAlign.center, style: context.texts.bodySmall),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () async {
                    await Clipboard.setData(ClipboardData(text: code));
                    if (context.mounted) toast(context, 'Code $code copied');
                  },
                  icon: const Icon(Icons.copy_rounded, size: 17),
                  label: const Text('Copy'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton.icon(
                  onPressed: () async {
                    final text = '${inv['share_text']}';
                    try {
                      await Share.share(text);
                    } catch (_) {
                      await Clipboard.setData(ClipboardData(text: text));
                      if (context.mounted) toast(context, 'Invite message copied to clipboard');
                    }
                  },
                  icon: const Icon(Icons.share_outlined, size: 17),
                  label: const Text('Share'),
                ),
              ),
              IconButton(
                tooltip: 'Make a new code',
                onPressed: () => _newCode(context, ref),
                icon: const Icon(Icons.refresh_rounded),
              ),
            ]),
          ]);
        },
      ),
    );
  }
}

/// Opens the invite code in a sheet (used by the Invite buttons).
Future<void> showInviteSheet(BuildContext context, String tripId) => showSafarSheet<void>(
      context,
      builder: (_) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const SafarSheetHeader(title: 'Invite friends', subtitle: 'Anyone with this code joins straight away.'),
        InviteCodeCard(tripId: tripId),
      ]),
    );

/// Pending join requests with Approve / Decline. Only the host sees these.
class JoinRequestsPanel extends ConsumerWidget {
  const JoinRequestsPanel({super.key, required this.tripId, this.emptyText = 'No pending requests.'});
  final String tripId;
  final String? emptyText;

  Future<void> _decide(BuildContext context, WidgetRef ref, Json r, bool approve) async {
    try {
      await ref.read(apiProvider).post('/join-requests/${r['id']}/${approve ? 'approve' : 'decline'}');
      ref.invalidate(joinRequestsProvider(tripId));
      ref.invalidate(tripProvider(tripId));
      ref.invalidate(myRequestsProvider);
      ref.invalidate(myTripsProvider);
      if (context.mounted) toast(context, approve ? '${r['user']['name']} is in the trip' : 'Request declined');
    } catch (e) {
      if (context.mounted) toast(context, e.toString(), error: true);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final requests = ref.watch(joinRequestsProvider(tripId));
    final palette = context.safar;
    return requests.when(
      loading: () => const SkeletonBox(height: 80, radius: 18),
      error: (e, _) => InfoBanner(text: '$e', tone: ChipTone.rose),
      data: (list) {
        final pending = list.where((r) => r['status'] == 'pending').toList();
        if (pending.isEmpty) {
          return emptyText == null ? const SizedBox.shrink() : Text(emptyText!, style: context.texts.bodySmall);
        }
        return Column(children: [
          for (final r in pending)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: SafarCard(
                padding: const EdgeInsets.all(14),
                radius: 18,
                color: palette.jadeSoft.withValues(alpha: 0.5),
                borderColor: palette.jade.withValues(alpha: 0.35),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    SafarAvatar(name: '${r['user']['name']}', size: 40),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('${r['user']['name']} wants to join', style: context.texts.titleSmall),
                        Text(
                          [
                            if ('${r['user']['home_city'] ?? ''}'.isNotEmpty) 'From ${r['user']['home_city']}',
                            ...((r['user']['interests'] as List?) ?? const []).take(3).map((e) => '$e'),
                          ].join(' · '),
                          style: context.texts.bodySmall,
                        ),
                      ]),
                    ),
                  ]),
                  if ('${r['message']}'.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Text('"${r['message']}"', style: context.texts.bodyMedium?.copyWith(fontStyle: FontStyle.italic)),
                  ],
                  const SizedBox(height: 12),
                  Row(children: [
                    Expanded(
                      child: OutlinedButton(onPressed: () => _decide(context, ref, r, false), child: const Text('Decline')),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton(onPressed: () => _decide(context, ref, r, true), child: const Text('Approve')),
                    ),
                  ]),
                ]),
              ),
            ),
        ]);
      },
    );
  }
}
