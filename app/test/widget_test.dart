import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:safar/core/session.dart';
import 'package:safar/core/widgets.dart';
import 'package:safar/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  appFlowTests();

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
    child: const SafarApp(),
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
}
