import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:safar_mobile/core/models/common.dart';
import 'package:safar_mobile/core/models/expenses.dart';
import 'package:safar_mobile/core/models/itinerary.dart';
import 'package:safar_mobile/core/models/trip.dart';
import 'package:safar_mobile/core/providers.dart';
import 'package:safar_mobile/core/theme/safar_theme.dart';
import 'package:safar_mobile/features/home/dashboard_screen.dart';
import 'package:safar_mobile/features/profile/journey_dna_screen.dart';
import 'package:safar_mobile/features/profile/profile_screen.dart';
import 'package:safar_mobile/features/trip/more_hub_screen.dart';
import 'package:safar_mobile/features/trip/proposals_screen.dart';
import 'package:safar_mobile/features/trip/trip_overview_screen.dart';
import 'package:safar_mobile/features/trips/trip_list_screen.dart';

Widget _wrap(Widget child, {List<Override> overrides = const []}) {
  return ProviderScope(
    overrides: overrides,
    child: MaterialApp(
      theme: SafarTheme.light(),
      home: child,
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const testUser = User(
    id: 'u-arjun',
    email: 'arjun@safar.demo',
    displayName: 'Arjun Mehta',
    isAdmin: false,
  );

  const testTrip = Trip(
    id: 'trip-rajasthan',
    name: 'Rajasthan Royal Heritage',
    destinationName: 'Jaipur, Rajasthan',
    startDate: '2026-12-08',
    endDate: '2026-12-15',
    groupSize: 4,
    currency: 'INR',
    baseLat: 26.9124,
    baseLon: 75.7873,
    status: 'confirmed',
    privacy: 'private',
    createdBy: 'u-arjun',
    memberCount: 4,
    myRole: 'owner',
  );

  const soloTrip = Trip(
    id: 'trip-kerala',
    name: 'Kerala Backwater Pause',
    destinationName: 'Alleppey, Kerala',
    startDate: '2026-12-20',
    endDate: '2026-12-24',
    groupSize: 1,
    currency: 'INR',
    baseLat: 9.4981,
    baseLon: 76.3388,
    status: 'planning',
    privacy: 'private',
    createdBy: 'u-arjun',
    tripType: 'solo',
    memberCount: 1,
    myRole: 'owner',
  );

  const testItinerary = Itinerary(
    itineraryId: 'it-rajasthan',
    confirmedVersion: 3,
    myRole: 'owner',
    items: [],
    versions: [],
    openProposals: 0,
    totals: ItineraryTotals(
      items: 8,
      days: 7,
      cost: 45000,
      currency: 'INR',
      perPerson: 11250,
    ),
  );

  const testExpenses = ExpenseTotals(
    totals: {'INR': 32000.0},
    items: [],
  );

  const testPulse = PulseResponse(
    date: '2026-11-20',
    items: [],
    coverageShared: 0,
    coverageMembers: 0,
    privacy: 'private',
  );

  final testMe = Me(
    user: testUser,
    profile: const Profile(publicProfile: true),
    dna: const Dna(
      scores: {'culture': 8.5, 'food': 7.8, 'adventure': 6.2},
    ),
    consents: const {},
    policyVersion: '2026-11',
  );

  group('Phase 15: Complete UI/UX Refinement Verification', () {
    testWidgets('DashboardScreen renders sleek hierarchy without redundant cards', (tester) async {
      tester.view.physicalSize = const Size(390 * 2, 1600 * 2);
      tester.view.devicePixelRatio = 2.0;
      final semanticsHandle = tester.ensureSemantics();
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        _wrap(
          const DashboardScreen(),
          overrides: [
            tripsProvider.overrideWith((ref) async => [testTrip, soloTrip]),
            meProvider.overrideWith((ref) async => testMe),
            notificationsProvider.overrideWith(
              (ref) async => const NotificationFeed(unread: 2, items: []),
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();

      // Wordmark and profile avatar target
      expect(find.text('SAFAR'), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('Your profile')), findsOneWidget);

      // Hero Trip Card (first trip shown as Hero, second trip under Other journeys)
      expect(find.text('JAIPUR, RAJASTHAN'), findsOneWidget);
      expect(find.text('Rajasthan Royal Heritage'), findsOneWidget);
      expect(find.text('Other journeys'), findsOneWidget);
      expect(find.text('Kerala Backwater Pause'), findsOneWidget);

      // 3-pill Quick Action Strip
      expect(find.text('Plan a Trip'), findsOneWidget);
      expect(find.text('Explore Places'), findsOneWidget);
      expect(find.text('Ask Assistant'), findsOneWidget);

      // Compact Travel Preferences Card
      expect(find.text('Travel Preferences'), findsOneWidget);
      expect(find.text('Journey DNA style'), findsOneWidget);
      expect(find.textContaining('Your style leans towards culture, food, adventure.'), findsOneWidget);

      expect(tester.takeException(), isNull);
      semanticsHandle.dispose();
    });

    testWidgets('TripOverviewScreen switches across all 4 segmented workspace tabs', (tester) async {
      tester.view.physicalSize = const Size(390 * 2, 1600 * 2);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        _wrap(
          const TripOverviewScreen(tripId: 'trip-rajasthan'),
          overrides: [
            tripProvider('trip-rajasthan').overrideWith((ref) async => testTrip),
            membersProvider('trip-rajasthan').overrideWith((ref) async => []),
            itineraryProvider('trip-rajasthan').overrideWith((ref) async => testItinerary),
            engineProvider('trip-rajasthan').overrideWith((ref) async => null),
            expensesProvider('trip-rajasthan').overrideWith((ref) async => testExpenses),
            pulseProvider('trip-rajasthan').overrideWith((ref) async => testPulse),
          ],
        ),
      );
      await tester.pumpAndSettle();

      // Header & Tab 1 (Overview)
      expect(find.text('Rajasthan Royal Heritage'), findsAtLeastNWidgets(1));
      expect(find.text('JAIPUR, RAJASTHAN'), findsOneWidget);
      expect(find.text('8 items across 7 days'), findsOneWidget);
      expect(find.text('Open timeline'), findsOneWidget);
      expect(find.text('All trip tools & settings'), findsOneWidget);

      // Tab 2 (Plan)
      await tester.ensureVisible(find.text('Plan'));
      await tester.tap(find.text('Plan'));
      await tester.pumpAndSettle();
      expect(find.text('Plan & Group Decisions'), findsOneWidget);
      expect(find.text('Itinerary Timeline'), findsOneWidget);
      expect(find.text('Group Decisions Engine'), findsOneWidget);
      expect(find.text('Proposals & Group Voting'), findsOneWidget);
      expect(find.text('Smart Trip Planner (Trip Twin)'), findsOneWidget);
      expect(find.text('Group Travel Agreement (Pact)'), findsOneWidget);

      // Tab 3 (Spend)
      await tester.ensureVisible(find.text('Spend'));
      await tester.tap(find.text('Spend'));
      await tester.pumpAndSettle();
      expect(find.text('Spend, Safety & Assistance'), findsOneWidget);
      expect(find.text('Solo Safety Centre'), findsOneWidget);
      expect(find.text('Trip Assistance (Backup Plans)'), findsOneWidget);
      expect(find.text('Explore Nearby & Local Pulse'), findsOneWidget);

      // Tab 4 (Memories)
      await tester.ensureVisible(find.text('Memories'));
      await tester.tap(find.text('Memories'));
      await tester.pumpAndSettle();
      expect(find.text('Memories & Travel Book'), findsOneWidget);
      expect(find.text('Replay & PDF Travel Book'), findsOneWidget);
      expect(find.text('Trip Memories & Audio Notes'), findsOneWidget);
      expect(find.text('Memory Studio'), findsOneWidget);
      expect(find.text('Smart Note & Photo Import (OCR)'), findsOneWidget);

      expect(tester.takeException(), isNull);
    });

    testWidgets('TripListScreen filters Group and Solo trips via segmented tabs', (tester) async {
      tester.view.physicalSize = const Size(390 * 2, 1600 * 2);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        _wrap(
          const TripListScreen(),
          overrides: [
            tripsProvider.overrideWith((ref) async => [testTrip, soloTrip]),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Rajasthan Royal Heritage'), findsOneWidget);
      expect(find.text('Kerala Backwater Pause'), findsOneWidget);

      await tester.ensureVisible(find.text('Solo').first);
      await tester.tap(find.text('Solo').first);
      await tester.pumpAndSettle();
      expect(find.text('Kerala Backwater Pause'), findsOneWidget);
      expect(find.text('Rajasthan Royal Heritage'), findsNothing);

      expect(tester.takeException(), isNull);
    });

    testWidgets('ProposalsScreen renders Open/Decided count pills cleanly', (tester) async {
      tester.view.physicalSize = const Size(390 * 2, 1600 * 2);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        _wrap(
          const ProposalsScreen(tripId: 'trip-rajasthan'),
          overrides: [
            proposalsProvider('trip-rajasthan').overrideWith((ref) async => const []),
            tripProvider('trip-rajasthan').overrideWith((ref) async => testTrip),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Proposals & Voting'), findsOneWidget);
      expect(find.text('Open (0)'), findsOneWidget);
      expect(find.text('Decided (0)'), findsOneWidget);
      expect(find.text('All (0)'), findsOneWidget);
      expect(find.text('Open Group Decisions'), findsOneWidget);

      expect(tester.takeException(), isNull);
    });

    testWidgets('MoreHubScreen renders humanized names with engineering concept captions', (tester) async {
      tester.view.physicalSize = const Size(390 * 2, 1600 * 2);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        _wrap(
          const MoreHubScreen(tripId: 'trip-rajasthan'),
          overrides: [
            tripProvider('trip-rajasthan').overrideWith((ref) async => testTrip),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Smart Trip Planner'), findsOneWidget);
      expect(find.text('Group Compromise'), findsOneWidget);
      expect(find.text('Free Time Window Finder'), findsOneWidget);
      expect(find.text('Plan Health & Resilience'), findsOneWidget);
      expect(find.text('Smart Fact Alerts'), findsOneWidget);
      expect(find.text('Ask Local Travellers'), findsOneWidget);
      expect(find.text('Group Travel Agreement'), findsOneWidget);
      expect(find.text('Shared Trip Tasks'), findsOneWidget);
      expect(find.text('Split & Reunite'), findsOneWidget);
      expect(find.text('Guest Quick Survey'), findsOneWidget);

      expect(tester.takeException(), isNull);
    });

    testWidgets('ProfileScreen and JourneyDnaScreen render Travel Preferences cleanly', (tester) async {
      tester.view.physicalSize = const Size(390 * 2, 1600 * 2);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        _wrap(
          const ProfileScreen(),
          overrides: [
            meProvider.overrideWith((ref) async => testMe),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Travel Preferences (Journey DNA)'), findsOneWidget);
      expect(find.text('Travel Preferences'), findsOneWidget);
      expect(find.text('TOP TRAVEL STYLES · TAP TO ADJUST'), findsOneWidget);

      await tester.pumpWidget(
        _wrap(
          const JourneyDnaScreen(),
          overrides: [
            meProvider.overrideWith((ref) async => testMe),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Travel Preferences'), findsOneWidget);
      expect(find.text('Your travel style and signals'), findsOneWidget);

      expect(tester.takeException(), isNull);
    });
  });
}
