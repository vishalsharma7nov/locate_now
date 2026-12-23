import 'package:plugin_platform_interface/plugin_platform_interface.dart';

import 'location_coordinates_pigeon.dart';
import 'src/messages.g.dart';

/// Contract every platform implementation of this plugin must fulfil.
///
/// Arguments arrive already validated by `LocationCoordinates`.
abstract class LocationCoordinatesPlatform extends PlatformInterface {
  /// Constructs a LocationCoordinatesPlatform.
  LocationCoordinatesPlatform() : super(token: _token);

  static final Object _token = Object();

  static LocationCoordinatesPlatform _instance = PigeonLocationCoordinates();

  /// The instance of [LocationCoordinatesPlatform] to use.
  ///
  /// Defaults to [PigeonLocationCoordinates].
  static LocationCoordinatesPlatform get instance => _instance;

  /// Platform-specific implementations should set this with their own
  /// platform-specific class that extends [LocationCoordinatesPlatform] when
  /// they register themselves.
  static set instance(LocationCoordinatesPlatform instance) {
    PlatformInterface.verifyToken(instance, _token);
    _instance = instance;
  }

  /// See `LocationCoordinates.checkPermission`.
  Future<LocationPermission> checkPermission();

  /// See `LocationCoordinates.requestPermission`.
  Future<LocationPermission> requestPermission({required bool always});

  /// See `LocationCoordinates.isLocationServiceEnabled`.
  Future<bool> isLocationServiceEnabled();

  /// See `LocationCoordinates.getLastKnownPosition`.
  Future<Position?> getLastKnownPosition();

  /// See `LocationCoordinates.getCurrentPosition`.
  Future<Position?> getCurrentPosition(
    LocationAccuracy accuracy,
    Duration timeout,
  );

  /// See `LocationCoordinates.getPositionStream`.
  Stream<Position> getPositionStream(
    LocationAccuracy accuracy,
    double distanceFilterM,
    Duration interval,
  );

  /// See `LocationCoordinates.openAppSettings`.
  Future<bool> openAppSettings();

  /// See `LocationCoordinates.openLocationSettings`.
  Future<bool> openLocationSettings();
}
