import 'package:plugin_platform_interface/plugin_platform_interface.dart';

import 'locate_now_pigeon.dart';
import 'src/exceptions.dart';
import 'src/messages.g.dart';

/// Contract every platform implementation of this plugin must fulfil.
///
/// Arguments arrive already validated by `LocateNow`. Errors must be
/// `LocationException`s.
///
/// To add a platform (for example Windows or Linux) from another package,
/// extend this class, implement the abstract methods, and set [instance] from
/// your plugin's `registerWith`. Optional features (compass, geofences,
/// background work, debug logging, battery settings) already fail with
/// [LocationFailure.unsupportedPlatform] unless you override them.
abstract class LocateNowPlatform extends PlatformInterface {
  /// Constructs a LocateNowPlatform.
  LocateNowPlatform() : super(token: _token);

  static final Object _token = Object();

  static LocateNowPlatform _instance = PigeonLocateNow();

  /// The instance of [LocateNowPlatform] to use.
  ///
  /// Defaults to [PigeonLocateNow] (Android, iOS, macOS); the web
  /// implementation replaces it when the app runs in a browser.
  static LocateNowPlatform get instance => _instance;

  /// Platform-specific implementations set this with their own class that
  /// extends [LocateNowPlatform] when they register themselves.
  static set instance(LocateNowPlatform instance) {
    PlatformInterface.verifyToken(instance, _token);
    _instance = instance;
  }

  /// See `LocateNow.getStatus`.
  Future<LocationStatus> getStatus();

  /// See `LocateNow.statusChanges`.
  Stream<LocationStatus> statusChanges();

  /// See `LocateNow.requestPermission`.
  Future<LocationPermission> requestPermission({required bool always});

  /// See `LocateNow.requestPrecise`.
  Future<bool> requestPrecise(String purposeKey);

  /// See `LocateNow.requestServiceEnable`.
  Future<bool> requestServiceEnable();

  /// See `LocateNow.requestNotificationPermission`. Default: true
  /// (no notification permission needed).
  Future<bool> requestNotificationPermission() async => true;

  /// See `LocateNow.getLastKnownPosition`.
  Future<Position?> getLastKnownPosition();

  /// See `LocateNow.getCurrentPosition`.
  Future<Position> getCurrentPosition(
    LocationAccuracy accuracy,
    Duration timeout, {
    Duration maxAge = Duration.zero,
    double? desiredAccuracyM,
  });

  /// See `LocateNow.getPositionStream`.
  Stream<Position> getPositionStream(StreamSettings settings);

  /// See `LocateNow.getHeadingStream`.
  Stream<Heading> getHeadingStream(double filterDeg) =>
      Stream<Heading>.error(_unsupported('Compass'));

  /// See `LocateNow.startBackgroundTracking`.
  Future<void> startBackgroundTracking(StreamSettings settings) =>
      Future<void>.error(_unsupported('Background tracking'));

  /// See `LocateNow.stopBackgroundTracking`.
  Future<void> stopBackgroundTracking() async {}

  /// See `LocateNow.isBackgroundTracking`.
  Future<bool> isBackgroundTracking() async => false;

  /// See `LocateNow.addGeofence`.
  Future<void> addGeofence(Geofence geofence) =>
      Future<void>.error(_unsupported('Geofencing'));

  /// See `LocateNow.removeGeofence`.
  Future<void> removeGeofence(String id) async {}

  /// See `LocateNow.getGeofences`.
  Future<List<Geofence>> getGeofences() async => const <Geofence>[];

  /// Saves the raw callback handles used to start background handling.
  Future<void> setBackgroundHandles(int dispatcherHandle, int handlerHandle) =>
      Future<void>.error(_unsupported('Background events'));

  /// The saved handler handle, or 0.
  Future<int> getHandlerHandle() async => 0;

  /// Emits whenever saved background events are waiting.
  Stream<int> backgroundEventSignals() => const Stream<int>.empty();

  /// Removes and returns up to [max] saved events, oldest first.
  Future<List<BackgroundEvent>> takeBackgroundEvents(int max) async =>
      const <BackgroundEvent>[];

  /// The background isolate finished a batch of events.
  Future<void> backgroundHandled() async {}

  /// See `LocateNow.setDebugLogging`.
  Future<void> setDebugLogging(bool enabled) async {}

  /// See `LocateNow.openAppSettings`.
  Future<bool> openAppSettings();

  /// See `LocateNow.openLocationSettings`.
  Future<bool> openLocationSettings();

  /// See `LocateNow.openBatteryOptimizationSettings`.
  Future<bool> openBatteryOptimizationSettings() async => false;
}

LocationException _unsupported(String feature) => LocationException(
  LocationFailure.unsupportedPlatform,
  '$feature is not available on this platform.',
);
