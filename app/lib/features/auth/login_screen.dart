import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/session.dart';
import '../../core/widgets.dart';

const _demo = [
  ('Arjun', 'arjun@safar.app', 'Kerala host'),
  ('Priya', 'priya@safar.app', 'Goa open trip'),
  ('Rohan', 'rohan@safar.app', 'Manali trek'),
  ('Ananya', 'ananya@safar.app', 'Solo traveller'),
];

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _obscure = true;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() => _error = null);
    if (!_formKey.currentState!.validate()) return;
    setState(() => _busy = true);
    try {
      await ref.read(sessionProvider.notifier).login(_email.text.trim(), _password.text);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _quickLogin(String email) async {
    _email.text = email;
    _password.text = 'demo1234';
    await _submit();
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.safar;
    return Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 18, 24, 28),
          child: AutofillGroup(
            child: Form(
              key: _formKey,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  InkWell(
                    onTap: () => context.go('/welcome'),
                    child: const Padding(padding: EdgeInsets.symmetric(vertical: 12), child: SafarWordmark()),
                  ),
                  const Spacer(),
                  const ServerButton(),
                ]),
                const SizedBox(height: 40),
                const Eyebrow('Sign in'),
                const SizedBox(height: 10),
                Text('Welcome back.', style: context.texts.displaySmall),
                const SizedBox(height: 8),
                Text('Your trips, travel buddies and albums are waiting.', style: context.texts.bodySmall),
                const SizedBox(height: 26),
                if (_error != null) ...[
                  InfoBanner(text: _error!, icon: Icons.error_outline, tone: ChipTone.rose),
                  const SizedBox(height: 16),
                ],
                Container(
                  margin: const EdgeInsets.only(bottom: 20),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: palette.raised,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: palette.line),
                  ),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Icon(Icons.stars_rounded, size: 16, color: palette.ember),
                      const SizedBox(width: 6),
                      Text(
                        'DEMO SIGN IN · 1-TAP ACCESS',
                        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 1.2, color: palette.ember),
                      ),
                    ]),
                    const SizedBox(height: 10),
                    Wrap(spacing: 8, runSpacing: 8, children: [
                      for (final (name, email, hint) in _demo)
                        ActionChip(
                          avatar: SafarAvatar(name: name, size: 22),
                          label: Text(name),
                          tooltip: hint,
                          backgroundColor: palette.surface,
                          onPressed: _busy ? null : () => _quickLogin(email),
                        ),
                    ]),
                  ]),
                ),
                TextFormField(
                  controller: _email,
                  keyboardType: TextInputType.emailAddress,
                  autocorrect: false,
                  textInputAction: TextInputAction.next,
                  autofillHints: const [AutofillHints.email],
                  decoration: const InputDecoration(labelText: 'Email', hintText: 'you@example.com'),
                  validator: (v) => (v?.trim() ?? '').contains('@') ? null : 'Enter a valid email address',
                ),
                const SizedBox(height: 14),
                TextFormField(
                  controller: _password,
                  obscureText: _obscure,
                  textInputAction: TextInputAction.done,
                  autofillHints: const [AutofillHints.password],
                  onFieldSubmitted: (_) => _submit(),
                  decoration: InputDecoration(
                    labelText: 'Password',
                    suffixIcon: IconButton(
                      onPressed: () => setState(() => _obscure = !_obscure),
                      icon: Icon(_obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined, size: 20),
                    ),
                  ),
                  validator: (v) => (v == null || v.isEmpty) ? 'Enter your password' : null,
                ),
                const SizedBox(height: 22),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: _busy ? null : _submit,
                    child: _busy
                        ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Text('Sign in'),
                  ),
                ),
                const SizedBox(height: 10),
                Center(
                  child: TextButton(
                    onPressed: _busy ? null : () => context.go('/register'),
                    child: const Text('New to SAFAR? Create an account'),
                  ),
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

class RegisterScreen extends ConsumerStatefulWidget {
  const RegisterScreen({super.key});

  @override
  ConsumerState<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends ConsumerState<RegisterScreen> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _obscure = true;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() => _error = null);
    if (!_formKey.currentState!.validate()) return;
    setState(() => _busy = true);
    try {
      await ref.read(sessionProvider.notifier).register(_name.text.trim(), _email.text.trim(), _password.text);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 18, 24, 28),
          child: Form(
            key: _formKey,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                InkWell(
                  onTap: () => context.go('/welcome'),
                  child: const Padding(padding: EdgeInsets.symmetric(vertical: 12), child: SafarWordmark()),
                ),
                const Spacer(),
                const ServerButton(),
              ]),
              const SizedBox(height: 40),
              const Eyebrow('Create account'),
              const SizedBox(height: 10),
              Text('Start your first journey.', style: context.texts.displaySmall),
              const SizedBox(height: 8),
              Text('One account for AI plans, open trips and shared albums.', style: context.texts.bodySmall),
              const SizedBox(height: 26),
              if (_error != null) ...[
                InfoBanner(text: _error!, icon: Icons.error_outline, tone: ChipTone.rose),
                const SizedBox(height: 16),
              ],
              TextFormField(
                controller: _name,
                textCapitalization: TextCapitalization.words,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(labelText: 'Your name'),
                validator: (v) => (v?.trim().length ?? 0) < 2 ? 'Tell us your name' : null,
              ),
              const SizedBox(height: 14),
              TextFormField(
                controller: _email,
                keyboardType: TextInputType.emailAddress,
                autocorrect: false,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(labelText: 'Email', hintText: 'you@example.com'),
                validator: (v) => (v?.trim() ?? '').contains('@') ? null : 'Enter a valid email address',
              ),
              const SizedBox(height: 14),
              TextFormField(
                controller: _password,
                obscureText: _obscure,
                onFieldSubmitted: (_) => _submit(),
                decoration: InputDecoration(
                  labelText: 'Password',
                  helperText: 'At least 6 characters',
                  suffixIcon: IconButton(
                    onPressed: () => setState(() => _obscure = !_obscure),
                    icon: Icon(_obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined, size: 20),
                  ),
                ),
                validator: (v) => (v?.length ?? 0) < 6 ? 'Use at least 6 characters' : null,
              ),
              const SizedBox(height: 22),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: _busy ? null : _submit,
                  child: _busy
                      ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Text('Create account'),
                ),
              ),
              const SizedBox(height: 10),
              Center(
                child: TextButton(
                  onPressed: _busy ? null : () => context.go('/login'),
                  child: const Text('Already travelling with us? Sign in'),
                ),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Small button to change the backend address (emulator / phone / Chrome).
class ServerButton extends ConsumerWidget {
  const ServerButton({super.key});

  Future<void> _edit(BuildContext context, WidgetRef ref) async {
    final controller = TextEditingController(text: ref.read(sessionProvider).serverUrl);
    final url = await showSafarSheet<String>(
      context,
      builder: (context) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const SafarSheetHeader(
          title: 'Server address',
          subtitle: 'Emulator: http://10.0.2.2:8000\nReal phone: http://<laptop Wi-Fi IP>:8000\nChrome: http://localhost:8000',
        ),
        TextField(controller: controller, keyboardType: TextInputType.url, autofocus: true),
        const SizedBox(height: 16),
        FilledButton(onPressed: () => Navigator.pop(context, controller.text), child: const Text('Save')),
      ]),
    );
    controller.dispose();
    if (url != null && url.trim().isNotEmpty) await ref.read(sessionProvider.notifier).setServer(url);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) => IconButton(
        tooltip: 'Server: ${ref.watch(sessionProvider).serverUrl}',
        onPressed: () => _edit(context, ref),
        icon: const Icon(Icons.dns_outlined, size: 20),
      );
}
