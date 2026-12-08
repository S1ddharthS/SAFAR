import 'package:flutter_test/flutter_test.dart';
import 'package:safar/core/widgets.dart';

void main() {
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
