import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/api.dart';
import '../../core/data.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../../core/theme_studio.dart';
import '../../core/widgets.dart';
import '../auth/login_screen.dart' show ServerButton;
import '../trip/face_match_sheet.dart';

const kInterestOptions = [
  'nature', 'food', 'beaches', 'mountains', 'trekking', 'adventure', 'culture', 'history',
  'photography', 'nightlife', 'cafes', 'shopping', 'wildlife', 'spiritual', 'road trips', 'relaxation',
];

class ProfileScreen extends ConsumerWidget {
  const ProfileScreen({super.key});

  Future<void> _logout(BuildContext context, WidgetRef ref) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Sign out?'),
        content: const Text('Your session ends on this device. Your trips and photos stay safe.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Stay')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Sign out')),
        ],
      ),
    );
    if (ok == true) await ref.read(sessionProvider.notifier).logout();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.safar;
    final session = ref.watch(sessionProvider);
    final user = session.user ?? const {};
    final interests = ((user['interests'] as List?) ?? const []).map((e) => '$e').toList();
    final trips = ref.watch(myTripsProvider).valueOrNull ?? const [];
    final requests = ref.watch(myRequestsProvider).valueOrNull;
    final sent = (requests?['sent'] as List?)?.length ?? 0;
    final health = ref.watch(healthProvider);
    final currentPreset = ref.watch(themePresetProvider);
    final modeLabel = switch (ref.watch(themeModeProvider)) {
      ThemeMode.system => 'Auto',
      ThemeMode.light => 'Light',
      ThemeMode.dark => 'Dark',
    };
    final themeLabel = '${currentPreset.title} · $modeLabel';

    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        title: const Text('Profile'),
        actions: [
          IconButton(tooltip: 'Edit profile', onPressed: () => context.push('/profile/edit'), icon: const Icon(Icons.edit_outlined)),
          const SizedBox(width: 4),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(myTripsProvider);
          ref.invalidate(myRequestsProvider);
          ref.invalidate(healthProvider);
        },
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 112),
          children: [
            SafarCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  SafarAvatar(name: session.userName, size: 62, highlight: true),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(session.userName, style: context.texts.headlineSmall),
                      const SizedBox(height: 2),
                      Text('${user['email'] ?? ''}', style: context.texts.bodySmall),
                      if ('${user['home_city'] ?? ''}'.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        StatusChip('${user['home_city']}', icon: Icons.place_outlined),
                      ],
                    ]),
                  ),
                ]),
                if ('${user['bio'] ?? ''}'.isNotEmpty) ...[
                  const Divider(height: 26),
                  Text('${user['bio']}', style: context.texts.bodyMedium?.copyWith(color: palette.muted)),
                ],
              ]),
            ),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(
                child: StatTile(label: 'Trips', value: '${trips.length}', icon: Icons.luggage_outlined, onTap: () => context.go('/trips')),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: StatTile(
                  label: 'Hosting',
                  value: '${trips.where((t) => t['my_role'] == 'owner').length}',
                  icon: Icons.star_outline,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: StatTile(
                  label: 'Requests',
                  value: '$sent',
                  icon: Icons.waving_hand_outlined,
                  onTap: () => context.push('/profile/requests'),
                ),
              ),
            ]),
            const SizedBox(height: 22),
            SectionHeader(eyebrow: 'Travel style', title: 'Interests', action: 'Edit', onAction: () => context.push('/profile/edit')),
            if (interests.isEmpty)
              SafarActionTile(
                icon: Icons.favorite_border,
                label: 'Add your interests',
                caption: 'Used to match you with travellers and personalise AI plans',
                onTap: () => context.push('/profile/edit'),
              )
            else
              Wrap(spacing: 6, runSpacing: 6, children: [
                for (final i in interests) StatusChip(i, tone: ChipTone.ember),
              ]),
            const SizedBox(height: 22),
            SectionHeader(
              eyebrow: 'Atmosphere',
              title: 'Themes',
              action: 'Customize',
              onAction: () => showSafarThemeStudio(context),
            ),
            SizedBox(
              height: 82,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: SafarThemePreset.values.length,
                separatorBuilder: (_, __) => const SizedBox(width: 10),
                itemBuilder: (context, i) {
                  final p = SafarThemePreset.values[i];
                  final selected = p == currentPreset;
                  return SizedBox(
                    width: 162,
                    child: ThreeGlassCard(
                      padding: const EdgeInsets.all(12),
                      radius: 18,
                      glowBorder: selected,
                      accent: p.swatchAccent,
                      onTap: () => ref.read(themePresetProvider.notifier).set(p, applyPreferredMode: true),
                      child: Row(
                        children: [
                          Container(
                            width: 34,
                            height: 34,
                            decoration: BoxDecoration(
                              color: p.swatchBg,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: palette.line),
                            ),
                            child: Center(
                              child: Container(
                                width: 14,
                                height: 14,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  gradient: LinearGradient(colors: [p.swatchAccent, p.swatchSecondary]),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(p.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.texts.titleSmall?.copyWith(fontSize: 12.5)),
                                const SizedBox(height: 2),
                                Text(selected ? 'Active' : 'Tap to use',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: context.texts.labelSmall?.copyWith(color: selected ? palette.ember : palette.faint, fontSize: 10.5)),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 22),
            const SectionHeader(eyebrow: 'Account', title: 'Settings'),
            SafarCard(
              padding: EdgeInsets.zero,
              child: Column(children: [
                _SettingsRow(
                  icon: Icons.person_outline,
                  title: 'Edit profile',
                  subtitle: 'Name, home city, bio and interests',
                  onTap: () => context.push('/profile/edit'),
                ),
                const Divider(height: 1),
                _SettingsRow(
                  icon: Icons.waving_hand_outlined,
                  title: 'My join requests',
                  subtitle: 'Trips you asked to join',
                  onTap: () => context.push('/profile/requests'),
                ),
                const Divider(height: 1),
                _SettingsRow(
                  icon: Icons.mail_outline,
                  title: 'Trip invitations',
                  subtitle: 'Hosts who invited you to their trip',
                  onTap: () => context.push('/profile/invitations'),
                ),
                const Divider(height: 1),
                _SettingsRow(
                  icon: Icons.notifications_none_rounded,
                  title: 'Notifications',
                  subtitle: 'Requests, expenses, votes and albums',
                  onTap: () => context.push('/notifications'),
                ),
                const Divider(height: 1),
                _SettingsRow(
                  icon: Icons.shield_outlined,
                  title: 'Safety centre',
                  subtitle: 'Emergency contacts, check-ins, helplines',
                  onTap: () => context.push('/safety'),
                ),
                const Divider(height: 1),
                _SettingsRow(
                  icon: Icons.place_outlined,
                  title: 'Nearby essentials',
                  subtitle: 'Food, ATMs, pharmacies and hospitals around you',
                  onTap: () => context.push('/nearby'),
                ),
                const Divider(height: 1),
                _SettingsRow(
                  icon: Icons.palette_outlined,
                  title: 'Appearance',
                  subtitle: themeLabel,
                  onTap: () => showSafarThemeStudio(context),
                ),
                const Divider(height: 1),
                _SettingsRow(
                  icon: Icons.logout,
                  title: 'Sign out',
                  subtitle: 'End your session on this device',
                  onTap: () => _logout(context, ref),
                ),
              ]),
            ),
            const SizedBox(height: 22),
            SectionHeader(eyebrow: 'Status', title: 'Server & AI'),
            SafarCard(
              padding: const EdgeInsets.all(14),
              radius: 18,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(child: Text(session.serverUrl, style: context.texts.bodySmall)),
                  const ServerButton(),
                ]),
                health.when(
                  loading: () => const LinearProgressIndicator(),
                  error: (_, __) => const InfoBanner(
                    text: 'Server not reachable. Check the address and that the backend is running.',
                    icon: Icons.cloud_off_outlined,
                    tone: ChipTone.rose,
                  ),
                  data: (h) {
                    final ai = Json.from(h['ai'] as Map);
                    final vision = Json.from(h['vision'] as Map);
                    return Wrap(spacing: 6, runSpacing: 6, children: [
                      StatusChip(ai['gemini'] == true ? 'Gemini · ${ai['gemini_model']}' : 'Gemini · no key',
                          icon: Icons.auto_awesome, tone: ai['gemini'] == true ? ChipTone.jade : ChipTone.ember),
                      StatusChip(ai['ollama'] == true ? 'Ollama · on' : 'Ollama · off',
                          icon: Icons.computer, tone: ai['ollama'] == true ? ChipTone.jade : ChipTone.neutral),
                      StatusChip(vision['loaded'] == true ? 'Photo AI · ${vision['device']}' : 'Photo AI · loading',
                          icon: Icons.memory, tone: vision['loaded'] == true ? ChipTone.jade : ChipTone.neutral),
                    ]);
                  },
                ),
              ]),
            ),
          ],
        ),
      ),
    );
  }
}

