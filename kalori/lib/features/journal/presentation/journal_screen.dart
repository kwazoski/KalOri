import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/state_views.dart';
import '../../../data/repositories/database_providers.dart';

class JournalScreen extends ConsumerWidget {
  const JournalScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final today = DateTime.now();
    final dateStr = DateFormat('yyyy-MM-dd').format(today);
    final formattedDate = DateFormat('EEEE, d MMMM yyyy', 'id_ID').format(today);

    final profileAsync = ref.watch(userProfileProvider);
    final entriesAsync = ref.watch(journalEntriesByDateProvider(dateStr));
    final foodsAsync = ref.watch(foodsStreamProvider);

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              AppConstants.appName,
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            Text(
              formattedDate,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Panel Admin',
            icon: const Icon(Icons.admin_panel_settings_outlined),
            onPressed: () => context.push('/admin'),
          ),
        ],
      ),
      body: entriesAsync.when(
        loading: () => const LoadingView(),
        error: (err, _) => ErrorView(message: err.toString()),
        data: (entries) {
          final targetCal = profileAsync.valueOrNull?.targetCalories ??
              AppConstants.defaultCalorieTarget;
          final totalCal = entries.fold<double>(0, (s, e) => s + e.calories);
          final totalProtein = entries.fold<double>(0, (s, e) => s + e.protein);
          final totalCarbs = entries.fold<double>(0, (s, e) => s + e.carbs);
          final totalFat = entries.fold<double>(0, (s, e) => s + e.fat);

          final foodMap = {
            for (final f in foodsAsync.valueOrNull ?? []) f.id: f.name,
          };

          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              _CalorieSummaryCard(
                consumed: totalCal,
                target: targetCal,
                protein: totalProtein,
                carbs: totalCarbs,
                fat: totalFat,
              ),
              const SizedBox(height: 20),
              Text(
                'Catatan Makan Hari Ini',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
              ),
              const SizedBox(height: 12),
              if (entries.isEmpty)
                EmptyView(
                  title: 'Belum ada catatan makan',
                  subtitle:
                      'Foto makananmu di tab Scan atau pilih dari daftar Gizi untuk mencatat asupan harian.',
                  action: FilledButton.icon(
                    onPressed: () => context.go('/scan'),
                    icon: const Icon(Icons.camera_alt_outlined),
                    label: const Text('Scan Makanan'),
                  ),
                )
              else
                ...entries.map(
                  (entry) => Card(
                    margin: const EdgeInsets.only(bottom: 10),
                    child: ListTile(
                      leading: CircleAvatar(
                        backgroundColor: Theme.of(context)
                            .colorScheme
                            .primary
                            .withValues(alpha: 0.12),
                        child: Icon(
                          Icons.restaurant,
                          color: Theme.of(context).colorScheme.primary,
                        ),
                      ),
                      title: Text(
                        foodMap[entry.foodId] ?? 'Makanan #${entry.foodId}',
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      subtitle: Text(
                        '${entry.mealTime} • ${entry.portionGrams.toStringAsFixed(0)} g',
                      ),
                      trailing: Text(
                        '${entry.calories.toStringAsFixed(0)} kkal',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          color: Theme.of(context).colorScheme.primary,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _CalorieSummaryCard extends StatelessWidget {
  const _CalorieSummaryCard({
    required this.consumed,
    required this.target,
    required this.protein,
    required this.carbs,
    required this.fat,
  });

  final double consumed;
  final double target;
  final double protein;
  final double carbs;
  final double fat;

  @override
  Widget build(BuildContext context) {
    final progress = (consumed / target).clamp(0.0, 1.0);
    final remaining = (target - consumed).clamp(0.0, target);
    final theme = Theme.of(context);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Kalori Masuk', style: theme.textTheme.bodyMedium),
                    Text(
                      '${consumed.toStringAsFixed(0)} / ${target.toStringAsFixed(0)} kkal',
                      style: theme.textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
                Chip(
                  label: Text('Sisa ${remaining.toStringAsFixed(0)} kkal'),
                  backgroundColor:
                      theme.colorScheme.secondary.withValues(alpha: 0.14),
                ),
              ],
            ),
            const SizedBox(height: 12),
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: LinearProgressIndicator(
                value: progress,
                minHeight: 10,
                backgroundColor: theme.colorScheme.surfaceContainerHighest,
              ),
            ),
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                _MacroChip('Protein', protein, AppTheme.proteinColor),
                _MacroChip('Karbo', carbs, AppTheme.carbsColor),
                _MacroChip('Lemak', fat, AppTheme.fatColor),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _MacroChip extends StatelessWidget {
  const _MacroChip(this.label, this.grams, this.color);

  final String label;
  final double grams;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(
          '${grams.toStringAsFixed(1)} g',
          style: TextStyle(fontWeight: FontWeight.bold, color: color),
        ),
        Text(label, style: Theme.of(context).textTheme.bodySmall),
      ],
    );
  }
}
