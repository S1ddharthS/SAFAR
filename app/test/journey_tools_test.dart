import 'package:flutter_test/flutter_test.dart';
import 'package:safar/features/live/journey_tools.dart';

void main() {
  test('GPS needs two recent fixes near the same stop and rejects drive-bys',
      () {
    final gate = ArrivalGate();
    final now = DateTime.utc(2026);
    bool sample(int second,
            {double speed = 1,
            double accuracy = 10,
            double distance = 40,
            String id = 'A'}) =>
        gate.sample(
            id, now.add(Duration(seconds: second)), distance, accuracy, speed);
    expect(sample(0), isFalse);
    expect(sample(2), isFalse);
    expect(sample(12, speed: 15), isFalse);
    expect(sample(24, accuracy: 65), isFalse);
    expect(sample(36, distance: 155), isFalse);
    expect(sample(48), isFalse);
    expect(sample(60, id: 'B'), isFalse);
    expect(sample(120, id: 'B'), isFalse);
    expect(sample(132, id: 'B'), isTrue);
  });
}
