import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api.dart';
import '../../core/data.dart';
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

  Future<void> _run(Future<void> Function() action, String done) async {
    setState(() => _busy = true);
    try {
      await action();
      ref.invalidate(tripProvider(_id));
      ref.invalidate(myTripsProvider);
      if (mounted) toast(context, done);
    } catch (e) {
      if (mounted) toast(context, e.toString(), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _change() async {
    final text = await askText(
      context,
      title: 'What should change?',
      subtitle: 'AI rewrites the plan and keeps everything else.',
      hint: 'e.g. Make day 2 more relaxed, add a sunset spot, cheaper hotels',
      action: 'Update plan',
    );
    if (text == null || text.length < 2) return;
    await _run(() => ref.read(apiProvider).post('/trips/$_id/replan', data: {'instruction': text}), 'Plan updated');
  }

  Future<void> _generate() async {
    final text = await askText(
      context,
      title: 'Plan this trip with AI',
      subtitle: 'Describe the kind of trip you want.',
      hint: 'e.g. relaxed pace, local food, one adventure activity',
      action: 'Generate plan',
    );
    if (text == null || text.length < 3) return;
    await _run(
      () => ref.read(apiProvider).post('/trips/$_id/plan', data: {'prompt': '${widget.trip['destination']}. $text'}),
      'Plan ready',
    );
  }

  @override
  Widget build(BuildContext context) {
    final plan = widget.trip['plan'] as Map?;
    if (_busy) {
      return Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const SizedBox(width: 44, height: 44, child: CircularProgressIndicator(strokeWidth: 3)),
          const SizedBox(height: 18),
          Text('AI is working on your plan…', style: context.texts.headlineSmall),
          const SizedBox(height: 6),
          Text('Usually 15–40 seconds', style: context.texts.bodySmall),
        ]),
      );
    }
    if (plan == null) {
      return SafarEmpty(
        icon: Icons.auto_awesome,
        title: 'No plan yet',
        message: 'Let AI build a day-by-day plan with stays, food and costs.',
        action: FilledButton.icon(onPressed: _generate, icon: const Icon(Icons.auto_awesome, size: 17), label: const Text('Generate plan')),
      );
    }
    return Stack(children: [
      PlanView(plan: Json.from(plan)),
      Positioned(
        right: 18,
        bottom: 18,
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
