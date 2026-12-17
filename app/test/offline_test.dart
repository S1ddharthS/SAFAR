import 'dart:io';
import 'package:flutter/material.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:image_picker/image_picker.dart';
import 'package:safar/core/api.dart';
import 'package:safar/core/data.dart';
import 'package:safar/core/session.dart';
import 'package:safar/core/travel_sync.dart';
import 'package:safar/core/offline_photos.dart';
import 'package:safar/features/trip/offline_widgets.dart';

TravelCache cache([String user = 'a']) => TravelCache(SessionState(
    serverUrl: 'https://test.invalid', user: {'id': user}, token: 'abc'));
Api fake(Object Function(RequestOptions) call) {
  final dio = Dio(BaseOptions(baseUrl: 'https://test.invalid'));
  dio.interceptors.add(InterceptorsWrapper(onRequest: (options, h) {
    final value = call(options);
    if (value is int) {
      h.reject(DioException(
          requestOptions: options,
          response: value == 0
              ? null
              : Response(
                  requestOptions: options,
                  statusCode: value,
                  data: {'detail': 'Conflict'})));
    } else {
      h.resolve(
          Response(requestOptions: options, data: value, statusCode: 200));
    }
  }));
  return Api(dio, 'https://test.invalid', () {});
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));
  const trip = <String, dynamic>{
    'id': 't',
    'title': 'Trip',
    'members': [],
    'version': '1',
    'checklist': [
      {'id': 'a', 'done': false, 'text': 'Bag'}
    ]
  };
  testWidgets('offline group actions require confirmation on a narrow phone',
      (tester) async {
    final c = cache();
    final t = offlinePreview({
      ...trip,
      'actors': 3,
      'status': 'live',
      'plan': {
        'days': [
          {
            'day': 1,
            'items': [
              {'name': 'Fort', 'time': '10:00'}
            ]
          }
        ]
      }
    });
    await c.save('t', t);
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: SingleChildScrollView(
                child: SizedBox(
                    width: 300,
                    child: SavedActions(c, t, refresh: (_) async {}))))));
    await tester.pumpAndSettle();
    expect(find.text('Add trip photos'), findsOneWidget);
    await tester.tap(find.byTooltip('Stop actions'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Arrived'));
    await tester.pumpAndSettle();
    expect((await c.list('pack')).single['changes'], isEmpty);
    await tester.tap(find.text('Record for group'));
    await tester.pumpAndSettle();
    expect((await c.list('pack')).single['changes'].single['action'], 'reach');
    expect(tester.takeException(), isNull);
  });

  test(
      'photo survives loss of original, account switch, lost response and stop rename',
      () async {
    final dir = await Directory.systemTemp.createTemp('safar-');
    addTearDown(() => dir.delete(recursive: true));
    final file = await File('${dir.path}/sample.jpg').writeAsBytes([1, 2, 3]);
    final ids = await cache().stagePhotos('t', 'Trip', [XFile(file.path)],
        directory: dir,
        stop: {'stop_day': 1, 'stop_index': 0, 'expected_stop': 'Fort'});
    await file.delete();
    expect(ids, hasLength(1));
    expect(await cache('b').list('photo'), isEmpty);
    final received = <Json>[];
    var status = 0;
    final api = fake((r) {
      final data = r.data as FormData;
      received.add(Map.fromEntries(data.fields));
      expect(data.files.single.value.length, 3);
      return status == 201
          ? {
              'uploaded': [{}]
            }
          : status;
    });
    expect(await cache().sendPhotos(api, directory: dir), 0);
    status = 409;
    await cache().sendPhotos(api, directory: dir);
    final row = (await cache().list('photo')).single;
    expect(row['untag'], true);
    expect(received.first['expected_stop'], 'Fort');
    await cache().updatePhoto(row, untag: true);
    status = 201;
    expect(await cache().sendPhotos(api, directory: dir), 1);
    expect(received.last.containsKey('expected_stop'), false);
    expect(received.map((r) => r['request_id']).toSet(), ids);
    expect(await cache().list('photo'), isEmpty);
    expect(dir.listSync(), isEmpty);
  });

  test('uncertain batch retries unchanged without dropping later edits',
      () async {
    final c = cache();
    await c.save('t', trip);
    await c.saveNotes('t', ['Private']);
    await c.record(
        't', {'action': 'check', 'item_id': 'a', 'name': 'Bag', 'done': true});
    final calls = <Json>[];
    final api = fake((r) {
      calls.add(r.data);
      return calls.length == 1 ? 0 : {...trip, 'applied_version': '1'};
    });
    await c.syncChanges(api);
    await cache().record('t', {'action': 'add', 'name': 'Water'});
    final before = (await c.list('pack')).single;
    expect(offlinePreview(before)['checklist'][0]['done'], true);
    expect(before['checklist'][0]['done'], false);
    await cache().syncChanges(api);
    expect(calls[0], calls[1]);
    final pack = (await c.list('pack')).single;
    expect(pack['changes'].single['name'], 'Water');
    expect(pack['notes'], ['Private']);
    await c.syncChanges(api);
    expect(calls.last['request_id'], isNot(calls.first['request_id']));
    expect((await c.list('pack')).single['changes'], isEmpty);
  });

  test(
      'conflict protects local changes from refresh, removal or automatic replay',
      () async {
    final c = cache();
    await c.save('t', trip);
    await c
        .record('t', {'action': 'reach', 'day': 1, 'index': 0, 'name': 'Fort'});
    var calls = 0;
    final api = fake((r) {
      calls++;
      return 409;
    });
    await c.syncChanges(api);
    await c.syncChanges(api);
    expect(calls, 1);
    final t = offlinePreview((await c.list('pack')).single);
    expect(t['visits']['1:0']['status'], 'reached');
    expect(t['problem'], 'Conflict');
    await expectLater(c.remove('t'), throwsStateError);
    await expectLater(c.save('t', trip), throwsStateError);
    await c.save('t', trip, replace: true);
    expect((await c.list('pack')).single['changes'], isEmpty);
  });
}
