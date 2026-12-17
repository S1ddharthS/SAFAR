import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../core/api.dart';
import '../../core/data.dart';
import '../../core/session.dart';
import '../../core/widgets.dart';
import '../profile/profile_screen.dart' show kInterestOptions;
import '../trip/invite_widgets.dart' show showInviteSheet;
import 'plan_view.dart';
import 'itinerary_editor.dart';
import 'trip_type.dart';

class PlannerScreen extends ConsumerStatefulWidget {
  const PlannerScreen({super.key});

  @override
  ConsumerState<PlannerScreen> createState() => _PlannerScreenState();
}

class _PlannerScreenState extends ConsumerState<PlannerScreen> {
  String _pace = 'Flexible';
  final _prompt = TextEditingController();
  final _budget = TextEditingController();
  int _days = 4;
  int _travellers = 2;
  String _tripType = 'friends';
  DateTime? _start;
  final Set<String> _interests = {};

  bool _loading = false;
  bool _preferences=false;
  Map<String, dynamic>? _plan;
  String? _provider;
  int _messageIndex = 0;
  Timer? _ticker;

  @override
  void initState(){
    super.initState();
    final prefs=ref.read(prefsProvider);
    final key="planner_draft_${ref.read(sessionProvider).userId}";
    _prompt.text=prefs.getString(key)??'';
    _prompt.addListener((){
      if(_prompt.text.trim().isEmpty){prefs.remove(key);}else{prefs.setString(key,_prompt.text);}
    });
  }

  static const _examples = [
    '4 days in Kerala: backwaters, tea hills and seafood',
    'Weekend in Goa with friends, beaches and nightlife',
    'Manali snow trip, adventure and cafes',
    '5 days Rajasthan forts and palaces, family trip',
  ];

  static const _loadingMessages = [
    'Reading your wishes…',
    'Picking the best places…',
    'Finding stays that fit your budget…',
    'Planning meals and local food…',
    'Working out travel times…',
    'Adding local tips…',
  ];

  @override
  void dispose() {
    _ticker?.cancel();
    _prompt.dispose();
    _budget.dispose();
    super.dispose();
  }

