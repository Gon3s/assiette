// Renders the main screens to PNG files so that they can be reviewed without
// an Android device. See the `verify` skill.
//
//   flutter test --no-pub tool/capture_ui_test.dart
//
// It lives outside `test/` on purpose: `flutter test` and the CI do not run
// it, because it downloads the Rubik font like the app does.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:assiette/app.dart';
import 'package:assiette/constants/app_theme.dart';
import 'package:assiette/data/db/app_database.dart';
import 'package:assiette/data/db/database_provider.dart';
import 'package:assiette/data/db/enums/meal_type.dart';
import 'package:assiette/data/db/enums/migraine_start_precision.dart';
import 'package:assiette/data/db/enums/symptom_type.dart';
import 'package:assiette/features/cloud_backup/domain/cloud_backup_repository.dart';
import 'package:assiette/routing/app_router.dart';
import 'package:drift/drift.dart' show DatabaseConnection, Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:mocktail/mocktail.dart';

/// Output folder, ignored by git. Override: `--dart-define=OUT=<folder>`.
const _out = String.fromEnvironment('OUT', defaultValue: 'build/captures');

/// Comma-separated screens to capture, all when empty:
/// `--dart-define=SCREENS=day,settings`.
const _only = String.fromEnvironment('SCREENS');

const _pixelRatio = 2.0;

/// Screen name to route. `day` is the home screen.
const _screens = <String, String>{
  'onboarding': '/onboarding',
  'day': '/',
  'day-empty': '/',
  'meal-entry': '/meal-entry',
  'symptom-entry': '/symptom-entry?type=migraine',
  'medication-entry': '/medication-entry',
  'sleep-entry': '/sleep-entry',
  'menstrual-entry': '/menstrual-entry',
  'migraine-stats': '/migraine-stats',
  'migraine-history': '/migraine-history',
  'favorites': '/favorites',
  'settings': '/settings',
  'tags': '/settings/tags',
  'notifications': '/settings/notifications',
  'menstrual-settings': '/settings/menstrual-settings',
  'pdf-export': '/settings/pdf-export',
  'cloud-backup': '/settings/cloud-backup',
};

/// Variant name to locale, logical size and text scale.
const _variants = <String, (Locale, Size, double)>{
  'fr': (Locale('fr'), Size(412, 915), 1),
  'en': (Locale('en'), Size(412, 915), 1),
  'fr-large-text': (Locale('fr'), Size(360, 640), 2),
};

class _MockCloudBackupRepository extends Mock
    implements CloudBackupRepository {}

void main() {
  final selected = _only.isEmpty
      ? _screens.keys.toList()
      : _only.split(',').map((name) => name.trim()).toList();

  setUpAll(() {
    final unknown = selected.where((name) => !_screens.containsKey(name));
    if (unknown.isNotEmpty) {
      throw ArgumentError('Unknown SCREENS: ${unknown.join(', ')}');
    }
    // Only this script's own files: OUT may be a folder with other content.
    final folder = Directory(_out)..createSync(recursive: true);
    for (final variant in _variants.keys) {
      for (final name in selected) {
        for (final suffix in ['', '-bottom']) {
          final file = File('${folder.path}/$name-$variant$suffix.png');
          if (file.existsSync()) file.deleteSync();
        }
      }
    }
  });

  for (final variant in _variants.entries) {
    for (final name in selected) {
      testWidgets('$name-${variant.key}', (tester) async {
        final (locale, size, textScale) = variant.value;
        tester.view
          ..physicalSize = size * _pixelRatio
          ..devicePixelRatio = _pixelRatio;
        tester.platformDispatcher
          ..localesTestValue = [locale]
          ..textScaleFactorTestValue = textScale;
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearAllTestValues);
        // Tests draw shadows as solid blocks by default.
        debugDisableShadows = false;

        try {
          await _capture(tester, name, '$name-${variant.key}');
        } finally {
          debugDisableShadows = true;
        }
      });
    }
  }
}

