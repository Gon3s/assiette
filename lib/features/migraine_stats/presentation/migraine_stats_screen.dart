import 'dart:math' as math;

import 'package:assiette/constants/app_colors.dart';
import 'package:assiette/constants/app_sizes.dart';
import 'package:assiette/features/migraine_stats/domain/migraine_stats.dart';
import 'package:assiette/features/migraine_stats/presentation/migraine_stats_controller.dart';
import 'package:assiette/localization/app_strings.dart';
import 'package:assiette/routing/app_router.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

/// Dashboard summarizing migraine episodes and medication intakes.
class MigraineStatsScreen extends ConsumerWidget {
  /// Creates the migraine statistics screen.
  const MigraineStatsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = AppStrings.of(context);
    final period = ref.watch(selectedMigraineStatsPeriodProvider);
    final stats = ref.watch(migraineStatsProvider(period));

    return Scaffold(
      appBar: AppBar(
        title: Text(s.migraineStatsTitle),
        actions: [
          IconButton(
            tooltip: s.migraineHistoryTitle,
            icon: const Icon(Icons.history),
            onPressed: () => context.pushNamed(AppRouter.migraineHistory.name),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              Sizes.p16,
              Sizes.p8,
              Sizes.p16,
              Sizes.p8,
            ),
            child: SizedBox(
              width: double.infinity,
              child: SegmentedButton<MigraineStatsPeriod>(
                segments: [
                  ButtonSegment(
                    value: MigraineStatsPeriod.thirtyDays,
                    label: Text(s.migraineStatsPeriod30Days),
                  ),
                  ButtonSegment(
                    value: MigraineStatsPeriod.ninetyDays,
                    label: Text(s.migraineStatsPeriod90Days),
                  ),
                  ButtonSegment(
                    value: MigraineStatsPeriod.oneYear,
                    label: Text(s.migraineStatsPeriodOneYear),
                  ),
                ],
                selected: {period},
                showSelectedIcon: false,
                onSelectionChanged: (selection) => ref
                    .read(selectedMigraineStatsPeriodProvider.notifier)
                    .select(selection.single),
              ),
            ),
          ),
          Expanded(
            child: switch (stats) {
              AsyncData(:final value) => _StatsBody(stats: value),
              AsyncError() => _ErrorBody(
                onRetry: () => ref.invalidate(migraineStatsProvider(period)),
              ),
              _ => const Center(child: CircularProgressIndicator()),
            },
          ),
        ],
      ),
    );
  }
}

class _StatsBody extends ConsumerWidget {
  const _StatsBody({required this.stats});

  final MigraineStats stats;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = AppStrings.of(context);
    if (stats.migraineCount == 0 && stats.medicationIntakeCount == 0) {
      return _EmptyBody(message: s.migraineStatsEmpty);
    }

    final period = ref.watch(selectedMigraineStatsPeriodProvider);
    return RefreshIndicator(
      onRefresh: () => ref.refresh(migraineStatsProvider(period).future),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(
          Sizes.p16,
          Sizes.p8,
          Sizes.p16,
          Sizes.p32,
        ),
        children: [
          _MetricsGrid(stats: stats),
          gapH24,
          _SectionTitle(title: s.migraineStatsFrequencyTitle),
          gapH8,
          _FrequencyCard(buckets: stats.frequency),
          gapH24,
          _SectionTitle(title: s.migraineStatsTreatmentsTitle),
          gapH8,
          if (stats.medications.isEmpty)
            _MessageCard(message: s.migraineStatsNoTreatments)
          else
            _TreatmentsCard(medications: stats.medications),
          gapH24,
          _Disclaimer(text: s.migraineStatsDisclaimer),
        ],
      ),
    );
  }
}

/// Grid whose rows grow with their tallest card. Falls back from two columns to
/// one when the text is too large for a value to fit without breaking a word.
class _MetricsGrid extends StatelessWidget {
  const _MetricsGrid({required this.stats});

  static const double _spacing = Sizes.p8;

  /// Sets the height of a card as long as its content fits.
  static const double _minHeightAspectRatio = 1.45;

