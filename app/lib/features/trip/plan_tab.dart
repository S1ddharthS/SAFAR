import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api.dart';
import '../../core/data.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../planner/plan_view.dart';

class PlanTab extends ConsumerStatefulWidget {
  const PlanTab({super.key, required this.trip});
  final Json trip;

  @override
  ConsumerState<PlanTab> createState() => _PlanTabState();
}

class _PlanTabState extends ConsumerState<PlanTab> {
  bool _busy = false;

  String get _id => widget.trip['id'] as String;

  Future<void> _run(Future<void> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
      ref.invalidate(tripProvider(_id));
    } catch (e) {
      if (mounted) toast(context, e.toString(), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<String?> _ask(String title, String hint) {
    final controller = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(title),
        content: TextField(controller: controller, autofocus: true, maxLines: 4, decoration: InputDecoration(hintText: hint)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, controller.text.trim()), child: const Text('Go')),
        ],
      ),
    );
  }

  Future<void> _change() async {
    final text = await _ask('What should change?', 'e.g. Make day 2 more relaxed, add a sunset spot, cheaper hotels');
    if (text == null || text.length < 2) return;
    await _run(() => ref.read(apiProvider).post('/trips/$_id/replan', data: {'instruction': text}));
    if (mounted) toast(context, 'Plan updated');
  }

  Future<void> _generate() async {
    final text = await _ask(
      'Plan this trip with AI',
      'e.g. ${widget.trip['destination']}: relaxed pace, local food, one adventure activity',
    );
    if (text == null || text.length < 3) return;
    await _run(() => ref.read(apiProvider).post('/trips/$_id/plan', data: {'prompt': '${widget.trip['destination']}. $text'}));
  }

  @override
  Widget build(BuildContext context) {
    final plan = widget.trip['plan'] as Map?;
    if (_busy) {
      return Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const CircularProgressIndicator(),
          const SizedBox(height: 16),
          Text('AI is working on your plan…', style: displayFont(size: 18)),
        ]),
      );
    }
    if (plan == null) {
      return EmptyState(
        icon: Icons.auto_awesome,
        title: 'No plan yet',
        message: 'Let AI build a day-by-day plan with stays, food and costs.',
        action: FilledButton.icon(onPressed: _generate, icon: const Icon(Icons.auto_awesome), label: const Text('Generate plan')),
      );
    }
    return Stack(children: [
      PlanView(plan: Json.from(plan)),
      Positioned(
        right: 16,
        bottom: 16,
        child: FloatingActionButton.extended(
          heroTag: 'replan',
          onPressed: _change,
          icon: const Icon(Icons.edit_note),
          label: const Text('Ask AI to change'),
        ),
      ),
    ]);
  }
}
