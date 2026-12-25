# Security policy

## Supported versions

Security fixes go into the latest minor release (currently 0.3.x).

## Reporting a problem

Please **do not open a public issue**. Report it privately through GitHub:
[Security → Report a vulnerability](https://github.com/vishalsharma7nov/locate_now/security/advisories/new).

Include the package version, the platform, what an attacker can do and the
steps to reproduce. Never include real coordinates; replace them with made-up ones.

You will get an answer within 7 days. A fix and an advisory are published
together; reporters are credited unless they ask not to be.

## What counts

Examples: location returned without the user's permission, location data
written to logs, backups or other apps, a crash an untrusted input can cause,
or a broken permission check. Platform behaviour (for example how Android
treats a force-stopped app) is not a vulnerability in this package.

## How the package protects location data

- Coordinates never leave the device through this package; it has no network code.
- Native logs (`setDebugLogging`) never include coordinates.
- Background events are stored in app-private storage excluded from backups
  (Android `noBackupFilesDir`; Apple Application Support with
  `isExcludedFromBackup` and file protection), capped at 1000 events.
- The privacy manifest (`PrivacyInfo.xcprivacy`) declares no tracking and no
  collected data. Your app must still declare the location it collects.
