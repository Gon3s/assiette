# assiette - Project Guide

Conventions and commands for coding agents and contributors. Keep this file up
to date as the project evolves.

## Project overview

Food · symptoms · environment. Connect the dots.

- **State management:** Riverpod 3 with code generation (`@riverpod`)
- **Routing:** GoRouter, routes written by hand in `lib/routing/app_router.dart`,
  with redirect guards
- **Models:** Freezed 4 + `json_serializable`
- **Architecture:** feature-first (`data` / `domain` / `presentation`)

## Agent handover

- `AGENTS.md` is the only repository guide. `CLAUDE.md` just imports it: never
  add rules there.
- Project-specific reusable workflows live in `.agents/skills/`, with an
  identical copy in `.claude/skills/` for Claude Code. Edit both together. The
  third-party skills listed in `skills-lock.json` exist only in
  `.agents/skills/`; do not edit them.
- Session hooks live in `.codex/` and `.claude/`. They must stay portable,
  repository-local and offline. Do not install tools or modify user-level agent
  configuration from a repository hook.
- `rtk` is an optional output filter. If it is not on `PATH`, run the same
  command without the `rtk` prefix.
- The shared Git pre-commit hook lives in `.githooks/pre-commit`; configure it
  with `git config core.hooksPath .githooks` if the session hook did not run.

## Flutter toolchain

- Use the exact Flutter version pinned by the CI workflows, currently
  **3.47.8**. The reference files are
  `.github/workflows/android-debug-apk.yml` and
  `.github/workflows/android-play-internal.yml`.
- At the start of each task, read both workflow pins and check the active SDK
  with `rtk flutter --version`. Resolve any disagreement between the pins.
- If the active SDK differs, select or provision the pinned version before
  code generation, analysis, tests or builds. Use the Dart SDK bundled with
  that same Flutter installation, and ensure Git hooks resolve to it too.
- Do not substitute another patch version and merely report the gap.
  An exception requires an explicit user instruction.
- On Windows, if `PATH` selects an older SDK, use the offline project wrapper:
  `rtk powershell -NoProfile -ExecutionPolicy Bypass -File tool/flutter.ps1 --version`.
  It selects the CI-pinned SDK from `FLUTTER_ROOT`, a sibling
  `flutter-<version>` installation, or the active SDK. Pass Flutter arguments
  normally, or add `-Dart` before `run build_runner build` for matching Dart.
  The Windows Git hook uses this wrapper too; it never changes the system PATH.

## Golden rules

1. **Never hand-write generated files.** Files ending in `.g.dart` and
   `.freezed.dart` are produced by `build_runner`. Edit the source annotated
   file, then re-run the generator.
2. **Always run code generation after touching annotated files** (providers,
   Freezed models, Drift tables and DAOs). The generated
   files are committed:
   ```bash
   dart run build_runner build --delete-conflicting-outputs
   # or keep it running while you work:
   dart run build_runner watch --delete-conflicting-outputs
   ```
3. **No hardcoded user-facing strings.** Add them to `AppStrings` and the
   `AppStringsFr` / `AppStringsEn` implementations, then use
   `AppStrings.of(context).yourKey`.
4. **Keep the analyzer clean.** Run `flutter analyze` - this project uses
   `very_good_analysis` (strict lints). Fix warnings/errors before committing.
5. **Respect the feature-first layering.** UI never talks to storage or the
   network directly - it goes through a repository in `domain` implemented in `data`.

## Common commands

```bash
flutter pub get                                    # install deps
dart run build_runner build --delete-conflicting-outputs   # code gen
flutter run -t lib/main_dev.dart                   # run (development)
flutter run -t lib/main.dart                       # run (production)
flutter test                                       # run tests
flutter analyze --no-pub                           # lint
```

## Drift (SQLite local)

- Tables → `lib/data/db/tables/` (schéma déclaré dans `lib/data/db/app_database.dart`, `schemaVersion`)
- DAOs → `lib/data/daos/`
- Migrations : incrémenter `schemaVersion` + `MigrationStrategy` (`onUpgrade`)
- Tags : créés par l'utilisateur, aucun tag système prérempli
- `.g.dart` : jamais à la main - `build_runner` uniquement

## Architecture & conventions