  Future<void> _generate() async {
    if (_prompt.text.trim().length < 3) {
      toast(context, 'Tell me where you want to go first', error: true);
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _loading = true;
      _messageIndex = 0;
    });
    _ticker = Timer.periodic(const Duration(seconds: 3), (_) {
      if (mounted) setState(() => _messageIndex = (_messageIndex + 1) % _loadingMessages.length);
    });
    try {
      final res = await ref.read(apiProvider).post('/ai/plan', data: {
        'prompt': _prompt.text.trim() + (_pace == 'Flexible' ? '' : '. Travel pace: $_pace'),
        'days': _days,
        'travellers': _travellers,
        if (int.tryParse(_budget.text.replaceAll(',', '')) != null) 'budget': int.parse(_budget.text.replaceAll(',', '')),
        if (_start != null) 'start_date': DateFormat('yyyy-MM-dd').format(_start!),
        'interests': _interests.toList(),
        'trip_type': _tripType,
      }) as Map;
      if(!mounted)return;
      setState(() {
        _preferences=false;
        _plan = Map<String, dynamic>.from(res['plan'] as Map);
        _provider = res['provider'] as String?;
      });
    } catch (e) {
      if (mounted) toast(context, e.toString(), error: true);
    } finally {
      _ticker?.cancel();
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _save() async {
    final plan = _plan!;
    final result = await showSafarSheet<Map<String, dynamic>>(
      context,
      builder: (_) => SaveTripSheet(plan: plan, start: _start, days: _days, travellers: _travellers, tripType: _tripType),
    );
    if (result == null || !mounted) return;
    try {
      final trip = await ref.read(apiProvider).post('/trips', data: result) as Map;
      ref.invalidate(myTripsProvider);
      if (!mounted) return;
      setState(() {
        _plan = null;
        _prompt.clear();
      });
      context.push('/trip/${trip['id']}');
      if (trip['trip_type'] == 'friends' && trip['is_over']!=true) {
        await Future<void>.delayed(const Duration(milliseconds: 450));
        if (mounted) await showInviteSheet(context, '${trip['id']}');
      }
    } catch (e) {
      if (mounted) toast(context, e.toString(), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return _loadingView();
    if (_plan != null&&!_preferences) return _planView();
    final palette = context.safar;
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(
        bottom: false,
        child: ListView(padding: const EdgeInsets.fromLTRB(18, 14, 18, 112), children: [
          if(_plan!=null) OutlinedButton.icon(onPressed:()=>setState(()=>_preferences=false),icon:const Icon(Icons.undo),label:const Text('Return to existing plan')),
          Eyebrow('AI trip planner', color: palette.ember),
          const SizedBox(height: 8),
          Text('Where do you want to go?', style: context.texts.displaySmall),
          const SizedBox(height: 6),
          Text('Describe your dream trip. You\'ll get stays, places, food, transport and costs for every day.',
              style: context.texts.bodySmall),
          const SizedBox(height: 18),
          const SectionHeader(eyebrow: 'Step 1', title: 'Who\'s going?'),
          TripTypePicker(
            value: _tripType,
            onChanged: (v) => setState(() {
              _tripType = v;
              if (v == 'solo') _travellers = 1;
              if (v != 'solo' && _travellers < 2) _travellers = 2;
            }),
          ),
          const SizedBox(height: 14),
          Wrap(spacing: 6, children: [
            for (final pace in ['Flexible','Relaxed','Balanced','Packed'])
              ChoiceChip(label: Text(pace), selected: _pace == pace, onSelected: (_) => setState(() => _pace = pace)),
          ]),
          const SizedBox(height: 12),
          const SectionHeader(eyebrow: 'Step 2', title: 'Your trip in a sentence'),
          TextField(
            controller: _prompt,
            minLines: 3,
            maxLines: 6,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(
              hintText: _tripType == 'solo'
                  ? 'e.g. Solo backpacking in Rishikesh, yoga and cafes'
                  : 'e.g. I want to visit Kerala with my friends, love nature and seafood',
            ),
          ),
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final e in _examples)
              ActionChip(
                avatar: Icon(Icons.north_east_rounded, size: 14, color: palette.ember),
                label: Text(e, style: const TextStyle(fontSize: 12)),
                onPressed: () => setState(() => _prompt.text = e),
              ),
          ]),
          const SizedBox(height: 24),
          const SectionHeader(eyebrow: 'Optional', title: 'Trip details'),
          SafarCard(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
            child: Column(children: [
              _Stepper(label: 'Days', icon: Icons.calendar_month_outlined, value: _days, min: 1, max: 14, onChanged: (v) => setState(() => _days = v)),
              if (_tripType != 'solo') ...[
                const Divider(height: 1),
                _Stepper(label: 'Travellers', icon: Icons.group_outlined, value: _travellers, min: 2, max: 20, onChanged: (v) => setState(() => _travellers = v)),
              ],
              const Divider(height: 1),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(Icons.event_outlined, color: palette.muted, size: 20),
                title: Text('Start date', style: context.texts.titleSmall),
                trailing: Text(_start == null ? 'Flexible' : DateFormat('d MMM yyyy').format(_start!),
                    style: context.texts.labelMedium?.copyWith(color: palette.ember)),
                onTap: () async {
                  final now = DateTime.now();
                  final picked = await showDatePicker(
                    context: context,
                    firstDate: now,
                    lastDate: now.add(const Duration(days: 730)),
                    initialDate: _start ?? now.add(const Duration(days: 14)),
                  );
                  if (picked != null) setState(() => _start = picked);
                },
              ),
              const Divider(height: 1),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: TextField(
                  controller: _budget,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(labelText: _tripType == 'solo' ? 'My budget (optional)' : 'Total budget (optional)', prefixText: '₹ '),
                ),
              ),
            ]),
          ),
          const SizedBox(height: 24),
          const SectionHeader(eyebrow: 'Your style', title: 'You love…'),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final i in kInterestOptions)
              FilterChip(
                label: Text(i),
                selected: _interests.contains(i),
                onSelected: (on) => setState(() => on ? _interests.add(i) : _interests.remove(i)),
              ),
          ]),
          const SizedBox(height: 18),
          const InfoBanner(
            text: 'Plans are AI-suggested. Every place has a Maps link, so check prices and timings before booking.',
            icon: Icons.info_outline,
          ),
          const SizedBox(height: 18),
          ThreeIgnitionButton(
            expand: true,
            height: 58,
            onPressed: _generate,
            icon: Icons.auto_awesome,
            label: 'Generate my trip',
          ),
        ]),
      ),
    );
  }

  Widget _loadingView() {
    final palette = context.safar;
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: ThreeUiBackdrop(
        intensity: ThreeUiBackdropIntensity.rich,
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(32, 24, 32, 112),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Spacer(flex: 3),
              Container(
                width: 52,
                height: 3,
                decoration: BoxDecoration(
                  gradient: LinearGradient(colors: [palette.gradientStart, palette.gradientEnd]),
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
              const SizedBox(height: 24),
              Text('Planning\nyour trip', style: context.texts.displayLarge),
              const SizedBox(height: 14),
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 400),
                child: Text(_loadingMessages[_messageIndex],
                    key: ValueKey(_messageIndex), style: context.texts.bodyLarge?.copyWith(color: palette.muted)),
              ),
              const Spacer(flex: 4),
              SizedBox(
                width: 160,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(99),
                  child: const LinearProgressIndicator(minHeight: 4),
                ),
              ),
              const SizedBox(height: 12),
              const Eyebrow('Usually 15–40 seconds'),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _planView() => Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          title: const Text('Your trip plan'),
          leading: IconButton(icon: const Icon(Icons.arrow_back), tooltip: "Edit preferences", onPressed: () => setState(() => _preferences = true)),
          actions: [
            if (_provider != null)
              Center(child: StatusChip('by $_provider', tone: ChipTone.jade, icon: Icons.auto_awesome)),
            IconButton(tooltip: 'Regenerate', icon: const Icon(Icons.refresh), onPressed: _generate),
            const SizedBox(width: 4),
          ],
        ),
        body: Column(children: [
          Expanded(child: PlanView(plan: _plan!, bottomPadding: 24)),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 8, 18, 98),
            child: Row(children: [
              Expanded(
                child: ThreeGlassButton(
                  expand: true,
                  onPressed: () async {
                    final updated=await Navigator.push<Json>(context,MaterialPageRoute(builder:(_)=>ItineraryEditor(plan:_plan!)));
                    if(mounted&&updated!=null)setState(()=>_plan=updated);
                  },
                  icon: Icons.edit_outlined,
                  label: 'Edit plan',
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: ThreeGradientPillButton(
                  expand: true,
                  onPressed: _save,
                  icon: Icons.bookmark_add_outlined,
                  label: 'Save trip',
                ),
              ),
            ]),
          ),
        ]),
      );
}

