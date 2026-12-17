import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api.dart';
import '../../core/data.dart';
import '../../core/widgets.dart';
import 'face_match_sheet.dart';

/// Uploader-only batch review and My Uploads management screen.
class PhotoReviewScreen extends ConsumerStatefulWidget {
  const PhotoReviewScreen({super.key, required this.tripId, this.initialStatus = 'pending'});
  final String tripId;
  final String initialStatus;

  @override
  ConsumerState<PhotoReviewScreen> createState() => _PhotoReviewScreenState();
}

class _PhotoReviewScreenState extends ConsumerState<PhotoReviewScreen> {
  late String _status = widget.initialStatus;
  final Set<String> _selectedIds = {};
  bool _busy = false;

  String get _id => widget.tripId;

  void _invalidateAll() {
    ref.invalidate(photoReviewProvider((tripId: _id, status: 'pending')));
    ref.invalidate(photoReviewProvider((tripId: _id, status: 'all')));
    ref.invalidate(photoReviewProvider((tripId: _id, status: 'suspended')));
    ref.invalidate(myGalleryProvider((tripId: _id, filter: 'all')));
    ref.invalidate(myAlbumProvider(_id));
    ref.invalidate(photosProvider(_id));
    ref.invalidate(tripProvider(_id));
  }

  String _bucketTitle(Json item, Map<String, String> memberNames) {
    if (item['state'] == 'suspended') return 'Needs review · flagged';
    if (item['state'] == 'quarantined') return 'Quarantined · confirm audience';
    final sugg = ((item['suggestions'] as List?) ?? const []).map((e) => Json.from(e as Map)).toList();
    if (sugg.isNotEmpty) {
      final names = sugg.map((s) => '${s['name']}'.split(' ').first).toList();
      if (names.length == 1) return 'Suggested: Only ${names.first}';
      if (names.length == 2) return 'Suggested: ${names[0]} and ${names[1]}';
      return 'Suggested: ${names.take(2).join(', ')} +${names.length - 2}';
    }
    return switch ('${item['suggested_bucket'] ?? 'check_these'}') {
      'scenery' => 'Trip scenery',
      'group' => 'Group shots',
      'person' => 'People',
      _ => 'Check these',
    };
  }

