import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/session.dart';
import '../../core/widgets.dart';

/// Landing: a dark title card, then three swipeable intro pages.
class WelcomeScreen extends ConsumerStatefulWidget {
  const WelcomeScreen({super.key});

  @override
  ConsumerState<WelcomeScreen> createState() => _WelcomeScreenState();
}

class _WelcomeScreenState extends ConsumerState<WelcomeScreen> {
  final _controller = PageController();
  bool _intro = true;
  int _page = 0;

  static const _pages = [
    _WelcomePage(
      icon: Icons.auto_awesome_outlined,
      eyebrow: 'AI trip planner',
      title: 'Say where.\nGet the whole trip.',
      body: '"I want to visit Kerala" becomes a day-by-day plan with stays, places, food, '
          'transport and costs, pinned on a map. Change anything by just asking.',
    ),
    _WelcomePage(
      icon: Icons.groups_2_outlined,
      eyebrow: 'Travel together',
      title: 'Bring friends,\nor meet new ones',
      body: 'Invite friends with a code, open your trip so travellers can ask to join, '
          'and find people heading to the same place on the same dates.',
    ),
    _WelcomePage(
      icon: Icons.auto_stories_outlined,
      eyebrow: 'AI photo albums',
      title: 'Your photos become\na story',
      body: 'Everyone uploads. SAFAR reads time and location, removes blurry shots and duplicates, '
          'picks the best, and writes chapters you can share as a PDF.',
    ),
  ];

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _finish({bool register = false}) async {
    await ref.read(onboardingSeenProvider.notifier).complete();
    if (mounted) context.go(register ? '/register' : '/login');
  }

  void _next() {
    if (_page == _pages.length - 1) {
      _finish(register: true);
      return;
    }
    _controller.nextPage(duration: const Duration(milliseconds: 280), curve: Curves.easeOutCubic);
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 350),
      child: _intro ? _TitleCard(onStart: () => setState(() => _intro = false)) : _pagesView(context),
    );
  }

  Widget _pagesView(BuildContext context) {
    final palette = context.safar;
    return Scaffold(
      key: const ValueKey('pages'),
      body: SafeArea(
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 14, 14, 0),
            child: Row(children: [
              const SafarWordmark(),
              const Spacer(),
              TextButton(onPressed: _finish, child: const Text('Skip')),
            ]),
          ),
          Expanded(
            child: PageView.builder(
              controller: _controller,
              itemCount: _pages.length,
              onPageChanged: (index) => setState(() => _page = index),
              itemBuilder: (context, index) => _pages[index],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 0, 22, 22),
            child: Column(children: [
              Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                for (var i = 0; i < _pages.length; i++)
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 220),
                    margin: const EdgeInsets.symmetric(horizontal: 3),
                    width: i == _page ? 22 : 7,
                    height: 7,
                    decoration: BoxDecoration(
                      color: i == _page ? palette.ink : palette.line,
                      borderRadius: BorderRadius.circular(99),
                    ),
                  ),
              ]),
              const SizedBox(height: 18),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: _next,
                  child: Text(_page == _pages.length - 1 ? 'Create my account' : 'Continue'),
                ),
              ),
              const SizedBox(height: 6),
              TextButton(onPressed: _finish, child: const Text('I already have an account')),
            ]),
          ),
        ]),
      ),
    );
  }
}

class _TitleCard extends StatelessWidget {
  const _TitleCard({required this.onStart});
  final VoidCallback onStart;

  static const ink = Color(0xFF12110E);
  static const cream = Color(0xFFF5EFE3);
  static const ember = Color(0xFFF0A34A);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      key: const ValueKey('title'),
      backgroundColor: ink,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Spacer(flex: 3),
            Container(width: 46, height: 2, color: ember),
            const SizedBox(height: 26),
            const SafarWordmark(size: 52, color: cream),
            const SizedBox(height: 14),
            Text(
              'Plan it with AI. Travel it together.\nKeep it as a story.',
              style: TextStyle(fontSize: 15, height: 1.5, color: cream.withValues(alpha: 0.62)),
            ),
            const Spacer(flex: 4),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                style: FilledButton.styleFrom(backgroundColor: ember, foregroundColor: ink),
                onPressed: onStart,
                child: const Text('Get started'),
              ),
            ),
            const SizedBox(height: 18),
            Text(
              'AI PLANS · OPEN TRIPS · PHOTO ALBUMS',
              style: TextStyle(
                fontSize: 9.5,
                letterSpacing: 1.8,
                fontWeight: FontWeight.w600,
                color: cream.withValues(alpha: 0.3),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

class _WelcomePage extends StatelessWidget {
  const _WelcomePage({required this.icon, required this.eyebrow, required this.title, required this.body});

  final IconData icon;
  final String eyebrow;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final palette = context.safar;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(22, 18, 22, 10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(
          height: 236,
          width: double.infinity,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(30),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [palette.emberSoft, palette.raised, palette.jadeSoft],
            ),
            border: Border.all(color: palette.line),
          ),
          child: Stack(children: [
            Positioned(
              right: -30,
              bottom: -40,
              child: Container(
                width: 190,
                height: 190,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: palette.ember.withValues(alpha: 0.28), width: 1.5),
                ),
              ),
            ),
            Positioned(right: 34, top: 44, child: Icon(icon, size: 74, color: palette.ink.withValues(alpha: 0.82))),
            Positioned(left: 24, bottom: 24, child: Container(width: 34, height: 2, color: palette.ember)),
          ]),
        ),
        const SizedBox(height: 26),
        Eyebrow(eyebrow),
        const SizedBox(height: 10),
        Text(title, style: context.texts.displaySmall),
        const SizedBox(height: 12),
        Text(body, style: context.texts.bodyMedium?.copyWith(color: palette.muted, height: 1.55)),
      ]),
    );
  }
}
