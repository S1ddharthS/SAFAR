import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../../core/data.dart';
import '../../core/travel_sync.dart';
import '../../core/offline_photos.dart';
import '../../core/widgets.dart';

// Render pending edits without mutating the downloaded baseline.
Json offlinePreview(Json original) {
  final t = jsonDecode(jsonEncode(original)) as Json;
  final visits = t['visits'] ??= {};
  final tasks = t['checklist'] ??= [];
  for (final e in t['changes'] ?? []) {
    final action = e['action'];
    if (action == 'add') {
      tasks.add({'text': e['name'], 'done': false});
    } else if (action == 'check') {
      for (final item in tasks) {
        if (item['id'] == e['item_id']) item['done'] = e['done'];
      }
    } else {
      final v = visits["${e['day']}:${e['index']}"] ??= {};
      if (action == 'memory') {
        v['note'] = e['note'];
        v['rating'] = e['rating'];
      } else {
        if (action == 'reach') {
          for (final other in visits.values) {
            if (other['status'] == 'reached') other['status'] = 'left';
            if (other['status'] == 'on_way') other['status'] = '';
          }
        }
        v['status'] = const {
          'reach': 'reached',
          'leave': 'left',
          'skip': 'skipped'
        }[action];
      }
    }
  }
  return t;
}

Future<bool> confirmOffline(
        BuildContext context, String message, String action) async =>
    await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(content: Text(message), actions: [
              TextButton(
                  onPressed: () => Navigator.pop(c, false),
                  child: const Text('Cancel')),
              FilledButton(
                  onPressed: () => Navigator.pop(c, true), child: Text(action))
            ])) ??
    false;

class PendingPhoto extends StatelessWidget {
  const PendingPhoto(this.cache, this.row, this.sync, {super.key});
  final TravelCache cache;
  final Json row;
  final Future<void> Function() sync;
  @override
  Widget build(BuildContext context) => ListTile(
      leading: FutureBuilder<File>(
          future: cache.photoFile(row),
          builder: (c, s) {
            if (!s.hasData) return const Icon(Icons.image_outlined);
            return InkWell(
                onTap: () => showDialog(
                    context: c,
                    builder: (_) => Dialog(
                        child: InteractiveViewer(
                            child: Image.file(s.data!,
                                errorBuilder: (_, __, ___) =>
                                    const Text('Copy unavailable'))))),
                child: Image.file(s.data!,
                    width: 48,
                    height: 48,
                    cacheWidth: 120,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) =>
                        const Icon(Icons.broken_image_outlined)));
          }),
      title: Text([row['title'], row['stop']['expected_stop']]
          .whereType<String>()
          .join(' · ')),
      subtitle: Text(row['error'] ?? 'Photo waiting for private upload'),
      trailing: PopupMenuButton<String>(
          itemBuilder: (_) => [
                const PopupMenuItem(
                    value: 'retry', child: Text('Retry upload')),
                if (row['untag'] == true)
                  const PopupMenuItem(
                      value: 'untag', child: Text('Upload without stop')),
                const PopupMenuItem(
                    value: 'delete', child: Text('Discard queued copy'))
              ],
          onSelected: (action) async {
            try {
              if (action == 'delete') {
                if (await confirmOffline(
                    context,
                    'Delete this local copy? A camera photo may have no other copy.',
                    'Discard')) {
                  await cache.updatePhoto(row, discard: true);
                }
              } else {
                await cache.updatePhoto(row, untag: action == 'untag');
                await sync();
              }
            } catch (e) {
              if (context.mounted) toast(context, e.toString(), error: true);
            }
          }));
}

class SavedActions extends StatelessWidget {
  const SavedActions(this.cache, this.t, {super.key, required this.refresh});
  final TravelCache cache;
  final Json t;
  final Future<void> Function(bool) refresh;

