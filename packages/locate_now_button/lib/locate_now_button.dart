/// Android 17's system location button as a Flutter widget.
///
/// One tap on the system-drawn button grants precise location for the current
/// session, without a permission dialog. Google Play requires it, from target
/// API 37, for features that need location only once (search nearby, share my
/// location, address pickers). On Android 16 and older the Jetpack library
/// shows a look-alike button that opens the normal permission dialog.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// The text on the button. The system draws it, translated.
enum LocationButtonText {
  /// Icon only.
  none,

  /// "Precise location".
  preciseLocation,

  /// "Use precise location" (default).
  usePreciseLocation,

  /// "Share precise location".
  sharePreciseLocation,

  /// "Near my precise location".
  nearMyPreciseLocation,

  /// "Near your precise location".
  nearYourPreciseLocation,
}

/// The platform view type registered by the Android plugin.
const String locationButtonViewType = 'locate_now_button/view';

/// Prefix of the per-button channel; the view id is appended.
const String locationButtonChannelPrefix = 'locate_now_button/view_';

/// Height used when the parent does not constrain it, in logical pixels.
const double defaultLocationButtonHeight = 48;

/// The system location button.
///
/// Needs, in the app:
/// - `MainActivity` extending `FlutterFragmentActivity` (the button reports its
///   result through the activity-result API); otherwise [onError] is called;
/// - `compileSdk = 37` (Android Gradle Plugin 9.1 or later);
/// - `<uses-permission android:name="android.permission.ACCESS_FINE_LOCATION"
///   android:usesPermissionFlags="onlyForLocationButton" />` when fine
///   location is used only through this button.
///
/// On platforms other than Android, [fallback] is shown instead (nothing when
/// null), for example a normal button that calls
/// `LocateNow().requestPermission()`.
class LocationButton extends StatefulWidget {
  /// Creates a location button. Colors are ARGB; sizes are logical pixels.
  const LocationButton({
    required this.onResult,
    this.onError,
    this.text = LocationButtonText.usePreciseLocation,
    this.backgroundColor,
    this.textColor,
    this.iconTint,
    this.strokeColor,
    this.strokeWidth,
    this.cornerRadius,
    this.height = defaultLocationButtonHeight,
    this.fallback,
    super.key,
  }) : assert(height > 0, 'height must be positive'),
       assert(
         strokeWidth == null || strokeWidth >= 0,
         'strokeWidth must not be negative',
       ),
       assert(
         cornerRadius == null || cornerRadius >= 0,
         'cornerRadius must not be negative',
       );

  /// Called after the user tapped the button: true when precise location is
  /// now granted for this session. Then get a fix with locate_now.
  final ValueChanged<bool> onResult;

  /// Called when the button cannot work (for example the activity is not a
  /// `FlutterFragmentActivity`), with a message for the developer.
  final ValueChanged<String>? onError;

  /// The text on the button; [LocationButtonText.usePreciseLocation] by default.
  final LocationButtonText text;

  /// Button colors; the system default when null. The system keeps text and
  /// background readable, so it may adjust colors that contrast too little.
  final Color? backgroundColor, textColor, iconTint, strokeColor;

  /// Border width and corner radius in logical pixels; system defaults when null.
  final double? strokeWidth, cornerRadius;

  /// Height of the button, 48 by default.
  final double height;

  /// Shown on platforms other than Android.
  final Widget? fallback;

  @override
  State<LocationButton> createState() => _LocationButtonState();
}

class _LocationButtonState extends State<LocationButton> {
  MethodChannel? _channel;

  bool get _onAndroid =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  @override
  void dispose() {
    _channel?.setMethodCallHandler(null);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_onAndroid) return widget.fallback ?? const SizedBox.shrink();
    return SizedBox(
      height: widget.height,
      child: PlatformViewLink(
        viewType: locationButtonViewType,
        surfaceFactory: (BuildContext context, PlatformViewController c) =>
            AndroidViewSurface(
              controller: c as AndroidViewController,
              gestureRecognizers:
                  const <Factory<OneSequenceGestureRecognizer>>{},
              hitTestBehavior: PlatformViewHitTestBehavior.opaque,
            ),
        onCreatePlatformView: _create,
      ),
    );
  }

  /// Hybrid composition: the button is a real Android view, which it needs to
  /// draw the system's secure surface.
  PlatformViewController _create(PlatformViewCreationParams params) {
    _channel?.setMethodCallHandler(null);
    _channel = MethodChannel('$locationButtonChannelPrefix${params.id}')
      ..setMethodCallHandler(_onCall);
    return PlatformViewsService.initExpensiveAndroidView(
        id: params.id,
        viewType: locationButtonViewType,
        layoutDirection: Directionality.maybeOf(context) ?? TextDirection.ltr,
        creationParams: creationParams(widget),
        creationParamsCodec: const StandardMessageCodec(),
        onFocus: () => params.onFocusChanged(true),
      )
      ..addOnPlatformViewCreatedListener(params.onPlatformViewCreated)
      ..create();
  }

  Future<void> _onCall(MethodCall call) async {
    if (!mounted) return;
    dispatchButtonCall(call, widget.onResult, widget.onError);
  }
}

/// Native → Dart: delivers the permission result or an error.
@visibleForTesting
void dispatchButtonCall(
  MethodCall call,
  ValueChanged<bool> onResult,
  ValueChanged<String>? onError,
) {
  switch (call.method) {
    case 'onPermissionResult':
      onResult(call.arguments == true);
    case 'onError':
      final Object? message = call.arguments;
      onError?.call(message is String ? message : 'Unknown error');
    default:
      debugPrint('LocationButton: unknown call ${call.method}');
  }
}

/// The values sent to Android when a button is created.
@visibleForTesting
Map<String, Object?> creationParams(LocationButton b) => <String, Object?>{
  'textType': b.text.index,
  'backgroundColor': b.backgroundColor?.toARGB32(),
  'textColor': b.textColor?.toARGB32(),
  'iconTint': b.iconTint?.toARGB32(),
  'strokeColor': b.strokeColor?.toARGB32(),
  'strokeWidth': b.strokeWidth,
  'cornerRadius': b.cornerRadius,
};
