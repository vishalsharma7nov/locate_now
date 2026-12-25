import 'dart:async';

import 'messages.g.dart';

/// Shares one native status subscription between all Dart listeners, so many
/// widgets watching `statusChanges` use one of the eight native request slots.
///
/// The native stream opens with the first listener and closes with the last.
/// A listener that joins late receives the latest status at once.
class StatusHub {
  /// Creates a hub that opens [open] when the first listener arrives.
  StatusHub(this._open);

  final Stream<LocationStatus> Function() _open;
  final Set<MultiStreamController<LocationStatus>> _listeners =
      <MultiStreamController<LocationStatus>>{};
  // ignore: cancel_subscriptions, cancelled in _remove() when the last listener leaves.
  StreamSubscription<LocationStatus>? _native;
  LocationStatus? _latest;

  /// Number of Dart listeners; for tests.
  int get listenerCount => _listeners.length;

  /// A stream that joins the shared native subscription on listen.
  Stream<LocationStatus> stream() =>
      Stream<LocationStatus>.multi(_add, isBroadcast: false);

  void _add(MultiStreamController<LocationStatus> controller) {
    _listeners.add(controller);
    controller.onCancel = () => _remove(controller);
    final LocationStatus? latest = _latest;
    if (latest != null) controller.addSync(latest);
    _native ??= _open().listen(_onStatus, onError: _onError, onDone: _onDone);
  }

  void _remove(MultiStreamController<LocationStatus> controller) {
    _listeners.remove(controller);
    if (_listeners.isNotEmpty) return;
    final StreamSubscription<LocationStatus>? native = _native;
    _native = null;
    _latest = null;
    // Errors from cancelling are reported by the native stream itself.
    unawaited(native?.cancel());
  }

  void _onStatus(LocationStatus status) {
    _latest = status;
    for (final MultiStreamController<LocationStatus> c in _listeners.toList()) {
      c.addSync(status);
    }
  }

  void _onError(Object error, StackTrace stack) {
    for (final MultiStreamController<LocationStatus> c in _listeners.toList()) {
      c.addErrorSync(error, stack);
    }
  }

  void _onDone() {
    final List<MultiStreamController<LocationStatus>> all = _listeners.toList();
    _listeners.clear();
    _native = null;
    _latest = null;
    for (final MultiStreamController<LocationStatus> c in all) {
      unawaited(c.close());
    }
  }
}
