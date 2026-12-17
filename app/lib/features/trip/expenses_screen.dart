import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:image_picker/image_picker.dart';
import '../../core/travel_sync.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/api.dart';
import '../../core/data.dart';
import '../../core/device.dart';
import '../../core/session.dart';
import '../../core/widgets.dart';

const expenseCategories = <String, (String, IconData)>{
  'food': ('Food', Icons.restaurant_outlined),
  'stay': ('Stay', Icons.hotel_outlined),
  'transport': ('Transport', Icons.directions_bus_outlined),
  'activities': ('Activities', Icons.local_activity_outlined),
  'shopping': ('Shopping', Icons.shopping_bag_outlined),
  'other': ('Other', Icons.receipt_long_outlined),
  'settlement': ('Settle up', Icons.handshake_outlined),
};

/// Shared spending: who paid, who owes whom, settle up.
class ExpensesScreen extends ConsumerWidget {
  const ExpensesScreen({super.key, required this.tripId});
  final String tripId;

  void _refresh(WidgetRef ref) {
    ref.invalidate(expensesProvider(tripId));
    ref.invalidate(balancesProvider(tripId));
  }

  Future<void> _add(BuildContext context, WidgetRef ref, Json trip,
      {bool scan = false}) async {
    final members = ((trip['members'] as List?) ?? const [])
        .map((e) => Json.from(e as Map))
        .toList();
    final body = await showSafarSheet<Json>(
      context,
      builder: (_) => AddExpenseSheet(
          members: members,
          me: ref.read(sessionProvider).userId,
          tripId: tripId,
          scanOnOpen: scan,
          owner: trip['my_role'] == 'owner'),
    );
    if (body == null || !context.mounted) return;
    final cache = TravelCache(ref.read(sessionProvider));
    try {
      final sent = await cache.submit(ref.read(apiProvider), tripId, body);
      if (!context.mounted) return;
      if (!sent) {
        toast(context, 'Check Offline trips for pending expenses.');
        return;
      }
      _refresh(ref);
      if (context.mounted) toast(context, 'Expense added');
    } catch (e) {
      if (context.mounted) toast(context, e.toString(), error: true);
    }
  }

