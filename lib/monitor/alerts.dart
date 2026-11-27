/// Trips after a reading stays at or above its limit for [confirm] samples,
/// and clears only once it falls [hysteresis] degrees below, so a value
/// hovering at the limit does not flap.
class ThresholdAlarm {
  ThresholdAlarm({this.confirm = 2, this.hysteresis = 3});
  final int confirm;
  final double hysteresis;

  bool active = false;
  int _over = 0;

  /// Returns true exactly when the alarm newly trips.
  bool update(double? value, double limit) {
    if (value == null) {
      _over = 0;
      return false;
    }
    if (value >= limit) {
      _over++;
      if (!active && _over >= confirm) {
        active = true;
        return true;
      }
    } else {
      _over = 0;
      if (active && value <= limit - hysteresis) active = false;
    }
    return false;
  }

  void reset() {
    active = false;
    _over = 0;
  }
}
