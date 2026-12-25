import 'dart:async';

import 'package:locate_now/locate_now.dart';
import 'package:material_ui/material_ui.dart';

import 'common.dart';

/// Store finder / "near me" search: one fix when needed, with every
/// permission step, and a typed address when location is not allowed.
class NearbyPage extends StatefulWidget {
  const NearbyPage({super.key});

  @override
  State<NearbyPage> createState() => _NearbyPageState();
}

class _NearbyPageState extends State<NearbyPage> {
  final LocateNow _location = LocateNow();
  final TextEditingController _address = TextEditingController();
  StreamSubscription<LocationStatus>? _statusSub;
  LocationStatus? _status;
  Position? _position;
  String? _message;

  @override
  void initState() {
    super.initState();
    _statusSub = _location.statusChanges.listen(
      (LocationStatus s) => setState(() => _status = s),
      onError: (Object e) => setState(() => _message = explain(e)),
    );
  }

  @override
  void dispose() {
    unawaited(_statusSub?.cancel());
    _address.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    try {
      await action();
      if (mounted) setState(() => _message = null);
    } on LocationException catch (e) {
      if (mounted) setState(() => _message = explain(e));
    }
  }

  Future<void> _findMe() => _run(() async {
    // A fix up to 30 s old is fine for "near me"; wait for 50 m accuracy.
    // (balanced would save battery but needs Wi-Fi or cell; emulators have neither.)
    final Position p = await _location.getCurrentPosition(
      accuracy: LocationAccuracy.high,
      maxAge: const Duration(seconds: 30),
      desiredAccuracyM: 50,
    );
    if (mounted) setState(() => _position = p);
  });

  @override
  Widget build(BuildContext context) {
    final LocationStatus? s = _status;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: <Widget>[
        if (s != null) StatusCard(status: s),
        if (_position != null) PositionCard(position: _position!),
        ErrorText(_message),
        Wrap(spacing: 8, runSpacing: 8, children: _actions(s)),
        // Apple 5.1.1(iv): offer manual entry when the user declines location.
        if (s != null && !s.permission.isGranted)
          Padding(
            padding: const EdgeInsets.only(top: 16),
            child: TextField(
              controller: _address,
              decoration: const InputDecoration(
                labelText: 'Or enter your address',
                border: OutlineInputBorder(),
              ),
            ),
          ),
      ],
    );
  }

  List<Widget> _actions(LocationStatus? s) => <Widget>[
    if (s == null || !s.permission.isGranted)
      FilledButton(
        onPressed: () => _run(() => _location.requestPermission()),
        child: const Text('Allow location'),
      ),
    if (s != null && s.permission.isGranted && !s.precise)
      OutlinedButton(
        onPressed: () =>
            _run(() => _location.requestPrecise(purposeKey: 'Navigation')),
        child: const Text('Use precise location'),
      ),
    if (s != null && !s.serviceEnabled)
      OutlinedButton(
        onPressed: () => _run(() => _location.requestServiceEnable()),
        child: const Text('Turn on location'),
      ),
    FilledButton.tonal(onPressed: _findMe, child: const Text('Find me')),
    OutlinedButton(
      onPressed: () => _run(() async {
        final Position? p = await _location.getLastKnownPosition(
          maxAge: const Duration(minutes: 2),
        );
        if (mounted) setState(() => _position = p);
      }),
      child: const Text('Last known (≤ 2 min)'),
    ),
    if (s?.permission == LocationPermission.deniedForever)
      OutlinedButton(
        onPressed: _location.openAppSettings,
        child: const Text('App settings'),
      ),
  ];
}