  Future<void> _confirmSingle(Json item, List<Json> members) async {
    final result = await showSafarSheet<_AudienceDecision>(
      context,
      builder: (_) => _AudienceSheet(
        item: item,
        members: members,
      ),
    );
    if (result == null || !mounted) return;
    setState(() => _busy = true);
    try {
      await ref.read(apiProvider).put('/trips/$_id/photos/${item['id']}/audience', data: {
        'recipient_ids': result.recipientIds,
        'category': result.category,
        'export_allowed': result.exportAllowed,
        'expected_version': item['version'],
      });
      _selectedIds.remove(item['id']);
      _invalidateAll();
      if (mounted) {
        toast(
          context,
          result.recipientIds.isEmpty
              ? 'Kept private'
              : 'Shared with ${result.recipientIds.length} traveller(s)',
        );
      }
    } catch (e) {
      if (mounted) toast(context, e.toString(), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _confirmBulk(List<Json> selectedItems, List<Json> members) async {
    if (selectedItems.isEmpty) return;
    final result = await showSafarSheet<_AudienceDecision>(
      context,
      builder: (_) => _AudienceSheet(
        item: selectedItems.first,
        members: members,
        batchCount: selectedItems.length,
      ),
    );
    if (result == null || !mounted) return;
    setState(() => _busy = true);
    try {
      await ref.read(apiProvider).put('/trips/$_id/photos/review/bulk', data: {
        'photo_ids': [for (final it in selectedItems) it['id']],
        'recipient_ids': result.recipientIds,
        'category': result.category,
        'export_allowed': result.exportAllowed,
        'expected_versions': {for (final it in selectedItems) '${it['id']}': it['version']},
      });
      _selectedIds.clear();
      _invalidateAll();
      if (mounted) toast(context, 'Updated ${selectedItems.length} photo(s)');
    } catch (e) {
      if (mounted) toast(context, e.toString(), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _deletePhoto(Json item) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Delete this photo?'),
        content: const Text('It will be removed from all personal albums and exports immediately.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Delete')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await ref.read(apiProvider).delete('/photos/${item['id']}');
      _selectedIds.remove(item['id']);
      _invalidateAll();
      if (mounted) toast(context, 'Photo deleted');
    } catch (e) {
      if (mounted) toast(context, e.toString(), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.safar;
    final review = ref.watch(photoReviewProvider((tripId: _id, status: _status)));
    final faceStatus = ref.watch(faceProfileProvider(_id)).valueOrNull;
    return Scaffold(
      appBar: AppBar(
        leading: SafarBackButton(fallback: '/trip/$_id/photos'),
        title: const Text('My uploads & review'),
        actions: [
          if (faceStatus?['available'] == true)
            IconButton(
              tooltip: 'Trip selfie matching',
              onPressed: () => showFaceMatchSheet(context, tripId: _id),
              icon: Icon(
                faceStatus?['enrolled'] == true ? Icons.face_retouching_natural : Icons.face_retouching_natural_outlined,
                color: faceStatus?['enrolled'] == true ? palette.jade : null,
              ),
            ),
        ],
      ),
      body: AsyncView(
        value: review,
        onRetry: () => ref.invalidate(photoReviewProvider((tripId: _id, status: _status))),
        builder: (data) {
          final items = ((data['items'] as List?) ?? const []).map((e) => Json.from(e as Map)).toList();
          final members = ((data['members'] as List?) ?? const []).map((e) => Json.from(e as Map)).toList();
          final memberNames = {for (final m in members) '${m['id']}': '${m['name']}'};
          final pendingCount = data['pending_count'] as int? ?? 0;
          final suspendedCount = data['suspended_count'] as int? ?? 0;

          // Group items by suggested audience / review bucket
          final grouped = <String, List<Json>>{};
          for (final item in items) {
            final label = _status == 'all'
                ? switch ('${item['state']}') {
                    'pending' || 'quarantined' => _bucketTitle(item, memberNames),
                    'suspended' => 'Suspended · needs review',
                    'private' => 'Private · only you',
                    _ => 'Shared in albums',
                  }
                : _bucketTitle(item, memberNames);
            grouped.putIfAbsent(label, () => []).add(item);
          }

          return RefreshIndicator(
            onRefresh: () async => _invalidateAll(),
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(18, 8, 18, 110),
              children: [
                SafarSegmentedBar<String>(
                  selected: _status,
                  onSelected: (s) => setState(() {
                    _status = s;
                    _selectedIds.clear();
                  }),
                  items: [
                    SafarTabItem(value: 'pending', label: 'To review (${pendingCount + suspendedCount})', icon: Icons.checklist_rtl),
                    SafarTabItem(value: 'suspended', label: 'Flagged ($suspendedCount)', icon: Icons.flag_outlined),
                    const SafarTabItem(value: 'all', label: 'All uploads', icon: Icons.collections_outlined),
                  ],
                ),
                const SizedBox(height: 12),
                const InfoBanner(
                  text: 'Photos stay private until you confirm who can see them. Unresolved shots remain hidden from everyone else.',
                  icon: Icons.lock_outline,
                ),
                const SizedBox(height: 14),
                if (items.isEmpty)
                  SafarEmpty(
                    icon: Icons.verified_outlined,
                    title: _status == 'pending' ? 'All caught up' : 'No uploads here',
                    message: _status == 'pending'
                        ? 'Every photo you uploaded has an audience decision.'
                        : 'Upload photos from the Photos tab to manage their sharing.',
                  )
                else
                  for (final entry in grouped.entries) ...[
                    SectionHeader(
                      eyebrow: '${entry.value.length} photo(s)',
                      title: entry.key,
                      action: entry.value.every((it) => _selectedIds.contains(it['id'])) ? 'Unselect group' : 'Select group',
                      onAction: () => setState(() {
                        final allSel = entry.value.every((it) => _selectedIds.contains(it['id']));
                        for (final it in entry.value) {
                          if (allSel) {
                            _selectedIds.remove('${it['id']}');
                          } else {
                            _selectedIds.add('${it['id']}');
                          }
                        }
                      }),
                    ),
                    for (final item in entry.value)
                      _ReviewPhotoCard(
                        item: item,
                        selected: _selectedIds.contains(item['id']),
                        onToggleSelect: () => setState(() {
                          final pid = '${item['id']}';
                          if (_selectedIds.contains(pid)) {
                            _selectedIds.remove(pid);
                          } else {
                            _selectedIds.add(pid);
                          }
                        }),
                        onEditAudience: _busy ? null : () => _confirmSingle(item, members),
                        onDelete: _busy ? null : () => _deletePhoto(item),
                      ),
                    const SizedBox(height: 10),
                  ],
              ],
            ),
          );
        },
      ),
      bottomNavigationBar: review.valueOrNull == null
          ? null
          : Builder(builder: (context) {
              final data = review.valueOrNull!;
              final items = ((data['items'] as List?) ?? const []).map((e) => Json.from(e as Map)).toList();
              final members = ((data['members'] as List?) ?? const []).map((e) => Json.from(e as Map)).toList();
              final selectedItems = items.where((it) => _selectedIds.contains(it['id'])).toList();
              if (selectedItems.isEmpty) return const SizedBox.shrink();
              return SafeArea(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(18, 8, 18, 12),
                  child: FilledButton.icon(
                    onPressed: _busy ? null : () => _confirmBulk(selectedItems, members),
                    icon: const Icon(Icons.group_add_outlined, size: 18),
                    label: Text(_busy ? 'Saving…' : 'Set audience for ${selectedItems.length} selected'),
                  ),
                ),
              );
            }),
    );
  }
}

class _ReviewPhotoCard extends StatelessWidget {
  const _ReviewPhotoCard({
    required this.item,
    required this.selected,
    required this.onToggleSelect,
    required this.onEditAudience,
    required this.onDelete,
  });

  final Json item;
  final bool selected;
  final VoidCallback onToggleSelect;
  final VoidCallback? onEditAudience;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final palette = context.safar;
    final state = '${item['state']}';
    final recipients = ((item['recipients'] as List?) ?? const []).map((e) => Json.from(e as Map)).toList();
    final suggestions = ((item['suggestions'] as List?) ?? const []).map((e) => Json.from(e as Map)).toList();
    final exportAllowed = item['export_allowed'] == true;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: SafarCard(
        padding: const EdgeInsets.all(12),
        radius: 18,
        borderColor: selected ? palette.ember : (state == 'suspended' ? palette.rose : null),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          GestureDetector(
            onTap: onToggleSelect,
            child: Stack(children: [
              SizedBox(
                width: 88,
                height: 88,
                child: NetImage('${item['thumb_url']}', borderRadius: BorderRadius.circular(12)),
              ),
              Positioned(
                left: 4,
                top: 4,
                child: Container(
                  width: 24,
                  height: 24,
                  decoration: BoxDecoration(
                    color: selected ? palette.ember : Colors.black54,
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white, width: 1.5),
                  ),
                  child: Icon(selected ? Icons.check : Icons.circle_outlined, size: 14, color: Colors.white),
                ),
              ),
            ]),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Wrap(spacing: 6, runSpacing: 4, children: [
                StatusChip(
                  state,
                  tone: state == 'approved'
                      ? ChipTone.jade
                      : (state == 'suspended' || state == 'quarantined' ? ChipTone.rose : ChipTone.ember),
                ),
                if (exportAllowed) const StatusChip('PDF OK', icon: Icons.picture_as_pdf_outlined, tone: ChipTone.jade),
                if ('${item['place_name'] ?? ''}'.isNotEmpty)
                  StatusChip('${item['place_name']}', icon: Icons.place_outlined),
              ]),
              const SizedBox(height: 6),
              if (state == 'suspended' && '${item['suspend_reason'] ?? ''}'.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Text('Flagged: ${item['suspend_reason']}', style: context.texts.bodySmall?.copyWith(color: palette.rose)),
                ),
              if (recipients.isNotEmpty)
                Text(
                  'Visible to: ${recipients.map((r) => '${r['name']}'.split(' ').first).join(', ')}',
                  style: context.texts.bodySmall?.copyWith(fontWeight: FontWeight.w600, color: palette.ink),
                )
              else if (suggestions.isNotEmpty)
                Text(
                  'Suggested: ${suggestions.map((s) => '${s['name']}'.split(' ').first).join(', ')} (unconfirmed)',
                  style: context.texts.bodySmall?.copyWith(color: palette.ember),
                )
              else
                Text(
                  state == 'private' ? 'Private (only you in My Uploads)' : 'No audience confirmed yet',
                  style: context.texts.bodySmall,
                ),
              const SizedBox(height: 8),
              Row(children: [
                Flexible(
                  child: OutlinedButton(
                    onPressed: onEditAudience,
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 36),
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                    ),
                    child: Text(
                      recipients.isEmpty ? 'Choose audience' : 'Edit sharing',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                IconButton(
                  tooltip: 'Delete photo',
                  onPressed: onDelete,
                  icon: Icon(Icons.delete_outline, color: palette.rose, size: 20),
                ),
              ]),
            ]),
          ),
        ]),
      ),
    );
  }
}

