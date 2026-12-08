import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/api.dart';
import '../../core/data.dart';
import '../../core/device.dart';
import '../../core/session.dart';
import '../../core/widgets.dart';

/// Trip group chat. Polls every 3 seconds while open.
class ChatScreen extends ConsumerStatefulWidget {
  const ChatScreen({super.key, required this.tripId});
  final String tripId;

  @override
  ConsumerState<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends ConsumerState<ChatScreen> {
  final _messages = <Json>[];
  final _input = TextEditingController();
  final _scroll = ScrollController();
  Timer? _timer;
  bool _loading = true;
  bool _sending = false;
  String? _error;

  String get _id => widget.tripId;

  @override
  void initState() {
    super.initState();
    _load();
    _timer = Timer.periodic(const Duration(seconds: 3), (_) => _poll());
  }

  @override
  void dispose() {
    _timer?.cancel();
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final rows = await ref.read(apiProvider).get('/trips/$_id/messages') as List;
      if (!mounted) return;
      setState(() {
        _messages
          ..clear()
          ..addAll(rows.map((e) => Json.from(e as Map)));
        _loading = false;
        _error = null;
      });
      _markRead();
      _toBottom(jump: true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = e.toString();
        });
      }
    }
  }

  Future<void> _poll() async {
    if (_loading || _messages.isEmpty && _error != null) return;
    try {
      final after = _messages.isEmpty ? null : _messages.last['created_at'];
      final rows = await ref.read(apiProvider).get('/trips/$_id/messages', query: {if (after != null) 'after': after}) as List;
      if (!mounted || rows.isEmpty) return;
      final known = _messages.map((m) => m['id']).toSet();
      final fresh = rows.map((e) => Json.from(e as Map)).where((m) => !known.contains(m['id'])).toList();
      if (fresh.isEmpty) return;
      final atBottom = !_scroll.hasClients || _scroll.position.pixels >= _scroll.position.maxScrollExtent - 80;
      setState(() => _messages.addAll(fresh));
      _markRead();
      if (atBottom) _toBottom();
    } catch (_) {}
  }

  void _markRead() {
    ref.read(apiProvider).post('/trips/$_id/messages/read').then((_) {
      ref.invalidate(tripProvider(_id));
      ref.invalidate(myTripsProvider);
    }).ignore();
  }

  void _toBottom({bool jump = false}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      final end = _scroll.position.maxScrollExtent;
      jump ? _scroll.jumpTo(end) : _scroll.animateTo(end, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
    });
  }

  Future<void> _send() async {
    final text = _input.text.trim();
    if (text.isEmpty || _sending) return;
    setState(() => _sending = true);
    try {
      final msg = await ref.read(apiProvider).post('/trips/$_id/messages', data: {'text': text}) as Map;
      _input.clear();
      if (mounted) {
        setState(() {
          if (!_messages.any((m) => m['id'] == msg['id'])) _messages.add(Json.from(msg));
        });
        _toBottom();
      }
    } catch (e) {
      if (mounted) toast(context, e.toString(), error: true);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final trip = ref.watch(tripProvider(_id)).valueOrNull;
    final me = ref.watch(sessionProvider).userId;
    final palette = context.safar;
    final memberCount = (trip?['members'] as List?)?.length ?? 0;
    return Scaffold(
      appBar: AppBar(
        leading: SafarBackButton(fallback: '/trip/$_id'),
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${trip?['title'] ?? 'Trip chat'}', maxLines: 1, overflow: TextOverflow.ellipsis),
          if (trip != null) Text('$memberCount member${memberCount == 1 ? '' : 's'}', style: context.texts.bodySmall),
        ]),
        actions: [
          IconButton(
            tooltip: 'Ask the AI assistant',
            onPressed: () => context.push('/trip/$_id/assistant'),
            icon: const Icon(Icons.auto_awesome_outlined),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: Column(children: [
        Expanded(
          child: _loading
              ? const SkeletonList(count: 4)
              : _error != null && _messages.isEmpty
                  ? SafarErrorView(message: _error!, onRetry: () {
                      setState(() => _loading = true);
                      _load();
                    })
                  : _messages.isEmpty
                      ? const SafarEmpty(
                          icon: Icons.forum_outlined,
                          title: 'Say hello 👋',
                          message: 'Everyone in the trip sees this chat. Plan changes and new members show up here too.',
                        )
                      : ListView.builder(
                          controller: _scroll,
                          padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                          itemCount: _messages.length,
                          itemBuilder: (context, i) {
                            final m = _messages[i];
                            final prev = i > 0 ? _messages[i - 1] : null;
                            final t = serverTime(m['created_at']);
                            final pt = prev == null ? null : serverTime(prev['created_at']);
                            final newDay = t != null && (pt == null || t.day != pt.day || t.month != pt.month);
                            final sameAuthor = prev != null &&
                                !newDay &&
                                prev['kind'] == 'text' &&
                                (prev['user'] as Map?)?['id'] == (m['user'] as Map?)?['id'];
                            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                              if (newDay) _DaySeparator(time: t),
                              if (m['kind'] == 'system')
                                _SystemLine(text: '${m['text']}')
                              else
                                _Bubble(message: m, mine: (m['user'] as Map?)?['id'] == me, showName: !sameAuthor),
                            ]);
                          },
                        ),
        ),
        Container(
          decoration: BoxDecoration(
            color: palette.surface,
            border: Border(top: BorderSide(color: palette.line, width: 0.8)),
          ),
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
              child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Expanded(
                  child: TextField(
                    controller: _input,
                    minLines: 1,
                    maxLines: 5,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: const InputDecoration(hintText: 'Message the group', isDense: true),
                    onSubmitted: (_) => _send(),
                  ),
                ),
                const SizedBox(width: 6),
                IconButton.filled(
                  onPressed: _sending ? null : _send,
                  style: IconButton.styleFrom(backgroundColor: palette.ember, foregroundColor: Colors.white),
                  icon: const Icon(Icons.send_rounded, size: 20),
                ),
              ]),
            ),
          ),
        ),
      ]),
    );
  }
}