  Future<void> _settle(BuildContext context, WidgetRef ref, Json t) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Mark as paid?'),
        content: Text(
            'Record that you paid ${t['to_name']} ${money(t['amount'] as num)}.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Mark paid')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await ref.read(apiProvider).post('/trips/$tripId/settlements',
          data: {'to_user': t['to'], 'amount': t['amount']});
      _refresh(ref);
      if (context.mounted) toast(context, 'Settled up');
    } catch (e) {
      if (context.mounted) toast(context, e.toString(), error: true);
    }
  }

  Future<void> _delete(BuildContext context, WidgetRef ref, Json e) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Delete this expense?'),
        content: Text('${e['title']} · ${money(e['amount'] as num)}'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Delete')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await ref.read(apiProvider).delete('/expenses/${e['id']}');
      _refresh(ref);
    } catch (err) {
      if (context.mounted) toast(context, err.toString(), error: true);
    }
  }

  Future<void> _export(BuildContext context, WidgetRef ref, Json trip) async {
    try {
      final csv =
          '${await ref.read(apiProvider).get('/trips/$tripId/expenses/export')}';
      try {
        await Share.shareXFiles(
          [
            XFile.fromData(Uint8List.fromList(utf8.encode(csv)),
                mimeType: 'text/csv', name: 'safar-expenses.csv')
          ],
          subject: '${trip['title']} expenses',
        );
      } catch (_) {
        await Clipboard.setData(ClipboardData(text: csv));
        if (context.mounted) toast(context, 'Expenses CSV copied to clipboard');
      }
    } catch (e) {
      if (context.mounted) toast(context, e.toString(), error: true);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.listen(updatesProvider(tripId), (_, next) {
      if (next.hasValue) _refresh(ref);
    });
    final trip = ref.watch(tripProvider(tripId));
    final tripData = trip.valueOrNull;
    final expenses = ref.watch(expensesProvider(tripId));
    final balances = ref.watch(balancesProvider(tripId));
    final me = ref.watch(sessionProvider).userId;
    final palette = context.safar;
    return Scaffold(
      appBar: AppBar(
        leading: SafarBackButton(fallback: '/trip/$tripId'),
        title: const Text('Expenses'),
        bottom: tripData == null
            ? null
            : PreferredSize(
                preferredSize: const Size.fromHeight(48),
                child: TextButton.icon(
                    onPressed: () => _add(context, ref, tripData, scan: true),
                    icon: const Icon(Icons.document_scanner_outlined),
                    label: const Text('Scan bill or receipt'))),
        actions: [
          if (tripData != null)
            IconButton(
              tooltip: 'Export CSV',
              onPressed: () => _export(context, ref, tripData),
              icon: const Icon(Icons.ios_share_outlined),
            ),
          const SizedBox(width: 4),
        ],
      ),
      floatingActionButton: tripData == null
          ? null
          : FloatingActionButton.extended(
              heroTag: 'add-expense',
              onPressed: () => _add(context, ref, tripData),
              icon: const Icon(Icons.add),
              label: const Text('Add expense'),
            ),
      body: AsyncView(
        value: balances,
        onRetry: () => _refresh(ref),
        builder: (b) {
          final transfers =
              (b['transfers'] as List).map((e) => Json.from(e as Map)).toList();
          final perMember = (b['per_member'] as List)
              .map((e) => Json.from(e as Map))
              .toList();
          final planned = b['planned_budget'] as num?;
          final total = b['total'] as num? ?? 0;
          final items = expenses.valueOrNull ?? const <Json>[];
          return RefreshIndicator(
            onRefresh: () async => _refresh(ref),
            child: ListView(
                padding: const EdgeInsets.fromLTRB(18, 4, 18, 100),
                children: [
                  Text(
                      "Private spend ${money(b['personal'] ?? 0)} | Shared funds ${money(b['wallet'] ?? 0)}"),
                  const Text(
                      'Funds track contributions and purchases separately from debts.'),
                  const SizedBox(height: 10),
                  Row(children: [
                    Expanded(
                      child: StatTile(
                        label: 'Spent',
                        value: money(total),
                        icon: Icons.payments_outlined,
                        hint:
                            '${items.where((e) => e['is_settlement'] != true).length} expenses',
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                        child: StatTile(
                            label: 'Your share',
                            value: money(b['my_share'] as num? ?? 0),
                            icon: Icons.person_outline)),
                    const SizedBox(width: 10),
                    Expanded(
                      child: StatTile(
                        label: 'AI budget',
                        value: planned == null ? '—' : money(planned),
                        icon: Icons.auto_awesome_outlined,
                        hint: planned == null || planned == 0
                            ? null
                            : '${(total / planned * 100).round()}% used',
                      ),
                    ),
                  ]),
                  if (planned != null && planned > 0) ...[
                    const SizedBox(height: 10),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: LinearProgressIndicator(
                        value: (total / planned).clamp(0, 1).toDouble(),
                        minHeight: 8,
                        backgroundColor: palette.raised,
                        color: total > planned ? palette.rose : palette.jade,
                      ),
                    ),
                  ],
                  const SizedBox(height: 20),
                  const SectionHeader(
                      eyebrow: 'Settle up', title: 'Who owes whom'),
                  if (transfers.isEmpty)
                    SafarCard(
                      padding: const EdgeInsets.all(14),
                      radius: 18,
                      color: palette.jadeSoft.withValues(alpha: 0.6),
                      borderColor: palette.jade.withValues(alpha: 0.3),
                      child: Row(children: [
                        Icon(Icons.check_circle_outline, color: palette.jade),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                              items.isEmpty
                                  ? 'No expenses yet.'
                                  : 'All settled. Nobody owes anything.',
                              style: context.texts.bodyMedium),
                        ),
                      ]),
                    )
                  else
                    for (final t in transfers)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: SafarCard(
                          padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
                          radius: 18,
                          child: Row(children: [
                            SafarAvatar(name: '${t['from_name']}', size: 34),
                            Padding(
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 6),
                              child: Icon(Icons.arrow_forward_rounded,
                                  size: 18, color: palette.faint),
                            ),
                            SafarAvatar(name: '${t['to_name']}', size: 34),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      t['from'] == me
                                          ? 'You owe ${t['to_name']}'
                                          : t['to'] == me
                                              ? '${t['from_name']} owes you'
                                              : '${t['from_name']} → ${t['to_name']}',
                                      style: context.texts.bodySmall,
                                    ),
                                    Text(money(t['amount'] as num),
                                        style: context.texts.titleMedium),
                                    if (t['from'] == me)
                                      TextButton(
                                          onPressed: () async {
                                            final pa = await askText(context,
                                                title:
                                                    'Verified UPI ID for ${t["to_name"]}',
                                                subtitle:
                                                    'Verify the recipient in your payment app. Mark paid only after successful transfer.');
                                            if (pa == null || !context.mounted)
                                              return;
                                            if (!RegExp(
                                                    r'^[a-zA-Z0-9._-]+@[a-zA-Z0-9.-]+$')
                                                .hasMatch(pa)) {
                                              toast(context, 'Invalid UPI ID',
                                                  error: true);
                                              return;
                                            }
                                            final url = Uri(
                                                scheme: 'upi',
                                                host: 'pay',
                                                queryParameters: {
                                                  'pa': pa,
                                                  'pn': t['to_name'],
                                                  'am': (t['amount'] as num)
                                                      .toStringAsFixed(2),
                                                  'cu': 'INR'
                                                });
                                            if (!await openExternal(
                                                    url.toString()) &&
                                                context.mounted)
                                              toast(
                                                  context, 'No UPI app found');
                                          },
                                          child: const Text('UPI')),
                                  ]),
                            ),
                            if (t['from'] == me)
                              FilledButton(
                                style: FilledButton.styleFrom(
                                    minimumSize: const Size(0, 38),
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 14)),
                                onPressed: () => _settle(context, ref, t),
                                child: const Text('Mark paid'),
                              ),
                          ]),
                        ),
                      ),
                  if (perMember.length > 1) ...[
                    const SizedBox(height: 12),
                    Wrap(spacing: 8, runSpacing: 8, children: [
                      for (final m in perMember)
                        StatusChip(
                          '${'${m['name']}'.split(' ').first} ${(m['net'] as num) >= 0 ? '+' : '−'}${money((m['net'] as num).abs())}',
                          tone: (m['net'] as num) > 0.01
                              ? ChipTone.jade
                              : (m['net'] as num) < -0.01
                                  ? ChipTone.rose
                                  : ChipTone.neutral,
                        ),
                    ]),
                  ],
                  const SizedBox(height: 22),
                  SectionHeader(
                      eyebrow: 'History', title: '${items.length} entries'),
                  if (items.isEmpty)
                    const SafarEmpty(
                      icon: Icons.receipt_long_outlined,
                      title: 'Track shared costs',
                      message:
                          'Add what you pay for the group. SAFAR works out the fewest payments to settle up.',
                    )
                  else
                    SafarCard(
                      padding: EdgeInsets.zero,
                      child: Column(children: [
                        for (var i = 0; i < items.length; i++) ...[
                          if (i > 0) const Divider(height: 1),
                          _ExpenseRow(
                              expense: items[i],
                              me: me,
                              onLongPress: () =>
                                  _delete(context, ref, items[i])),
                        ],
                      ]),
                    ),
                  if (items.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text('Long-press an entry to delete it.',
                          textAlign: TextAlign.center,
                          style: context.texts.labelSmall),
                    ),
                ]),
          );
        },
      ),
    );
  }
}

