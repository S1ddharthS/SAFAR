import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api.dart';
import '../../core/data.dart';
import '../../core/device.dart';
import '../../core/session.dart';
import '../../core/widgets.dart';

/// Solo safety centre: check in, SOS, emergency contacts and India helplines.
/// When opened from a trip, check-ins also alert the trip's members.
class SafetyScreen extends ConsumerStatefulWidget {
  const SafetyScreen({super.key, this.tripId});
  final String? tripId;

  @override
  ConsumerState<SafetyScreen> createState() => _SafetyScreenState();
}

class _SafetyScreenState extends ConsumerState<SafetyScreen> {
  bool _busy = false;

  Future<void> _addContact() async {
    final result = await showSafarSheet<Json>(context, builder: (_) => const _ContactSheet());
    if (result == null) return;
    try {
      await ref.read(apiProvider).post('/me/safety/contacts', data: result);
      ref.invalidate(safetyProvider);
    } catch (e) {
      if (mounted) toast(context, e.toString(), error: true);
    }
  }

  Future<void> _removeContact(Json c) async {
    try {
      await ref.read(apiProvider).delete('/me/safety/contacts/${c['id']}');
      ref.invalidate(safetyProvider);
    } catch (e) {
      if (mounted) toast(context, e.toString(), error: true);
    }
  }

