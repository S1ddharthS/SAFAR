import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:safar/core/theme.dart';
import 'package:safar/features/trip/travel_screen.dart';

void main() {
  testWidgets('live dashboard shows group and next stop on a narrow phone',
      (tester) async {
    await tester.pumpWidget(ProviderScope(
        overrides: [
          boardProvider(('one', 0)).overrideWith((ref) async => {
                'status': 'live',
                'day': {'day': 1},
                'together_count': 3,
                'stops': [
                  {'name': 'Cafe'},
                  {'time': '11:00', 'name': 'Museum'}
                ],
                'next_index': 1,
                'current_index': 0,
                'currency': 'INR',
                'spent': 120,
                'share': 40,
                'alerts': [],
                'meetup': 'Gate B'
              })
        ],
        child: MaterialApp(
            theme: SafarTheme.light(),
            home: const Scaffold(
                body: SingleChildScrollView(
                    child: SizedBox(
                        width: 305,
                        child: TodayCard(id: 'one', compact: true)))))));
    await tester.pumpAndSettle();
    expect(find.text('Cafe'), findsOneWidget);
    expect(find.textContaining('11:00 Museum'), findsOneWidget);
    expect(find.text('Meet at Gate B'), findsOneWidget);
    expect(find.textContaining('3 together'), findsOneWidget);
  });
}
