import 'dart:async';
import 'package:printing/printing.dart' show PdfPreview;
import 'package:latlong2/latlong.dart';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:file_selector/file_selector.dart' show openFile, XTypeGroup;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:share_plus/share_plus.dart';
import '../../core/api.dart';
import '../../core/data.dart';
import '../../core/device.dart';
import '../../core/session.dart';
import '../../core/travel_sync.dart';
import '../../core/widgets.dart';
import '../planner/plan_view.dart';
import 'expenses_screen.dart';
import 'offline_widgets.dart';
import '../../core/offline_photos.dart';

final boardProvider =
    FutureProvider.autoDispose.family<Json, (String, int)>((ref, key) async {
  ref.watch(sessionProvider.select((s) => s.userId));
  final timer = Timer(const Duration(seconds: 30), () {
    if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed)
      ref.invalidateSelf();
  });
  ref.onDispose(timer.cancel);
  return Json.from(await ref.watch(apiProvider).get(
      '/trips/${key.$1}/dashboard',
      query: {if (key.$2 > 0) 'day': key.$2}) as Map);
});

class TodayCard extends ConsumerWidget {
  const TodayCard({super.key, required this.id, this.compact = false});
  final String id;
  final bool compact;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final d = ref.watch(boardProvider((id, 0))).valueOrNull;
    if (d == null) return const SizedBox.shrink();
    final live = d['status'] == 'live', ended = d['status'] == 'ended';
    final stops = d['stops'] as List;
    final next = d['next_index'] != null ? stops[d['next_index']] : null;
    final here = d['current_index'] != null ? stops[d['current_index']] : null;
    final currency = d['currency'];
    return Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: SafarCard(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(
              ended
                  ? 'Trip recap'
                  : live
                      ? "Day ${d['day']['day']} · ${d['together_count']} together"
                      : "Before you go · ${d['todo']} checklist items left",
              style: context.texts.labelLarge
                  ?.copyWith(color: context.safar.jade)),
          const SizedBox(height: 6),
          Text(
              live
                  ? (here?['name'] ?? next?['name'] ?? 'Day complete')
                  : d['title'],
              style: context.texts.headlineSmall),
          if (ended)
            Text(
                "${d['visited']} stops visited | ${d['planned_km']} km planned in straight lines"),
          if (live && next != null)
            Text("Next · ${next['time'] ?? ''} ${next['name']}"),
          if (!ended && (d['meetup'] ?? '') != '')
            Text("Meet at ${d['meetup']}"),
          const SizedBox(height: 8),
          Text("$currency ${d['spent']} spent" +
              (d['remaining'] != null
                  ? " · $currency ${d['remaining']} left"
                  : "")),
          Text("Your share · $currency ${d['share']}"),
          for (final msg in d['alerts'])
            Text(msg, style: TextStyle(color: context.safar.rose)),
          const SizedBox(height: 8),
          Wrap(spacing: 8, children: [
            FilledButton(
                onPressed: () => context.push(
                    '/trip/$id/${ended ? 'album' : live ? 'live' : 'plan'}'),
                child: Text(ended
                    ? 'Memories'
                    : live
                        ? 'Open journey'
                        : 'Plan')),
            if (compact)
              OutlinedButton(
                  onPressed: () => context.push('/trip/$id/today'),
                  child: const Text('Dashboard')),
            if (live &&
                next != null &&
                next['lat'] != null &&
                next['lon'] != null)
              OutlinedButton(
                  onPressed: () => openExternal(
                      "https://www.google.com/maps/dir/?api=1&destination=${next['lat']},${next['lon']}"),
                  child: const Text('Navigate')),
          ])
        ])));
  }
}

class TravelScreen extends ConsumerStatefulWidget {
  const TravelScreen({super.key, required this.id});
  final String id;
  @override
  ConsumerState<TravelScreen> createState() => _TravelState();
}

class _TravelState extends ConsumerState<TravelScreen> {
  int day = 0;
  bool busy = false;
  String get id => widget.id;
  String get path => '/trips/$id';
  Api get api => ref.read(apiProvider);
  void refresh() {
    ref.invalidate(boardProvider((id, day)));
    ref.invalidate(boardProvider((id, 0)));
    ref.invalidate(tripProvider(id));
  }

