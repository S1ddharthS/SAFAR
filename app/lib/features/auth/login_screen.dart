import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/session.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _register = false;
  bool _busy = false;

  static const _demo = [
    ('Arjun', 'arjun@safar.app'),
    ('Priya', 'priya@safar.app'),
    ('Rohan', 'rohan@safar.app'),
    ('Ananya', 'ananya@safar.app'),
  ];

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit({String? email, String? password}) async {
    final session = ref.read(sessionProvider.notifier);
    setState(() => _busy = true);
    try {
      if (_register && email == null) {
        await session.register(_name.text.trim(), _email.text.trim(), _password.text);
      } else {
        await session.login(email ?? _email.text.trim(), password ?? _password.text);
      }
    } catch (e) {
      if (mounted) toast(context, e.toString(), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _editServer() async {
    final controller = TextEditingController(text: ref.read(sessionProvider).serverUrl);
    final url = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Server address'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text(
            'Emulator: http://10.0.2.2:8000\nReal phone: http://<laptop Wi-Fi IP>:8000\nChrome: http://localhost:8000',
            style: TextStyle(color: SafarColors.muted, fontSize: 13),
          ),
          const SizedBox(height: 12),
          TextField(controller: controller, keyboardType: TextInputType.url, autofocus: true),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, controller.text), child: const Text('Save')),
        ],
      ),
    );
    if (url != null && url.trim().isNotEmpty) {
      await ref.read(sessionProvider.notifier).setServer(url);
    }
  }

  @override
  Widget build(BuildContext context) {
    final server = ref.watch(sessionProvider).serverUrl;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                const SizedBox(height: 12),
                Icon(Icons.flight_takeoff_rounded, size: 44, color: SafarColors.teal),
                const SizedBox(height: 12),
                Text('SAFAR', style: displayFont(size: 40), textAlign: TextAlign.center),
                const SizedBox(height: 6),
                const Text(
                  'Plan trips with AI. Travel together.\nTurn your photos into beautiful albums.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: SafarColors.muted, height: 1.4),
                ),
                const SizedBox(height: 28),
                if (_register) ...[
                  TextField(
                    controller: _name,
                    textCapitalization: TextCapitalization.words,
                    decoration: const InputDecoration(labelText: 'Your name', prefixIcon: Icon(Icons.person_outline)),
                  ),
                  const SizedBox(height: 12),
                ],
                TextField(
                  controller: _email,
                  keyboardType: TextInputType.emailAddress,
                  decoration: const InputDecoration(labelText: 'Email', prefixIcon: Icon(Icons.mail_outline)),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _password,
                  obscureText: true,
                  onSubmitted: (_) => _submit(),
                  decoration: const InputDecoration(labelText: 'Password', prefixIcon: Icon(Icons.lock_outline)),
                ),
                const SizedBox(height: 18),
                FilledButton(
                  onPressed: _busy ? null : _submit,
                  child: _busy
                      ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2))
                      : Text(_register ? 'Create account' : 'Sign in'),
                ),
                TextButton(
                  onPressed: () => setState(() => _register = !_register),
                  child: Text(_register ? 'I already have an account' : 'New here? Create an account'),
                ),
                const SizedBox(height: 18),
                const Row(children: [
                  Expanded(child: Divider()),
                  Padding(
                    padding: EdgeInsets.symmetric(horizontal: 10),
                    child: Text('Demo accounts', style: TextStyle(color: SafarColors.muted, fontSize: 12)),
                  ),
                  Expanded(child: Divider()),
                ]),
                const SizedBox(height: 10),
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final (name, email) in _demo)
                      ActionChip(
                        avatar: Avatar(name, radius: 11),
                        label: Text(name),
                        onPressed: _busy ? null : () => _submit(email: email, password: 'demo1234'),
                      ),
                  ],
                ),
                const SizedBox(height: 24),
                TextButton.icon(
                  onPressed: _editServer,
                  icon: const Icon(Icons.dns_outlined, size: 18),
                  label: Text('Server: $server', style: const TextStyle(fontSize: 12)),
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}
