import 'package:locate_now/locate_now.dart';
import 'package:material_ui/material_ui.dart';

/// Turns any error into a sentence with the next step.
String explain(Object error) {
  if (error is! LocationException) return error.toString();
  final String next = switch (error.reason.recovery) {
    LocationRecovery.requestPermission => 'Tap "Allow location".',
    LocationRecovery.openAppSettings => 'Allow location in App settings.',
    LocationRecovery.enableLocationService => 'Tap "Turn on location".',
    LocationRecovery.fixAppConfiguration => 'Developer: ${error.message}',
    LocationRecovery.reduceUsage => 'Remove an old geofence first.',
    LocationRecovery.retry => 'Try again.',
    LocationRecovery.none => 'Not available on this device.',
  };
  return '${error.reason.name}: $next';
}

/// Red error text, or nothing.
class ErrorText extends StatelessWidget {
  const ErrorText(this.message, {super.key});

  final String? message;

  @override
  Widget build(BuildContext context) {
    final String? m = message;
    if (m == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Text(
        m,
        style: TextStyle(color: Theme.of(context).colorScheme.error),
      ),
    );
  }
}

/// Everything that decides whether location works, with the reason it does not.
class StatusCard extends StatelessWidget {
  const StatusCard({required this.status, super.key});

  final LocationStatus status;

  @override
  Widget build(BuildContext context) {
    final LocationFailure? blocker = status.blocker;
    final String precision = status.permission.isGranted
        ? (status.precise ? ' (precise)' : ' (approximate)')
        : '';
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              blocker == null ? 'Ready' : 'Blocked: ${blocker.name}',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            Text('Permission: ${status.permission.name}$precision'),
            Text('Location switch: ${status.serviceEnabled ? 'on' : 'off'}'),
            if (status.batteryOptimized)
              const Text('Battery saving may stop background tracking'),
            if (!status.notificationsAllowed)
              const Text('Notifications off: tracking notice is hidden'),
          ],
        ),
      ),
    );
  }
}

/// The main values of a fix.
class PositionCard extends StatelessWidget {
  const PositionCard({required this.position, super.key});

  final Position position;

  @override
  Widget build(BuildContext context) {
    final Position p = position;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              '${p.latitude.toStringAsFixed(6)}, ${p.longitude.toStringAsFixed(6)}',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            Text(
              '±${p.accuracyM.toStringAsFixed(1)} m · ${p.source.name} · '
              'age ${p.age.inMilliseconds} ms',
            ),
            Text(
              'Altitude ${p.altitudeM?.toStringAsFixed(1) ?? '-'} m · '
              'speed ${p.speedMps?.toStringAsFixed(1) ?? '-'} m/s',
            ),
            if (p.isMocked) const Text('Mock location'),
          ],
        ),
      ),
    );
  }
}
