# Store compliance for apps using locate_now

Checked against the official pages on 2026-12-24. Policies change; re-check
before each release. You are responsible for the libraries in your app
(Google: "Confirm that any third-party SDKs or libraries that you use comply
with our policies").

## What the plugin does for you

| Rule | How the plugin follows it |
|---|---|
| Play Minimum Scope: precise location only when needed | Declares no permissions; asks only for what your manifest declares; approximate-only apps work. |
| Play background location review | Never declares `ACCESS_BACKGROUND_LOCATION` or the foreground service; you opt in. |
| Play: location data never sold, not for ads alone | Sends nothing off the device. |
| Play: geofencing must not use a foreground service | Geofences use the Geofence API (`GeofencingClient`) and a broadcast receiver, no service. |
| Play: a location foreground service must be stoppable | `notificationStopLabel` adds a Stop action; `stopBackgroundTracking()` ends it at once. |
| Play / Apple: keep stored location data minimal | Background events are capped at 1000, kept in app-private storage excluded from backups, and removed once your handler takes them. |
| Apple 5.1.1(ii): purpose strings | Fails with `missingPermissionDeclaration` when a key is missing, instead of iOS silently ignoring the request. |
| Apple privacy manifest | Ships `PrivacyInfo.xcprivacy`: no tracking, no collected data (nothing leaves the device), no required-reason APIs. |
| Play target API 36 (since 2026-08-31) | Compiles against API 36. Flutter 3.50 apps target 36 by default. |
| Apple: Xcode 26 / iOS 26 SDK (since 2026-04-28), iOS 13+ target (since 2026-09-09) | Builds with Xcode 26+; needs iOS 15. |

## Google Play: what you must do

**Precise location (`ACCESS_FINE_LOCATION`).** All apps that request it must
complete the location declaration in Play Console. The form opens December 2026,
and **compliance is mandatory from 2027-01-27**, with a 60-day self-extension.
Precise location must serve a core, ongoing feature. Use approximate location
when the feature does not strictly need precision (local news, store locator,
regional settings).

**Android 17 location button.** Apps targeting API 37+ whose features only need
location once (search nearby, one-time sharing, address picker) must use the
system location button. It grants one session of precise location, foreground
only. Use the companion package
[`locate_now_button`](../packages/locate_now_button/) (it
needs compileSdk 37 and wraps the Jetpack library `androidx.core.locationbutton:locationbutton`,
still alpha). Declare fine location only for the button with
`android:usesPermissionFlags="onlyForLocationButton"`; `LocationStatus.locationButtonOnly`
then reports it and the plugin never asks for fine location itself.

**Background location (`ACCESS_BACKGROUND_LOCATION`).** Allowed only for a core
feature with real benefit (safety, health, fitness and similar). You need:
- a declaration describing **one** feature;
- a video of 30 seconds or less showing the in-app disclosure, the runtime
  prompt and the feature working in the background;
- a **prominent in-app disclosure**, shown before the permission prompt, in normal
  app flow, not only in the privacy policy. It must say "location" and one of
  "background" / "when the app is closed" / "always in use" / "when the app is
  not in use". Recommended wording: *"[App] collects location data to enable
  [feature], [feature], and [feature] even when the app is closed or not in use."*
  Add "used to support ads" if ads use it.
- a privacy policy covering location, linked in the app and on the store listing.

**Foreground service of type `location`** (`background: true`). Declare it on
Play Console → App content. It must start from a user action and stop as soon
as the task ends: cancel the stream. Geofencing is no longer an approved
foreground-service use (announced 2026-04-15); use the Geofence API.

**Geofences.** They need `ACCESS_BACKGROUND_LOCATION`, so the background
location declaration, disclosure and video above apply. `RECEIVE_BOOT_COMPLETED`
only re-registers your geofences after a reboot; it needs no declaration.

**Data safety form.** Declare "Location: approximate / precise" as collected
only if *your* app sends it off the device.

## Apple App Store: what you must do

- **5.1.5:** use location only when directly relevant to your features; explain
  why in the app and in the purpose string.
- **5.1.1(iii)/(iv):** request only what the feature needs ("while in use" by
  default), and **offer manual address entry when the user declines**. The
  example app shows this.
- **5.1.2(i):** do not require location to use the app or unlock content.
- **2.5.4:** `UIBackgroundModes` `location` only for real background location
  features. Geofences and significant changes need "Always": ask only after the
  user turns on the feature, with your own explanation first.
- **macOS:** add `NSLocationUsageDescription` and the
  `com.apple.security.personal-information.location` entitlement; Mac App Store
  review applies the same location rules.
- **Privacy label:** declare location as collected only if your app sends it
  off the device.

## Sources

- [Play: Minimum Scope and the location button](https://support.google.com/googleplay/android-developer/answer/17033915?hl=en)
- [Play: policy announcement, 2026-04-15](https://support.google.com/googleplay/android-developer/answer/16926792?hl=en)
- [Play: background location](https://support.google.com/googleplay/android-developer/answer/9799150?hl=en)
- [Play: target API level](https://support.google.com/googleplay/android-developer/answer/11926878)
- [Play: foreground service requirements](https://support.google.com/googleplay/android-developer/answer/13392821?hl=en)
- [Android: location button](https://developer.android.com/guide/topics/permissions/private-alternatives/location-button)
- [Apple: App Review Guidelines](https://developer.apple.com/app-store/review/guidelines/)
- [Apple: third-party SDK requirements](https://developer.apple.com/support/third-party-SDK-requirements/)
- [Apple: upcoming requirements](https://developer.apple.com/news/upcoming-requirements/)