class _Stepper extends StatelessWidget {
  const _Stepper({required this.label, required this.icon, required this.value, required this.min, required this.max, required this.onChanged});
  final String label;
  final IconData icon;
  final int value;
  final int min;
  final int max;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) => Row(children: [
        Icon(icon, size: 20, color: context.safar.muted),
        const SizedBox(width: 16),
        Expanded(child: Text(label, style: context.texts.titleSmall)),
        IconButton(onPressed: value > min ? () => onChanged(value - 1) : null, icon: const Icon(Icons.remove_circle_outline)),
        SizedBox(width: 28, child: Text('$value', textAlign: TextAlign.center, style: context.texts.titleMedium)),
        IconButton(onPressed: value < max ? () => onChanged(value + 1) : null, icon: const Icon(Icons.add_circle_outline)),
      ]);
}

/// Bottom sheet to name the trip, set dates and choose whether strangers can join.
class SaveTripSheet extends StatefulWidget {
  const SaveTripSheet({super.key, required this.plan, this.start, required this.days, required this.travellers, this.tripType = 'friends'});
  final Map<String, dynamic> plan;
  final DateTime? start;
  final int days;
  final int travellers;
  final String tripType;

  @override
  State<SaveTripSheet> createState() => _SaveTripSheetState();
}