  /// Post a check-in, then hand the message to WhatsApp / SMS for each contact.
  Future<void> _checkIn({required bool sos, required List<Json> contacts}) async {
    if (sos) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          icon: Icon(Icons.sos, color: c.safar.rose, size: 36),
          title: const Text('Send an SOS?'),
          content: Text(widget.tripId != null
              ? 'Your location goes to everyone in this trip, and you can message your emergency contacts. '
                  'For immediate danger, call 112.'
              : 'You can message your emergency contacts with your location. For immediate danger, call 112.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: c.safar.rose),
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Send SOS'),
            ),
          ],
        ),
      );
      if (ok != true) return;
    }
    setState(() => _busy = true);
    final pos = await currentPosition();
    final name = '${ref.read(sessionProvider).user?['name'] ?? 'I'}'.split(' ').first;
    final link = pos == null ? '' : mapsLink(pos.latitude, pos.longitude);
    try {
      await ref.read(apiProvider).post('/me/safety/check-ins', data: {
        if (widget.tripId != null) 'trip_id': widget.tripId,
        if (pos != null) 'lat': pos.latitude,
        if (pos != null) 'lon': pos.longitude,
        'status': sos ? 'sos' : 'ok',
      });
      ref.invalidate(safetyProvider);
      if (widget.tripId != null) ref.invalidate(checkInsProvider(widget.tripId!));
    } catch (e) {
      if (mounted) toast(context, e.toString(), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (!mounted) return;
    final text = sos
        ? '🆘 $name needs help.${link.isEmpty ? '' : ' My location: $link'} Please call me now. (Sent from SAFAR)'
        : '✅ $name here: I\'m safe.${link.isEmpty ? '' : ' My location: $link'} (Sent from SAFAR)';
    if (pos == null) toast(context, 'Couldn\'t get your location; the message is sent without it.');
    if (contacts.isEmpty) {
      toast(context, widget.tripId != null ? 'Checked in. Trip members were notified.' : 'Checked in. Add contacts to message them.');
      return;
    }
    await showSafarSheet<void>(context, builder: (_) => _SendSheet(contacts: contacts, text: text, sos: sos));
  }

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(safetyProvider);
    final palette = context.safar;
    return Scaffold(
      appBar: AppBar(leading: const SafarBackButton(fallback: '/profile'), title: const Text('Safety centre')),
      body: AsyncView(
        value: data,
        onRetry: () => ref.invalidate(safetyProvider),
        builder: (s) {
          final contacts = (s['contacts'] as List).map((e) => Json.from(e as Map)).toList();
          final helplines = (s['helplines'] as List).map((e) => Json.from(e as Map)).toList();
          final last = s['last_check_in'] as Map?;
          return ListView(padding: const EdgeInsets.fromLTRB(18, 4, 18, 32), children: [
            HeroPanel(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  IconBox(Icons.shield_outlined, color: palette.jade, background: palette.surface),
                  const SizedBox(width: 10),
                  Expanded(child: Eyebrow(widget.tripId != null ? 'Trip safety' : 'Solo safety', color: palette.jade)),
                ]),
                const SizedBox(height: 10),
                Text('Let people know you\'re okay', style: context.texts.headlineSmall),
                const SizedBox(height: 4),
                Text(
                  last == null ? 'No check-ins yet.' : 'Last check-in ${timeAgo(last['created_at'])} ago'.replaceFirst('Just now ago', 'just now'),
                  style: context.texts.bodySmall,
                ),
                const SizedBox(height: 14),
                Row(children: [
                  Expanded(
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(backgroundColor: palette.jade, minimumSize: const Size(0, 52)),
                      onPressed: _busy ? null : () => _checkIn(sos: false, contacts: contacts),
                      icon: _busy
                          ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                          : const Icon(Icons.verified_user_outlined),
                      label: const Text('I\'m safe'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(backgroundColor: palette.rose, minimumSize: const Size(0, 52)),
                      onPressed: _busy ? null : () => _checkIn(sos: true, contacts: contacts),
                      icon: const Icon(Icons.emergency_outlined),
                      label: const Text('SOS'),
                    ),
                  ),
                ]),
              ]),
            ),
            if (widget.tripId != null) ...[
              const SizedBox(height: 18),
              _TripCheckIns(tripId: widget.tripId!),
            ],
            const SizedBox(height: 20),
            SectionHeader(
              eyebrow: 'Up to 5',
              title: 'Emergency contacts',
              action: contacts.length < 5 ? 'Add' : null,
              onAction: _addContact,
            ),
            if (contacts.isEmpty)
              SafarActionTile(
                icon: Icons.person_add_alt,
                label: 'Add an emergency contact',
                caption: 'Family or a friend who should know where you are',
                onTap: _addContact,
              )
            else
              SafarCard(
                padding: EdgeInsets.zero,
                child: Column(children: [
                  for (var i = 0; i < contacts.length; i++) ...[
                    if (i > 0) const Divider(height: 1),
                    ListTile(
                      leading: SafarAvatar(name: '${contacts[i]['name']}', size: 36),
                      title: Text('${contacts[i]['name']}', style: context.texts.titleSmall),
                      subtitle: Text(
                        [contacts[i]['phone'], contacts[i]['relation']].where((v) => '${v ?? ''}'.isNotEmpty).join(' · '),
                        style: context.texts.bodySmall,
                      ),
                      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                        IconButton(
                          tooltip: 'Call',
                          onPressed: () => openExternal('tel:${contacts[i]['phone']}'),
                          icon: Icon(Icons.call_outlined, color: palette.jade),
                        ),
                        IconButton(
                          tooltip: 'Remove',
                          onPressed: () => _removeContact(contacts[i]),
                          icon: const Icon(Icons.close, size: 18),
                        ),
                      ]),
                    ),
                  ],
                ]),
              ),
            const SizedBox(height: 20),
            const SectionHeader(eyebrow: 'India', title: 'Helplines'),
            SafarCard(
              padding: EdgeInsets.zero,
              child: Column(children: [
                for (var i = 0; i < helplines.length; i++) ...[
                  if (i > 0) const Divider(height: 1),
                  ListTile(
                    onTap: () => openExternal('tel:${helplines[i]['number']}'),
                    leading: Container(
                      width: 52,
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      decoration: BoxDecoration(
                        color: i == 0 ? palette.rose.withValues(alpha: 0.1) : palette.raised,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      alignment: Alignment.center,
                      child: Text('${helplines[i]['number']}',
                          style: context.texts.titleSmall?.copyWith(color: i == 0 ? palette.rose : palette.ink)),
                    ),
                    title: Text('${helplines[i]['label']}', style: context.texts.bodyMedium),
                    trailing: Icon(Icons.call_outlined, size: 19, color: palette.faint),
                  ),
                ],
              ]),
            ),
            const SizedBox(height: 16),
            const InfoBanner(
              icon: Icons.info_outline,
              text: 'SAFAR only alerts people when you tap a button. There is no automatic background tracking. '
                  'In an emergency, call 112 first.',
            ),
          ]);
        },
      ),
    );
  }
}

