import 'dart:async';
import 'dart:math' as math;

import 'package:locate_now/locate_now.dart';
import 'package:material_ui/material_ui.dart';

import 'common.dart';

/// Navigation / AR: where the device points, with a calibration hint.
class CompassPage extends StatefulWidget {
  const CompassPage({super.key});

  @override
  State<CompassPage> createState() => _CompassPageState();
}

class _CompassPageState extends State<CompassPage> {
  final LocateNow _location = LocateNow();
  StreamSubscription<Heading>? _sub;
  Heading? _heading;
  String? _message;

  @override
  void initState() {
    super.initState();
    _sub = _location
        .getHeadingStream(filterDeg: 2)
        .listen(
          (Heading h) => setState(() => _heading = h),
          onError: (Object e) => setState(() => _message = explain(e)),
        );
  }

  @override
  void dispose() {
    unawaited(_sub?.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final Heading? h = _heading;
    final double degrees = h?.trueHeadingDeg ?? h?.magneticHeadingDeg ?? 0;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: <Widget>[
        ErrorText(_message),
        Center(
          child: Transform.rotate(
            angle: -degrees * math.pi / 180,
            child: const Icon(Icons.navigation, size: 160),
          ),
        ),
        Center(
          child: Text(
            h == null ? 'Waiting for the compass…' : '${degrees.round()}°',
            style: Theme.of(context).textTheme.displaySmall,
          ),
        ),
        if (h != null)
          Center(
            child: Text(
              h.trueHeadingDeg == null ? 'Magnetic north' : 'True north',
            ),
          ),
        if (h != null && h.needsCalibration)
          const Center(
            child: Text('Move the phone in a figure 8 to calibrate'),
          ),
      ],
    );
  }
}
