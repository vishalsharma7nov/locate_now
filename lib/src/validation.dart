import 'messages.g.dart';

/// Largest distance or accuracy accepted, metres (mirrors
/// `LocateNow.maxDistanceFilterM`).
const double _maxMetres = 100000;

/// Longest text accepted (mirrors `LocateNow.maxTextLength`).
const int _maxText = 200;

/// Longest interval accepted (mirrors `LocateNow.maxInterval`).
const Duration _maxInterval = Duration(hours: 1);

/// Android resource names: lower case letters, digits and underscores.
final RegExp _resourceName = RegExp(r'^[a-z][a-z0-9_]*$');

/// Checks a distance in metres: finite, 0 (unless not [allowZero]) to 100 km.
void checkMetres(double value, String name, {bool allowZero = true}) {
  if (!value.isFinite) {
    throw ArgumentError.value(value, name, 'must be finite');
  }
  final bool tooSmall = allowZero ? value < 0 : value <= 0;
  if (tooSmall || value > _maxMetres) {
    throw RangeError.range(
      value.ceil(),
      allowZero ? 0 : 1,
      _maxMetres.toInt(),
      name,
    );
  }
}

/// Checks a duration: 0 to one hour.
void checkDuration(Duration value, String name) {
  RangeError.checkValueInInterval(
    value.inMilliseconds,
    0,
    _maxInterval.inMilliseconds,
    name,
    'milliseconds',
  );
}

/// Checks optional text: at most 200 characters, non-empty unless [allowEmpty].
void checkText(String? value, String name, {bool allowEmpty = true}) {
  if (value == null) return;
  if (!allowEmpty && value.isEmpty) {
    throw ArgumentError.value(value, name, 'must not be empty');
  }
  if (value.length > _maxText) {
    throw ArgumentError.value(
      value.length,
      name,
      'must be at most $_maxText characters',
    );
  }
}

/// Checks a geofence before it reaches native code.
void checkGeofence(Geofence g) {
  checkText(g.id, 'id', allowEmpty: false);
  // Google Play services limits request ids to 100 characters.
  if (g.id.length > 100) {
    throw ArgumentError.value(
      g.id.length,
      'id',
      'must be at most 100 characters',
    );
  }
  if (!g.latitude.isFinite || g.latitude < -90 || g.latitude > 90) {
    throw ArgumentError.value(g.latitude, 'latitude', 'must be -90..90');
  }
  if (!g.longitude.isFinite || g.longitude < -180 || g.longitude > 180) {
    throw ArgumentError.value(g.longitude, 'longitude', 'must be -180..180');
  }
  checkMetres(g.radiusM, 'radiusM', allowZero: false);
  if (!g.notifyOnEntry && !g.notifyOnExit) {
    throw ArgumentError('notifyOnEntry or notifyOnExit must be true');
  }
}

/// Validates every stream option and builds the bridge value.
StreamSettings buildSettings({
  required LocationAccuracy accuracy,
  required double distanceFilterM,
  required Duration interval,
  required Duration maxUpdateDelay,
  required LocationMode mode,
  required bool background,
  required ActivityType activityType,
  required bool pauseAutomatically,
  required String? notificationTitle,
  required String? notificationText,
  required String? notificationIcon,
  required String? notificationStopLabel,
}) {
  checkMetres(distanceFilterM, 'distanceFilterM');
  checkDuration(interval, 'interval');
  checkDuration(maxUpdateDelay, 'maxUpdateDelay');
  checkText(notificationTitle, 'notificationTitle');
  checkText(notificationText, 'notificationText');
  checkText(notificationStopLabel, 'notificationStopLabel', allowEmpty: false);
  if (notificationIcon != null && !_resourceName.hasMatch(notificationIcon)) {
    throw ArgumentError.value(
      notificationIcon,
      'notificationIcon',
      'must be an Android drawable name (a-z, 0-9, _)',
    );
  }
  return StreamSettings(
    accuracy: accuracy,
    distanceFilterM: distanceFilterM,
    intervalMs: interval.inMilliseconds,
    maxUpdateDelayMs: maxUpdateDelay.inMilliseconds,
    background: background,
    activityType: activityType,
    pauseAutomatically: pauseAutomatically,
    mode: mode,
    notificationTitle: notificationTitle,
    notificationText: notificationText,
    notificationIcon: notificationIcon,
    notificationStopLabel: notificationStopLabel,
  );
}
