import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:safar/core/data.dart';
import 'package:safar/core/router.dart';
import 'package:safar/core/session.dart';
import 'package:safar/core/theme.dart';
import 'package:safar/core/widgets.dart';
import 'package:safar/features/album/personal_album_screen.dart';
import 'package:safar/features/trip/face_match_sheet.dart';
import 'package:safar/features/trip/photo_review_screen.dart';
import 'package:safar/features/trip/trip_screen.dart';

class _TestSessionNotifier extends SessionNotifier {
  _TestSessionNotifier(this._initial);
  final SessionState _initial;

  @override
  SessionState build() => _initial;

  void signInAs({required String id, required String name, required String token}) {
    state = SessionState(
      serverUrl: state.serverUrl,
      token: token,
      user: {'id': id, 'name': name, 'email': '$id@safar.app'},
    );
  }
}

Widget _wrapWithTheme({Key? key, required Widget child, List<Override> overrides = const []}) {
  return ProviderScope(
    key: key,
    overrides: overrides,
    child: MaterialApp(
      theme: SafarTheme.build(SafarThemePreset.editorial, Brightness.light),
      home: child,
    ),
  );
}

Finder _verticalScrollable() => find.byWidgetPredicate(
      (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
    );

Map<String, dynamic> _sampleEdition({String style = 'pine_paper'}) => {
      'id': 'ed-1',
      'trip_id': 'trip-1',
      'trip_title': 'Spiti Valley',
      'destination': 'Spiti, India',
      'state': 'ready',
      'style': style,
      'title': 'Monasteries in thin air',
      'subtitle': 'Four days across high passes',
      'opaque_id': 'op-spiti-b',
      'visible_count': 4,
      'exportable_count': 3,
      'manifest': {
        'title': 'Monasteries in thin air',
        'subtitle': 'Four days across high passes',
        'destination': 'Spiti, India',
        'style': style,
        'cover': {
          'photo_id': 'p1',
          'url': '',
          'title': 'Monasteries in thin air',
          'subtitle': 'Four days across high passes',
          'dates': '10-14 JAN',
          'by': 'Divya',
          'place_name': 'Kaza',
          'caption': 'First light over Kaza.',
        },
        'chapters': [
          {
            'id': 'ch-cmp',
            'day': 1,
            'place': 'Chandratal',
            'title': 'Two perspectives at dusk',
            'layout': 'comparison',
            'narrative': 'Different lenses on the same lakeside sunset.',
            'photo_ids': ['p2', 'p3'],
            'photos': [
              {
                'photo_id': 'p2',
                'url': '',
                'thumb_url': '',
                'by': 'Aarav',
                'caption': 'Wide horizon view.',
                'place_name': 'Chandratal',
                'category': 'scenery',
                'export_allowed': true,
              },
              {
                'photo_id': 'p3',
                'url': '',
                'thumb_url': '',
                'by': 'Bhavna',
                'caption': 'Reflected ridge glow.',
                'place_name': 'Chandratal',
                'category': 'people',
                'export_allowed': false,
              },
            ],
          },
          {
            'id': 'ch-1',
            'day': 2,
            'place': 'Key Monastery',
            'title': 'Key Monastery',
            'layout': 'hero',
            'narrative': 'We climbed up to the prayer hall above the river.',
            'note': 'Shared moment with the group.',
            'photo_ids': ['p1'],
            'photos': [
              {
                'photo_id': 'p1',
                'url': '',
                'thumb_url': '',
                'by': 'Divya',
                'caption': 'Prayer flags on the ridge.',
                'place_name': 'Key Monastery',
                'category': 'group',
                'export_allowed': true,
              },
            ],
          },
          {
            'id': 'ch-shared',
            'title': 'Shared along the way',
            'kind': 'shared',
            'layout': 'curated_strip',
            'narrative': 'Moments gathered between planned stops.',
            'photo_ids': ['p4'],
            'photos': [
              {
                'photo_id': 'p4',
                'url': '',
                'thumb_url': '',
                'by': 'Divya',
                'caption': 'Chai stall before Kunzum La.',
                'place_name': 'Kunzum Pass',
                'category': 'scenery',
                'export_allowed': true,
              },
            ],
          },
        ],
        'postcard': {
          'photo_id': 'p4',
          'url': '',
          'closing_line': 'Still carrying the silence of Kunzum Pass.',
          'stops': ['Kaza', 'Key Monastery', 'Chandratal'],
        },
      },
    };

void main() {
  late Directory tempDir;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    tempDir = Directory.systemTemp.createTempSync('safar_widget_test_');
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      channel,
      (call) async => tempDir.path,
    );
  });

  tearDownAll(() {
    if (tempDir.existsSync()) {
      try {
        tempDir.deleteSync(recursive: true);
      } catch (_) {}
    }
  });

  test('BookStylePalette supports pine_paper, ocean_sand and ink_amber', () {
    expect(BookStylePalette.fromId('pine_paper').id, 'pine_paper');
    expect(BookStylePalette.fromId('ocean_sand').id, 'ocean_sand');
    expect(BookStylePalette.fromId('ink_amber').id, 'ink_amber');
    expect(BookStylePalette.all.length, 3);
  });

  testWidgets('PersonalAlbumScreen renders Story, skipped stop, Gallery and Export across narrow and wide widths', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final galleryPayload = {
      'items': [
        {
          'id': 'p1',
          'thumb_url': '',
          'media_url': '',
          'caption': 'Prayer flags on the ridge.',
          'place_name': 'Key Monastery',
          'category': 'group',
          'export_allowed': true,
          'uploader': {'id': 'u4', 'name': 'Divya'},
          'favorite': false,
        },
        {
          'id': 'p3',
          'thumb_url': '',
          'media_url': '',
          'caption': 'Reflected ridge glow.',
          'place_name': 'Chandratal',
          'category': 'people',
          'export_allowed': false,
          'uploader': {'id': 'u4', 'name': 'Divya'},
          'favorite': true,
        },
      ],
    };

    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    for (final size in const [Size(360, 760), Size(1024, 800)]) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;

      for (final preset in const ['pine_paper', 'ocean_sand', 'ink_amber']) {
        final edition = _sampleEdition(style: preset);
        await tester.pumpWidget(
          _wrapWithTheme(
            key: ValueKey('${size.width}_$preset'),
            overrides: [
              prefsProvider.overrideWithValue(prefs),
              sessionProvider.overrideWith(() => _TestSessionNotifier(
                    const SessionState(serverUrl: 'http://localhost:8000', token: 'tok', user: {'id': 'u2', 'name': 'Bhavna'}),
                  )),
              myAlbumProvider('trip-1').overrideWith((ref) async => edition),
              myGalleryProvider((tripId: 'trip-1', filter: 'all')).overrideWith((ref) async => galleryPayload),
            ],
            child: const PersonalAlbumScreen(tripId: 'trip-1'),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Monasteries in thin air'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.text('Shared along the way'),
          250,
          scrollable: _verticalScrollable().first,
        );
        expect(find.text('Shared along the way'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }

      // Switch to Gallery and Export views on last preset.
      await tester.tap(find.text('Gallery'));
      await tester.pumpAndSettle();
      expect(find.text('Personal'), findsOneWidget);
      expect(find.text('Group'), findsOneWidget);

      await tester.ensureVisible(find.text('Export'));
      await tester.tap(find.text('Export'));
      await tester.pumpAndSettle();
      expect(find.text('3 of 4 permitted photos can be exported'), findsOneWidget);
      expect(find.textContaining('1 view-only photo(s) are omitted'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('PersonalAlbumScreen respects reduced-motion for comparison layout and handles empty state', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();

    final customClipRectFinder = find.byWidgetPredicate((w) => w is ClipRect && w.clipper != null);

    // Normal motion uses _WidthClipper swipe comparison.
    await tester.pumpWidget(
      _wrapWithTheme(
        overrides: [
          prefsProvider.overrideWithValue(prefs),
          myAlbumProvider('trip-1').overrideWith((ref) async => _sampleEdition()),
        ],
        child: const PersonalAlbumScreen(tripId: 'trip-1'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Two perspectives at dusk'),
      200,
      scrollable: _verticalScrollable().first,
    );
    expect(customClipRectFinder, findsOneWidget);

    // Reduced motion renders side-by-side cards (no _WidthClipper).
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(disableAnimations: true),
        child: _wrapWithTheme(
          overrides: [
            prefsProvider.overrideWithValue(prefs),
            myAlbumProvider('trip-1').overrideWith((ref) async => _sampleEdition()),
          ],
          child: const PersonalAlbumScreen(tripId: 'trip-1'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text("View Aarav's shot"),
      200,
      scrollable: _verticalScrollable().first,
    );
    expect(customClipRectFinder, findsNothing);
    expect(find.text("View Aarav's shot"), findsOneWidget);
    expect(find.text("View Bhavna's shot"), findsOneWidget);

    // Empty state screen.
    await tester.pumpWidget(
      _wrapWithTheme(
        overrides: [
          prefsProvider.overrideWithValue(prefs),
          myAlbumProvider('trip-empty').overrideWith((ref) async => {
                'trip_id': 'trip-empty',
                'trip_title': 'Empty Trip',
                'state': 'empty',
                'style': 'ink_amber',
                'manifest': {'empty': true},
              }),
        ],
        child: const PersonalAlbumScreen(tripId: 'trip-empty'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('No shared photos yet'), findsOneWidget);
    expect(find.text('Check My Uploads'), findsOneWidget);
  });

  testWidgets('PhotoReviewScreen renders suggested audience buckets and flagged counts', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();

    final reviewPayload = {
      'items': [
        {
          'id': 'p1',
          'state': 'pending',
          'thumb_url': '',
          'suggested_bucket': 'person',
          'suggested_audience': 'specific',
          'category': 'people',
          'export_allowed': true,
          'version': 1,
          'suggestions': [
            {'user_id': 'u1', 'name': 'Aarav Sharma', 'source': 'face_suggestion'},
          ],
          'grants': [],
        },
        {
          'id': 'p2',
          'state': 'pending',
          'thumb_url': '',
          'suggested_bucket': 'scenery',
          'suggested_audience': 'all_trip',
          'category': 'scenery',
          'export_allowed': true,
          'version': 1,
          'suggestions': [],
          'grants': [],
        },
      ],
      'pending_count': 2,
      'suspended_count': 1,
      'members': [
        {'id': 'u1', 'name': 'Aarav Sharma'},
        {'id': 'u2', 'name': 'Bhavna Rao'},
      ],
    };

    await tester.pumpWidget(
      _wrapWithTheme(
        overrides: [
          prefsProvider.overrideWithValue(prefs),
          photoReviewProvider((tripId: 'trip-1', status: 'pending')).overrideWith((ref) async => reviewPayload),
          faceProfileProvider('trip-1').overrideWith((ref) async => {'available': false, 'enrolled': false}),
        ],
        child: const PhotoReviewScreen(tripId: 'trip-1'),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Suggested: Only Aarav'), findsOneWidget);
    expect(find.text('Trip scenery'), findsOneWidget);
    expect(find.text('To review (3)'), findsOneWidget);
    expect(find.text('Flagged (1)'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('NetImage scopes cacheKey and Bearer token to server media and session logout clears cache', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final sessionNotifier = _TestSessionNotifier(
      const SessionState(serverUrl: 'http://localhost:8000', token: 'tok-A', user: {'id': 'user-A', 'name': 'Aarav'}),
    );

    final container = ProviderContainer(
      overrides: [
        prefsProvider.overrideWithValue(prefs),
        sessionProvider.overrideWith(() => sessionNotifier),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: SafarTheme.build(SafarThemePreset.editorial, Brightness.light),
          home: const Scaffold(
            body: Column(children: [
              SizedBox(height: 50, width: 50, child: NetImage('/photos/p1/media/thumb')),
              SizedBox(height: 50, width: 50, child: NetImage('https://example.com/public.jpg')),
              SizedBox(height: 50, width: 50, child: NetImage('https://thumb.wikimedia.org/place.jpg')),
            ]),
          ),
        ),
      ),
    );
    await tester.pump();

    final images = tester.widgetList<CachedNetworkImage>(find.byType(CachedNetworkImage)).toList();
    expect(images.length, 3);
    expect(images[0].cacheKey, 'user-A:http://localhost:8000/photos/p1/media/thumb');
    expect(images[0].httpHeaders, {'Authorization': 'Bearer tok-A'});
    expect(images[1].cacheKey, 'https://example.com/public.jpg');
    expect(images[1].httpHeaders, isNull);
    expect(images[2].httpHeaders?['User-Agent'], startsWith('SAFAR'));
    expect(images[2].httpHeaders?.containsKey('Authorization'), isFalse);

    sessionNotifier.signInAs(id: 'user-B', name: 'Bhavna', token: 'tok-B');
    await tester.pump();
    final imagesB = tester.widgetList<CachedNetworkImage>(find.byType(CachedNetworkImage)).toList();
    expect(imagesB[0].cacheKey, 'user-B:http://localhost:8000/photos/p1/media/thumb');
    expect(imagesB[0].httpHeaders, {'Authorization': 'Bearer tok-B'});

    await tester.runAsync(() => container.read(sessionProvider.notifier).logout());
    await tester.pump();
    expect(container.read(sessionProvider).signedIn, isFalse);
    expect(container.read(sessionProvider).userId, isEmpty);
  });

  testWidgets('Router preserves deep-link destination across login and clears it on logout', (tester) async {
    SharedPreferences.setMockInitialValues({'onboarding_seen': true});
    final prefs = await SharedPreferences.getInstance();
    final sessionNotifier = _TestSessionNotifier(
      const SessionState(serverUrl: 'http://localhost:8000'),
    );

    final container = ProviderContainer(
      overrides: [
        prefsProvider.overrideWithValue(prefs),
        sessionProvider.overrideWith(() => sessionNotifier),
        healthProvider.overrideWith((ref) async => {'status': 'ok'}),
        albumLinkResolveProvider('opaque-xyz').overrideWith((ref) async => {'trip_id': 'trip-9'}),
        myAlbumProvider('trip-9').overrideWith((ref) async => _sampleEdition()),
      ],
    );
    addTearDown(container.dispose);

    final router = container.read(routerProvider);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
          theme: SafarTheme.build(SafarThemePreset.editorial, Brightness.light),
          routerConfig: router,
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    router.go('/a/opaque-xyz');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(router.routeInformationProvider.value.uri.path, '/login');
    expect(router.routeInformationProvider.value.uri.queryParameters['next'], '/a/opaque-xyz');

    sessionNotifier.signInAs(id: 'user-B', name: 'Bhavna', token: 'tok-B');
    await tester.pumpAndSettle();
    expect(router.routeInformationProvider.value.uri.path, '/a/opaque-xyz');
    expect(find.text('Monasteries in thin air'), findsOneWidget);

    await tester.runAsync(() => container.read(sessionProvider.notifier).logout());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(router.routeInformationProvider.value.uri.path, '/login');

    sessionNotifier.signInAs(id: 'user-A', name: 'Aarav', token: 'tok-A');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(router.routeInformationProvider.value.uri.path, isNot('/a/opaque-xyz'));
  });

  test('preloadSecureToken migrates legacy plaintext SharedPreferences token into TokenStore', () async {
    SharedPreferences.setMockInitialValues({'token': 'legacy-jwt-secret'});
    final prefs = await SharedPreferences.getInstance();
    final store = InMemoryTokenStore();

    final loaded = await preloadSecureToken(prefs, store);
    expect(loaded, 'legacy-jwt-secret');
    expect(await store.read(), 'legacy-jwt-secret');
    expect(prefs.containsKey('token'), isFalse);
  });

  testWidgets('Explore-approved non-owner member sees Yaadein privacy sheet once on first TripScreen open', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();

    final tripPayload = {
      'id': 'trip-joined',
      'title': 'Coorg Mist',
      'destination': 'Coorg',
      'status': 'planned',
      'my_role': 'member',
      'trip_type': 'open',
      'is_public': true,
      'currency': 'INR',
      'photo_count': 0,
      'pending_review_count': 0,
      'flagged_review_count': 0,
      'host': {'id': 'owner-1', 'name': 'Aarav'},
      'members': [
        {'id': 'owner-1', 'name': 'Aarav', 'role': 'owner'},
        {'id': 'user-B', 'name': 'Bhavna', 'role': 'member'},
      ],
    };

    await tester.pumpWidget(
      _wrapWithTheme(
        key: const ValueKey('first_join_open'),
        overrides: [
          prefsProvider.overrideWithValue(prefs),
          tokenStoreProvider.overrideWithValue(InMemoryTokenStore('tok-B')),
          sessionProvider.overrideWith(() => _TestSessionNotifier(
                const SessionState(serverUrl: 'http://localhost:8000', token: 'tok-B', user: {'id': 'user-B', 'name': 'Bhavna'}),
              )),
          tripProvider('trip-joined').overrideWith((ref) async => tripPayload),
          myAlbumProvider('trip-joined').overrideWith((ref) async => {'state': 'not_started', 'manifest': null}),
          myGalleryProvider((tripId: 'trip-joined', filter: 'all')).overrideWith((ref) async => {'items': []}),
          matchesProvider('trip-joined').overrideWith((ref) async => const []),
          proposalsProvider('trip-joined').overrideWith((ref) async => const []),
          balancesProvider('trip-joined').overrideWith((ref) async => {'total': 0, 'my_share': 0, 'transfers': []}),
          checklistProvider('trip-joined').overrideWith((ref) async => const []),
          faceProfileProvider('trip-joined').overrideWith((ref) async => {'available': true, 'enrolled': false}),
        ],
        child: const TripScreen(tripId: 'trip-joined'),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump(const Duration(milliseconds: 350));

    expect(find.text('Welcome to Coorg Mist'), findsOneWidget);
    expect(find.text('Private by default'), findsOneWidget);
    expect(prefs.getBool(joinPrivacySeenKey('user-B', 'trip-joined')), isTrue);
  });
}
