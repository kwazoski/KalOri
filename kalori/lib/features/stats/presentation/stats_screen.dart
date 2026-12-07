import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/state_views.dart';
import '../application/stats_provider.dart';

class StatsScreen extends ConsumerWidget {
  const StatsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final days = ref.watch(statsRangeDaysProvider);
    final statsAsync = ref.watch(nutritionStatsProvider);
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Statistik & Grafik'),
      ),
      body: statsAsync.when(
        loading: () => const LoadingView(),
        error: (err, _) => ErrorView(message: err.toString()),
        data: (stats) => ListView(
          padding: const EdgeInsets.all(16),
          children: [
            // 7 Days / 30 Days Toggle
            SegmentedButton<int>(
              segments: const [
                ButtonSegment(value: 7, label: Text('7 Hari Terakhir')),
                ButtonSegment(value: 30, label: Text('30 Hari Terakhir')),
              ],
              selected: {days},
              onSelectionChanged: (sel) {
                ref.read(statsRangeDaysProvider.notifier).state = sel.first;
              },
            ),
            const SizedBox(height: 16),

            // Period Summary KPIs
            Row(
              children: [
                Expanded(
                  child: _StatKpiCard(
                    label: 'Rata-rata / Hari',
                    value: '${stats.averageCalories.toStringAsFixed(0)} kkal',
                    icon: Icons.local_fire_department_outlined,
                    color: theme.colorScheme.primary,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _StatKpiCard(
                    label: 'Hari Sesuai Target',
                    value: '${stats.daysOnTarget} hari',
                    icon: Icons.check_circle_outline,
                    color: theme.colorScheme.secondary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),

            // Daily Calorie Bar Chart
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Tren Kalori Harian ($days Hari)',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Target harian: ${stats.targetCalories.toStringAsFixed(0)} kkal',
                      style: theme.textTheme.bodySmall,
                    ),
                    const SizedBox(height: 20),
                    SizedBox(
                      height: 210,
                      child: _CalorieBarChart(stats: stats),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),

            // Macronutrient Pie Chart
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Proporsi Makronutrien',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 16),
                    if (stats.totalMacroGrams == 0)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 24),
                        child: Center(
                          child: Text('Belum ada data makan pada periode ini.'),
                        ),
                      )
                    else
                      Row(
                        children: [
                          SizedBox(
                            height: 150,
                            width: 150,
                            child: _MacroPieChart(stats: stats),
                          ),
                          const SizedBox(width: 20),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                _MacroLegend(
                                  'Protein',
                                  stats.totalProtein,
                                  stats.totalMacroGrams,
                                  AppTheme.proteinColor,
                                ),
                                const SizedBox(height: 10),
                                _MacroLegend(
                                  'Karbohidrat',
                                  stats.totalCarbs,
                                  stats.totalMacroGrams,
                                  AppTheme.carbsColor,
                                ),
                                const SizedBox(height: 10),
                                _MacroLegend(
                                  'Lemak',
                                  stats.totalFat,
                                  stats.totalMacroGrams,
                                  AppTheme.fatColor,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),

            // Local AI Model Log Card
            Card(
              child: ListTile(
                leading: CircleAvatar(
                  backgroundColor:
                      theme.colorScheme.primary.withValues(alpha: 0.12),
                  child: Icon(
                    Icons.auto_awesome,
                    color: theme.colorScheme.primary,
                  ),
                ),
                title: const Text(
                  'Performa Scan AI Lokal',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                subtitle: Text(
                  stats.totalScans == 0
                      ? 'Belum ada riwayat scan AI.'
                      : '${stats.totalScans} total scan • '
                          '${stats.aiAcceptanceRate.toStringAsFixed(0)}% tepat tanpa koreksi',
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StatKpiCard extends StatelessWidget {
  const _StatKpiCard({
    required this.label,
    required this.value,
    required this.icon,
    required this.color,
  });

  final String label;
  final String value;
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: color, size: 22),
            const SizedBox(height: 8),
            Text(
              value,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
            ),
            Text(label, style: Theme.of(context).textTheme.bodySmall),
          ],
        ),
      ),
    );
  }
}

class _CalorieBarChart extends StatelessWidget {
  const _CalorieBarChart({required this.stats});

  final NutritionStatsSummary stats;

  @override
  Widget build(BuildContext context) {
    final maxY = (stats.maxCalories > stats.targetCalories
            ? stats.maxCalories
            : stats.targetCalories) *
        1.15;
    final theme = Theme.of(context);
    final step = stats.daysCount <= 7 ? 1 : 5;

    return BarChart(
      BarChartData(
        maxY: maxY < 500 ? 2500 : maxY,
        gridData: const FlGridData(show: true, drawVerticalLine: false),
        borderData: FlBorderData(show: false),
        extraLinesData: ExtraLinesData(
          horizontalLines: [
            HorizontalLine(
              y: stats.targetCalories,
              color: theme.colorScheme.secondary,
              strokeWidth: 1.5,
              dashArray: [6, 4],
            ),
          ],
        ),
        titlesData: FlTitlesData(
          topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          rightTitles:
              const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          leftTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 42,
              getTitlesWidget: (v, _) => Text(
                v.toInt().toString(),
                style: const TextStyle(fontSize: 10),
              ),
            ),
          ),
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              getTitlesWidget: (value, _) {
                final idx = value.toInt();
                if (idx < 0 || idx >= stats.dailyPoints.length) {
                  return const SizedBox.shrink();
                }
                if (idx % step != 0) return const SizedBox.shrink();
                final d = stats.dailyPoints[idx].date;
                return Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    DateFormat('d/M').format(d),
                    style: const TextStyle(fontSize: 10),
                  ),
                );
              },
            ),
          ),
        ),
        barGroups: List.generate(stats.dailyPoints.length, (i) {
          final cal = stats.dailyPoints[i].calories;
          return BarChartGroupData(
            x: i,
            barRods: [
              BarChartRodData(
                toY: cal,
                width: stats.daysCount <= 7 ? 18 : 6,
                borderRadius:
                    const BorderRadius.vertical(top: Radius.circular(4)),
                color: cal > stats.targetCalories
                    ? theme.colorScheme.secondary
                    : theme.colorScheme.primary,
              ),
            ],
          );
        }),
      ),
    );
  }
}

class _MacroPieChart extends StatelessWidget {
  const _MacroPieChart({required this.stats});

  final NutritionStatsSummary stats;

  @override
  Widget build(BuildContext context) {
    return PieChart(
      PieChartData(
        sectionsSpace: 3,
        centerSpaceRadius: 34,
        sections: [
          PieChartSectionData(
            value: stats.totalProtein,
            color: AppTheme.proteinColor,
            radius: 32,
            showTitle: false,
          ),
          PieChartSectionData(
            value: stats.totalCarbs,
            color: AppTheme.carbsColor,
            radius: 32,
            showTitle: false,
          ),
          PieChartSectionData(
            value: stats.totalFat,
            color: AppTheme.fatColor,
            radius: 32,
            showTitle: false,
          ),
        ],
      ),
    );
  }
}

class _MacroLegend extends StatelessWidget {
  const _MacroLegend(this.label, this.grams, this.total, this.color);

  final String label;
  final double grams;
  final double total;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final pct = total == 0 ? 0.0 : (grams / total) * 100.0;
    return Row(
      children: [
        Container(
          width: 12,
          height: 12,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            '$label: ${grams.toStringAsFixed(0)}g (${pct.toStringAsFixed(0)}%)',
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
          ),
        ),
      ],
    );
  }
}
