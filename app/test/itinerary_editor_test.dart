import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:safar/core/theme.dart';
import 'package:safar/features/planner/itinerary_editor.dart';
import 'package:safar/features/trip/expenses_screen.dart';
import 'package:safar/features/trip/people_tab.dart';

void main() {
  Widget app(Widget child) => ProviderScope(
      child:
          MaterialApp(theme: SafarTheme.light(), home: Scaffold(body: child)));
  testWidgets(
      'Edit multiple days, review and apply without touching the original',
      (tester) async {
    final plan = {
      'days': [
        for (final n in [1, 2])
          {
            'day': n,
            'items': [
              {
                'name': 'Stop $n',
                'time': '09:00',
                'area': 'City',
                'duration_min': 30,
                'est_cost': 10,
                'lat': 10.0,
                'lon': 76.0
              }
            ]
          }
      ]
    };
    Map? saved;
    await tester.pumpWidget(app(Builder(
        builder: (context) => TextButton(
            onPressed: () async {
              saved = await Navigator.push(
                  context,
                  MaterialPageRoute(
                      builder: (_) => ItineraryEditor(plan: plan)));
            },
            child: const Text('Open')))));
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, 'New cafe');
    await tester.tap(find.text('Day 2'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, 'New museum');
    await tester.tap(find.text('Review changes'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Update preview'));
    await tester.pumpAndSettle();
    expect(saved!['days'][0]['items'][0]['name'], 'New cafe');
    expect(saved!['days'][1]['items'][0]['name'], 'New museum');
    expect(saved!['days'][1]['items'][0]['lat'], isNull);
    expect((plan as Map)['days'][0]['items'][0]['name'], 'Stop 1');
  });
  testWidgets('Ended group shows travellers without invites or editing',
      (tester) async {
    final t = {
      'id': 'trip',
      'status': 'ended',
      'my_role': 'owner',
      'members': [
        {'name': 'Manvith', 'role': 'owner'}
      ]
    };
    await tester.pumpWidget(app(Column(children: [
      EditPlanButton(trip: t),
      Expanded(child: PeopleTab(trip: t))
    ])));
    expect(find.text('Manvith'), findsOneWidget);
    expect(find.textContaining('Invite'), findsNothing);
    expect(find.text('Edit plan'), findsNothing);
  });
  testWidgets('Direct bill shortcut offers camera and gallery before upload',
      (tester) async {
    await tester.pumpWidget(app(const AddExpenseSheet(
        tripId: 'trip',
        scanOnOpen: true,
        me: 'me',
        members: [
          {'id': 'me', 'name': 'Me'}
        ])));
    await tester.pumpAndSettle();
    expect(find.text('Take photo'), findsOneWidget);
    expect(find.text('Choose photo'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Scan receipt'), findsOneWidget);
  });
}
