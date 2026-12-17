import '../planner/itinerary_editor.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/api.dart';
import '../../core/data.dart';
import '../../core/widgets.dart';
import '../planner/plan_view.dart';
import 'proposals_screen.dart';

class PlanTab extends ConsumerStatefulWidget {
  const PlanTab({super.key, required this.trip});
  final Json trip;

  @override
  ConsumerState<PlanTab> createState() => _PlanTabState();
}

class _PlanTabState extends ConsumerState<PlanTab> {
  bool _busy = false;

  String get _id => widget.trip['id'] as String;

  Future<void> _generate() async {
    final text = await askText(
      context,
      title: 'Plan this trip with AI',
      subtitle: 'Describe the kind of trip you want.',
      hint: 'e.g. relaxed pace, local food, one adventure activity',
      action: 'Generate plan',
    );
    if (text == null || text.length < 3) return;
    setState(() => _busy = true);
    try {
      await ref.read(apiProvider).post('/trips/$_id/plan', data: {'prompt': '${widget.trip['destination']}. $text'});
      ref.invalidate(tripProvider(_id));
      ref.invalidate(myTripsProvider);
      if (mounted) toast(context, 'Plan ready');
    } catch (e) {
      if (mounted) toast(context, e.toString(), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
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
    if(widget.trip['status']=='ended'||widget.trip['is_over']==true){
      return plan==null?const Center(child:Text('No saved itinerary')):PlanView(plan:Json.from(plan));
    }
    if (plan == null) {
      return SafarEmpty(
        icon: Icons.auto_awesome,
        title: 'No plan yet',
        message: 'Let AI build a day-by-day plan with stays, food and costs.',
        action: FilledButton.icon(onPressed: _generate, icon: const Icon(Icons.auto_awesome, size: 17), label: const Text('Generate plan')),
      );
    }
    final open = (ref.watch(proposalsProvider(_id)).valueOrNull ?? const []).where((p) => p['status'] == 'open').length;
    final weather = {
      for (final w in ref.watch(weatherProvider(_id)).valueOrNull ?? const <Json>[]) w['day']: w,
    };
    return Stack(children: [
      Column(children: [
        EditPlanButton(trip:widget.trip),
        if (open > 0)
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 4, 18, 6),
            child: SafarCard(
              onTap: () => context.push('/trip/$_id/proposals'),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              radius: 16,
              color: context.safar.emberSoft.withValues(alpha: 0.6),
              borderColor: context.safar.ember.withValues(alpha: 0.3),
              child: Row(children: [
                Icon(Icons.how_to_vote_outlined, color: context.safar.ember, size: 20),
                const SizedBox(width: 10),
                Expanded(child: Text('$open plan change${open == 1 ? '' : 's'} waiting for votes', style: context.texts.titleSmall)),
                Icon(Icons.chevron_right, color: context.safar.ember),
              ]),
            ),
          ),
        Expanded(
          child: PlanView(
            plan: Json.from(plan),
            dayHeader: (day) => DayWeather(trip: widget.trip, day: day, weather: weather[day['day']]),
          ),
        ),
      ]),
      Positioned(
        right: 18,
        bottom: 18,
        child: FloatingActionButton.extended(
          heroTag: 'replan',
          onPressed: () => proposePlanChange(context, ref, widget.trip),
          icon: const Icon(Icons.edit_note),
          label: const Text('Ask AI to change'),
        ),
      ),
    ]);
  }
}

IconData weatherIcon(String? icon) => switch (icon) {
      'sunny' => Icons.wb_sunny_outlined,
      'partly' => Icons.wb_cloudy_outlined,
      'cloudy' => Icons.cloud_outlined,
      'fog' => Icons.foggy,
      'rain' => Icons.umbrella_outlined,
      'snow' => Icons.ac_unit,
      'storm' => Icons.thunderstorm_outlined,
      _ => Icons.thermostat_outlined,
    };

/// Weather chip for one plan day, plus a "rain plan" button.
class DayWeather extends ConsumerWidget {
  const DayWeather({super.key, required this.trip, required this.day, required this.weather});
  final Json trip;
  final Json day;
  final Json? weather;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final w = weather;
    final wet = w?['wet'] == true || ((w?['rain_prob'] as num?) ?? 0) >= 50;
    return Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
      if (w != null && w['available'] == true)
        StatusChip(
          '${w['label']} · ${w['tmin']}–${w['tmax']}° · ${w['rain_prob']}% rain',
          icon: weatherIcon('${w['icon']}'),
          tone: wet ? ChipTone.rose : ChipTone.jade,
        )
      else if (w != null)
        StatusChip('${w['reason'] ?? 'No forecast yet'}', icon: Icons.cloud_queue),
      ActionChip(
        avatar: Icon(Icons.umbrella_outlined, size: 16, color: wet ? context.safar.rose : null),
        label: Text(wet ? 'Make a rain plan' : 'Rain backup'),
        onPressed: () => showSafarSheet<void>(context, builder: (_) => _RainPlanSheet(trip: trip, day: day)),
      ),
    ]);
  }
}

class _RainPlanSheet extends ConsumerStatefulWidget {
  const _RainPlanSheet({required this.trip, required this.day});
  final Json trip;
  final Json day;

  @override
  ConsumerState<_RainPlanSheet> createState() => _RainPlanSheetState();
}

class _RainPlanSheetState extends ConsumerState<_RainPlanSheet> {
  Json? _backup;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final res = await ref.read(apiProvider).post('/trips/${widget.trip['id']}/days/${widget.day['day']}/backup') as Map;
      if (mounted) setState(() => _backup = Json.from(res['backup'] as Map));
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  Future<void> _propose() async {
    final backup = _backup!;
    final plan = Json.from(widget.trip['plan'] as Map);
    final days = (plan['days'] as List).map((e) => Json.from(e as Map)).toList();
    final n = widget.day['day'];
    plan['days'] = [
      for (final d in days)
        if (d['day'] == n) {...d, 'title': backup['title'], 'items': backup['items']} else d,
    ];
    final ok = await proposePlanChange(context, ref, widget.trip, instruction: 'Rain plan for day $n: ${backup['title']}', plan: plan);
    if (ok && mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final b = _backup;
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.8),
      child: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SafarSheetHeader(title: 'Rain plan · Day ${widget.day['day']}', subtitle: 'Indoor and covered places nearby, same town.'),
          if (_error != null)
            InfoBanner(text: _error!, tone: ChipTone.rose, icon: Icons.cloud_off_outlined)
          else if (b == null)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 30),
              child: Column(children: [
                CircularProgressIndicator(strokeWidth: 3),
                SizedBox(height: 12),
                Text('AI is finding indoor alternatives…'),
              ]),
            )
          else ...[
            Text('${b['title']}', style: context.texts.titleLarge),
            const SizedBox(height: 4),
            Text('${b['reason']}', style: context.texts.bodySmall),
            const SizedBox(height: 12),
            for (final raw in (b['items'] as List))
              Builder(builder: (context) {
                final i = Json.from(raw as Map);
                return ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: IconBox(iconForType('${i['type']}'), size: 34),
                  title: Text('${i['name']}', style: context.texts.titleSmall),
                  subtitle: Text('${i['time']} · ${i['area']}', style: context.texts.bodySmall),
                );
              }),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: _propose,
              icon: const Icon(Icons.how_to_vote_outlined, size: 18),
              label: Text(((widget.trip['members'] as List?)?.length ?? 1) > 1 ? 'Propose this to the group' : 'Use this plan'),
            ),
          ],
        ]),
      ),
    );
  }
}