class _DaySeparator extends StatelessWidget {
  const _DaySeparator({required this.time});
  final DateTime? time;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final t = time!;
    final label = t.year == now.year && t.month == now.month && t.day == now.day
        ? 'Today'
        : t.year == now.year && t.month == now.month && t.day == now.day - 1
            ? 'Yesterday'
            : '${t.day} ${const ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'][t.month - 1]}';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Center(child: StatusChip(label)),
    );
  }
}

class _SystemLine extends StatelessWidget {
  const _SystemLine({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 24),
        child: Text(text, textAlign: TextAlign.center, style: context.texts.labelSmall?.copyWith(color: context.safar.muted)),
      );
}

class _Bubble extends StatelessWidget {
  const _Bubble({required this.message, required this.mine, required this.showName});
  final Json message;
  final bool mine;
  final bool showName;

  @override
  Widget build(BuildContext context) {
    final palette = context.safar;
    final user = message['user'] as Map?;
    final name = '${user?['name'] ?? 'Someone'}';
    final t = serverTime(message['created_at']);
    final time = t == null ? '' : '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
    final bubble = Container(
      constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.72),
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
      decoration: BoxDecoration(
        color: mine ? palette.ink : palette.surface,
        borderRadius: BorderRadius.only(
          topLeft: const Radius.circular(18),
          topRight: const Radius.circular(18),
          bottomLeft: Radius.circular(mine ? 18 : 6),
          bottomRight: Radius.circular(mine ? 6 : 18),
        ),
        border: mine ? null : Border.all(color: palette.line, width: 0.8),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (!mine && showName)
          Padding(
            padding: const EdgeInsets.only(bottom: 2),
            child: Text(name, style: context.texts.labelSmall?.copyWith(color: palette.ember, fontWeight: FontWeight.w700)),
          ),
        Text('${message['text']}', style: context.texts.bodyMedium?.copyWith(color: mine ? palette.paper : palette.ink)),
        const SizedBox(height: 2),
        Align(
          alignment: Alignment.bottomRight,
          child: Text(time,
              style: context.texts.labelSmall?.copyWith(fontSize: 10, color: mine ? palette.paper.withValues(alpha: 0.6) : palette.faint)),
        ),
      ]),
    );
    return Padding(
      padding: EdgeInsets.only(top: showName ? 8 : 2),
      child: Row(
        mainAxisAlignment: mine ? MainAxisAlignment.end : MainAxisAlignment.start,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          if (!mine) ...[
            showName ? SafarAvatar(name: name, size: 28) : const SizedBox(width: 28),
            const SizedBox(width: 6),
          ],
          bubble,
        ],
      ),
    );
  }
}
