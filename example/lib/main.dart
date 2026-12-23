import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:location_coordinates/location_coordinates.dart';

void main() => runApp(const MaterialApp(home: LocationPage()));

/// Shows the permission state, a one-shot fix and a live stream of fixes.
class LocationPage extends StatefulWidget {
  const LocationPage({super.key});

  @override
  State<LocationPage> createState() => _LocationPageState();
}

class _LocationPageState extends State<LocationPage> {
  final LocationCoordinates _location = LocationCoordinates();
  LocationPermission? _permission;
  Position? _position;
  String? _error;
  StreamSubscription<Position>? _subscription;

  @override
  void initState() {
    super.initState();
    unawaited(_run(() async => _permission = await _location.checkPermission()));
  }

  @override
  void dispose() {
    unawaited(_subscription?.cancel());
    super.dispose();
  }

  /// Runs [action], then shows its result or its error.
  Future<void> _run(Future<void> Function() action) async {
    try {
      await action();
      _error = null;
    } on LocationException catch (e) {
      _error = e.toString();
    }
    if (mounted) setState(() {});
  }

  Future<void> _toggleStream() async {
    final StreamSubscription<Position>? current = _subscription;
    if (current != null) {
      await current.cancel();
      setState(() => _subscription = null);
      return;
    }
    setState(() {
      _subscription = _location.getPositionStream(distanceFilterM: 5).listen((Position p) => setState(() => _position = p), onError: (Object e) => setState(() => _error = e.toString()));
    });
  }

  @override
  Widget build(BuildContext context) {
    final Position? p = _position;
    return Scaffold(
      appBar: AppBar(title: const Text('location_coordinates')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: <Widget>[
          Text('Permission: ${_permission?.name ?? '…'}'),
          if (p != null) ...<Widget>[
            Text('Latitude: ${p.latitude}'),
            Text('Longitude: ${p.longitude}'),
            Text('Accuracy: ${p.accuracyM.toStringAsFixed(1)} m'),
            Text('Altitude: ${p.altitudeM?.toStringAsFixed(1) ?? '-'} m'),
            Text('Speed: ${p.speedMps?.toStringAsFixed(1) ?? '-'} m/s'),
            Text('Heading: ${p.headingDeg?.toStringAsFixed(0) ?? '-'}°'),
            Text('Time: ${p.timestamp.toLocal()}  Mocked: ${p.isMocked}'),
          ],
          if (_error != null) Text(_error!, style: const TextStyle(color: Colors.red)),
          const SizedBox(height: 16),
          FilledButton(onPressed: () => _run(() async => _permission = await _location.requestPermission()), child: const Text('Request permission')),
          FilledButton(onPressed: () => _run(() async => _position = await _location.getCurrentPosition()), child: const Text('Get current position')),
          FilledButton(onPressed: () => _run(() async => _position = await _location.getLastKnownPosition()), child: const Text('Get last known position')),
          FilledButton(onPressed: _toggleStream, child: Text(_subscription == null ? 'Start stream' : 'Stop stream')),
          OutlinedButton(onPressed: _location.openAppSettings, child: const Text('Open app settings')),
        ],
      ),
    );
  }
}