  Future<void> run(Future<void> Function() task) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await task();
      if (mounted) refresh();
    } catch (e) {
      if (mounted) toast(context, e.toString(), error: true);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> update(String action, {String value = '', String target = ''}) =>
      run(() async {
        await api.post('$path/coordination',
            data: {'action': action, 'value': value, 'target': target});
      });
  Future<void> edit(String title, String action, [String target = '']) async {
    final text = await askText(context, title: title);
    if (mounted && text != null)
      await update(action, value: text, target: target);
  }

  Future<void> upload() async {
    final file = await openFile(acceptedTypeGroups: const [
      XTypeGroup(label: 'Booking', extensions: [
        'pdf',
        'png',
        'jpeg',
        'jpg'
      ], mimeTypes: [
        'application/pdf',
        'image/png',
        'image/jpeg'
      ], uniformTypeIdentifiers: [
        'com.adobe.pdf',
        'public.png',
        'public.jpeg'
      ])
    ]);
    if (file == null || !mounted) return;
    if (await file.length() > 10485760)
      throw Exception('Choose a file up to 10 MB');
    final title =
        await askText(context, title: 'Booking name', hint: 'Train to Mysuru');
    if (title == null || !mounted) return;
    final share = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
                title: const Text('Who can access this file?'),
                content: const Text('Keep personal IDs and tickets private.'),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(c, true),
                      child: const Text('Share with trip')),
                  FilledButton(
                      onPressed: () => Navigator.pop(c, false),
                      child: const Text('Only me'))
                ]));
    if (share == null || !mounted) return;
    final date = await showDatePicker(
        context: context,
        helpText: 'Booking date (optional)',
        cancelText: 'Skip',
        firstDate: DateTime.now(),
        lastDate: DateTime.now().add(const Duration(days: 1825)));
    DateTime? reminder;
    if (date != null && mounted) {
      final time =
          await showTimePicker(context: context, initialTime: TimeOfDay.now());
      if (time != null)
        reminder =
            DateTime(date.year, date.month, date.day, time.hour, time.minute);
    }
    if (!mounted) return;
    await api.upload(
        '$path/documents',
        FormData.fromMap({
          'file': MultipartFile.fromBytes(await file.readAsBytes(),
              filename: file.name),
          'title': title,
          'shared': share,
          if (reminder != null) 'reminder': reminder.toUtc().toIso8601String()
        }));
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(updatesProvider(id), (_, value) {
      if (value.hasValue) refresh();
    });
    final q = ref.watch(boardProvider((id, day))), d = q.valueOrNull;
    final me = ref.watch(sessionProvider);
    final weather = d?['status'] == 'ended'
        ? null
        : ref.watch(weatherProvider(id)).valueOrNull;
    if (d == null)
      return Scaffold(
          appBar: AppBar(title: const Text('Trip dashboard')),
          body: q.hasError
              ? SafarErrorView(message: q.error.toString(), onRetry: refresh)
              : const Center(child: CircularProgressIndicator()));
    final members = (d['members'] as List).cast<Json>(),
        owner = d['is_owner'] == true;
    final ended = d['status'] == 'ended';
    final pins = [
      for (final m in members)
        if (m['pin'] != null) {...Json.from(m['pin']), 'name': m['name']}
    ];
    final sharing =
        members.any((m) => m['id'] == me.userId && m['pin'] != null);
    final dayNo = d['day']['day'] as int;
    return Scaffold(
        appBar: AppBar(title: Text(d['title']), actions: [
          IconButton(
              tooltip: 'Save offline itinerary',
              icon: const Icon(Icons.download_for_offline_outlined),
              onPressed: busy
                  ? null
                  : () => run(() async {
                        await TravelCache(me).download(api, id);
                        if (mounted)
                          toast(context,
                              'Saved itinerary in Home > Offline trips');
                      }))
        ]),
        body: RefreshIndicator(
            onRefresh: () async {
              refresh();
            },
            child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 68),
                children: [
                  if (busy) const LinearProgressIndicator(),
                  TodayCard(id: id),
                  Wrap(spacing: 6, children: [
                    for (final entry in {
                      'expenses': 'Expenses',
                      'photos': 'Photos',
                      'chat': 'Chat',
                      if (!ended) 'nearby': 'Nearby',
                      if (!ended) 'assistant': 'Ask SAFAR',
                      if (!ended) 'checklist': 'Checklist',
                      if (!ended) 'safety': 'Safety',
                      'album': 'Album'
                    }.entries)
                      ActionChip(
                          label: Text(entry.value),
                          onPressed: () =>
                              context.push('/trip/$id/${entry.key}'))
                  ]),
                  const SizedBox(height: 12),
                  Wrap(spacing: 6, children: [
                    for (int i = 1; i <= d['total_days']; i++)
                      ChoiceChip(
                          label: Text('Day $i'),
                          selected: dayNo == i,
                          onSelected: (_) => setState(() => day = i))
                  ]),
                  if (!ended && d['stops'].isNotEmpty)
                    OutlinedButton.icon(
                        icon: const Icon(Icons.download_outlined),
                        label: Text('Download Day $dayNo street maps'),
                        onPressed: busy
                            ? null
                            : () => run(() async {
                                  final cache = TravelCache(me);
                                  await cache.download(api, id);
                                  if (!mounted) return;
                                  final result = await api
                                      .get('$path/days/$dayNo/offline-map');
                                  final coverage = await cache.saveMap(
                                      id, dayNo, Json.from(result));
                                  if (mounted)
                                    toast(context,
                                        'Home → Offline trips · $coverage');
                                })),
                  if (!ended && d['stops'].isNotEmpty)
                    const Text(
                        'Local streets around each stop. Map data from OpenStreetMap. Download each day before leaving.'),
                  if (!ended && weather != null)
                    for (final w in weather)
                      if (w['day'] == dayNo && w['available'] == true)
                        Text(
                            "${w['label']} · ${w['tmin']}–${w['tmax']}°C · ${w['rain_prob']}% rain"),
                  if (owner && !ended && d['stops'].isNotEmpty)
                    OutlinedButton.icon(
                        onPressed: () => context.push('/trip/$id/plan'),
                        icon: const Icon(Icons.edit_outlined),
                        label: const Text('Open plan to edit stops')),
                  if (owner && d['status'] != 'ended' && d['stops'].isNotEmpty)
                    OutlinedButton.icon(
                        icon: const Icon(Icons.schedule),
                        label: const Text('Review or adjust this day'),
                        onPressed: () => run(() async {
                              await Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                      builder: (_) =>
                                          ScheduleScreen(data: d, id: id)));
                            })),
                  const SizedBox(height: 12),
                  if (!ended) ...[
                    Text('Group coordination', style: context.texts.titleLarge),
                    if (owner)
                      TextButton.icon(
                          onPressed: () =>
                              edit('Meeting point and time', 'meetup'),
                          icon: const Icon(Icons.place_outlined),
                          label: const Text('Set meetup')),
                    Wrap(spacing: 6, children: [
                      for (final label in [
                        'Ready',
                        'Waiting',
                        'On my way',
                        'Need 5 min',
                        'Running late'
                      ])
                        ActionChip(
                            label: Text(label),
                            onPressed: busy
                                ? null
                                : () => update('reaction', value: label))
                    ]),
                    for (final m in members)
                      ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(m['name']),
                          subtitle: Text([
                            m['team'],
                            if (m['leader']) 'Leader',
                            if (m['coordinator']) 'Coordinator',
                            if (m['independent']) 'Separate',
                            if (m['reaction'] != null) m['reaction'],
                            if (m['pin'] != null)
                              "${m['pin']['tracking'] == true ? 'Live GPS' : 'Pin'} · ${timeAgo(m['pin']['at'])}"
                          ].join(' · ')),
                          trailing: owner
                              ? PopupMenuButton<String>(
                                  onSelected: (v) {
                                    if (v == 'team') {
                                      edit('Subgroup name', 'team', m['id']);
                                    } else {
                                      update(v,
                                          target: m['id'],
                                          value:
                                              m['coordinator'] ? 'no' : 'yes');
                                    }
                                  },
                                  itemBuilder: (_) => [
                                        const PopupMenuItem(
                                            value: 'team',
                                            child: Text('Change subgroup')),
                                        if (!m['leader'])
                                          const PopupMenuItem(
                                              value: 'leader',
                                              child: Text('Make leader')),
                                        if (!m['leader'])
                                          PopupMenuItem(
                                              value: 'deputy',
                                              child: Text(m['coordinator']
                                                  ? 'Remove coordinator'
                                                  : 'Make coordinator'))
                                      ])
                              : null),
                    if (d['status'] == 'live')
                      OutlinedButton.icon(
                          icon: const Icon(Icons.location_on_outlined),
                          label: Text(sharing
                              ? 'Stop sharing'
                              : 'Share current pin for 15 min'),
                          onPressed: busy
                              ? null
                              : () => sharing
                                  ? update('stop_pin')
                                  : run(() async {
                                      final pos = await currentPosition();
                                      if (pos == null)
                                        throw Exception('Location unavailable');
                                      if (mounted)
                                        await api.post('$path/coordination',
                                            data: {
                                              'action': 'pin',
                                              'lat': pos.latitude,
                                              'lon': pos.longitude
                                            });
                                    })),
                    if (pins.isNotEmpty) ...[
                      SizedBox(
                          height: 230,
                          child: PlanMap(
                              key: ValueKey(pins.map((p) => p['at']).join()),
                              days: [
                                for (final pin in pins)
                                  {
                                    'day': pins.indexOf(pin) + 1,
                                    'items': [pin]
                                  }
                              ])),
                      for (final pin in pins)
                        TextButton(
                            onPressed: () => openExternal(
                                "https://www.google.com/maps/search/?api=1&query=${pin['lat']},${pin['lon']}"),
                            child: Text("Open ${pin['name']}'s pin")),
                    ],
                    SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Mute routine group alerts'),
                        value: d['quiet'],
                        onChanged: (v) =>
                            update('quiet', value: v ? 'yes' : 'no')),
                    const Divider(),
                  ],
                  if (!ended || d['documents'].isNotEmpty)
                    Text('Travel documents', style: context.texts.titleLarge),
                  if (!ended) const Text('PDF, JPEG or PNG · 10 MB maximum'),
                  for (final doc in d['documents'])
                    ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(doc['title']),
                        subtitle: Text((doc['shared'] ? 'Shared' : 'Private') +
                            (doc['reminder'] != null
                                ? ' · ${serverTime(doc['reminder'])}'
                                : '')),
                        leading: const Icon(Icons.file_present_outlined),
                        onTap: () => run(() async {
                              final bytes = await api.downloadBytes(
                                  "$path/documents/${doc['id']}");
                              final name =
                                  "booking.${doc['mime'].split('/').last}";
                              await Share.shareXFiles([
                                XFile.fromData(Uint8List.fromList(bytes),
                                    mimeType: doc['mime'], name: name)
                              ], fileNameOverrides: [
                                name
                              ]);
                            }),
                        trailing:
                            Row(mainAxisSize: MainAxisSize.min, children: [
                          IconButton(
                              tooltip: 'Save booking offline',
                              icon: const Icon(Icons.download_outlined),
                              onPressed: busy
                                  ? null
                                  : () => run(() async {
                                        final ok = await confirmOffline(
                                            context,
                                            'Keep this document in app storage on this phone? It stays available until you delete the offline copy, even if sharing changes.',
                                            'Download');
                                        if (!ok || !mounted) return;
                                        await TravelCache(me)
                                            .keepBooking(api, id, doc);
                                        if (mounted)
                                          toast(context,
                                              'Booking saved in Offline trips');
                                      })),
                          if (doc['mine'])
                            IconButton(
                                tooltip: 'Delete',
                                icon: const Icon(Icons.delete_outline),
                                onPressed: () => run(() async {
                                      final ok = await showDialog<bool>(
                                          context: context,
                                          builder: (c) => AlertDialog(
                                                  title: const Text(
                                                      'Delete this document?'),
                                                  actions: [
                                                    TextButton(
                                                        onPressed: () =>
                                                            Navigator.pop(c),
                                                        child: const Text(
                                                            'Cancel')),
                                                    TextButton(
                                                        onPressed: () =>
                                                            Navigator.pop(
                                                                c, true),
                                                        child: const Text(
                                                            'Delete'))
                                                  ]));
                                      if (ok == true && mounted) {
                                        await api.delete(
                                            "$path/documents/${doc['id']}");
                                        await TravelCache(me)
                                            .forgetBooking(id, doc['id']);
                                      }
                                    }))
                        ])),
                  if (!ended)
                    OutlinedButton.icon(
                        onPressed: busy ? null : () => run(upload),
                        icon: const Icon(Icons.upload_file),
                        label: const Text('Add booking')),
                  if (!ended && d['stops'].isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Text('Day $dayNo map', style: context.texts.titleLarge),
                    _RoadMap(
                        key: ValueKey((dayNo, d['revision'])), id: id, data: d)
                  ]
                ])));
  }
}

