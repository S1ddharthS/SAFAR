import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api.dart';
import '../../core/data.dart';
import '../../core/widgets.dart';

const _categories = {'packing': 'Packing', 'booking': 'Bookings', 'todo': 'To-dos'};
const _categoryIcons = {
  'packing': Icons.backpack_outlined,
  'booking': Icons.confirmation_number_outlined,
  'todo': Icons.task_alt_outlined,
};

/// Shared trip checklist: packing, bookings and to-dos, with assignees.
class ChecklistScreen extends ConsumerStatefulWidget {
  const ChecklistScreen({super.key, required this.tripId});
  final String tripId;

  @override
  ConsumerState<ChecklistScreen> createState() => _ChecklistScreenState();
}

class _ChecklistScreenState extends ConsumerState<ChecklistScreen> {
  String _filter = 'all';
  bool _suggesting = false;

  String get _id => widget.tripId;

  List<Json> get _members {
    final trip = ref.read(tripProvider(_id)).valueOrNull;
    return ((trip?['members'] as List?) ?? const []).map((e) => Json.from(e as Map)).toList();
  }

  Future<void> _act(Future<void> Function() action) async {
    try {
      await action();
    } catch (e) {
      if (mounted) toast(context, e.toString(), error: true);
    }
    ref.invalidate(checklistProvider(_id));
  }

  Future<void> _suggest() async {
    setState(() => _suggesting = true);
    try {
      final res = await ref.read(apiProvider).post('/trips/$_id/checklist/suggest') as Map;
      ref.invalidate(checklistProvider(_id));
      if (mounted) {
        final added = res['added'] as int? ?? 0;
        toast(context, added == 0 ? 'Nothing new to add' : 'Added $added items${res['provider'] == 'template' ? ' from the plan' : ''}');
      }
    } catch (e) {
      if (mounted) toast(context, e.toString(), error: true);
    } finally {
      if (mounted) setState(() => _suggesting = false);
    }
  }

  Future<void> _add() async {
    final result = await showSafarSheet<Json>(
      context,
      builder: (_) => _AddItemSheet(members: _members, initialCategory: _filter == 'all' ? 'todo' : _filter),
    );
    if (result == null) return;
    await _act(() => ref.read(apiProvider).post('/trips/$_id/checklist', data: result));
  }

  Future<void> _manage(Json item) async {
    final members = _members;
    final picked = await showSafarSheet<String>(
      context,
      builder: (c) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SafarSheetHeader(title: 'Who\'s on it?', subtitle: '${item['text']}'),
        for (final m in members)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: SafarAvatar(name: '${m['name']}', size: 34),
            title: Text('${m['name']}'),
            trailing: (item['assignee'] as Map?)?['id'] == m['id'] ? Icon(Icons.check, color: c.safar.jade) : null,
            onTap: () => Navigator.pop(c, '${m['id']}'),
          ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.person_off_outlined),
          title: const Text('Nobody yet'),
          onTap: () => Navigator.pop(c, ''),
        ),
        const Divider(),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Icon(Icons.delete_outline, color: c.safar.rose),
          title: Text('Delete item', style: TextStyle(color: c.safar.rose)),
          onTap: () => Navigator.pop(c, '__delete'),
        ),
      ]),
    );
    if (picked == null) return;
    if (picked == '__delete') {
      await _act(() => ref.read(apiProvider).delete('/checklist/${item['id']}'));
    } else {
      await _act(() => ref.read(apiProvider).patch('/checklist/${item['id']}', data: {'assignee_id': picked.isEmpty ? null : picked}));
    }
  }

  @override
  Widget build(BuildContext context) {
    final items = ref.watch(checklistProvider(_id));
    final palette = context.safar;
    return Scaffold(
      appBar: AppBar(
        leading: SafarBackButton(fallback: '/trip/$_id'),
        title: const Text('Checklist'),
        actions: [
          TextButton.icon(
            onPressed: _suggesting ? null : _suggest,
            icon: _suggesting
                ? const SizedBox(width: 15, height: 15, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.auto_awesome, size: 17),
            label: const Text('AI suggest'),
          ),
          const SizedBox(width: 6),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'add-check',
        onPressed: _add,
        icon: const Icon(Icons.add),
        label: const Text('Add item'),
      ),
      body: AsyncView(
        value: items,
        onRetry: () => ref.invalidate(checklistProvider(_id)),
        builder: (all) {
          final done = all.where((i) => i['done'] == true).length;
          final shown = _filter == 'all' ? all : all.where((i) => i['category'] == _filter).toList();
          return RefreshIndicator(
            onRefresh: () async => ref.invalidate(checklistProvider(_id)),
            child: ListView(padding: const EdgeInsets.fromLTRB(18, 4, 18, 100), children: [
              SafarCard(
                padding: const EdgeInsets.all(16),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    const Expanded(child: Eyebrow('Shared with the trip')),
                    StatusChip('$done of ${all.length} done',
                        tone: done == all.length && all.isNotEmpty ? ChipTone.jade : ChipTone.neutral),
                  ]),
                  const SizedBox(height: 10),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: LinearProgressIndicator(
                      value: all.isEmpty ? 0 : done / all.length,
                      minHeight: 8,
                      backgroundColor: palette.raised,
                      color: palette.jade,
                    ),
                  ),
                ]),
              ),
              const SizedBox(height: 14),
              SafarSegmentedBar<String>(
                selected: _filter,
                onSelected: (v) => setState(() => _filter = v),
                items: [
                  const SafarTabItem(value: 'all', label: 'All'),
                  for (final e in _categories.entries) SafarTabItem(value: e.key, label: e.value, icon: _categoryIcons[e.key]),
                ],
              ),
              const SizedBox(height: 12),
              if (all.isEmpty)
                SafarEmpty(
                  icon: Icons.checklist_rounded,
                  title: 'Nothing on the list yet',
                  message: 'Let AI write a packing and booking list from your plan, or add your own.',
                  action: FilledButton.icon(
                    onPressed: _suggesting ? null : _suggest,
                    icon: const Icon(Icons.auto_awesome, size: 17),
                    label: const Text('Suggest a checklist'),
                  ),
                )
              else if (shown.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text('Nothing in this list.', textAlign: TextAlign.center, style: context.texts.bodySmall),
                )
              else
                SafarCard(
                  padding: EdgeInsets.zero,
                  child: Column(children: [
                    for (var i = 0; i < shown.length; i++) ...[
                      if (i > 0) const Divider(height: 1),
                      _ItemRow(
                        item: shown[i],
                        onToggle: (v) => _act(() => ref.read(apiProvider).patch('/checklist/${shown[i]['id']}', data: {'done': v})),
                        onMore: () => _manage(shown[i]),
                      ),
                    ],
                  ]),
                ),
            ]),
          );
        },
      ),
    );
  }
}

