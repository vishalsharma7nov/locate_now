import 'dart:async';

import 'package:locate_now/locate_now.dart';
import 'package:material_ui/material_ui.dart';

import 'common.dart';

/// Fitness run / live map: a filtered stream, distance travelled, and an
/// optional background notification with a Stop action.
class TrackPage extends StatefulWidget {
  const TrackPage({super.key});

  @override
  State<TrackPage> createState() => _TrackPageState();
}

class _TrackPageState extends State<TrackPage> {
  final LocateNow _location = LocateNow();
  StreamSubscription<Position>? _sub;
  Position? _last;
  double _distanceM = 0;
  int _fixes = 0;
  bool _background = false;
  LocationMode _mode = LocationMode.continuous;
  String? _message;

  @override
  void dispose() {
    unawaited(_sub?.cancel());
    super.dispose();
  }

  Future<void> _toggle() async {
    final StreamSubscription<Position>? current = _sub;
    if (current != null) {
      await current.cancel();
      setState(() => _sub = null);
      return;
    }
    setState(() {
      _message = null;
      _distanceM = 0;
      _fixes = 0;
      _last = null;
      _sub = _location
          .getPositionStream(
            distanceFilterM: 5,
            mode: _mode,
            background: _background,
            activityType: ActivityType.fitness,
            notificationTitle: 'Recording your run',
            notificationStopLabel: 'Stop',
          )
          // GPS jumps and fixes worse than 30 m would add fake distance.
          .transform(PositionFilter(maxAccuracyM: 30, maxSpeedMps: 15))
          .listen(
            _onFix,
            onError: (Object e) => setState(() {
              _message = explain(e);
              _sub = null;
            }),
            onDone: () => setState(() => _sub = null),
            cancelOnError: true,
          );
    });
  }

  void _onFix(Position p) {
    final Position? previous = _last;
    setState(() {
      if (previous != null) _distanceM += previous.distanceTo(p);
      _last = p;
      _fixes++;
    });
  }

  @override
  Widget build(BuildContext context) {
    final bool running = _sub != null;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: <Widget>[
        Text(
          '${(_distanceM / 1000).toStringAsFixed(2)} km',
          style: Theme.of(context).textTheme.displayMedium,
        ),
        Text('$_fixes fixes kept after filtering'),
        if (_last != null) PositionCard(position: _last!),
        ErrorText(_message),
        SegmentedButton<LocationMode>(
          segments: const <ButtonSegment<LocationMode>>[
            ButtonSegment<LocationMode>(
              value: LocationMode.continuous,
              label: Text('Continuous'),
            ),
            ButtonSegment<LocationMode>(
              value: LocationMode.significantChanges,
              label: Text('Low power'),
            ),
          ],
          selected: <LocationMode>{_mode},
          onSelectionChanged: running
              ? null
              : (Set<LocationMode> v) => setState(() => _mode = v.first),
        ),
        SwitchListTile(
          title: const Text('Keep tracking in the background'),
          value: _background,
          onChanged: running
              ? null
              : (bool v) => setState(() => _background = v),
        ),
        FilledButton(
          onPressed: _toggle,
          child: Text(running ? 'Stop' : 'Start run'),
        ),
      ],
    );
  }
}