  /// Room for the longest unbreakable value, such as `10.0/10`, relative to its
  /// font size.
  static const double _minValueWidthFactor = 3.5;

  final MigraineStats stats;

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final cards = [
      _MetricCard(
        icon: Icons.bolt,
        accent: AppColors.alert,
        value: stats.migraineCount.toString(),
        label: s.migraineStatsCrisesLabel,
      ),
      _MetricCard(
        icon: Icons.calendar_today_outlined,
        accent: AppColors.warning,
        value: stats.migraineDays.toString(),
        label: s.migraineStatsDaysLabel,
      ),
      _MetricCard(
        icon: Icons.schedule,
        accent: AppColors.primary,
        value: _formatDuration(s, stats.averageDuration),
        label: s.migraineStatsAverageDurationLabel,
      ),
      _MetricCard(
        icon: Icons.show_chart,
        accent: AppColors.turquoise,
        value: stats.averageMaximumIntensity == null
            ? s.migraineStatsNotAvailable
            : s.migraineStatsIntensityValue(
                stats.averageMaximumIntensity!.toStringAsFixed(1),
              ),
        label: s.migraineStatsAverageIntensityLabel,
      ),
      _MetricCard(
        icon: Icons.medication_outlined,
        accent: AppColors.primary,
        value: stats.medicationDays.toString(),
        label: s.migraineStatsMedicationDaysLabel,
        supporting: s.migraineStatsIntakeCount(stats.medicationIntakeCount),
      ),
    ];

    final valueFontSize = MediaQuery.textScalerOf(
      context,
    ).scale(Theme.of(context).textTheme.headlineSmall?.fontSize ?? 24);

    return LayoutBuilder(
      builder: (context, constraints) {
        final halfWidth = (constraints.maxWidth - _spacing) / 2;
        final fitsTwoColumns =
            halfWidth - _MetricCard.padding * 2 >=
            valueFontSize * _minValueWidthFactor;
        final columns = fitsTwoColumns ? 2 : 1;
        return Column(
          spacing: _spacing,
          children: [
            for (var start = 0; start < cards.length; start += columns)
              ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight: halfWidth / _minHeightAspectRatio,
                ),
                child: IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: _spacing,
                    children: [
                      for (var i = start; i < start + columns; i++)
                        Expanded(
                          child: i < cards.length
                              ? cards[i]
                              : const SizedBox.shrink(),
                        ),
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _MetricCard extends StatelessWidget {
  const _MetricCard({
    required this.icon,
    required this.accent,
    required this.value,
    required this.label,
    this.supporting,
  });

  static const double padding = Sizes.p12;

  final IconData icon;
  final Color accent;
  final String value;
  final String label;
  final String? supporting;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(padding),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Icon(icon, color: accent, size: 20),
            Text(value, style: theme.textTheme.headlineSmall),
            Text(label, style: theme.textTheme.bodySmall),
            if (supporting case final text?)
              Text(text, style: theme.textTheme.labelSmall),
          ],
        ),
      ),
    );
  }
}

class _FrequencyCard extends StatelessWidget {
  const _FrequencyCard({required this.buckets});