class ScheduleScreen extends ConsumerStatefulWidget {
  const ScheduleScreen({super.key, required this.data, required this.id});
  final Json data;
  final String id;
  @override
  ConsumerState<ScheduleScreen> createState() => _ScheduleState();
}

class _ScheduleState extends ConsumerState<ScheduleScreen> {
  late final stops = (widget.data['stops'] as List).cast<Json>();
  late final ids = List.generate(stops.length, (i) => i);
  late final fixed = {
    for (final s in stops)
      if (s['fixed'] == true) s['index'] as int
  };
  int delay = 0;
  List options = [];
  final swapped = <int>{};
  Future<void> alternative() async {
    setState(() => busy = true);
    try {
      final result = await ref.read(apiProvider).post(
          '/trips/${widget.id}/days/${widget.data['day']['day']}/alternative');
      if (mounted)
        setState(() {
          options = result['items'];
          swapped.clear();
        });
    } catch (e) {
      if (mounted) toast(context, e.toString(), error: true);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> undo() async {
    final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
                title: const Text('Restore previous schedule?'),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(c),
                      child: const Text('Cancel')),
                  FilledButton(
                      onPressed: () => Navigator.pop(c, true),
                      child: const Text('Restore'))
                ]));
    if (ok != true || !mounted) return;
    try {
      await ref.read(apiProvider).post(
          '/trips/${widget.id}/days/${widget.data['day']['day']}/schedule',
          data: {'version': widget.data['revision'], 'undo': true});
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) toast(context, e.toString(), error: true);
    }
  }

  bool busy = false;
  Future<void> review() async {
    setState(() => busy = true);
    try {
      final url =
          '/trips/${widget.id}/days/${widget.data['day']['day']}/schedule';
      final payload = {
        'version': widget.data['revision'],
        'delay': delay,
        'replacements': {
          for (final i in swapped)
            if (!fixed.contains(i)) i.toString(): options[i]
        },
        'order': [...ids],
        'fixed': fixed.toList()
      };
      final api = ref.read(apiProvider);
      final preview = await api.post(url, data: payload);
      if (!mounted) return;
      final ok = await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
                  title: const Text('Review the day'),
                  content: SingleChildScrollView(
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                        for (final i in preview['items'])
                          Text("${i['time']}  ${i['name']}"),
                        for (final msg in preview['warnings'])
                          Text(msg, style: TextStyle(color: context.safar.rose))
                      ])),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(c),
                        child: const Text('Back')),
                    FilledButton(
                        onPressed: () => Navigator.pop(c, true),
                        child: const Text('Apply for everyone'))
                  ]));
      if (ok == true && mounted) {
        await api.post(url, data: {...payload, 'apply': true});
        if (mounted) Navigator.pop(context);
      }
    } catch (e) {
      if (mounted) toast(context, e.toString(), error: true);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
      appBar: AppBar(title: const Text('Adjust itinerary')),
      body: SafeArea(
          child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(children: [
                Text(
                    'Shift upcoming stops by $delay min. Tick fixed bookings to keep their times. Hold and drag to reorder before visits begin.'),
                Wrap(children: [
                  if ((widget.data['suggested_delay'] ?? 0) >= 10)
                    TextButton(
                        onPressed: () => setState(
                            () => delay = widget.data['suggested_delay']),
                        child: const Text('Use current delay')),
                  TextButton(
                      onPressed: busy ? null : alternative,
                      child: const Text('AI alternatives')),
                  if (options.isNotEmpty)
                    TextButton(
                        onPressed: () => setState(() {
                              swapped
                                  .addAll(ids.where((i) => !fixed.contains(i)));
                            }),
                        child: const Text('Replace unlocked')),
                  if (widget.data['can_undo'] == true)
                    TextButton(
                        onPressed: busy ? null : undo,
                        child: const Text('Undo edit')),
                ]),
                Slider(
                    min: -120,
                    max: 240,
                    divisions: 72,
                    value: delay.toDouble(),
                    onChanged: (v) => setState(() => delay = v.round())),
                Expanded(
                    child: ReorderableListView(
                        onReorder: (a, b) => setState(() =>
                            ids.insert(b > a ? b - 1 : b, ids.removeAt(a))),
                        children: [
                      for (final i in ids)
                        CheckboxListTile(
                            key: ValueKey(i),
                            title: Text(
                                swapped.contains(i) && !fixed.contains(i)
                                    ? options[i]['name']
                                    : stops[i]['name']),
                            secondary: options.isEmpty || fixed.contains(i)
                                ? null
                                : IconButton(
                                    tooltip: swapped.contains(i)
                                        ? 'Use original'
                                        : "Try ${options[i]['name']}",
                                    icon: const Icon(Icons.swap_horiz),
                                    onPressed: () => setState(() {
                                      if (!swapped.add(i)) swapped.remove(i);
                                    }),
                                  ),
                            subtitle: Text("${stops[i]['time']}"),
                            controlAffinity: ListTileControlAffinity.leading,
                            value: fixed.contains(i),
                            onChanged: (v) => setState(() {
                                  if (v == true) {
                                    fixed.add(i);
                                  } else {
                                    fixed.remove(i);
                                  }
                                }))
                    ])),
                FilledButton(
                    onPressed: busy ? null : review,
                    child: const Text('Review changes'))
              ]))));
}