class _ItemRow extends StatelessWidget {
  const _ItemRow({required this.item, required this.onToggle, required this.onMore});
  final Json item;
  final ValueChanged<bool> onToggle;
  final VoidCallback onMore;

  @override
  Widget build(BuildContext context) {
    final done = item['done'] == true;
    final assignee = item['assignee'] as Map?;
    final palette = context.safar;
    return InkWell(
      onTap: onMore,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(4, 4, 12, 4),
        child: Row(children: [
          Checkbox(value: done, onChanged: (v) => onToggle(v ?? false), activeColor: palette.jade),
          Icon(_categoryIcons[item['category']] ?? Icons.task_alt_outlined, size: 17, color: palette.faint),
          const SizedBox(width: 8),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(
                '${item['text']}',
                style: context.texts.bodyMedium?.copyWith(
                  decoration: done ? TextDecoration.lineThrough : null,
                  color: done ? palette.faint : palette.ink,
                ),
              ),
              if (done && item['done_by'] != null)
                Text('Done by ${(item['done_by'] as Map)['name']}', style: context.texts.labelSmall),
            ]),
          ),
          if (assignee != null)
            SafarAvatar(name: '${assignee['name']}', size: 26)
          else
            Icon(Icons.person_add_alt, size: 18, color: palette.faint),
        ]),
      ),
    );
  }
}

class _AddItemSheet extends StatefulWidget {
  const _AddItemSheet({required this.members, required this.initialCategory});
  final List<Json> members;
  final String initialCategory;

  @override
  State<_AddItemSheet> createState() => _AddItemSheetState();
}

class _AddItemSheetState extends State<_AddItemSheet> {
  final _text = TextEditingController();
  late String _category = widget.initialCategory;
  String? _assignee;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _submit() {
    if (_text.text.trim().isEmpty) return;
    Navigator.pop(context, {'text': _text.text.trim(), 'category': _category, 'assignee_id': _assignee});
  }

  @override
  Widget build(BuildContext context) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const SafarSheetHeader(title: 'Add to checklist'),
        TextField(
          controller: _text,
          autofocus: true,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(hintText: 'e.g. Power bank, Book Munnar homestay'),
          onSubmitted: (_) => _submit(),
        ),
        const SizedBox(height: 12),
        Wrap(spacing: 8, children: [
          for (final e in _categories.entries)
            ChoiceChip(
              label: Text(e.value),
              avatar: Icon(_categoryIcons[e.key], size: 16),
              selected: _category == e.key,
              onSelected: (_) => setState(() => _category = e.key),
            ),
        ]),
        if (widget.members.length > 1) ...[
          const SizedBox(height: 12),
          Text('Assign to', style: context.texts.labelMedium),
          const SizedBox(height: 6),
          Wrap(spacing: 8, runSpacing: 6, children: [
            ChoiceChip(label: const Text('Anyone'), selected: _assignee == null, onSelected: (_) => setState(() => _assignee = null)),
            for (final m in widget.members)
              ChoiceChip(
                label: Text('${m['name']}'.split(' ').first),
                selected: _assignee == m['id'],
                onSelected: (_) => setState(() => _assignee = '${m['id']}'),
              ),
          ]),
        ],
        const SizedBox(height: 16),
        FilledButton(onPressed: _submit, child: const Text('Add')),
      ]);
}
