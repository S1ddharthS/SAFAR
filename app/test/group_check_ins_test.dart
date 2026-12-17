import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:safar/core/theme.dart';
import 'package:safar/features/live/journey_screen.dart';

void main() {
  testWidgets('Personal actions stay independent and old reports are labelled', (tester) async {
    final data = <String, dynamic>{
      'stops': [
        {'status': 'reached', 'my_status': 'left'},
        {'status': 'reached', 'my_status': ''},
      ],
      'progress': {'total': 2},
      'group_done': 0,
      'together_count': 2,
      'host_name': 'Priya',
      'following': true,
      'travellers': [
        {'name': 'Me', 'is_me': true},
        {'name': 'Priya', 'minutes_ago': 21, 'stale': true, 'status': 'reached', 'place': 'Cafe'},
      ],
    };
    expect(personalStops(data).map((s) => s['status']), ['left', '']);
    await tester.pumpWidget(MaterialApp(
      theme: SafarTheme.light(),
      home: Scaffold(body: GroupCheckIns(data: data)),
    ));
    expect(find.text('Following Priya'), findsOneWidget);
    expect(find.text('Travel separately'), findsOneWidget);
    expect(personalStops(data).first['following'], true);
    await tester.tap(find.text('Group check-ins (2)'));
    await tester.pumpAndSettle();
    expect(find.text('No update for this day'), findsOneWidget);
    expect(find.text('Last update: Arrived at Cafe - 21 min ago'), findsOneWidget);
  });
}
