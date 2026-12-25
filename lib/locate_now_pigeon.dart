import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'locate_now_platform_interface.dart';
import 'src/exceptions.dart';
import 'src/messages.g.dart';

/// [LocateNowPlatform] over the Pigeon bridge: direct JNI calls on
/// Android, platform channels on iOS and macOS.
///
/// Every error leaves as a [LocationException]. Calls that do not wait for
/// the user get a safety time limit, so a lost native reply cannot hang the
/// app.
class PigeonLocateNow extends LocateNowPlatform {
  /// Creates the implementation. [api], [platform], [callTimeout] and
  /// [fixGrace] are for tests.
  PigeonLocateNow({
    @visibleForTesting LocateNowHostApi? api,
    @visibleForTesting this.platform,
    @visibleForTesting this.callTimeout = defaultCallTimeout,
    @visibleForTesting this.fixGrace = defaultFixGrace,
  }) : _apiOverride = api,
       assert(callTimeout > Duration.zero, 'callTimeout must be positive'),
       assert(!fixGrace.isNegative, 'fixGrace must not be negative');

  /// Limit for calls that answer at once on the device.
  static const Duration defaultCallTimeout = Duration(seconds: 30);

  /// Extra time on top of a fix timeout before Dart gives up on native code.
  static const Duration defaultFixGrace = Duration(seconds: 5);

  /// Limit for calls that answer at once on the device.
  final Duration callTimeout;

  /// Extra time on top of a fix timeout.
  final Duration fixGrace;

  final LocateNowHostApi? _apiOverride;

  /// Platform override for tests; null uses the running platform.
  final TargetPlatform? platform;

  // Lazy: creating the JNI API before main() crashes ("JNI is not initialized").
  late final LocateNowHostApi _api = _start(_apiOverride ?? _createApi());

  LocateNowHostApi _createApi() {
    if (kIsWeb) throw _unsupported;
    return switch (platform ?? defaultTargetPlatform) {
      TargetPlatform.android => LocateNowHostApi.createWithNativeInteropApi(),
      TargetPlatform.iOS || TargetPlatform.macOS => LocateNowHostApi(),
      _ => throw _unsupported,
    };
  }

  /// A hot restart drops Dart listeners without cancelling native requests,
  /// so the first call of a Dart run ends whatever the last run left.
  static LocateNowHostApi _start(LocateNowHostApi api) {
    unawaited(
      api.stopAll().catchError((Object e) {
        debugPrint('LocateNow: stopAll failed: $e');
      }),
    );
    return api;
  }

  static const LocationException _unsupported = LocationException(
    LocationFailure.unsupportedPlatform,
    'Supported: Android, iOS, macOS and web.',
  );

  @override
  Future<LocationStatus> getStatus() =>
      _call(() => _api.getStatus(), callTimeout);

  @override
  Stream<LocationStatus> statusChanges() => _stream(() => _api.statusStream());

  // User-driven: the dialog stays open as long as the user wants, so no limit.
  @override
  Future<LocationPermission> requestPermission({required bool always}) =>
      _call(() => _api.requestPermission(always), null);

  @override
  Future<bool> requestPrecise(String purposeKey) =>
      _call(() => _api.requestPrecise(purposeKey), null);

  @override
  Future<bool> requestServiceEnable() =>
      _call(() => _api.requestServiceEnable(), null);

  @override
  Future<bool> requestNotificationPermission() =>
      _call(() => _api.requestNotificationPermission(), null);

  @override
  Future<Position?> getLastKnownPosition() =>
      _call(() => _api.getLastKnownPosition(), callTimeout);

  @override
  Future<Position> getCurrentPosition(
    LocationAccuracy accuracy,
    Duration timeout, {
    Duration maxAge = Duration.zero,
    double? desiredAccuracyM,
  }) {
    assert(timeout > Duration.zero, 'timeout must be positive');
    assert(!maxAge.isNegative, 'maxAge must not be negative');
    return _call(
      () => _api.getCurrentPosition(
        accuracy,
        timeout.inMilliseconds,
        maxAge.inMilliseconds,
        desiredAccuracyM,
      ),
      timeout + fixGrace,
    );
  }