class _ExpenseRow extends StatelessWidget {
  const _ExpenseRow(
      {required this.expense, required this.me, required this.onLongPress});
  final Json expense;
  final String me;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final cat =
        expenseCategories[expense['category']] ?? expenseCategories['other']!;
    final payer = expense['paid_by'] as Map;
    final shares =
        (expense['shares'] as List).map((e) => Json.from(e as Map)).toList();
    final settlement = expense['is_settlement'] == true;
    final myShare = shares
        .where((s) => s['user_id'] == me)
        .fold<num>(0, (a, s) => a + (s['amount'] as num));
    return ListTile(
      onLongPress: onLongPress,
      leading: IconBox(cat.$2,
          size: 36, color: settlement ? context.safar.jade : null),
      title: Text('${expense['title']}', style: context.texts.titleSmall),
      subtitle: Text(
        expense['scope'] != null && expense['scope'] != 'group'
            ? "${expense['scope']} | ${payer['name']}"
            : settlement
                ? timeAgo(expense['spent_at'])
                : '${payer['id'] == me ? 'You' : payer['name']} paid · split ${shares.length} way${shares.length == 1 ? '' : 's'} · ${timeAgo(expense['spent_at'])}',
        style: context.texts.bodySmall,
      ),
      trailing: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(money(expense['amount'] as num),
                style: context.texts.titleSmall),
            if (!settlement && myShare > 0)
              Text('you ${money(myShare)}', style: context.texts.labelSmall),
          ]),
    );
  }
}