```
lib/
├── main.dart / main_dev.dart   # entry points (prod / dev flavors)
├── bootstrap.dart              # init + error zone + runApp
├── app.dart                    # MaterialApp.router, theme, localization
├── app_env.dart                # environment selector
├── common_widgets/             # shared widgets
├── constants/                  # sizes, spacing
├── localization/               # AppStrings (FR/EN)
├── routing/                    # GoRouter, app startup, 404
├── utils/                      # helpers
└── features/<feature>/
    ├── data/                   # repository implementations, DTOs
    ├── domain/                 # models + repository contracts (abstractions)
    └── presentation/<screen>/  # screen widget + Riverpod controller
```

### Adding a feature, a table or a string

Follow the matching project skill: `new-feature`, `new-dao` or `add-string`.

### Riverpod 3.x notes (important)

- Functional providers take a plain `Ref` parameter - the old generated
  `*Ref` aliases (e.g. `MyProviderRef`) **no longer exist**.
- `isLoading` / `requireValue` are native on `AsyncValue` - don't redefine them.
- For async controllers, use `AsyncValue.guard` so the state transitions
  `AsyncLoading → AsyncData/AsyncError` cleanly:
  ```dart
  state = const AsyncLoading();
  state = await AsyncValue.guard(() async { /* work */ });
  ```

### Freezed notes

- Data classes that use `with _$X` **must be declared `abstract`**:
  ```dart
  @freezed
  abstract class MyModel with _$MyModel { ... }
  ```

### Background tasks (workmanager)

- Live under `lib/features/<feature>/background/`.
- The callback dispatcher is a **top-level** function tagged
  `@pragma('vm:entry-point')`. It runs in its own isolate with no shared
  memory: reopen `AppDatabase()` directly there, never reuse the instance
  from `appDatabaseProvider`.
- The `@pragma('vm:entry-point')` marker makes `very_good_analysis`'s
  `unreachable_from_main` lint treat that file as its own entry point, so it
  can't see callers in `bootstrap.dart`. Add
  `// ignore_for_file: unreachable_from_main` with a one-line justification
  comment at the top of the file rather than fighting the false positive.
- Register the task from `bootstrap.dart` inside a `try/catch`, gated on
  `Platform.isAndroid` (or the platforms you actually support) so an
  unsupported platform or a plugin failure never blocks app startup.
- See `lib/features/environment_capture/` (US-8) for the reference
  implementation.


## Testing conventions

- Tests use `mocktail`.
- Test controllers by listening to their `AsyncValue` state through a
  `ProviderContainer` with overridden providers.
- Mirror the `lib/` structure under `test/`.
- **Sandbox sessions only**: `flutter test` needs a native `libsqlite3` and
  the sandbox has no network access to the GitHub host serving the
  prebuilt binary (`Bad state: Hash of downloaded file libsqlite3...`). Fix
  locally, **do not commit**, by pointing the `sqlite3` package hook at the
  OS-provided library (already present via `libsqlite3-dev`):
  ```yaml
  # pubspec.yaml — temporary, revert before committing
  hooks:
    user_defines:
      sqlite3:
        source: system
  ```
  Run `flutter pub get` after adding it, run the tests, then remove the
  block again before committing.

## Convention commits

Format : `type(scope): message` - anglais, impératif, ≤72 car.
Scopes : `db`, `feature/<name>`, `routing`, `ui`, `i18n`, `deps`, `config`

## Before you commit

Hook git disponible (`.githooks/pre-commit`) : bloque le commit si `flutter
analyze` ou `flutter test` échoue. Activation (une fois par clone) :
```bash
git config core.hooksPath .githooks
```
Bypass volontaire pour un commit WIP : `SKIP_GATE=1 git commit ...`.

Gate obligatoire (dans cet ordre) :
```bash
dart run build_runner build --delete-conflicting-outputs  # si fichiers annotés modifiés
flutter analyze --no-pub   # zéro erreur/warning
flutter test               # doit passer
```
- [ ] Aucune string UI hardcodée
- [ ] Écran, widget, thème ou texte modifié : skill `verify` suivi, captures relues
- [ ] Page Notion de l'US mise à jour (status + hash commit)

## Merge et publication

`main` est protégée : passer par une PR, avec `Flutter quality gate` et
`Dependency automation policy` au vert.

- Un merge sur `main` remplace l'APK de debug public (release `dev-latest`) et
  republie le site GitHub Pages (`docs/`).
- La publication sur le Play Store est un workflow manuel : ne la lancer que sur
  demande explicite.

## Notion - suivi des US

Après chaque US livrée :
1. MCP Notion → page US → `status = Done`
2. Ajouter hash commit court dans les notes de la page
3. Noter blocages éventuels

MCP `notion-update-page` et `notion-fetch` disponibles en session.
