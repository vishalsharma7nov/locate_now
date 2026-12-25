import 'package:locate_now/locate_now.dart';
import 'package:locate_now_button/locate_now_button.dart';
import 'package:material_ui/material_ui.dart';

void main() => runApp(const MaterialApp(home: NearMePage()));

/// "Search near me": precise location for this session from one tap on the
/// system location button, then one fix from locate_now.
class NearMePage extends StatefulWidget {
  const NearMePage({super.key});

  @override
  State<NearMePage> createState() => _NearMePageState();
}

class _NearMePageState extends State<NearMePage> {
  final LocateNow _location = LocateNow();
  String _text = 'Tap the button to search near you.';

  /// Set when the system button cannot work here; the normal dialog is used instead.
  String? _buttonError;

  Future<void> _onResult(bool granted) async {
    if (!granted) {
      setState(() => _text = 'Location not shared. Enter an address instead.');
      return;
    }
    try {
      final Position p = await _location.getCurrentPosition();
      if (!mounted) return;
      setState(
        () => _text =
            'Near ${p.latitude.toStringAsFixed(4)}, '
            '${p.longitude.toStringAsFixed(4)} (±${p.accuracyM.round()} m)',
      );
    } on LocationException catch (e) {
      if (mounted) setState(() => _text = 'No fix: ${e.reason.name}');
    }
  }

  /// The usual permission dialog, for platforms or devices without the system button.
  Widget _askNormally() => FilledButton(
    onPressed: () async =>
        _onResult((await _location.requestPermission()).isGranted),
    child: const Text('Use my location'),
  );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Location button')),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            if (_buttonError == null)
              LocationButton(
                text: LocationButtonText.nearMyPreciseLocation,
                onResult: _onResult,
                onError: (String m) => setState(() => _buttonError = m),
                // Not Android: ask the normal way.
                fallback: _askNormally(),
              )
            else
              _askNormally(),
            const SizedBox(height: 16),
            Text(_text),
          ],
        ),
      ),
    );
  }
}
