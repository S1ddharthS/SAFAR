import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../core/api.dart';
import '../../core/data.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../profile/profile_screen.dart' show kInterestOptions;
import 'plan_view.dart';

class PlannerScreen extends ConsumerStatefulWidget {
  const PlannerScreen({super.key});

  @override
  ConsumerState<PlannerScreen> createState() => _PlannerScreenState();
}

class _PlannerScreenState extends ConsumerState<PlannerScreen> {
  final _prompt = TextEditingController();
  final _budget = TextEditingController();
  int _days = 4;
  int _travellers = 2;
  DateTime? _start;
  final Set<String> _interests = {};

  bool _loading = false;
  Map<String, dynamic>? _plan;
  String? _provider;
  int _messageIndex = 0;
  Timer? _ticker;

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
        'prompt': _prompt.text.trim(),
        'days': _days,
        'travellers': _travellers,
        if (int.tryParse(_budget.text.replaceAll(',', '')) != null) 'budget': int.parse(_budget.text.replaceAll(',', '')),
        if (_start != null) 'start_date': DateFormat('yyyy-MM-dd').format(_start!),
        'interests': _interests.toList(),
      }) as Map;
      setState(() {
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
    final result = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => SaveTripSheet(plan: plan, start: _start, days: _days, travellers: _travellers),
    );
    if (result == null || !mounted) return;
    try {
      final trip = await ref.read(apiProvider).post('/trips', data: result) as Map;
      ref.invalidate(myTripsProvider);
      if (mounted) context.pushReplacement('/trip/${trip['id']}');
    } catch (e) {
      if (mounted) toast(context, e.toString(), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return _loadingView();
    if (_plan != null) return _planView();
    return Scaffold(
      appBar: AppBar(title: const Text('Plan with AI')),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 120), children: [
        Text('Where do you want to go?', style: displayFont(size: 26)),
        const SizedBox(height: 6),
        const Text('Describe your dream trip. You\'ll get stays, places, food, transport and costs.',
            style: TextStyle(color: SafarColors.muted)),
        const SizedBox(height: 14),
        TextField(
          controller: _prompt,
          minLines: 3,
          maxLines: 6,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(hintText: 'e.g. I want to visit Kerala with my partner, love nature and seafood'),
        ),
        const SizedBox(height: 10),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final e in _examples)
            ActionChip(label: Text(e, style: const TextStyle(fontSize: 12)), onPressed: () => setState(() => _prompt.text = e)),
        ]),
        const SectionTitle('Trip details'),
        Card(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            child: Column(children: [
              _Stepper(label: 'Days', value: _days, min: 1, max: 14, onChanged: (v) => setState(() => _days = v)),
              const Divider(height: 1),
              _Stepper(label: 'Travellers', value: _travellers, min: 1, max: 20, onChanged: (v) => setState(() => _travellers = v)),
              const Divider(height: 1),
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Start date'),
                trailing: Text(_start == null ? 'Flexible' : DateFormat('d MMM yyyy').format(_start!),
                    style: const TextStyle(fontWeight: FontWeight.w600)),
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
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: TextField(
                  controller: _budget,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Total budget (₹, optional)', prefixText: '₹ '),
                ),
              ),
            ]),
          ),
        ),
        const SectionTitle('You love…'),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final i in kInterestOptions)
            FilterChip(
              label: Text(i),
              selected: _interests.contains(i),
              onSelected: (on) => setState(() => on ? _interests.add(i) : _interests.remove(i)),
            ),
        ]),
      ]),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: FilledButton.icon(
            onPressed: _generate,
            icon: const Icon(Icons.auto_awesome),
            label: const Text('Generate my trip'),
          ),
        ),
      ),
    );
  }

  Widget _loadingView() => Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const SizedBox(width: 64, height: 64, child: CircularProgressIndicator(strokeWidth: 5)),
              const SizedBox(height: 28),
              Text('Planning your trip', style: displayFont(size: 26)),
              const SizedBox(height: 10),
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 400),
                child: Text(_loadingMessages[_messageIndex],
                    key: ValueKey(_messageIndex), style: const TextStyle(color: SafarColors.muted, fontSize: 16)),
              ),
              const SizedBox(height: 8),
              const Text('This usually takes 15–40 seconds', style: TextStyle(color: SafarColors.muted, fontSize: 12)),
            ]),
          ),
        ),
      );

  Widget _planView() => Scaffold(
        appBar: AppBar(
          title: const Text('Your trip plan'),
          leading: IconButton(icon: const Icon(Icons.arrow_back), onPressed: () => setState(() => _plan = null)),
          actions: [
            IconButton(tooltip: 'Regenerate', icon: const Icon(Icons.refresh), onPressed: _generate),
          ],
        ),
        body: PlanView(plan: _plan!),
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: Row(children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => setState(() => _plan = null),
                  icon: const Icon(Icons.edit_outlined),
                  label: const Text('Edit request'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton.icon(onPressed: _save, icon: const Icon(Icons.bookmark_add_outlined), label: const Text('Save trip')),
              ),
            ]),
          ),
        ),
        floatingActionButton: _provider == null
            ? null
            : Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Pill('Planned by $_provider', icon: Icons.auto_awesome),
              ),
        floatingActionButtonLocation: FloatingActionButtonLocation.centerTop,
      );
}

class _Stepper extends StatelessWidget {
  const _Stepper({required this.label, required this.value, required this.min, required this.max, required this.onChanged});
  final String label;
  final int value;
  final int min;
  final int max;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) => Row(children: [
        Expanded(child: Text(label, style: const TextStyle(fontSize: 16))),
        IconButton(onPressed: value > min ? () => onChanged(value - 1) : null, icon: const Icon(Icons.remove_circle_outline)),
        SizedBox(width: 28, child: Text('$value', textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16))),
        IconButton(onPressed: value < max ? () => onChanged(value + 1) : null, icon: const Icon(Icons.add_circle_outline)),
      ]);
}

/// Bottom sheet to name the trip, set dates and choose whether strangers can join.
class SaveTripSheet extends StatefulWidget {
  const SaveTripSheet({super.key, required this.plan, this.start, required this.days, required this.travellers});
  final Map<String, dynamic> plan;
  final DateTime? start;
  final int days;
  final int travellers;

  @override
  State<SaveTripSheet> createState() => _SaveTripSheetState();
}

class _SaveTripSheetState extends State<SaveTripSheet> {
  late final TextEditingController _title = TextEditingController(text: '${widget.plan['title'] ?? 'My trip'}');
  final _description = TextEditingController();
  late DateTime? _start = widget.start;
  bool _public = false;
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
      padding: EdgeInsets.fromLTRB(20, 0, 20, MediaQuery.viewInsetsOf(context).bottom + 20),
      child: SingleChildScrollView(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          Text('Save trip', style: displayFont(size: 24)),
          const SizedBox(height: 14),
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
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: _public,
            onChanged: (v) => setState(() => _public = v),
            title: const Text('Open trip'),
            subtitle: const Text('Show on Explore so other travellers can ask to join you. You approve every request.'),
          ),
          if (_public) ...[
            Row(children: [
              const Expanded(child: Text('Max people (including you)')),
              IconButton(onPressed: _maxMembers > 2 ? () => setState(() => _maxMembers--) : null, icon: const Icon(Icons.remove)),
              Text('$_maxMembers', style: const TextStyle(fontWeight: FontWeight.w700)),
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
                'travellers': widget.travellers,
                'is_public': _public,
                'max_members': _public ? _maxMembers : 20,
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