class _AudienceDecision {
  const _AudienceDecision({
    required this.recipientIds,
    required this.category,
    required this.exportAllowed,
  });

  final List<String> recipientIds;
  final String category;
  final bool exportAllowed;
}

class _AudienceSheet extends StatefulWidget {
  const _AudienceSheet({required this.item, required this.members, this.batchCount});
  final Json item;
  final List<Json> members;
  final int? batchCount;

  @override
  State<_AudienceSheet> createState() => _AudienceSheetState();
}

class _AudienceSheetState extends State<_AudienceSheet> {
  late final Set<String> _selectedIds;
  late String _category;
  late bool _exportAllowed;

  @override
  void initState() {
    super.initState();
    final existing = ((widget.item['recipient_ids'] as List?) ?? const []).map((e) => '$e').toSet();
    final suggested = ((widget.item['suggestions'] as List?) ?? const []).map((e) => '${(e as Map)['member_id']}').toSet();
    _selectedIds = existing.isNotEmpty ? existing : suggested;
    _category = '${widget.item['category'] ?? 'people'}';
    if (_category == 'unreviewed' || _category == 'private') _category = 'people';
    _exportAllowed = widget.item['export_allowed'] == true;
  }

  void _selectAllScenery() {
    setState(() {
      _selectedIds
        ..clear()
        ..addAll(widget.members.map((m) => '${m['id']}'));
      _category = 'scenery';
    });
  }

