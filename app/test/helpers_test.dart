import 'package:safar/features/home/my_trips_screen.dart' show splitTrips, tripIsOver;
import 'package:flutter_test/flutter_test.dart';
import 'package:safar/core/device.dart';

void main() {
  group('memories', () {
    String day(int offset) {
      final d = DateTime.now().add(Duration(days: offset));
      return '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
    }

    test('ended early is a memory even with dates ahead', () {
      expect(tripIsOver({'status': 'ended', 'start_date': day(-1), 'end_date': day(3)}), isTrue);
    });
    test('live trip stays current, past planned trip is a memory', () {
      expect(tripIsOver({'status': 'live', 'end_date': day(-1)}), isFalse);
      expect(tripIsOver({'status': 'planned', 'end_date': day(-2)}), isTrue);
      expect(tripIsOver({'status': 'planned', 'end_date': day(5)}), isFalse);
    });
    test('live trip is the hero, ended one goes to memories', () {
      final (up, past) = splitTrips([
        {'id': 'soon', 'status': 'planned', 'start_date': day(2), 'end_date': day(4)},
        {'id': 'live', 'status': 'live', 'start_date': day(0), 'end_date': day(1)},
        {'id': 'done', 'status': 'ended', 'start_date': day(0), 'end_date': day(3)},
      ]);
      expect(up.map((t) => t['id']), ['live', 'soon']);
      expect(past.map((t) => t['id']), ['done']);
    });
  });

  test('whatsappNumber adds India code to 10-digit numbers', () {
    expect(whatsappNumber('98765 43210'), '919876543210');
    expect(whatsappNumber('+44 7700 900123'), '447700900123');
  });

  test('mapsLink formats coordinates', () {
    expect(mapsLink(9.93, 76.26), 'https://maps.google.com/?q=9.930000,76.260000');
  });

  test('timeAgo and serverTime read naive UTC timestamps', () {
    final now = DateTime.now().toUtc();
    final iso = now.subtract(const Duration(minutes: 5)).toIso8601String().replaceAll('Z', '');
    expect(timeAgo(iso), '5 min');
    expect(timeAgo(now.toIso8601String()), 'Just now');
    expect(serverTime(iso)!.isUtc, isFalse);
    expect(timeAgo(null), '');
  });
}
