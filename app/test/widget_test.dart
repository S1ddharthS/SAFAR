import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:safar/core/session.dart';
import 'package:safar/core/theme.dart';
import 'package:safar/core/theme_studio.dart';
import 'package:safar/core/widgets.dart';
import 'package:safar/features/planner/plan_view.dart';
import 'package:safar/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  appFlowTests();
  threeUiAndThemeTests();

  test('money formats rupees with Indian grouping', () {
    expect(money(150000), '₹1,50,000');
    expect(money(null), '—');
  });

  test('dateRange handles same month, different months and missing dates', () {
    expect(dateRange('2027-01-10', '2027-01-13'), '10–13 Jan 2027');
    expect(dateRange('2027-01-30', '2027-02-02'), '30 Jan – 2 Feb 2027');
    expect(dateRange(null, null), 'Dates not set');
  });

  test('initials', () {
    expect(initials('Arjun Mehta'), 'AM');
    expect(initials('priya'), 'P');
    expect(initials('  '), '?');
  });
}

// ---------------------------------------------------------------- app flow

Future<void> _pumpApp(WidgetTester tester, Map<String, Object> prefs) async {
  SharedPreferences.setMockInitialValues(prefs);
  final instance = await SharedPreferences.getInstance();
  await tester.pumpWidget(ProviderScope(
    overrides: [prefsProvider.overrideWithValue(instance)],
    child: const MediaQuery(
      data: MediaQueryData(size: Size(800, 600), disableAnimations: true),
      child: SafarApp(),
    ),
  ));
  await tester.pumpAndSettle();
}

void appFlowTests() {
  testWidgets('first launch shows the landing page, then the intro pages', (tester) async {
    await _pumpApp(tester, {});
    expect(find.text('Get started'), findsOneWidget);
    await tester.tap(find.text('Get started'));
    await tester.pumpAndSettle();
    expect(find.text('AI TRIP PLANNER'), findsOneWidget);
    expect(find.text('Continue'), findsOneWidget);
  });

  testWidgets('returning visitor lands on sign in, and can switch to register', (tester) async {
    await _pumpApp(tester, {'onboarding_seen': true});
    expect(find.text('Welcome back.'), findsOneWidget);
    expect(find.text('Arjun'), findsOneWidget);
    await tester.tap(find.text('New to SAFAR? Create an account'));
    await tester.pumpAndSettle();
    expect(find.text('Start your first journey.'), findsOneWidget);
  });

  testWidgets('PlanMap handles duplicate coordinates without crashing', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: PlanMap(days: [
            {
              'day': 1,
              'items': [
                {'name': 'Houseboat', 'type': 'stay', 'lat': 9.4981, 'lon': 76.3388},
                {'name': 'Dinner', 'type': 'food', 'lat': 9.4981, 'lon': 76.3388},
              ],
            },
          ]),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Day 1'), findsOneWidget);
  });
}

void threeUiAndThemeTests() {
  testWidgets('Classic uses the original solid cards and Material buttons', (tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: SafarTheme.light(SafarThemePreset.classic),
      home: Scaffold(
        body: ThreeUiBackdrop(
          child: ThreeGlassCard(
            child: ThreeIgnitionButton(label: 'Plan', onPressed: () {}),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.byType(SafarCard), findsOneWidget);
    expect(find.byType(FilledButton), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('SafarTheme builds all 9 presets for light and dark brightness', (tester) async {
    expect(SafarThemePreset.values.length, 9);
    for (final preset in SafarThemePreset.values) {
      for (final brightness in Brightness.values) {
        final theme = SafarTheme.build(preset, brightness);
        final palette = theme.extension<SafarPalette>()!;
        expect(palette.preset, preset);
        expect(palette.isDark, brightness == Brightness.dark);
      }
    }
  });

  testWidgets('ThreeUI buttons and Theme Studio switch across all 9 presets cleanly', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(ProviderScope(
      overrides: [prefsProvider.overrideWithValue(prefs)],
      child: MaterialApp(
        theme: SafarTheme.light(),
        home: MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: Builder(
            builder: (context) => Scaffold(
              body: ThreeUiBackdrop(
                intensity: ThreeUiBackdropIntensity.rich,
                child: SingleChildScrollView(
                  child: Column(
                    children: [
                      ThreeIgnitionButton(label: 'Ignition CTA', onPressed: () {}),
                      ThreeLiquidMetalButton(label: 'Metal CTA', onPressed: () {}),
                      ThreeGradientBeamButton(label: 'Beam CTA', onPressed: () {}),
                      ThreeTactileButton(label: 'Tactile CTA', onPressed: () {}),
                      ThreeGlassButton(label: 'Glass CTA', spinningBorder: true, onPressed: () {}),
                      ThreeThemePill(onTap: () => showSafarThemeStudio(context)),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ));

    await tester.pump();
    expect(find.text('Ignition CTA'), findsOneWidget);
    expect(find.text('Metal CTA'), findsOneWidget);
    expect(find.text('Beam CTA'), findsOneWidget);
    expect(find.text('Tactile CTA'), findsOneWidget);
    expect(find.text('Glass CTA'), findsOneWidget);

    await tester.tap(find.text('Warm Editorial'));
    await tester.pumpAndSettle();
    expect(find.text('Theme Studio'), findsOneWidget);

    for (final preset in SafarThemePreset.values) {
      await tester.ensureVisible(find.text(preset.title).last);
      await tester.tap(find.text(preset.title).last);
      await tester.pumpAndSettle();
      expect(prefs.getString('theme_preset'), preset.name);
      expect(prefs.getString('theme_mode'), preset.preferredMode.name);
    }
  });
}
