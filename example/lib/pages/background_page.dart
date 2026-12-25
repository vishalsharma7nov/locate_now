import 'dart:async';

import 'package:locate_now/locate_now.dart';
import 'package:material_ui/material_ui.dart';

import 'common.dart';

/// Most recent background events seen by this isolate, for the screen.
/// (In the Android background engine this list is separate and unused.)
final ValueNotifier<List<String>> backgroundLog = ValueNotifier<List<String>>(
  <String>[],
);

/// Most lines kept in [backgroundLog].
const int _maxLogLines = 50;

/// Runs for every batch of background fixes and geofence events, also when
/// the app is closed. Top-level, as `registerBackgroundHandler` requires.
/// A real app would upload or save them here.
@pragma('vm:entry-point')
Future<void> onBackgroundEvents(List<BackgroundEvent> events) async {
  final List<String> lines = events.map((BackgroundEvent e) {
    final GeofenceEvent? g = e.geofence;
    if (g != null) return 'Geofence ${g.geofenceId}: ${g.transition.name}';
    final LocationFailure? stopped = e.trackingStopped;
    if (stopped != null) return 'Tracking stopped: ${stopped.name}';
    final Position? p = e.position;
    if (p == null) return 'Unknown event';
    return 'Fix ±${p.accuracyM.round()} m at ${p.timestamp.toLocal()}';
  }).toList();
  debugPrint('Background events: ${lines.join('; ')}');
  final List<String> all = <String>[...lines.reversed, ...backgroundLog.value];
  backgroundLog.value = all.take(_maxLogLines).toList();
}

/// Delivery / field team / attendance: tracking that survives closing the
/// app, and geofences around a place.
class BackgroundPage extends StatefulWidget {
  const BackgroundPage({super.key});

  @override
  State<BackgroundPage> createState() => _BackgroundPageState();
}

class _BackgroundPageState extends State<BackgroundPage> {
  final LocateNow _location = LocateNow();
  bool _tracking = false;
  List<Geofence> _fences = <Geofence>[];
  String? _message;

  @override
  void initState() {
    super.initState();
    unawaited(_refresh());
  }

  Future<void> _refresh() => _run(() async {
    final bool tracking = await _location.isBackgroundTracking();
    final List<Geofence> fences = await _location.getGeofences();
    if (!mounted) return;
    setState(() {
      _tracking = tracking;
      _fences = fences;
    });
  });

  Future<void> _run(Future<void> Function() action) async {
    try {
      await action();
      if (mounted) setState(() => _message = null);
    } on LocationException catch (e) {
      if (mounted) setState(() => _message = explain(e));
    }
  }

  Future<void> _toggleTracking() => _run(() async {
    if (_tracking) {
      await _location.stopBackgroundTracking();
    } else {
      await _location.requestNotificationPermission();
      await _location.startBackgroundTracking(
        distanceFilterM: 20,
        interval: const Duration(seconds: 10),
        notificationTitle: 'Delivery in progress',
        notificationText: 'Sharing your location with the customer',
        notificationStopLabel: 'End delivery',
      );
    }
    await _refresh();
  });

  Future<void> _fenceHere() => _run(() async {
    final Position p = await _location.getCurrentPosition();
    await _location.addGeofence(
      Geofence(
        id: 'here',
        latitude: p.latitude,
        longitude: p.longitude,
        radiusM: 200,
        notifyOnEntry: true,
        notifyOnExit: true,
      ),
    );
    await _refresh();
  });

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: <Widget>[
        const Text(
          'These need "Allow all the time" (Android) / "Always" (iOS). '
          'Explain why in your app before asking.',
        ),
        ErrorText(_message),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: <Widget>[
            OutlinedButton(
              onPressed: () =>
                  _run(() => _location.requestPermission(always: true)),
              child: const Text('Allow all the time'),
            ),
            FilledButton(
              onPressed: _toggleTracking,
              child: Text(_tracking ? 'Stop tracking' : 'Start tracking'),
            ),
            FilledButton.tonal(
              onPressed: _fenceHere,
              child: const Text('Geofence here (200 m)'),
            ),
            if (_fences.isNotEmpty)
              OutlinedButton(
                onPressed: () => _run(() async {
                  await _location.removeGeofence('here');
                  await _refresh();
                }),
                child: const Text('Remove geofence'),
              ),
            OutlinedButton(
              onPressed: _location.openBatteryOptimizationSettings,
              child: const Text('Battery settings'),
            ),
          ],
        ),
        const SizedBox(height: 16),
        Text('Geofences: ${_fences.map((Geofence g) => g.id).join(', ')}'),
        const Divider(),
        ValueListenableBuilder<List<String>>(
          valueListenable: backgroundLog,
          builder: (BuildContext context, List<String> lines, _) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: lines.isEmpty
                ? <Widget>[const Text('No background events yet')]
                : lines.map(Text.new).toList(),
          ),
        ),
      ],
    );
  }
}