class OfflineTrips extends ConsumerStatefulWidget {
  const OfflineTrips({super.key});
  @override
  ConsumerState<OfflineTrips> createState() => _OfflineState();
}

class _OfflineState extends ConsumerState<OfflineTrips> {
  late final user = ref.read(sessionProvider);
  late final cache = TravelCache(user);
  late Future<List<Json>> packs = cache.list('pack');

  @override
  void initState() {
    super.initState();
    TravelCache.changed.addListener(reload);
  }

  @override
  void dispose() {
    TravelCache.changed.removeListener(reload);
    super.dispose();
  }

  void reload() {
    if (mounted) setState(() => packs = cache.list('pack'));
  }

  Future<void> notes(Json t, {int? remove}) async {
    final entries = List<String>.from(t['notes'] ?? []);
    if (remove == null) {
      final text = await askText(context,
          title: 'Private trip note',
          subtitle: 'Saved on this device until you remove the offline copy.',
          action: 'Save on device',
          maxLines: 5);
      if (text == null || text.isEmpty) return;
      entries.add(text);
    } else {
      entries.removeAt(remove);
    }
    try {
      await cache.saveNotes(t['id'], entries);
      if (mounted) setState(() => packs = cache.list('pack'));
    } catch (e) {
      if (mounted) toast(context, e.toString(), error: true);
    }
  }

