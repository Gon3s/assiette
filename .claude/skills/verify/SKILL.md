---
name: verify
description: Check the real rendering of the app's screens (assiette) from PNG captures, without an Android device. Use whenever a screen, widget, theme or user-facing string changes, or when the user asks to see or check a screen.
---

# Verify the rendering

The analyzer and the tests pass even when a label is cut off. Only a capture
that someone has looked at shows it. This skill adds to `pre-commit-gate`
(code generation, analyzer, tests) and does not replace it.

## 1. Capture

Use the Flutter version pinned by the CI (see `AGENTS.md`). From the root:

```bash
flutter pub get --enforce-lockfile
flutter test --no-pub tool/capture_ui_test.dart
```

During development, capture only the screens you changed:

```bash
flutter test --no-pub --dart-define=SCREENS=day,settings tool/capture_ui_test.dart
```

- Runs the real app and its router on an in-memory database filled with
  fictional data. It never reads a real journal, Google Drive or the location.
- Writes `build/captures/<screen>-<variant>.png` (ignored by git), plus
  `-bottom` once scrolled to the end. `--dart-define=OUT=<folder>` changes the
  folder.
- Variants: `fr` and `en` (412×915), `fr-large-text` (360×640, text ×2).
- Needs network access to download the Rubik font. Nothing else is fetched.
- Not run by `flutter test` nor by the CI.

The command fails on a layout overflow, an exception, an unexpected redirect or
a screen still loading.

Known failure: `migraine-stats-fr-large-text` overflows, because the statistic
tiles have a fixed height. Any other failure comes from your change. Remove this
note once the tiles are fixed.

## 2. Read the captures

Open every capture of the screens you changed, in the three variants. Look for:

- text cut off, faded out or broken in the middle of a word;
- overlapping blocks, or a button hidden behind another;
- a French text on an English screen (the food tags, the favorite and the
  medication are sample data: they stay in French);
- squares instead of letters or icons.

## 3. New screen

Add its route to `_screens` in `tool/capture_ui_test.dart`, and sample data to
`_seedJournal` if it needs some.

## 4. Not covered

Say so in your report, and ask the user to check on a device when the change
touches one of these: notifications, permissions, location, Android shortcuts,
Google sign-in and Drive, sharing, the generated PDF, dialogs and bottom sheets,
animations, the on-screen keyboard.