  void _selectPrivate() {
    setState(() {
      _selectedIds.clear();
      _category = 'private';
      _exportAllowed = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.safar;
    final title = widget.batchCount != null
        ? 'Confirm audience for ${widget.batchCount} photos'
        : 'Who gets this photo?';
    return SingleChildScrollView(
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SafarSheetHeader(
          title: title,
          subtitle: 'Only selected travellers see it in their personal trip album.',
        ),
        Wrap(spacing: 8, runSpacing: 8, children: [
          ActionChip(
            avatar: const Icon(Icons.landscape_outlined, size: 16),
            label: const Text('Trip scenery (all)'),
            onPressed: _selectAllScenery,
          ),
          ActionChip(
            avatar: const Icon(Icons.group_outlined, size: 16),
            label: const Text('Group shot (all)'),
            onPressed: () {
              _selectAllScenery();
              setState(() => _category = 'group');
            },
          ),
          ActionChip(
            avatar: const Icon(Icons.lock_outline, size: 16),
            label: const Text('Keep private'),
            onPressed: _selectPrivate,
          ),
        ]),
        const SizedBox(height: 14),
        const Eyebrow('Recipients'),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final m in widget.members)
            FilterChip(
              avatar: SafarAvatar(name: '${m['name']}', size: 22),
              label: Text('${m['name']}'),
              selected: _selectedIds.contains('${m['id']}'),
              onSelected: (on) => setState(() {
                final id = '${m['id']}';
                if (on) {
                  _selectedIds.add(id);
                  if (_category == 'private') _category = 'people';
                } else {
                  _selectedIds.remove(id);
                }
              }),
            ),
        ]),
        const SizedBox(height: 12),
        if (_selectedIds.isNotEmpty) ...[
          const Eyebrow('Photo kind'),
          const SizedBox(height: 6),
          SafarSegmentedBar<String>(
            selected: _category,
            onSelected: (c) => setState(() => _category = c),
            items: const [
              SafarTabItem(value: 'people', label: 'People'),
              SafarTabItem(value: 'group', label: 'Group'),
              SafarTabItem(value: 'scenery', label: 'Scenery'),
            ],
          ),
          const SizedBox(height: 8),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            value: _exportAllowed,
            onChanged: (v) => setState(() => _exportAllowed = v),
            title: Text('Allow PDF export', style: context.texts.titleSmall),
            subtitle: Text('When off, recipients can view it in the app only.', style: context.texts.bodySmall),
          ),
        ],
        const SizedBox(height: 12),
        FilledButton(
          onPressed: () => Navigator.pop(
            context,
            _AudienceDecision(
              recipientIds: _selectedIds.toList(),
              category: _selectedIds.isEmpty ? 'private' : _category,
              exportAllowed: _selectedIds.isNotEmpty && _exportAllowed,
            ),
          ),
          child: Text(
            _selectedIds.isEmpty
                ? 'Save as private'
                : 'Confirm for ${_selectedIds.length} recipient(s)',
          ),
        ),
        if (_selectedIds.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              'Saving as private removes it from everyone\'s personal album.',
              textAlign: TextAlign.center,
              style: context.texts.labelSmall?.copyWith(color: palette.muted),
            ),
          ),
      ]),
    );
  }
}