Future<void> _capture(WidgetTester tester, String name, String file) async {
  final db = AppDatabase(
    DatabaseConnection(
      NativeDatabase.memory(),
      closeStreamsSynchronously: true,
    ),
  );
  await tester.runAsync(() async {
    await _loadFonts();
    await _seed(db, onboardingDone: name != 'onboarding');
    if (name != 'day-empty' && name != 'onboarding') await _seedJournal(db);
  });

  final cloudBackup = _MockCloudBackupRepository();
  when(cloudBackup.signInSilently).thenAnswer((_) async => 'demo@example.com');
  final boundary = GlobalKey();

  await tester.pumpWidget(
    RepaintBoundary(
      key: boundary,
      child: ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          cloudBackupRepositoryProvider.overrideWithValue(cloudBackup),
        ],
        child: const MyApp(),
      ),
    ),
  );
  await _settle(tester);

  final path = _screens[name]!;
  if (path != '/' && path != '/onboarding') {
    GoRouter.of(rootNavigatorKey.currentContext!).go(path);
    await _settle(tester);
  }
  final router = GoRouter.of(rootNavigatorKey.currentContext!);
  expect(
    router.routerDelegate.currentConfiguration.uri.path,
    Uri.parse(path).path,
    reason: 'the app redirected to another screen',
  );
  expect(
    find.byType(CircularProgressIndicator),
    findsNothing,
    reason: 'the screen is still loading',
  );

  await _save(tester, boundary, file);
  if (await _scrollToEnd(tester)) {
    await _save(tester, boundary, '$file-bottom');
  }

  // Unmount before closing the database, so that no stream stays open.
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 1));
  await tester.runAsync(db.close);
}

/// Lets database streams, which need real time, and animations finish.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 15; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// Scrolls the longest vertical list to its end. Returns `false` when
/// everything already fits.
Future<bool> _scrollToEnd(WidgetTester tester) async {
  ScrollPosition? longest;
  final states = tester.stateList<ScrollableState>(find.byType(Scrollable));
  for (final state in states) {
    final position = state.position;
    if (position.axis != Axis.vertical || !position.hasContentDimensions) {
      continue;
    }
    // Text fields scroll too, and are not worth a second capture.
    if (state.context.findAncestorWidgetOfExactType<EditableText>() != null) {
      continue;
    }
    // Neither is a small pager inside a card, such as the weather metrics.
    if (position.viewportDimension < 200) continue;
    if (position.maxScrollExtent > (longest?.maxScrollExtent ?? 0)) {
      longest = position;
    }
  }
  if (longest == null) return false;
  longest.jumpTo(longest.maxScrollExtent);
  await _settle(tester);
  // Lazy lists only know their real length once scrolled.
  longest.jumpTo(longest.maxScrollExtent);
  await _settle(tester);
  return true;
}

Future<void> _save(WidgetTester tester, GlobalKey key, String file) async {
  final boundary =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: _pixelRatio);
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    File('$_out/$file.png').writeAsBytesSync(png!.buffer.asUint8List());
  });
}

bool _fontsLoaded = false;

/// Tests use a font made of squares by default. Loads the real ones.
Future<void> _loadFonts() async {
  if (_fontsLoaded) return;
  // Flutter tests answer every HTTP request with an error by default.
  HttpOverrides.global = null;
  // google_fonts looks for a cache folder through this plugin.
  final cache = Directory.systemTemp.createTempSync('assiette-fonts-');
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (_) async => cache.path,
      );
  try {
    AppTheme.dark;
    await GoogleFonts.pendingFonts([
      for (final weight in FontWeight.values)
        GoogleFonts.rubik(fontWeight: weight),
    ]);
    final icons = FontLoader('MaterialIcons')
      ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
    await icons.load();
  } finally {
    cache.deleteSync(recursive: true);
  }
  _fontsLoaded = true;
}

