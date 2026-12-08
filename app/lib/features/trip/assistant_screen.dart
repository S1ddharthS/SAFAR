import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api.dart';
import '../../core/data.dart';
import '../../core/widgets.dart';

/// AI assistant that knows this trip's plan, dates, group and weather.
/// History lives only in this screen.
class AssistantScreen extends ConsumerStatefulWidget {
  const AssistantScreen({super.key, required this.tripId});
  final String tripId;

  @override
  ConsumerState<AssistantScreen> createState() => _AssistantScreenState();
}

class _AssistantScreenState extends ConsumerState<AssistantScreen> {
  final _turns = <Json>[];
  final _input = TextEditingController();
  final _scroll = ScrollController();
  List<String> _suggestions = const [];
  bool _thinking = false;

  @override
  void dispose() {
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  List<String> _starters(Json? trip) {
    final days = ((trip?['plan'] as Map?)?['days'] as List?)?.length ?? 0;
    return [
      if (days >= 2) 'Best street food near the day 2 stay?',
      if (days >= 3) 'What if it rains on day 3?',
      'What should I pack for this trip?',
      'How do we get around cheaply?',
      'Any scams or safety tips here?',
    ];
  }

  Future<void> _ask(String text) async {
    text = text.trim();
    if (text.isEmpty || _thinking) return;
    setState(() {
      _turns.add({'role': 'user', 'text': text});
      _thinking = true;
      _suggestions = const [];
    });
    _input.clear();
    _toBottom();
    try {
      final res = await ref.read(apiProvider).post('/trips/${widget.tripId}/assistant', data: {
        'messages': _turns.where((t) => t['error'] != true).map((t) => {'role': t['role'], 'text': t['text']}).toList(),
      }) as Map;
      if (!mounted) return;
      setState(() {
        _turns.add({'role': 'assistant', 'text': '${res['reply']}', 'provider': res['provider']});
        _suggestions = ((res['suggestions'] as List?) ?? const []).map((e) => '$e').take(3).toList();
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _turns.add({
            'role': 'assistant',
            'error': true,
            'text': e is ApiError && e.status == 503
                ? 'The AI is unavailable right now (no Gemini key or Ollama not running). Try again in a bit.'
                : e.toString(),
          }));
    } finally {
      if (mounted) setState(() => _thinking = false);
      _toBottom();
    }
  }

  void _toBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(_scroll.position.maxScrollExtent, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final trip = ref.watch(tripProvider(widget.tripId)).valueOrNull;
    final palette = context.safar;
    final chips = _turns.isEmpty ? _starters(trip) : _suggestions;
    return Scaffold(
      appBar: AppBar(
        leading: SafarBackButton(fallback: '/trip/${widget.tripId}'),
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Trip assistant'),
          if (trip != null) Text('${trip['title']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: context.texts.bodySmall),
        ]),
        actions: [
          if (_turns.isNotEmpty)
            IconButton(
              tooltip: 'New conversation',
              onPressed: () => setState(() {
                _turns.clear();
                _suggestions = const [];
              }),
              icon: const Icon(Icons.refresh),
            ),
        ],
      ),
      body: Column(children: [
        Expanded(
          child: ListView(controller: _scroll, padding: const EdgeInsets.fromLTRB(16, 8, 16, 12), children: [
            if (_turns.isEmpty)
              HeroPanel(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    IconBox(Icons.auto_awesome, background: palette.surface),
                    const SizedBox(width: 10),
                    const Expanded(child: Eyebrow('Knows your plan')),
                  ]),
                  const SizedBox(height: 10),
                  Text('Ask anything about this trip', style: context.texts.headlineSmall),
                  const SizedBox(height: 6),
                  Text(
                    'Food near your stay, what to do if it rains, getting around, what to pack. '
                    'Answers use your day-by-day plan, dates and the weather forecast.',
                    style: context.texts.bodySmall,
                  ),
                ]),
              ),
            for (final t in _turns) _Turn(turn: t),
            if (_thinking)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Row(children: [
                  const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
                  const SizedBox(width: 10),
                  Text('Thinking…', style: context.texts.bodySmall),
                ]),
              ),
            if (chips.isNotEmpty && !_thinking) ...[
              const SizedBox(height: 14),
              Wrap(spacing: 8, runSpacing: 8, children: [
                for (final s in chips)
                  ActionChip(
                    avatar: Icon(Icons.subdirectory_arrow_right, size: 15, color: palette.ember),
                    label: Text(s),
                    onPressed: () => _ask(s),
                  ),
              ]),
            ],
          ]),
        ),
        Container(
          decoration: BoxDecoration(color: palette.surface, border: Border(top: BorderSide(color: palette.line, width: 0.8))),
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
              child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Expanded(
                  child: TextField(
                    controller: _input,
                    minLines: 1,
                    maxLines: 4,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: const InputDecoration(hintText: 'Ask about your trip', isDense: true),
                    onSubmitted: _ask,
                  ),
                ),
                const SizedBox(width: 6),
                IconButton.filled(
                  onPressed: _thinking ? null : () => _ask(_input.text),
                  style: IconButton.styleFrom(backgroundColor: palette.ink, foregroundColor: palette.paper),
                  icon: const Icon(Icons.arrow_upward_rounded, size: 20),
                ),
              ]),
            ),
          ),
        ),
      ]),
    );
  }
}

class _Turn extends StatelessWidget {
  const _Turn({required this.turn});
  final Json turn;

  @override
  Widget build(BuildContext context) {
    final palette = context.safar;
    final user = turn['role'] == 'user';
    final error = turn['error'] == true;
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Align(
        alignment: user ? Alignment.centerRight : Alignment.centerLeft,
        child: Container(
          constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * (user ? 0.75 : 0.9)),
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
          decoration: BoxDecoration(
            color: user ? palette.ink : error ? palette.rose.withValues(alpha: 0.08) : palette.surface,
            borderRadius: BorderRadius.circular(18),
            border: user ? null : Border.all(color: error ? palette.rose.withValues(alpha: 0.3) : palette.line, width: 0.8),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (!user && !error)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(Icons.auto_awesome, size: 13, color: palette.ember),
                  const SizedBox(width: 4),
                  Text('SAFAR', style: context.texts.labelSmall?.copyWith(color: palette.ember, fontWeight: FontWeight.w700)),
                ]),
              ),
            SelectableText(
              '${turn['text']}',
              style: context.texts.bodyMedium?.copyWith(color: user ? palette.paper : error ? palette.rose : palette.ink, height: 1.45),
            ),
          ]),
        ),
      ),
    );
  }
}