  final List<MigraineFrequencyBucket> buckets;

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final locale = Localizations.maybeLocaleOf(context)?.toString();
    final dateFormat = DateFormat.MMMd(locale);
    final maxCount = buckets.fold<int>(
      1,
      (maximum, bucket) => math.max(maximum, bucket.count),
    );

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(Sizes.p16),
        child: Column(
          children: [
            SizedBox(
              height: 146,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final bucket in buckets)
                    Expanded(
                      child: _FrequencyBar(
                        bucket: bucket,
                        maximum: maxCount,
                        semanticLabel: s.migraineStatsFrequencyBucket(
                          dateFormat.format(bucket.start.toLocal()),
                          bucket.count,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            gapH8,
            _FrequencyDates(
              barCount: buckets.length,
              labels: [
                if (buckets.isNotEmpty)
                  dateFormat.format(buckets.first.start.toLocal()),
                if (buckets.length > 1)
                  dateFormat.format(buckets.last.start.toLocal()),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Dates of the first and last bars. Each one is centered under its bar, and
/// extends towards the middle of the chart when it is wider than the bar.
class _FrequencyDates extends StatelessWidget {
  const _FrequencyDates({required this.barCount, required this.labels});

  final int barCount;
  final List<String> labels;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.labelSmall;
    // The bars already announce their date.
    return ExcludeSemantics(
      child: LayoutBuilder(
        builder: (context, constraints) => Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            for (final label in labels)
              Flexible(
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minWidth: constraints.maxWidth / barCount,
                    minHeight: 16,
                  ),
                  child: Text(
                    label,
                    textAlign: TextAlign.center,
                    style: style,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _FrequencyBar extends StatelessWidget {
  const _FrequencyBar({
    required this.bucket,
    required this.maximum,
    required this.semanticLabel,
  });

  final MigraineFrequencyBucket bucket;
  final int maximum;
  final String semanticLabel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      label: semanticLabel,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2),
        child: Column(
          children: [
            Text(
              bucket.count == 0 ? '' : bucket.count.toString(),
              style: theme.textTheme.labelSmall,
            ),
            Expanded(
              child: Align(
                alignment: Alignment.bottomCenter,
                child: FractionallySizedBox(
                  heightFactor: bucket.count == 0
                      ? 0.02
                      : bucket.count / maximum,
                  widthFactor: 0.7,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: bucket.count == 0
                          ? AppColors.slate
                          : AppColors.alert,
                      borderRadius: const BorderRadius.vertical(
                        top: Radius.circular(6),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TreatmentsCard extends StatelessWidget {
  const _TreatmentsCard({required this.medications});

  final List<MedicationStats> medications;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: EdgeInsets.zero,
      child: Column(
        children: [
          for (var index = 0; index < medications.length; index++) ...[
            _MedicationTile(medication: medications[index]),
            if (index != medications.length - 1) const Divider(height: 1),
          ],
        ],
      ),
    );
  }
}

class _MedicationTile extends StatelessWidget {
  const _MedicationTile({required this.medication});

  final MedicationStats medication;

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final delay = medication.averageDelayAfterMigraineStart;
    return ListTile(
      key: ValueKey(medication.name.toLowerCase()),
      leading: const CircleAvatar(child: Icon(Icons.medication_outlined)),
      title: Text(medication.name),
      subtitle: Text(
        [
          s.migraineStatsIntakeCount(medication.intakeCount),
          s.migraineStatsLinkedCrises(medication.linkedMigraineCount),
          if (delay != null)
            s.migraineStatsAverageDelay(_formatDuration(s, delay)),
        ].join(' · '),
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) => Text(
    title,
    style: Theme.of(context).textTheme.titleLarge,
  );
}

class _Disclaimer extends StatelessWidget {
  const _Disclaimer({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const Icon(Icons.info_outline, size: 18, color: AppColors.textSecondary),
      gapW8,
      Expanded(
        child: Text(
          text,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
            color: AppColors.textSecondary,
          ),
        ),
      ),
    ],
  );
}

class _EmptyBody extends StatelessWidget {
  const _EmptyBody({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(Sizes.p32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.insights_outlined, size: 48),
          gapH16,
          Text(message, textAlign: TextAlign.center),
        ],
      ),
    ),
  );
}

class _MessageCard extends StatelessWidget {
  const _MessageCard({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) => Card(
    margin: EdgeInsets.zero,
    child: Padding(
      padding: const EdgeInsets.all(Sizes.p16),
      child: Text(message),
    ),
  );
}

class _ErrorBody extends StatelessWidget {
  const _ErrorBody({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(Sizes.p32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(s.migraineStatsLoadError, textAlign: TextAlign.center),
            gapH16,
            FilledButton(onPressed: onRetry, child: Text(s.migraineStatsRetry)),
          ],
        ),
      ),
    );
  }
}

String _formatDuration(AppStrings s, Duration? duration) {
  if (duration == null) return s.migraineStatsNotAvailable;
  final hours = duration.inHours;
  final minutes = duration.inMinutes.remainder(60);
  return hours == 0
      ? s.migraineStatsDurationMinutes(minutes)
      : s.migraineStatsDurationHoursMinutes(hours, minutes);
}