  @override
  Stream<Position> getPositionStream(StreamSettings settings) =>
      _stream(() => _api.positionStream(settings));

  @override
  Stream<Heading> getHeadingStream(double filterDeg) =>
      _stream(() => _api.headingStream(filterDeg));

  // Waits only for the service to start, never for the user.
  @override
  Future<void> startBackgroundTracking(StreamSettings settings) =>
      _call(() => _api.startBackgroundTracking(settings), callTimeout);

  @override
  Future<void> stopBackgroundTracking() =>
      _call(() => _api.stopBackgroundTracking(), callTimeout);

  @override
  Future<bool> isBackgroundTracking() =>
      _call(() => _api.isBackgroundTracking(), callTimeout);

  @override
  Future<void> addGeofence(Geofence geofence) =>
      _call(() => _api.addGeofence(geofence), callTimeout);

  @override
  Future<void> removeGeofence(String id) =>
      _call(() => _api.removeGeofence(id), callTimeout);

  @override
  Future<List<Geofence>> getGeofences() =>
      _call(() => _api.getGeofences(), callTimeout);

  @override
  Future<void> setBackgroundHandles(int dispatcherHandle, int handlerHandle) =>
      _call(
        () => _api.setBackgroundHandles(dispatcherHandle, handlerHandle),
        callTimeout,
      );

  @override
  Future<int> getHandlerHandle() =>
      _call(() => _api.getHandlerHandle(), callTimeout);

  @override
  Stream<int> backgroundEventSignals() =>
      _stream(() => _api.backgroundEventSignals());

  @override
  Future<List<BackgroundEvent>> takeBackgroundEvents(int max) =>
      _call(() => _api.takeBackgroundEvents(max), callTimeout);

  @override
  Future<void> backgroundHandled() =>
      _call(() => _api.backgroundHandled(), callTimeout);

  @override
  Future<void> setDebugLogging(bool enabled) =>
      _call(() => _api.setDebugLogging(enabled), callTimeout);

  @override
  Future<bool> openAppSettings() =>
      _call(() => _api.openAppSettings(), callTimeout);

  @override
  Future<bool> openLocationSettings() =>
      _call(() => _api.openLocationSettings(), callTimeout);

  @override
  Future<bool> openBatteryOptimizationSettings() =>
      _call(() => _api.openBatteryOptimizationSettings(), callTimeout);
}

/// Runs [call], mapping errors and enforcing [limit] (none when null).
Future<T> _call<T>(Future<T> Function() call, Duration? limit) async {
  try {
    final Future<T> future = call();
    return await (limit == null ? future : future.timeout(limit));
  } on TimeoutException {
    throw LocationException(
      LocationFailure.timeout,
      'No answer from the device within $limit.',
    );
  } catch (e, st) {
    Error.throwWithStackTrace(toLocationException(e), st);
  }
}

/// Opens [open] lazily on listen and maps its errors.
Stream<T> _stream<T>(Stream<T> Function() open) {
  final Stream<T> source;
  try {
    source = open();
  } catch (e, st) {
    return Stream<T>.error(toLocationException(e), st);
  }
  return source.transform(
    StreamTransformer<T, T>.fromHandlers(
      handleError: (Object e, StackTrace st, EventSink<T> sink) =>
          sink.addError(toLocationException(e), st),
    ),
  );
}

/// Converts any error from the bridge into a [LocationException].
@visibleForTesting
LocationException toLocationException(Object error) {
  if (error is LocationException) return error;
  if (error is MissingPluginException) {
    return LocationException(
      LocationFailure.unsupportedPlatform,
      error.message,
    );
  }
  if (error is PlatformException) {
    final LocationFailure reason = LocationFailure.fromCode(error.code);
    // Keep the raw code visible when this version does not know it.
    final String? message = reason == LocationFailure.unknown
        ? '${error.code}: ${error.message}'
        : error.message;
    return LocationException(reason, message);
  }
  return LocationException(LocationFailure.unknown, error.toString());
}