class _TripCheckIns extends ConsumerWidget {
  const _TripCheckIns({required this.tripId});
  final String tripId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = ref.watch(checkInsProvider(tripId)).valueOrNull ?? const [];
    final palette = context.safar;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const SectionHeader(eyebrow: 'Your group', title: 'Latest check-ins'),
      if (list.isEmpty)
        Text('Nobody has checked in on this trip yet.', style: context.texts.bodySmall)
      else
        SafarCard(
          padding: EdgeInsets.zero,
          child: Column(children: [
            for (var i = 0; i < list.length; i++) ...[
              if (i > 0) const Divider(height: 1),
              ListTile(
                leading: SafarAvatar(name: '${(list[i]['user'] as Map)['name']}', size: 34),
                title: Text('${(list[i]['user'] as Map)['name']}', style: context.texts.titleSmall),
                subtitle: Text(timeAgo(list[i]['created_at']), style: context.texts.bodySmall),
                trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                  StatusChip(list[i]['status'] == 'sos' ? 'SOS' : 'Safe',
                      tone: list[i]['status'] == 'sos' ? ChipTone.rose : ChipTone.jade),
                  if ('${list[i]['maps_url']}'.isNotEmpty)
                    IconButton(
                      tooltip: 'Open in Maps',
                      onPressed: () => openExternal('${list[i]['maps_url']}'),
                      icon: Icon(Icons.map_outlined, color: palette.ember),
                    ),
                ]),
              ),
            ],
          ]),
        ),
    ]);
  }
}

class _SendSheet extends StatelessWidget {
  const _SendSheet({required this.contacts, required this.text, required this.sos});
  final List<Json> contacts;
  final String text;
  final bool sos;

  @override
  Widget build(BuildContext context) {
    final encoded = Uri.encodeComponent(text);
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SafarSheetHeader(title: sos ? 'Tell your contacts' : 'Checked in ✓', subtitle: 'Send this message:'),
      SafarCard(padding: const EdgeInsets.all(12), radius: 14, child: Text(text, style: context.texts.bodySmall)),
      const SizedBox(height: 10),
      for (final c in contacts)
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: SafarAvatar(name: '${c['name']}', size: 34),
          title: Text('${c['name']}'),
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
            TextButton(
              onPressed: () => openExternal('https://wa.me/${whatsappNumber('${c['phone']}')}?text=$encoded'),
              child: const Text('WhatsApp'),
            ),
            TextButton(onPressed: () => openExternal('sms:${c['phone']}?body=$encoded'), child: const Text('SMS')),
            if (sos)
              IconButton(onPressed: () => openExternal('tel:${c['phone']}'), icon: const Icon(Icons.call_outlined)),
          ]),
        ),
    ]);
  }
}

class _ContactSheet extends StatefulWidget {
  const _ContactSheet();

  @override
  State<_ContactSheet> createState() => _ContactSheetState();
}

class _ContactSheetState extends State<_ContactSheet> {
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _relation = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _relation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const SafarSheetHeader(title: 'Emergency contact', subtitle: 'Only you can see these.'),
        TextField(
          controller: _name,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(labelText: 'Name'),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _phone,
          keyboardType: TextInputType.phone,
          decoration: const InputDecoration(labelText: 'Phone (with country code if not Indian)', hintText: '98765 43210'),
        ),
        const SizedBox(height: 10),
        TextField(controller: _relation, decoration: const InputDecoration(labelText: 'Relation (optional)', hintText: 'Mom, friend…')),
        const SizedBox(height: 16),
        FilledButton(
          onPressed: () {
            if (_name.text.trim().isEmpty || _phone.text.replaceAll(RegExp(r'[^0-9]'), '').length < 5) {
              toast(context, 'Enter a name and phone number', error: true);
              return;
            }
            Navigator.pop(context, {'name': _name.text.trim(), 'phone': _phone.text.trim(), 'relation': _relation.text.trim()});
          },
          child: const Text('Save contact'),
        ),
      ]);
}
