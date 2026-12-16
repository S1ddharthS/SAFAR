import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/session.dart';
import '../../core/theme_studio.dart';
import '../../core/widgets.dart';

/// Landing: ThreeUI hero title card, then three swipeable intro pages.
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
      body: ThreeUiBackdrop(
        intensity: ThreeUiBackdropIntensity.rich,
        child: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Column(children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(22, 14, 14, 0),
                  child: Row(children: [
                    const SafarWordmark(),
                    const Spacer(),
                    ThreeThemePill(compact: true, onTap: () => showSafarThemeStudio(context)),
                    const SizedBox(width: 6),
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
                          width: i == _page ? 24 : 7,
                          height: 7,
                          decoration: BoxDecoration(
                            color: i == _page ? palette.ember : palette.line,
                            borderRadius: BorderRadius.circular(99),
                          ),
                        ),
                    ]),
                    const SizedBox(height: 18),
                    ThreeTactileButton(
                      label: _page == _pages.length - 1 ? 'Create my account' : 'Continue',
                      accent: palette.ember,
                      trailingIcon: Icons.arrow_forward_rounded,
                      onPressed: _next,
                    ),
                    const SizedBox(height: 8),
                    TextButton(onPressed: _finish, child: const Text('I already have an account')),
                  ]),
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

class _TitleCard extends StatelessWidget {
  const _TitleCard({required this.onStart});
  final VoidCallback onStart;

  static const ink = Color(0xFF12110E);
  static const cream = Color(0xFFF5EFE3);

  @override
  Widget build(BuildContext context) {
    final palette = context.safar;
    final useThemeBg = palette.preset != SafarThemePreset.editorial || palette.isDark;
    final bg = useThemeBg ? palette.paper : ink;
    final titleColor = useThemeBg ? palette.ink : cream;
    final barColor = palette.preset == SafarThemePreset.editorial && !palette.isDark
        ? const Color(0xFFF0A34A)
        : palette.ember;

    return Scaffold(
      key: const ValueKey('title'),
      backgroundColor: bg,
      body: ThreeUiBackdrop(
        intensity: ThreeUiBackdropIntensity.rich,
        presetOverride: palette.preset == SafarThemePreset.editorial && !palette.isDark
            ? SafarThemePreset.obsidian
            : null,
        child: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(
                    children: [
                      Eyebrow('SAFAR v2', color: titleColor.withValues(alpha: 0.65)),
                      const Spacer(),
                      ThreeThemePill(compact: true, onTap: () => showSafarThemeStudio(context)),
                    ],
                  ),
                  const Spacer(flex: 3),
                  Container(width: 52, height: 2.5, decoration: BoxDecoration(color: barColor, borderRadius: BorderRadius.circular(2))),
                  const SizedBox(height: 24),
                  SafarWordmark(size: 52, color: titleColor),
                  const SizedBox(height: 14),
                  Text(
                    'Plan it with AI. Travel it together.\nKeep it as a story.',
                    style: TextStyle(fontSize: 15.5, height: 1.55, color: titleColor.withValues(alpha: 0.7)),
                  ),
                  const Spacer(flex: 4),
                  ThreeIgnitionButton(
                    label: 'Get started',
                    height: 60,
                    onPressed: onStart,
                  ),
                  const SizedBox(height: 18),
                  Text(
                    'AI PLANS · OPEN TRIPS · PHOTO ALBUMS',
                    style: TextStyle(
                      fontSize: 9.5,
                      letterSpacing: 1.8,
                      fontWeight: FontWeight.w600,
                      color: titleColor.withValues(alpha: 0.42),
                    ),
                  ),
                ]),
              ),
            ),
          ),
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
        ThreeGlassCard(
          padding: EdgeInsets.zero,
          radius: 30,
          glowBorder: true,
          child: SizedBox(
            height: 232,
            width: double.infinity,
            child: Stack(children: [
              Positioned(
                right: -30,
                bottom: -40,
                child: Container(
                  width: 200,
                  height: 200,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(
                      colors: [palette.ember.withValues(alpha: 0.2), Colors.transparent],
                    ),
                    border: Border.all(color: palette.ember.withValues(alpha: 0.3), width: 1.5),
                  ),
                ),
              ),
              Positioned(
                left: 24,
                top: 24,
                child: Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: palette.emberSoft,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: palette.ember.withValues(alpha: 0.28)),
                  ),
                  child: Icon(Icons.auto_awesome_rounded, size: 18, color: palette.ember),
                ),
              ),
              Positioned(right: 34, top: 48, child: Icon(icon, size: 74, color: palette.ink.withValues(alpha: 0.85))),
              Positioned(
                left: 24,
                bottom: 24,
                child: Container(
                  width: 42,
                  height: 3,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(colors: [palette.gradientStart, palette.gradientEnd]),
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
              ),
            ]),
          ),
        ),
        const SizedBox(height: 26),
        Eyebrow(eyebrow, color: palette.ember),
        const SizedBox(height: 10),
        Text(title, style: context.texts.displaySmall),
        const SizedBox(height: 12),
        Text(body, style: context.texts.bodyMedium?.copyWith(color: palette.muted, height: 1.55)),
      ]),
    );
  }
}