class AddExpenseSheet extends ConsumerStatefulWidget {
  const AddExpenseSheet(
      {super.key,
      required this.members,
      required this.me,
      this.initialTitle = '',
      this.tripId,
      this.scanOnOpen = false,
      this.owner = false});
  final bool scanOnOpen;
  final String? tripId;
  final bool owner;
  final List<Json> members;
  final String me;
  final String initialTitle;

  @override
  ConsumerState<AddExpenseSheet> createState() => _AddExpenseSheetState();
}

class _AddExpenseSheetState extends ConsumerState<AddExpenseSheet> {
  String scope = 'group', split = 'equal';
  final values = <String, double>{};
  bool reading = false;
  List lines = [];
  @override
  void initState() {
    super.initState();
    if (widget.scanOnOpen)
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) scan();
      });
  }

  Future<void> scan() async {
    final source = await showDialog<ImageSource>(
        context: context,
        builder: (c) => AlertDialog(
                title: const Text('Scan receipt?'),
                content: const Text(
                    'Send a receipt photo to the configured AI provider (Gemini or Ollama). Hide payment details first. Check the result before saving.'),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(c),
                      child: const Text('Cancel')),
                  TextButton(
                      onPressed: () => Navigator.pop(c, ImageSource.camera),
                      child: const Text('Take photo')),
                  FilledButton(
                      onPressed: () => Navigator.pop(c, ImageSource.gallery),
                      child: const Text('Choose photo'))
                ]));
    if (source == null || !mounted) return;
    setState(() => reading = true);
    try {
      final file = await ImagePicker()
          .pickImage(source: source, maxWidth: 1600, imageQuality: 90);
      if (file == null || !mounted) return;
      final result = await ref.read(apiProvider).upload(
          '/trips/${widget.tripId}/receipt',
          FormData.fromMap({
            'consent': true,
            'file': MultipartFile.fromBytes(await file.readAsBytes(),
                filename: file.name)
          }));
      if (mounted)
        setState(() {
          _amount.text = result['amount'].toString();
          _title.text = result['title'];
          lines = result['items'];
        });
    } catch (e) {
      if (mounted) toast(context, e.toString(), error: true);
    } finally {
      if (mounted) setState(() => reading = false);
    }
  }

  final _amount = TextEditingController();
  late final _title = TextEditingController(text: widget.initialTitle);
  String _category = 'food';
  late String _paidBy = widget.me;
  late final Set<String> _between =
      widget.members.map((m) => '${m['id']}').toSet();

  @override
  void dispose() {
    _amount.dispose();
    _title.dispose();
    super.dispose();
  }

  void _submit() {
    final amount = double.tryParse(_amount.text.replaceAll(',', '').trim());
    if (amount == null || amount <= 0) {
      toast(context, 'Enter an amount', error: true);
      return;
    }
    if (split != 'equal' && scope == 'group') {
      final sum = values.values.fold<double>(0, (a, b) => a + b);
      final total = split == 'shares' ? amount : 100;
      if ((sum - total).abs() > 0.0001 ||
          values.values.any((v) => !v.isFinite || v < 0)) {
        toast(context, 'The shares must add up to $total', error: true);
        return;
      }
    }
    if (scope == 'group' && split == 'equal' && _between.isEmpty) {
      toast(context, 'Pick at least one person to split with', error: true);
      return;
    }
    final title = _title.text.trim().isEmpty
        ? expenseCategories[_category]!.$1
        : _title.text.trim();
    Navigator.pop(context, {
      'title': title,
      'amount': amount,
      'category': _category,
      'scope': scope,
      if (scope == 'group' && split != 'equal') split: values,
      'paid_by': scope == 'group' ? _paidBy : widget.me,
      'split_between': _between.toList(),
    });
  }

  String _label(Json m) =>
      m['id'] == widget.me ? 'You' : '${m['name']}'.split(' ').first;

  @override
  Widget build(BuildContext context) {
    final amount =
        double.tryParse(_amount.text.replaceAll(',', '').trim()) ?? 0;
    final each = _between.isEmpty ? 0 : amount / _between.length;
    final group = widget.members.length > 1;
    return SingleChildScrollView(
      child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SafarSheetHeader(title: 'Add expense'),
            if (widget.tripId != null)
              OutlinedButton.icon(
                  onPressed: reading ? null : scan,
                  icon: const Icon(Icons.document_scanner_outlined),
                  label: Text(reading ? 'Reading receipt...' : 'Scan receipt')),
            for (final line in lines) Text(line.toString()),
            Wrap(spacing: 6, children: [
              for (final entry in {
                'group': 'Group',
                'personal': 'Private',
                'deposit': 'Add funds',
                if (widget.owner) 'withdrawal': 'Use funds'
              }.entries)
                ChoiceChip(
                    label: Text(entry.value),
                    selected: scope == entry.key,
                    onSelected: (_) => setState(() => scope = entry.key))
            ]),
            TextField(
              controller: _amount,
              autofocus: !widget.scanOnOpen,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))
              ],
              style: context.texts.headlineMedium,
              decoration:
                  const InputDecoration(prefixText: '₹ ', hintText: '0'),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _title,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                  hintText: 'What for? e.g. Dinner at Kayees'),
            ),
            const SizedBox(height: 12),
            Wrap(spacing: 8, runSpacing: 6, children: [
              for (final e in expenseCategories.entries
                  .where((e) => e.key != 'settlement'))
                ChoiceChip(
                  avatar: Icon(e.value.$2, size: 16),
                  label: Text(e.value.$1),
                  selected: _category == e.key,
                  onSelected: (_) => setState(() => _category = e.key),
                ),
            ]),
            if (group && scope == "group") ...[
              const SizedBox(height: 16),
              Text('Paid by', style: context.texts.labelMedium),
              const SizedBox(height: 6),
              Wrap(spacing: 8, runSpacing: 6, children: [
                for (final m in widget.members)
                  ChoiceChip(
                    label: Text(_label(m)),
                    selected: _paidBy == m['id'],
                    onSelected: (_) => setState(() => _paidBy = '${m['id']}'),
                  ),
              ]),
              const SizedBox(height: 14),
              Wrap(spacing: 6, children: [
                for (final entry in {
                  'equal': 'Equally',
                  'shares': 'By amount',
                  'percentages': 'By %'
                }.entries)
                  ChoiceChip(
                      label: Text(entry.value),
                      selected: split == entry.key,
                      onSelected: (_) => setState(() {
                            split = entry.key;
                            values.clear();
                          }))
              ]),
              if (split != 'equal') ...[
                for (final m in widget.members)
                  TextField(
                      key: ValueKey("$split-${m['id']}"),
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: InputDecoration(
                          labelText: _label(m),
                          suffixText: split == 'shares' ? 'INR' : '%'),
                      onChanged: (v) =>
                          values[m['id']] = double.tryParse(v) ?? 0)
              ] else ...[
                Row(children: [
                  Expanded(
                      child: Text('Split equally between',
                          style: context.texts.labelMedium)),
                  if (amount > 0 && _between.isNotEmpty)
                    Text('${money(each)} each',
                        style: context.texts.labelMedium
                            ?.copyWith(color: context.safar.ember)),
                ]),
                const SizedBox(height: 6),
                Wrap(spacing: 8, runSpacing: 6, children: [
                  for (final m in widget.members)
                    FilterChip(
                      label: Text(_label(m)),
                      selected: _between.contains(m['id']),
                      onSelected: (v) => setState(() => v
                          ? _between.add('${m['id']}')
                          : _between.remove(m['id'])),
                    ),
                ]),
              ],
            ],
            const SizedBox(height: 18),
            FilledButton(
                onPressed: reading ? null : _submit,
                child: const Text('Add expense')),
          ]),
    );
  }
}