class _SettingsRow extends StatelessWidget {
  const _SettingsRow({required this.icon, required this.title, required this.subtitle, required this.onTap});
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ListTile(
        leading: Icon(icon),
        title: Text(title, style: context.texts.titleSmall),
        subtitle: Text(subtitle, style: context.texts.bodySmall),
        trailing: const Icon(Icons.chevron_right, size: 18),
        onTap: onTap,
      );
}

// ---------------------------------------------------------------- edit profile

class EditProfileScreen extends ConsumerStatefulWidget {
  const EditProfileScreen({super.key});

  @override
  ConsumerState<EditProfileScreen> createState() => _EditProfileScreenState();
}

class _EditProfileScreenState extends ConsumerState<EditProfileScreen> {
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
        'name': _name.text.trim(),
        'bio': _bio.text.trim(),
        'home_city': _city.text.trim(),
        'interests': _interests.toList(),
      });
      await ref.read(sessionProvider.notifier).updateUser(Map<String, dynamic>.from(user as Map));
      if (mounted) {
        toast(context, 'Profile saved');
        context.pop();
      }
    } catch (e) {
      if (mounted) toast(context, e.toString(), error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Edit profile')),
      body: ListView(padding: const EdgeInsets.fromLTRB(18, 8, 18, 32), children: [
        const Eyebrow('About you'),
        const SizedBox(height: 10),
        TextField(controller: _name, textCapitalization: TextCapitalization.words, decoration: const InputDecoration(labelText: 'Name')),
        const SizedBox(height: 12),
        TextField(controller: _city, textCapitalization: TextCapitalization.words, decoration: const InputDecoration(labelText: 'Home city')),
        const SizedBox(height: 12),
        TextField(
          controller: _bio,
          maxLines: 3,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(labelText: 'Bio', hintText: 'Shown to hosts and people you travel with'),
        ),
        const SizedBox(height: 24),
        const Eyebrow('Interests'),
        const SizedBox(height: 4),
        Text('Used to match you with travellers and personalise AI plans.', style: context.texts.bodySmall),
        const SizedBox(height: 12),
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
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 12),
          child: FilledButton(onPressed: _saving ? null : _save, child: Text(_saving ? 'Saving…' : 'Save profile')),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- my requests

class MyRequestsScreen extends ConsumerWidget {
  const MyRequestsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final requests = ref.watch(myRequestsProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('My join requests')),
      body: RefreshIndicator(
        onRefresh: () => ref.refresh(myRequestsProvider.future),
        child: AsyncView(
          value: requests,
          onRetry: () => ref.invalidate(myRequestsProvider),
          builder: (data) {
            final sent = ((data['sent'] as List?) ?? const []).map((e) => Json.from(e as Map)).toList();
            if (sent.isEmpty) {
              return ListView(children: [
                SafarEmpty(
                  icon: Icons.waving_hand_outlined,
                  title: 'No requests yet',
                  message: 'Find an open trip on Explore and ask the host to join.',
                  action: FilledButton(onPressed: () => context.go('/explore'), child: const Text('Explore open trips')),
                ),
              ]);
            }
            return ListView.separated(
              padding: const EdgeInsets.fromLTRB(18, 8, 18, 32),
              itemCount: sent.length,
              separatorBuilder: (_, __) => const SizedBox(height: 10),
              itemBuilder: (context, i) {
                final r = sent[i];
                final status = '${r['status']}';
                return SafarActionTile(
                  icon: Icons.travel_explore,
                  label: '${r['trip_title']}',
                  caption: '${r['message']}'.isEmpty ? 'No message' : '"${r['message']}"',
                  trailing: StatusChip(
                    status,
                    tone: status == 'approved' ? ChipTone.jade : (status == 'declined' ? ChipTone.rose : ChipTone.neutral),
                  ),
                  onTap: () => context.push('/trip/${r['trip_id']}'),
                );
              },
            );
          },
        ),
      ),
    );
  }
}

class InvitationsScreen extends ConsumerWidget {
  const InvitationsScreen({super.key});

  Future<void> _answer(BuildContext context, WidgetRef ref, Json inv, bool accept) async {
    try {
      await ref.read(apiProvider).post('/invitations/${inv['id']}/${accept ? 'accept' : 'decline'}');
      ref.invalidate(invitationsProvider);
      ref.invalidate(myTripsProvider);
      if (!context.mounted) return;
      if (accept) {
        final trip = inv['trip'] as Map;
        final tripId = '${trip['id']}';
        final tripTitle = '${trip['title'] ?? 'this trip'}';
        toast(context, 'You joined $tripTitle');
        await showJoinAlbumPrivacySheet(context, ref, tripId: tripId, tripTitle: tripTitle);
        if (context.mounted) context.push('/trip/$tripId');
      }
    } catch (e) {
      if (context.mounted) toast(context, e.toString(), error: true);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final invitations = ref.watch(invitationsProvider);
    return Scaffold(
      appBar: AppBar(leading: const SafarBackButton(fallback: '/profile'), title: const Text('Trip invitations')),
      body: AsyncView(
        value: invitations,
        onRetry: () => ref.invalidate(invitationsProvider),
        builder: (list) {
          if (list.isEmpty) {
            return const SafarEmpty(
              icon: Icons.mail_outline,
              title: 'No invitations yet',
              message: 'Turn on "Let travellers going the same way find me" in a trip\'s settings to get matched.',
            );
          }
          return RefreshIndicator(
            onRefresh: () async => ref.invalidate(invitationsProvider),
            child: ListView.separated(
              padding: const EdgeInsets.fromLTRB(18, 8, 18, 32),
              itemCount: list.length,
              separatorBuilder: (_, __) => const SizedBox(height: 12),
              itemBuilder: (context, i) {
                final inv = list[i];
                final trip = Json.from(inv['trip'] as Map);
                final pending = inv['status'] == 'pending';
                return TripCard(
                  trip: trip,
                  onTap: () => pending ? null : context.push('/trip/${trip['id']}'),
                  footer: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Text(
                      '${(inv['from'] as Map)['name']} invited you'
                      '${'${inv['message'] ?? ''}'.isEmpty ? '' : ': "${inv['message']}"'}',
                      style: context.texts.bodySmall,
                    ),
                    const SizedBox(height: 10),
                    if (pending)
                      Row(children: [
                        Expanded(
                          child: OutlinedButton(onPressed: () => _answer(context, ref, inv, false), child: const Text('Decline')),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: FilledButton(onPressed: () => _answer(context, ref, inv, true), child: const Text('Join trip')),
                        ),
                      ])
                    else
                      Align(
                        alignment: Alignment.centerLeft,
                        child: StatusChip('${inv['status']}', tone: inv['status'] == 'accepted' ? ChipTone.jade : ChipTone.neutral),
                      ),
                  ]),
                );
              },
            ),
          );
        },
      ),
    );
  }
}
