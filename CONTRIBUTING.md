# Contributing

Thanks for helping! Bug reports, docs fixes and pull requests are all welcome.

## Before you start

- For a new feature or an API change, open an issue first so we can agree on the API.
- Security problems: see [SECURITY.md](SECURITY.md), never a public issue.

## Setup

- Flutter **3.50.4** (pinned in `.fvmrc`; with [fvm](https://fvm.app): `fvm install`).
- Android: JDK 17, Android SDK 36. Apple: Xcode 16 or later.

```sh
fvm flutter pub get && (cd example && fvm flutter pub get)
```

## The rules for every change

1. **Test first.** Write the failing test, then the code. Dart tests live in
   `test/`, Kotlin in `android/src/test/`, Swift in `example/ios/RunnerTests/`,
   device tests in `example/integration_test/`.
2. **Run every check** (format, analyzer, Dart tests with a 90 % coverage gate,
   Kotlin and Swift tests, generated-code drift):
   ```sh
   tool/check.sh <ios-simulator-id>   # xcrun simctl list devices available
   ```
3. **Zero warnings.** The analyzer must be clean; Kotlin compiles with warnings as errors.
4. **Safe code.** Bounded loops and timeouts (named constants), short functions,
   asserts on inputs, every error handled or reported, never logs coordinates.
5. **Docs in the same change.** Dartdoc for public API, README and `doc/` guides,
   and a CHANGELOG entry. Mark breaking changes and show the old and new usage.

## Changing the native bridge

The Dart ↔ native API is defined once in `pigeon/messages.dart`. After editing it:

```sh
tool/regenerate.sh     # Pigeon, Kotlin compile, JNIgen, dart format
```

Commit the generated files (`lib/src/*.g.dart`, `*.g.kt`, `*.g.swift`); `tool/check.sh`
fails when they are stale. Pigeon and JNIgen are pinned to exact versions on purpose.

## Testing on devices

See [example/README.md](example/README.md) for granting permissions on
emulators and simulators and for running the integration tests.

## Pull requests

Keep them small and focused, fill in the template, and run `tool/check.sh` before
opening one: the repository has no CI, so this is the only check.
By contributing you agree that your work is released under the
[BSD-3-Clause license](LICENSE).

## Releasing (maintainers)

1. Bump `version` in `pubspec.yaml` and add the CHANGELOG entry.
2. Run `tool/check.sh <ios-simulator-id>`; every step must pass.
3. Merge to `main`, then push a tag `vX.Y.Z` that matches the version.
4. To publish to pub.dev, run `fvm flutter pub publish --dry-run`, then
   `fvm flutter pub publish` (nothing publishes automatically).
