import 'package:assiette/features/migraine_stats/domain/migraine_stats.dart';
import 'package:assiette/features/migraine_stats/domain/migraine_stats_repository.dart';
import 'package:assiette/features/migraine_stats/presentation/migraine_stats_screen.dart';
import 'package:assiette/routing/app_router.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

void main() {
  testWidgets('opens the complete history from the statistics', (tester) async {
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (context, state) => const MigraineStatsScreen(),
        ),
        GoRoute(
          path: '/history',
          name: AppRouter.migraineHistory.name,
          builder: (context, state) =>
              const Scaffold(body: Text('All episodes')),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          migraineStatsRepositoryProvider.overrideWithValue(
            _FakeMigraineStatsRepository(),
          ),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Migraine history'));
    await tester.pumpAndSettle();
    expect(find.text('All episodes'), findsOneWidget);
  });

  testWidgets('shows the main indicators and treatment summary', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          migraineStatsRepositoryProvider.overrideWithValue(
            _FakeMigraineStatsRepository(),
          ),
        ],
        child: const MaterialApp(
          locale: Locale('fr'),
          localizationsDelegates: [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: [Locale('fr'), Locale('en')],
          home: MigraineStatsScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Migraines et traitements'), findsOneWidget);
    expect(find.text('3'), findsWidgets);
    expect(find.text('Crises'), findsOneWidget);
    expect(find.text('3h 30min'), findsOneWidget);
    expect(find.text('Évolution des crises'), findsOneWidget);
    expect(find.text('Ibuprofène'), findsOneWidget);
    expect(find.textContaining('2 prises'), findsWidgets);
  });

  testWidgets('metric cards grow with large text', (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          migraineStatsRepositoryProvider.overrideWithValue(
            _FakeMigraineStatsRepository(),
          ),
        ],
        child: const MaterialApp(
          locale: Locale('fr'),
          localizationsDelegates: [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: [Locale('fr'), Locale('en')],
          home: MigraineStatsScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // An overflow is reported as an exception.
    expect(tester.takeException(), isNull);
    final value = tester.getRect(find.text('3h 30min'));
    final label = tester.getRect(find.text('Durée moyenne'));
    expect(label.top, greaterThanOrEqualTo(value.bottom));
    // Too narrow for two columns: the cards are stacked.
    final firstCard = tester.getRect(find.text('Crises'));
    final secondCard = tester.getRect(find.text('Jours avec migraine'));
    expect(secondCard.left, firstCard.left);
    expect(secondCard.top, greaterThan(firstCard.bottom));
  });

  testWidgets('chart dates are not cut off with large text', (tester) async {
    tester.view.physicalSize = const Size(360, 3000);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          migraineStatsRepositoryProvider.overrideWithValue(
            _FakeMigraineStatsRepository(
              frequency: [
                for (var month = 1; month <= 12; month++)
                  MigraineFrequencyBucket(
                    start: DateTime(2026, month, 15),
                    end: DateTime(2026, month + 1, 15),
                    count: 1,
                  ),
              ],
            ),
          ),
        ],
        child: const MaterialApp(home: MigraineStatsScreen()),
      ),
    );
    await tester.pumpAndSettle();

    for (final date in ['Jan 15', 'Dec 15']) {
      final text = tester.renderObject<RenderParagraph>(find.text(date));
      final lineWidth = text.getMaxIntrinsicWidth(double.infinity);
      expect(text.size.width, greaterThanOrEqualTo(lineWidth));
      expect(
        text.size.height,
        greaterThanOrEqualTo(text.getMinIntrinsicHeight(lineWidth)),
      );
    }
  });
}

class _FakeMigraineStatsRepository implements MigraineStatsRepository {
  _FakeMigraineStatsRepository({this.frequency});

  final List<MigraineFrequencyBucket>? frequency;

  @override
  Future<MigraineStats> load(MigraineStatsPeriod period, DateTime now) async =>
      MigraineStats(
        start: now.subtract(Duration(days: period.days)),
        end: now,
        migraineCount: 3,
        migraineDays: 2,
        averageDuration: const Duration(hours: 3, minutes: 30),
        averageMaximumIntensity: 7.5,
        medicationIntakeCount: 2,
        medicationDays: 1,
        frequency:
            frequency ??
            [
              MigraineFrequencyBucket(
                start: now.subtract(const Duration(days: 7)),
                end: now,
                count: 3,
              ),
            ],
        medications: const [
          MedicationStats(
            name: 'Ibuprofène',
            intakeCount: 2,
            linkedMigraineCount: 2,
            averageDelayAfterMigraineStart: Duration(hours: 1),
          ),
        ],
      );
}