  Future<void> photos(BuildContext context, [Json stop = const {}]) async {
    final source = await showModalBottomSheet<ImageSource>(
        context: context,
        builder: (c) => SafeArea(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
              ListTile(
                  leading: const Icon(Icons.camera_alt_outlined),
                  title: const Text('Take a photo'),
                  onTap: () => Navigator.pop(c, ImageSource.camera)),
              ListTile(
                  leading: const Icon(Icons.collections_outlined),
                  title: const Text('Choose photos'),
                  onTap: () => Navigator.pop(c, ImageSource.gallery))
            ])));
    if (source == null) return;
    try {
      final picker = ImagePicker();
      final camera = source == ImageSource.camera;
      final files = camera
          ? <XFile>[
              if (await picker.pickImage(source: source, imageQuality: 92)
                  case final f?)
                f
            ]
          : await picker.pickMultiImage(requestFullMetadata: true);
      if (files.isEmpty) return;
      final ids = await cache.stagePhotos(t['id'], t['title'], files,
          camera: camera, stop: stop);
      if (context.mounted)
        toast(context, photoSummary(files.length, ids.length, 0));
    } catch (e) {
      if (context.mounted) toast(context, e.toString(), error: true);
    }
  }

  Future<void> record(BuildContext context, Json e) async {
    try {
      await cache.record(t['id'], e);
    } catch (error) {
      if (context.mounted) toast(context, error.toString(), error: true);
    }
  }

  Widget stopTile(BuildContext context, int day, int index, Json stop) {
    final v = t['visits']['$day:$index'] ?? {};
    final status = v['status'] ?? '';
    final actors = t['actors'] ?? 0;
    final edit = t['version'] != null && t['problem'] == null;
    final move = edit && t['status'] == 'live' && actors > 0;
    final name = stop['name'] ?? '';
    final base = {'day': day, 'index': index, 'name': name};
    return ListTile(
        title: Text("${stop['time'] ?? ''} · $name"),
        subtitle: Text([
          stop['area'],
          stop['description'],
          stop['tip'],
          if (stop['lat'] != null) "${stop['lat']}, ${stop['lon']}",
          if (status != '') status,
          if (v['rating'] != null) "★ ${v['rating']}/5",
          v['note']
        ].whereType<String>().where((s) => s.isNotEmpty).join('\n')),
        trailing: PopupMenuButton<String>(
            tooltip: 'Stop actions',
            itemBuilder: (_) => [
                  const PopupMenuItem(
                      value: 'photo', child: Text('Add photos here')),
                  if (edit)
                    const PopupMenuItem(
                        value: 'memory', child: Text('Note & rating')),
                  if (move && status == 'reached')
                    const PopupMenuItem(value: 'leave', child: Text('Leaving')),
                  if (move && ['', 'on_way'].contains(status)) ...[
                    const PopupMenuItem(value: 'reach', child: Text('Arrived')),
                    const PopupMenuItem(value: 'skip', child: Text('Skip stop'))
                  ]
                ],
            onSelected: (action) async {
              if (action == 'photo') {
                await photos(context, {
                  'stop_day': day,
                  'stop_index': index,
                  'expected_stop': name
                });
              } else if (action == 'memory') {
                int? rating = v['rating'];
                String note = v['note'] ?? '';
                final ok = await showDialog<bool>(
                    context: context,
                    builder: (c) => StatefulBuilder(
                        builder: (c, set) => AlertDialog(
                                title: Text(name),
                                scrollable: true,
                                content: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Wrap(children: [
                                        for (int i = 1; i <= 5; i++)
                                          IconButton(
                                              tooltip: '$i stars',
                                              onPressed: () =>
                                                  set(() => rating = i),
                                              icon: Icon(i <= (rating ?? 0)
                                                  ? Icons.star
                                                  : Icons.star_border))
                                      ]),
                                      TextFormField(
                                          initialValue: note,
                                          maxLength: 280,
                                          maxLines: 3,
                                          onChanged: (s) => note = s.trim(),
                                          decoration: const InputDecoration(
                                              labelText: 'Stop note'))
                                    ]),
                                actions: [
                                  TextButton(
                                      onPressed: () => Navigator.pop(c, false),
                                      child: const Text('Cancel')),
                                  FilledButton(
                                      onPressed: () => Navigator.pop(c, true),
                                      child: const Text('Save'))
                                ])));
                if (ok == true && context.mounted)
                  await record(context, {
                    ...base,
                    'action': action,
                    'note': note,
                    'rating': rating,
                    'old_note': v['note'] ?? '',
                    'old_rating': v['rating']
                  });
              } else {
                if (actors > 1 &&
                    !await confirmOffline(
                        context,
                        'Record this for all $actors travellers in your group when you reconnect?',
                        'Record for group')) return;
                if (context.mounted)
                  await record(context, {...base, 'action': action});
              }
            }));
  }

  @override
  Widget build(BuildContext context) {
    final pending = t['changes'] as List? ?? [];
    final canEdit = t['status'] != 'ended' && t['problem'] == null;
    final b = t['balances'];
    return Column(children: [
      OutlinedButton.icon(
          onPressed: () => photos(context),
          icon: const Icon(Icons.add_a_photo_outlined),
          label: const Text('Add trip photos')),
      if (pending.isEmpty)
        TextButton(
            onPressed: () => refresh(false),
            child: Text(t['version'] == null
                ? 'Download offline tools'
                : 'Refresh saved trip')),
      if (pending.isNotEmpty)
        ExpansionTile(
            initiallyExpanded: t['problem'] != null,
            title: Text('${pending.length} unsynced changes'),
            subtitle: Text(t['problem'] ?? 'Waiting to sync'),
            children: [
              for (final e in pending)
                ListTile(
                    title: Text("${e['action']} · ${e['name']}"),
                    subtitle: SelectableText([
                      e['note'],
                      if (e['rating'] != null) "★ ${e['rating']}",
                      e['at']
                    ].whereType<String>().join(' '))),
              if (t['problem'] != null)
                TextButton(
                    onPressed: () async {
                      if (await confirmOffline(
                          context,
                          'Discard these unsynced changes and download the latest trip? Queued photos, expenses and private notes stay on this phone.',
                          'Discard and reload')) await refresh(true);
                    },
                    child: const Text('Discard changes and reload'))
            ]),
      if (t['version'] != null)
        ExpansionTile(title: const Text('Checklist'), children: [
          for (final item in t['checklist'])
            CheckboxListTile(
                value: item['done'],
                title: Text(item['text']),
                subtitle: item['id'] == null
                    ? const Text('Available to tick after sync')
                    : null,
                onChanged: !canEdit || item['id'] == null
                    ? null
                    : (done) => record(context, {
                          'action': 'check',
                          'name': item['text'],
                          'item_id': item['id'],
                          'done': done
                        })),
          if (canEdit)
            TextButton(
                onPressed: () async {
                  final text = await askText(context,
                      title: 'New group task', action: 'Save');
                  if (text == null || text.trim().isEmpty || !context.mounted)
                    return;
                  if (text.length > 200) {
                    toast(context, 'Use up to 200 characters', error: true);
                    return;
                  }
                  await record(context, {'action': 'add', 'name': text.trim()});
                },
                child: const Text('Add task'))
        ]),
      if (b != null)
        ExpansionTile(
            title: const Text('Saved expenses'),
            subtitle: Text(
                "${t['currency']} · Group ${b['total']} · My share ${b['my_share']}\nPersonal ${b['personal']} · Wallet ${b['wallet']}"),
            children: [
              const Text(
                  'Last download · Up to 100 entries. Refresh after sync.'),
              for (final e in t['expenses'])
                ListTile(
                    title: Text(e['title']),
                    subtitle: Text(e['scope']),
                    trailing: Text("${e['amount']}"))
            ]),
      if (t['status'] == 'live')
        Text(t['actors'] == 0
            ? 'Your group leader records arrivals.'
            : 'Use ⋮ to record arrivals and departures.'),
      for (final day in t['plan']?['days'] ?? []) ...[
        ListTile(title: Text("Day ${day['day']} · ${day['title'] ?? ''}")),
        for (final entry in (day['items'] as List).asMap().entries)
          stopTile(context, day['day'], entry.key, entry.value)
      ]
    ]);
  }
}