  bool busy = false;
  Future<void> sync() async {
    if (busy) return;
    setState(() => busy = true);
    try {
      final api = ref.read(apiProvider);
      await api.get('/me');
      await cache.syncChanges(api);
      await cache.flush(api);
      await cache.sendPhotos(api);
      final trips = await cache.list('pack');
      final pending = (await cache.list('photo')).length +
          (await cache.list('outbox')).length +
          (await cache.list('rejected')).length +
          trips.fold<int>(
              0, (n, t) => n + (t['changes'] as List? ?? []).length);
      if (!mounted) return;
      for (final t in trips) {
        final String id = t['id'];
        ref.invalidate(expensesProvider(id));
        ref.invalidate(balancesProvider(id));
        ref.invalidate(checklistProvider(id));
        ref.invalidate(photosProvider(id));
        ref.invalidate(myGalleryProvider((tripId: id, filter: 'all')));
        ref.invalidate(photoReviewProvider((tripId: id, status: 'pending')));
        ref.invalidate(tripProvider(id));
      }
      reload();
      toast(
          context,
          pending == 0
              ? 'Sync complete · Check photo review in your trip'
              : '$pending pending or needing review');
    } catch (e) {
      if (mounted) toast(context, e.toString(), error: true);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
      appBar: AppBar(title: const Text('Offline trips')),
      body: FutureBuilder<List<Json>>(
          future: packs,
          builder: (context, s) {
            if (s.hasError)
              return const Center(child: Text('Could not open saved trips'));
            if (!s.hasData)
              return const Center(child: CircularProgressIndicator());
            return ListView(padding: const EdgeInsets.all(16), children: [
              const Text(
                  'Changes sync when SAFAR is open and connected. Uploaded photos stay private until you review them.'),
              OutlinedButton(
                  onPressed: busy ? null : sync,
                  child: Text(busy ? 'Syncing…' : 'Sync all')),
              FutureBuilder<List<Json>>(
                  future: cache.list('photo'),
                  builder: (_, s) => Column(children: [
                        for (final row in s.data ?? <Json>[])
                          PendingPhoto(cache, row, sync)
                      ])),
              for (final kind in ['outbox', 'rejected'])
                FutureBuilder<List<Json>>(
                    future: cache.list(kind),
                    builder: (context, state) => Column(children: [
                          for (final row in state.data ?? <Json>[])
                            ListTile(
                                title: Text(
                                    "${row['body']['title']} · ${row['body']['amount']}"),
                                subtitle: Text(row['error'] == null
                                    ? 'Waiting to sync'
                                    : "Not saved. ${row['error']} Re-enter the corrected expense."),
                                trailing: kind == 'outbox'
                                    ? null
                                    : TextButton(
                                        onPressed: () async {
                                          await cache.discard(
                                              row['body']['request_id']);
                                          if (mounted) setState(() {});
                                        },
                                        child: const Text('Dismiss')))
                        ])),
              if (s.data!.isEmpty)
                const Text(
                    'Use the download button in a trip dashboard to save the itinerary.'),
              for (final t in s.data!.map(offlinePreview))
                ExpansionTile(
                    key: PageStorageKey(t['id']),
                    title: Text(t['title']),
                    subtitle: Text(
                        "Saved ${t['saved'].substring(0, 16).replaceAll('T', ' ')}"),
                    children: [
                      const Text(
                          'Downloaded maps are snapshots. Download again after changing places.'),
                      TextButton.icon(
                          icon: const Icon(Icons.note_add_outlined),
                          label: const Text('Add offline note'),
                          onPressed: () => notes(t)),
                      for (final e
                          in (t['notes'] as List? ?? []).asMap().entries)
                        ListTile(
                            title: SelectableText(e.value),
                            trailing: IconButton(
                                tooltip: 'Delete note',
                                icon: const Icon(Icons.delete_outline),
                                onPressed: () => notes(t, remove: e.key))),
                      for (final doc in (t['bookings'] as Map? ?? {}).values)
                        ListTile(
                            leading: const Icon(Icons.file_present_outlined),
                            title: Text(doc['title']),
                            subtitle: const Text('Saved booking · Local copy'),
                            onTap: () async {
                              try {
                                final file =
                                    await cache.bookingFile(t['id'], doc['id']);
                                final bytes = await file.readAsBytes();
                                if (!context.mounted) return;
                                await Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                        builder: (_) => Scaffold(
                                            appBar: AppBar(
                                                title: Text(doc['title'])),
                                            body:
                                                doc['mime'] == 'application/pdf'
                                                    ? PdfPreview(
                                                        build: (_) => bytes,
                                                        useActions: false,
                                                        allowPrinting: false,
                                                        allowSharing: false)
                                                    : InteractiveViewer(
                                                        child: Center(
                                                            child: Image.memory(
                                                                bytes))))));
                              } catch (e) {
                                if (context.mounted)
                                  toast(context, 'Download the booking again.',
                                      error: true);
                              }
                            },
                            trailing: IconButton(
                                tooltip: 'Remove local copy',
                                icon: const Icon(Icons.delete_outline),
                                onPressed: () async {
                                  if (await confirmOffline(
                                      context,
                                      'Remove this saved booking from the phone?',
                                      'Remove')) {
                                    await cache.forgetBooking(
                                        t['id'], doc['id']);
                                  }
                                })),
                      for (final map in (t['maps'] as Map? ?? {}).entries)
                        ListTile(
                            leading: const Icon(Icons.map_outlined),
                            title: Text('Day ${map.key} · Offline map'),
                            subtitle: Text(map.value),
                            onTap: () async {
                              try {
                                final file = await cache.dayFile(
                                    t['id'], int.parse(map.key));
                                final bytes = await file.readAsBytes();
                                if (!context.mounted) return;
                                await Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                        builder: (_) => Scaffold(
                                            appBar: AppBar(
                                                title: Text(
                                                    'Day ${map.key} · Pinch to zoom')),
                                            body: InteractiveViewer(
                                                maxScale: 20,
                                                child: Center(
                                                    child:
                                                        Image.memory(bytes))),
                                            bottomNavigationBar: const SafeArea(
                                                child: Text(
                                                    '© OpenStreetMap contributors · openstreetmap.org/copyright',
                                                    textAlign:
                                                        TextAlign.center)))));
                              } catch (e) {
                                if (context.mounted)
                                  toast(context,
                                      'Download the map again from Dashboard.',
                                      error: true);
                              }
                            }),
                      SavedActions(cache, t, refresh: (replace) async {
                        try {
                          await cache.download(ref.read(apiProvider), t['id'],
                              replace: replace);
                          if (context.mounted)
                            toast(context, 'Saved trip refreshed');
                        } catch (e) {
                          if (context.mounted)
                            toast(context, e.toString(), error: true);
                        }
                      }),
                      FilledButton(
                          onPressed: () async {
                            final result = await showSafarSheet<Json>(context,
                                builder: (_) => AddExpenseSheet(
                                    members:
                                        (t['members'] as List).cast<Json>(),
                                    me: user.userId));
                            if (result != null) {
                              await cache.enqueue(t['id'], result);
                              if (mounted) {
                                reload();
                                if (context.mounted)
                                  toast(context, 'Expense queued for sync');
                              }
                            }
                          },
                          child: const Text('Record expense')),
                      if ((t['changes'] as List? ?? []).isEmpty)
                        TextButton(
                            onPressed: () async {
                              if ((t['notes'] as List? ?? []).isNotEmpty ||
                                  (t['bookings'] as Map? ?? {}).isNotEmpty) {
                                final ok = await showDialog<bool>(
                                    context: context,
                                    builder: (c) => AlertDialog(
                                            title: const Text(
                                                'Delete this offline copy, saved bookings and private notes?'),
                                            actions: [
                                              TextButton(
                                                  onPressed: () =>
                                                      Navigator.pop(c, false),
                                                  child: const Text('Keep')),
                                              TextButton(
                                                  onPressed: () =>
                                                      Navigator.pop(c, true),
                                                  child: const Text('Delete'))
                                            ]));
                                if (ok != true) return;
                              }
                              await cache.remove(t['id']);
                              if (mounted)
                                setState(() => packs = cache.list('pack'));
                            },
                            child: const Text('Remove offline copy'))
                    ])
            ]);
          }));
}

