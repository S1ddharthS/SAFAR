import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/api.dart';
import '../../core/data.dart';
import '../../core/widgets.dart';

const _fields = {
  'name': 'Place or activity',
  'time': 'Start time (HH:mm)',
  'duration_min': 'Duration (minutes)',
  'est_cost': 'Cost per person',
  'area': 'Area or town',
  'description': 'Description',
  'tip': 'Tip',
  'lat': 'Latitude',
  'lon': 'Longitude'
};

class EditPlanButton extends ConsumerWidget {
  const EditPlanButton({super.key, required this.trip});
  final Json trip;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (trip['my_role'] != 'owner' ||
        trip['plan'] == null ||
        trip['status'] == 'ended' ||
        trip['is_over'] == true) return const SizedBox.shrink();
    return OutlinedButton.icon(
        icon: const Icon(Icons.edit_outlined),
        label: const Text('Edit plan'),
        onPressed: () async {
          final result = await Navigator.push<Json>(
              context,
              MaterialPageRoute(
                  builder: (_) =>
                      ItineraryEditor(plan: trip['plan'], trip: trip)));
          if (context.mounted && result != null) {
            ref.invalidate(tripProvider(trip['id']));
            ref.invalidate(myTripsProvider);
            toast(context, 'Itinerary updated');
          }
        });
  }
}

class ItineraryEditor extends ConsumerStatefulWidget {
  const ItineraryEditor({super.key, required this.plan, this.trip});
  final Json plan;
  final Json? trip;
  @override
  ConsumerState<ItineraryEditor> createState() => _ItineraryEditorState();
}