Future<void> _seed(AppDatabase db, {required bool onboardingDone}) async {
  await db
      .into(db.appSettings)
      .insertOnConflictUpdate(
        AppSettingsCompanion.insert(
          id: const Value(0),
          onboardingDone: Value(onboardingDone),
          menstrualTrackingEnabled: const Value(true),
        ),
      );
  await db
      .into(db.cloudBackupStates)
      .insertOnConflictUpdate(
        CloudBackupStatesCompanion.insert(
          id: const Value(0),
          hasRestoredOnThisDevice: const Value(true),
        ),
      );
}

/// Fictional journal. Dates follow today, since the app opens on today.
Future<void> _seedJournal(AppDatabase db) async {
  final now = DateTime.now();
  DateTime at(int daysAgo, int hour, [int minute = 0]) =>
      DateTime(now.year, now.month, now.day - daysAgo, hour, minute).toUtc();

  await db.batch((batch) {
    batch
      ..insertAll(db.tags, [
        for (final (id, label) in [
          ('t1', 'Fromage'),
          ('t2', 'Tomate'),
          ('t3', 'Pain complet'),
          ('t4', 'Chocolat noir'),
        ])
          TagsCompanion.insert(id: id, label: label),
      ])
      ..insertAll(db.meals, [
        MealsCompanion.insert(
          id: 'm1',
          timestamp: at(0, 8, 15),
          mealType: MealType.breakfast,
        ),
        MealsCompanion.insert(
          id: 'm2',
          timestamp: at(0, 12, 40),
          mealType: MealType.lunch,
          note: const Value('Déjeuner au restaurant, servi tard'),
        ),
      ])
      ..insertAll(db.mealTags, [
        MealTagsCompanion.insert(mealId: 'm1', tagId: 't3'),
        for (final tag in ['t1', 't2', 't4'])
          MealTagsCompanion.insert(mealId: 'm2', tagId: tag),
      ])
      ..insertAll(db.mealTemplates, [
        MealTemplatesCompanion.insert(
          id: 'f1',
          name: 'Petit-déjeuner habituel',
          defaultMealType: Value(MealType.breakfast.name),
        ),
      ])
      ..insertAll(db.templateTags, [
        TemplateTagsCompanion.insert(templateId: 'f1', tagId: 't3'),
      ])
      ..insertAll(db.symptoms, [
        for (final (id, daysAgo, intensity) in [
          ('s1', 0, 7),
          ('s2', 6, 4),
          ('s3', 17, 8),
        ])
          SymptomsCompanion.insert(
            id: id,
            timestamp: at(daysAgo, 14),
            type: SymptomType.migraine,
            startedAt: Value(at(daysAgo, 14)),
            startPrecision: const Value(MigraineStartPrecision.exact),
            endedAt: Value(at(daysAgo, 18, 30)),
            maximumIntensity: Value(intensity),
          ),
      ])
      ..insertAll(db.medicationIntakes, [
        for (final (id, daysAgo) in [('s1', 0), ('s3', 17)])
          MedicationIntakesCompanion.insert(
            id: 'i-$id',
            timestamp: at(daysAgo, 15),
            name: 'Ibuprofène',
            symptomId: Value(id),
          ),
      ])
      ..insertAll(db.coffeeIntakes, [
        CoffeeIntakesCompanion.insert(id: 'c1', timestamp: at(0, 9, 30)),
      ])
      ..insertAll(db.sleepEntries, [
        SleepEntriesCompanion.insert(
          id: 'n1',
          nightDate: DateTime.utc(now.year, now.month, now.day),
          quality: const Value(2),
          bedTime: Value(at(1, 23, 10)),
          wakeTime: Value(at(0, 7, 5)),
        ),
      ])
      ..insertAll(db.environmentSnapshots, [
        for (var hour = 0; hour < 24; hour += 3)
          EnvironmentSnapshotsCompanion.insert(
            id: 'e$hour',
            timestamp: at(0, hour),
            temperature: Value(9 + hour / 3),
            pressure: Value(1018 - hour / 2),
            pressureDelta: const Value(-1.5),
            humidity: const Value(64),
            weatherCode: const Value(2),
            uvIndex: const Value(3),
            pm25: const Value(8),
            pm10: const Value(14),
            grassPollen: const Value(12),
          ),
      ]);
  });
}