class _RoadMap extends ConsumerStatefulWidget {
  const _RoadMap({super.key, required this.id, required this.data});
  final String id;
  final Json data;
  @override
  ConsumerState<_RoadMap> createState() => _RoadMapState();
}

class _RoadMapState extends ConsumerState<_RoadMap> {
  int leg = -1;
  Future<dynamic>? route;
  @override
  Widget build(BuildContext context) {
    final stops = widget.data['stops'] as List;
    final day = widget.data['day']['day'];
    return Column(children: [
      if (stops.length > 1)
        DropdownButton<int>(
            value: leg,
            isExpanded: true,
            items: [
              const DropdownMenuItem(value: -1, child: Text('Whole day')),
              for (int i = 0; i < stops.length - 1; i++)
                DropdownMenuItem(
                    value: i,
                    child: Text("${stops[i]['name']} → ${stops[i + 1]['name']}",
                        overflow: TextOverflow.ellipsis)),
            ],
            onChanged: (value) {
              if (value == null) return;
              setState(() {
                leg = value;
                route = leg < 0
                    ? null
                    : ref.read(apiProvider).get('/trips/${widget.id}/route',
                        query: {
                            'day': day,
                            'from_index': leg,
                            'to_index': leg + 1,
                            'stops': false
                          });
              });
            }),
      FutureBuilder<dynamic>(
          key: ValueKey(leg),
          future: route,
          builder: (context, s) {
            final r = s.data;
            final road = r?['source'] == 'osrm'
                ? [
                    for (final p in r['line'])
                      LatLng((p[0] as num).toDouble(), (p[1] as num).toDouble())
                  ]
                : null;
            return Column(children: [
              SizedBox(
                  height: 300,
                  child:
                      PlanMap(key: ValueKey(road != null), road: road, days: [
                    {
                      'day': day,
                      'items': leg < 0 ? stops : stops.sublist(leg, leg + 2)
                    }
                  ])),
              if (leg < 0)
                const Text(
                    'Lines connect stops. Choose a leg for road directions.')
              else if (s.hasError)
                const Text('Road directions unavailable. Lines connect stops.')
              else if (r == null)
                const LinearProgressIndicator()
              else
                Text(
                    "${road == null ? 'Straight-line estimate' : 'Road route'} · ${r['distance_km']} km · about ${r['car_minutes']} min by car")
            ]);
          })
    ]);
  }
}
