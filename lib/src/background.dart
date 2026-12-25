import 'dart:async';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../locate_now_platform_interface.dart';
import 'exceptions.dart';
import 'messages.g.dart';

/// Handles saved background events (fixes from background tracking and
/// geofence transitions), oldest first. Must be a top-level or static function.
typedef BackgroundEventHandler = Future<void> Function(
  List<BackgroundEvent> events,
);

/// Events taken from native storage per batch.
const int _batchSize = 100;

/// Batches handled per signal before waiting for the next one (1000 events,
/// the most native code keeps).
const int _maxBatchesPerSignal = 10;

_Delivery? _delivery;

/// Saves the handles natively and starts handling events in this isolate.
Future<void> registerHandler(
  BackgroundEventHandler handler,
  void Function(LocationException) report,
) async {
  if (kIsWeb) {
    throw const LocationException(
      LocationFailure.unsupportedPlatform,
      'Background events are not available on web.',
    );
  }
  final CallbackHandle? handlerHandle = PluginUtilities.getCallbackHandle(
    handler,
  );
  if (handlerHandle == null) {
    throw ArgumentError.value(
      handler,
      'handler',
      'must be a top-level or static function',
    );
  }
  final CallbackHandle? dispatcher = PluginUtilities.getCallbackHandle(
    locateNowBackgroundMain,
  );
  // A top-level function always has a handle; null means a broken build.
  assert(dispatcher != null, 'background entry point has no callback handle');
  await LocateNowPlatform.instance.setBackgroundHandles(
    dispatcher?.toRawHandle() ?? 0,
    handlerHandle.toRawHandle(),
  );
  await _delivery?.stop();
  _delivery = _Delivery(handler, report, background: false)..start();
}

/// Stops handling and clears the saved handles.
Future<void> clearHandler() async {
  await _delivery?.stop();
  _delivery = null;
  await LocateNowPlatform.instance.setBackgroundHandles(0, 0);
}

/// Entry point of the Android background engine (no UI). Looks up the app's
/// handler and handles saved events; stays alive while tracking runs.
@pragma('vm:entry-point')
Future<void> locateNowBackgroundMain() async {
  WidgetsFlutterBinding.ensureInitialized();
  DartPluginRegistrant.ensureInitialized();
  final LocateNowPlatform platform = LocateNowPlatform.instance;
  final int raw = await platform.getHandlerHandle();
  final Function? callback = raw == 0
      ? null
      : PluginUtilities.getCallbackFromHandle(
          CallbackHandle.fromRawHandle(raw),
        );
  if (callback is! BackgroundEventHandler) {
    debugPrint('LocateNow: no background handler; events stay saved');
    await platform.backgroundHandled();
    return;
  }
  _Delivery(callback, (LocationException e) {
    debugPrint('LocateNow background: $e');
  }, background: true).start();
}

/// Listens for "events waiting" signals and hands events to the handler,
/// one batch at a time.
class _Delivery {
  _Delivery(this.handler, this.report, {required this.background});

  final BackgroundEventHandler handler;
  final void Function(LocationException) report;

  /// In the background engine: tells native code after each drain, so it can
  /// stop the engine when nothing else needs it.
  final bool background;

  StreamSubscription<int>? _signals;
  bool _draining = false;
  bool _again = false;

  void start() {
    _signals = LocateNowPlatform.instance.backgroundEventSignals().listen(
      (_) => unawaited(_drain()),
      onError: (Object e) {
        if (e is LocationException) report(e);
      },
    );
    // Events saved while no listener was attached.
    unawaited(_drain());
  }

  Future<void> stop() async {
    await _signals?.cancel();
    _signals = null;
  }

  Future<void> _drain() async {
    if (_draining) {
      _again = true;
      return;
    }
    _draining = true;
    try {
      for (int round = 0; round < _maxBatchesPerSignal; round++) {
        _again = false;
        final bool more = await _handleBatch();
        if (!more && !_again) break;
      }
    } finally {
      _draining = false;
    }
    if (background) {
      await LocateNowPlatform.instance.backgroundHandled().catchError(
        (Object e) => debugPrint('LocateNow: $e'),
      );
    }
  }

  /// Handles one batch; true when it was full, so more may be waiting.
  Future<bool> _handleBatch() async {
    final List<BackgroundEvent> events;
    try {
      events = await LocateNowPlatform.instance.takeBackgroundEvents(
        _batchSize,
      );
    } on LocationException catch (e) {
      report(e);
      return false;
    }
    if (events.isEmpty) return false;
    try {
      await handler(events);
    } catch (e) {
      report(
        LocationException(
          LocationFailure.unknown,
          'Background handler threw (${events.length} events skipped): $e',
        ),
      );
    }
    return events.length == _batchSize;
  }
}