class _ItineraryEditorState extends ConsumerState<ItineraryEditor> {
  late final List days = widget.plan['days'];
  int selected = 0;
  bool saving = false;
  final drafts = <(int, int), Map<String, String>>{};
  String value(Map stop, String field) => '${stop[field] ?? ''}';
  Future<void> save() async {
    FocusScope.of(context).unfocus();
    final plan = jsonDecode(jsonEncode(widget.plan)) as Json;
    final edits = <Json>[];
    final review = <String>[];
    for (final entry in drafts.entries) {
      final (d, i) = entry.key;
      final original = days[d]['items'][i] as Map;
      final item = plan['days'][d]['items'][i] as Map;
      final change = entry.value;
      final labels = [
        for (final k in change.keys)
          if (change[k]!.trim() != value(original, k)) _fields[k]!
      ];
      if (labels.isEmpty) continue;
      for (final k in _fields.keys) {
        final raw = (change[k] ?? value(original, k)).trim();
        item[k] = switch (k) {
          'lat' ||
          'lon' =>
            raw.isEmpty ? null : double.tryParse(raw) ?? double.nan,
          'duration_min' || 'est_cost' => int.tryParse(raw) ?? -1,
          _ => raw,
        };
      }
      final lat = item['lat'] as double?, lon = item['lon'] as double?;
      final label = "Day ${days[d]['day']} · stop ${i + 1}";
      void fail(String msg) {
        setState(() => selected = d);
        toast(context, '$label · $msg', error: true);
      }

      if (item['name'] == '' ||
          !RegExp(r'^([01]\d|2[0-3]):[0-5]\d$').hasMatch(item['time']))
        return fail('Enter a name and 24-hour time like 09:30');
      if (item['duration_min'] < 1 ||
          item['duration_min'] > 1440 ||
          item['est_cost'] < 0 ||
          item['est_cost'] > 100000000)
        return fail('Check the duration and whole-number cost');
      if ((lat == null) != (lon == null) ||
          lat != null &&
              (!lat.isFinite ||
                  lat.abs() > 90 ||
                  !lon!.isFinite ||
                  lon.abs() > 180))
        return fail('Enter valid latitude and longitude together');
      final moved =
          item['name'] != original['name'] || item['area'] != original['area'];
      if (moved || lat != original['lat'] || lon != original['lon']) {
        item.removeWhere(
            (k, v) => k.startsWith('image') || k == 'geo_verified');
        if (moved && lat == original['lat'] && lon == original['lon'])
          item['lat'] = item['lon'] = null;
        if (item['lat'] != null) item['geo_verified'] = true;
        final query = item['lat'] == null
            ? "${item['name']}, ${item['area']}"
            : "${item['lat']},${item['lon']}";
        item['maps_url'] =
            'https://www.google.com/maps/search/?api=1&query=${Uri.encodeComponent(query)}';
      }
      edits.add({
        'day': days[d]['day'],
        'index': i,
        for (final k in _fields.keys) k: item[k]
      });
      review.add(
          "$label\n${item['time']} · ${item['name']}\n${labels.join(', ')}");
    }
    if (edits.isEmpty) {
      toast(context, 'No changes yet');
      return;
    }
    for (final (d, i) in drafts.keys) {
      final items = plan['days'][d]['items'] as List;
      for (final j in [i - 1, i]) {
        if (j >= 0 &&
            j + 1 < items.length &&
            ('${items[j]['time']}').compareTo('${items[j + 1]['time']}') > 0) {
          setState(() => selected = d);
          toast(context,
              'Day ${days[d]['day']} · check start times for stops ${j + 1} and ${j + 2}',
              error: true);
          return;
        }
      }
    }
    final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
                title: const Text('Review changes'),
                content:
                    SingleChildScrollView(child: Text(review.join('\n\n'))),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(c),
                      child: const Text('Keep editing')),
                  FilledButton(
                      onPressed: () => Navigator.pop(c, true),
                      child: Text(widget.trip == null
                          ? 'Update preview'
                          : 'Save for everyone'))
                ]));
    if (!mounted || ok != true) return;
    setState(() => saving = true);
    try {
      final t = widget.trip;
      if (t != null)
        await ref.read(apiProvider).patch("/trips/${t['id']}/itinerary",
            data: {'version': t['plan_version'], 'edits': edits});
      if (mounted) Navigator.pop(context, plan);
    } catch (e) {
      if (mounted) toast(context, e.toString(), error: true);
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final day = days[selected], items = day['items'] as List;
    return PopScope(
        canPop: !saving && drafts.isEmpty,
        onPopInvokedWithResult: (popped, _) async {
          if (popped || saving) return;
          final discard = await showDialog<bool>(
              context: context,
              builder: (c) => AlertDialog(
                      title: const Text('Discard unsaved edits?'),
                      actions: [
                        TextButton(
                            onPressed: () => Navigator.pop(c),
                            child: const Text('Keep editing')),
                        TextButton(
                            onPressed: () => Navigator.pop(c, true),
                            child: const Text('Discard'))
                      ]));
          if (mounted && discard == true) Navigator.pop(context);
        },
        child: Scaffold(
            appBar: AppBar(title: const Text('Edit plan')),
            bottomNavigationBar: SafeArea(
                child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: FilledButton(
                        onPressed: saving ? null : save,
                        child: Text(saving ? 'Saving…' : 'Review changes')))),
            body: AbsorbPointer(
                absorbing: saving,
                child: ListView(
                    key: ValueKey(selected),
                    padding: const EdgeInsets.all(16),
                    children: [
                      Wrap(spacing: 8, children: [
                        for (int d = 0; d < days.length; d++)
                          ChoiceChip(
                              label: Text("Day ${days[d]['day']}"),
                              selected: selected == d,
                              onSelected: (_) => setState(() => selected = d))
                      ]),
                      const Text(
                          'Edit any day before saving. Changing a place clears its old photo and pin. Add coordinates to choose a specific pin.'),
                      for (int i = 0; i < items.length; i++)
                        stop(i, items[i], day['day'])
                    ]))));
  }

  Widget stop(int i, Map item, int day) {
    final key = (selected, i);
    final locked = item['fixed'] == true ||
        widget.trip?['protected_stops']?.contains('$day:$i') == true;
    final title = Text("${i + 1}. ${drafts[key]?['name'] ?? item['name']}");
    if (locked)
      return ListTile(
          title: title,
          leading: const Icon(Icons.lock_outline),
          subtitle: Text(item['fixed'] == true
              ? 'Unlock in Adjust itinerary first'
              : 'Has a visit or photo'));
    return ExpansionTile(
        initiallyExpanded: i == 0,
        maintainState: true,
        title: title,
        children: [
          for (final k in _fields.keys)
            Padding(
                padding: const EdgeInsets.symmetric(vertical: 7),
                child: TextFormField(
                    initialValue: drafts[key]?[k] ?? value(item, k),
                    decoration: InputDecoration(labelText: _fields[k]),
                    maxLines: k == 'description' || k == 'tip' ? 3 : 1,
                    keyboardType: ['duration_min', 'est_cost'].contains(k)
                        ? TextInputType.number
                        : TextInputType.text,
                    onChanged: (v) {
                      final first = drafts.isEmpty;
                      (drafts[key] ??= {})[k] = v;
                      if (first || k == 'name') setState(() {});
                    }))
        ]);
  }
}
