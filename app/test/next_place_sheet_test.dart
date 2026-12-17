import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:safar/core/api.dart';
import 'package:safar/core/theme.dart';
import 'package:safar/core/widgets.dart';
import 'package:safar/features/live/next_place_sheet.dart';

class _RouteApi extends Fake implements Api {
  @override
  Future<dynamic> get(String path, {Map<String, dynamic>? query}) async => {
        'modes': [
          for (var i = 0; i < 4; i++)
            {'key': '$i', 'emoji': '🚕', 'minutes': 75, 'cost': 310},
        ],
        'rides': {'ola': '', 'uber': ''},
        'on_the_way': [
          for (final name in ['I Think Fitness Cafe', 'Mahim Fort', 'ATM'])
            {'name': name, 'km_from_start': 1.1, 'emoji': '☕'},
        ],
      };
}

void main() {
  for (final large in [false, true]) {
    testWidgets('Leaving keeps actions reachable with large text = $large',
        (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize =
          large ? const Size(360, 640) : const Size(432, 960);
      addTearDown(tester.view.reset);
      bool? result;
      await tester.pumpWidget(ProviderScope(
        overrides: [apiProvider.overrideWithValue(_RouteApi())],
        child: MaterialApp(
          theme: SafarTheme.light(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(large ? 1.5 : 1)),
            child: child!,
          ),
          home: Scaffold(
              body: Builder(
                  builder: (context) => TextButton(
                        onPressed: () async {
                          result = await showSafarSheet<bool>(context,
                              builder: (_) => NextPlaceSheet(
                                    tripId: 'test',
                                    day: 1,
                                    from: const {
                                      'name': 'The Bombay Coffee House',
                                      'index': 0
                                    },
                                    to: const {
                                      'name': 'Gateway of India',
                                      'index': 1
                                    },
                                    dayColor: Colors.orange,
                                    onInserted: (_) {},
                                  ));
                        },
                        child: const Text('Leaving'),
                      ))),
        ),
      ));
      await tester.tap(find.text('Leaving'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Later').hitTestable(), findsOneWidget);
      await tester.ensureVisible(find.text('+ Add').first);
      await tester.pumpAndSettle();
      expect(find.text('+ Add').first.hitTestable(), findsOneWidget);
      await tester
          .tap(large ? find.text('Later') : find.textContaining("I'm going"));
      await tester.pumpAndSettle();
      expect(result, !large);
    });
  }
}
