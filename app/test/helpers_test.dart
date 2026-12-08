import 'package:flutter_test/flutter_test.dart';
import 'package:safar/core/device.dart';

void main() {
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
