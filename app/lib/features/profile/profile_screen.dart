import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/api.dart';
import '../../core/data.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';

const kInterestOptions = [
  'nature', 'food', 'beaches', 'mountains', 'trekking', 'adventure', 'culture', 'history',
  'photography', 'nightlife', 'cafes', 'shopping', 'wildlife', 'spiritual', 'road trips', 'relaxation',
];

class ProfileScreen extends ConsumerStatefulWidget {
  const ProfileScreen({super.key});

  @override
  ConsumerState<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends ConsumerState<ProfileScreen> {
  late final TextEditingController _name;
  late final TextEditingController _bio;
  late final TextEditingController _city;
  late Set<String> _interests;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final user = ref.read(sessionProvider).user ?? const {};
    _name = TextEditingController(text: user['name'] as String? ?? '');
    _bio = TextEditingController(text: user['bio'] as String? ?? '');
    _city = TextEditingController(text: user['home_city'] as String? ?? '');
    _interests = {...((user['interests'] as List?)?.cast<String>() ?? const [])};
  }

  @override
  void dispose() {
    _name.dispose();
    _bio.dispose();
    _city.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      final user = await ref.read(apiProvider).patch('/me', data: {
        'name': _name.text,
        'bio': _bio.text,
        'home_city': _city.text,
        'interests': _interests.toList(),
      });
      await ref.read(sessionProvider.notifier).updateUser(Map<String, dynamic>.from(user as Map));
      if (mounted) toast(context, 'Profile saved');
    } catch (e) {
      if (mounted) toast(context, e.toString(), error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider);
    final requests = ref.watch(myRequestsProvider);
    final health = ref.watch(healthProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Profile'), actions: [
        IconButton(
          tooltip: 'Sign out',
          icon: const Icon(Icons.logout),
          onPressed: () => ref.read(sessionProvider.notifier).logout(),
        ),
      ]),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 40), children: [
        Row(children: [
          Avatar(session.userName, radius: 30),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(session.userName, style: displayFont(size: 22)),
              Text('${session.user?['email'] ?? ''}', style: const TextStyle(color: SafarColors.muted)),
            ]),
          ),
        ]),
        const SizedBox(height: 18),
        TextField(controller: _name, decoration: const InputDecoration(labelText: 'Name')),
        const SizedBox(height: 10),
        TextField(controller: _city, decoration: const InputDecoration(labelText: 'Home city')),
        const SizedBox(height: 10),
        TextField(
          controller: _bio,
          maxLines: 3,
          decoration: const InputDecoration(labelText: 'About you (shown to people you travel with)'),
        ),
        const SectionTitle('Travel interests'),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final i in kInterestOptions)
            FilterChip(
              label: Text(i),
              selected: _interests.contains(i),
              onSelected: (on) => setState(() => on ? _interests.add(i) : _interests.remove(i)),
            ),
        ]),
        const SizedBox(height: 16),
        FilledButton(onPressed: _saving ? null : _save, child: Text(_saving ? 'Saving…' : 'Save profile')),
        const SectionTitle('My join requests'),
        requests.when(
          loading: () => const LinearProgressIndicator(),
          error: (e, _) => Text(e.toString()),
          data: (data) {
            final sent = (data['sent'] as List).cast<Map>();
            if (sent.isEmpty) {
              return const Text('You haven\'t asked to join any trips yet. Check Explore!',
                  style: TextStyle(color: SafarColors.muted));
            }
            return Column(children: [
              for (final r in sent)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.travel_explore),
                  title: Text('${r['trip_title']}'),
                  subtitle: Text(r['message'] == '' ? 'No message' : '${r['message']}',
                      maxLines: 1, overflow: TextOverflow.ellipsis),
                  trailing: Pill(
                    '${r['status']}',
                    color: r['status'] == 'approved'
                        ? SafarColors.teal
                        : r['status'] == 'declined'
                            ? Colors.red
                            : Colors.indigo,
                  ),
                  onTap: () => context.push('/trip/${r['trip_id']}'),
                ),
            ]);
          },
        ),
        const SectionTitle('Server & AI'),
        Text('Server: ${session.serverUrl}', style: const TextStyle(color: SafarColors.muted)),
        const SizedBox(height: 6),
        health.when(
          loading: () => const SizedBox.shrink(),
          error: (e, _) => Text('Server not reachable', style: TextStyle(color: Colors.red.shade700)),
          data: (h) {
            final ai = Map<String, dynamic>.from(h['ai'] as Map);
            final vision = Map<String, dynamic>.from(h['vision'] as Map);
            return Wrap(spacing: 6, runSpacing: 6, children: [
              Pill(ai['gemini'] == true ? 'Gemini: ${ai['gemini_model']}' : 'Gemini: no key',
                  icon: Icons.auto_awesome, color: ai['gemini'] == true ? SafarColors.teal : Colors.orange),
              Pill(ai['ollama'] == true ? 'Ollama: on' : 'Ollama: off',
                  icon: Icons.computer, color: ai['ollama'] == true ? SafarColors.teal : SafarColors.muted),
              Pill(
                vision['loaded'] == true ? 'Photo AI: ${vision['device']}' : 'Photo AI: loading/off',
                icon: Icons.memory,
                color: vision['loaded'] == true ? SafarColors.teal : SafarColors.muted,
              ),
            ]);
          },
        ),
      ]),
    );
  }
}
