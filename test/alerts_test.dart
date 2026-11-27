import 'package:flutter_test/flutter_test.dart';
import 'package:rig_monitor/monitor/alerts.dart';

void main() {
  test('trips after two samples over, clears only below hysteresis', () {
    final alarm = ThresholdAlarm();
    expect(alarm.update(86, 85), isFalse, reason: 'one spike is not enough');
    expect(alarm.update(87, 85), isTrue);
    expect(alarm.active, isTrue);
    expect(alarm.update(88, 85), isFalse, reason: 'fires once per episode');
    expect(alarm.update(84, 85), isFalse);
    expect(alarm.active, isTrue, reason: 'still within 3 °C of the limit');
    alarm.update(81.9, 85);
    expect(alarm.active, isFalse);
    expect(alarm.update(null, 85), isFalse);
  });
}