class _SaveTripSheetState extends State<SaveTripSheet> {
  late final TextEditingController _title = TextEditingController(text: '${widget.plan['title'] ?? 'My trip'}');
  final _description = TextEditingController();
  late DateTime? _start = widget.start;
  late String _type = widget.tripType;
  bool get _public => _type == 'open';
  int _maxMembers = 6;

  @override
  void dispose() {
    _title.dispose();
    _description.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final days = (widget.plan['days'] as List?)?.length ?? widget.days;
    final fmt = DateFormat('yyyy-MM-dd');
    return Padding(
      padding: EdgeInsets.zero,
      child: SingleChildScrollView(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          const SafarSheetHeader(title: 'Save trip', subtitle: 'You can change the trip type later in Trip settings.'),
          TextField(controller: _title, decoration: const InputDecoration(labelText: 'Trip name')),
          const SizedBox(height: 10),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.calendar_today_outlined),
            title: Text(_start == null
                ? 'Pick start date'
                : '${DateFormat('d MMM').format(_start!)} – ${DateFormat('d MMM yyyy').format(_start!.add(Duration(days: days - 1)))}'),
            subtitle: Text('$days days'),
            onTap: () async {
              final now = DateTime.now();
              final picked = await showDatePicker(
                context: context,
                firstDate: now.subtract(const Duration(days: 365)),
                lastDate: now.add(const Duration(days: 730)),
                initialDate: _start ?? now.add(const Duration(days: 14)),
              );
              if (picked != null) setState(() => _start = picked);
            },
          ),
          const SizedBox(height: 6),
          TripTypePicker(value: _type, onChanged: (v) => setState(() => _type = v)),
          if (_public) ...[
            Row(children: [
              const Expanded(child: Text('Max people (including you)')),
              IconButton(onPressed: _maxMembers > 2 ? () => setState(() => _maxMembers--) : null, icon: const Icon(Icons.remove)),
              Text('$_maxMembers', style: context.texts.titleMedium),
              IconButton(onPressed: _maxMembers < 20 ? () => setState(() => _maxMembers++) : null, icon: const Icon(Icons.add)),
            ]),
            TextField(
              controller: _description,
              maxLines: 3,
              decoration: const InputDecoration(labelText: 'Who are you looking for?', hintText: 'e.g. 2 people to share a cab and a houseboat'),
            ),
          ],
          const SizedBox(height: 16),
          FilledButton(
            onPressed: () {
              Navigator.pop(context, {
                'title': _title.text.trim().isEmpty ? 'My trip' : _title.text.trim(),
                'destination': '${widget.plan['destination'] ?? widget.plan['title']}',
                'start_date': _start == null ? null : fmt.format(_start!),
                'end_date': _start == null ? null : fmt.format(_start!.add(Duration(days: days - 1))),
                'budget': (widget.plan['budget_breakdown'] as Map?)?['total'],
                'currency': '${widget.plan['currency'] ?? 'INR'}',
                'travellers': _type == 'solo' ? 1 : widget.travellers.clamp(2, 30),
                'trip_type': _type,
                'is_public': _public,
                'max_members': _type == 'solo' ? 1 : (_public ? _maxMembers : 20),
                'description': _description.text.trim(),
                'plan': widget.plan,
              });
            },
            child: const Text('Save trip'),
          ),
        ]),
      ),
    );
  }
}
