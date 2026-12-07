import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/state_views.dart';
import '../../../data/datasource/local/app_database.dart';
import '../../../data/repositories/database_providers.dart';
import '../application/journal_controller.dart';
import 'widgets/food_entry_sheet.dart';

class JournalScreen extends ConsumerWidget {
  const JournalScreen({super.key});

  Future<void> _openEntrySheet(
    BuildContext context,
    DateTime date, {
    JournalEntry? entry,
  }) async {
    await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (_) => FoodEntrySheet(date: date, existingEntry: entry),
    );
  }

  IconData _mealIcon(MealTime meal) {
    switch (meal) {
      case MealTime.breakfast:
        return Icons.wb_twilight_rounded;
      case MealTime.lunch:
        return Icons.wb_sunny_outlined;
      case MealTime.dinner:
        return Icons.nights_stay_outlined;
      case MealTime.snack:
        return Icons.cookie_outlined;
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selectedDate = ref.watch(selectedJournalDateProvider);
    final dateStr = DateFormat('yyyy-MM-dd').format(selectedDate);
    final formattedDate =
        DateFormat('EEEE, d MMM yyyy', 'id_ID').format(selectedDate);

    final profileAsync = ref.watch(userProfileProvider);
    final entriesAsync = ref.watch(journalEntriesByDateProvider(dateStr));
    final foodsAsync = ref.watch(foodsStreamProvider);

    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: AppTheme.primaryGreen.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Icon(
                Icons.eco_rounded,
                color: AppTheme.primaryGreen,
                size: 20,
              ),
            ),
            const SizedBox(width: 10),
            const Text(
              AppConstants.appName,
              style: TextStyle(fontWeight: FontWeight.bold),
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
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openEntrySheet(context, selectedDate),
        icon: const Icon(Icons.add),
        label: const Text('Tambah'),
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
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 88),
            children: [
              _DateSwitcherBar(
                selectedDate: selectedDate,
                formattedDate: formattedDate,
                onChanged: (d) =>
                    ref.read(selectedJournalDateProvider.notifier).state = d,
              ),
              const SizedBox(height: 12),

              _HeroCalorieCard(
                consumed: totalCal,
                target: targetCal,
                protein: totalProtein,
                carbs: totalCarbs,
                fat: totalFat,
              ),
              const SizedBox(height: 20),

              if (entries.isEmpty)
                EmptyView(
                  title: 'Belum ada catatan makan',
                  subtitle:
                      'Scan makanan di tab Scan atau ketuk "+ Tambah" untuk mencatat makanan secara manual.',
                  action: FilledButton.icon(
                    onPressed: () => context.go('/scan'),
                    icon: const Icon(Icons.camera_alt_outlined),
                    label: const Text('Scan Makanan'),
                  ),
                )
              else
                ...MealTime.values.map((mealTime) {
                  final groupEntries = entries
                      .where((e) => e.mealTime == mealTime.label)
                      .toList();
                  if (groupEntries.isEmpty) return const SizedBox.shrink();

                  final groupCal = groupEntries.fold<double>(
                    0,
                    (s, e) => s + e.calories,
                  );

                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        child: Row(
                          children: [
                            Icon(
                              _mealIcon(mealTime),
                              size: 18,
                              color: Theme.of(context).colorScheme.primary,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                mealTime.label,
                                style: Theme.of(context)
                                    .textTheme
                                    .titleMedium
                                    ?.copyWith(fontWeight: FontWeight.bold),
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: Theme.of(context)
                                    .colorScheme
                                    .primary
                                    .withValues(alpha: 0.1),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Text(
                                '${groupCal.toStringAsFixed(0)} kkal',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                  color: Theme.of(context).colorScheme.primary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      ...groupEntries.map(
                        (entry) => Dismissible(
                          key: ValueKey(entry.id),
                          direction: DismissDirection.endToStart,
                          background: Container(
                            alignment: Alignment.centerRight,
                            padding: const EdgeInsets.only(right: 20),
                            margin: const EdgeInsets.only(bottom: 10),
                            decoration: BoxDecoration(
                              color: Theme.of(context).colorScheme.error,
                              borderRadius: BorderRadius.circular(16),
                            ),
                            child: const Icon(
                              Icons.delete_outline,
                              color: Colors.white,
                            ),
                          ),
                          onDismissed: (_) async {
                            final ctrl = ref.read(journalControllerProvider);
                            await ctrl.deleteEntry(entry.id);
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: const Text('Catatan dihapus'),
                                  action: SnackBarAction(
                                    label: 'Urungkan',
                                    onPressed: () => ctrl.restoreEntry(entry),
                                  ),
                                ),
                              );
                            }
                          },
                          child: Card(
                            margin: const EdgeInsets.only(bottom: 10),
                            child: ListTile(
                              onTap: () => _openEntrySheet(
                                context,
                                selectedDate,
                                entry: entry,
                              ),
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
                                foodMap[entry.foodId] ??
                                    'Makanan #${entry.foodId}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              subtitle: Text(
                                '${entry.portionGrams.toStringAsFixed(0)} g • '
                                'P:${entry.protein.toStringAsFixed(0)}g '
                                'K:${entry.carbs.toStringAsFixed(0)}g '
                                'L:${entry.fat.toStringAsFixed(0)}g',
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
                      ),
                    ],
                  );
                }),
            ],
          );
        },
      ),
    );
  }
}

class _DateSwitcherBar extends StatelessWidget {
  const _DateSwitcherBar({
    required this.selectedDate,
    required this.formattedDate,
    required this.onChanged,
  });

  final DateTime selectedDate;
  final String formattedDate;
  final ValueChanged<DateTime> onChanged;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final isToday = selectedDate == today;

    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            IconButton(
              tooltip: 'Hari sebelumnya',
              icon: const Icon(Icons.chevron_left),
              onPressed: () =>
                  onChanged(selectedDate.subtract(const Duration(days: 1))),
            ),
            InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () async {
                final picked = await showDatePicker(
                  context: context,
                  initialDate: selectedDate,
                  firstDate: DateTime(2024),
                  lastDate: today.add(const Duration(days: 7)),
                );
                if (picked != null) onChanged(picked);
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                child: Row(
                  children: [
                    Icon(
                      Icons.calendar_today,
                      size: 15,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      isToday ? 'Hari Ini • $formattedDate' : formattedDate,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
              ),
            ),
            IconButton(
              tooltip: 'Hari berikutnya',
              icon: const Icon(Icons.chevron_right),
              onPressed: () =>
                  onChanged(selectedDate.add(const Duration(days: 1))),
            ),
          ],
        ),
      ),
    );
  }
}

class _HeroCalorieCard extends StatelessWidget {
  const _HeroCalorieCard({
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
    final over = consumed > target;

    return Container(
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF1B8A5A), Color(0xFF0E5E3D)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(22),
        boxShadow: [
          BoxShadow(
            color: AppTheme.primaryGreen.withValues(alpha: 0.28),
            blurRadius: 16,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      padding: const EdgeInsets.all(20),
      child: Column(
        children: [
          Row(
            children: [
              // Circular Calorie Progress Ring
              SizedBox(
                width: 96,
                height: 96,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    CircularProgressIndicator(
                      value: progress,
                      strokeWidth: 9,
                      backgroundColor: Colors.white.withValues(alpha: 0.2),
                      valueColor: AlwaysStoppedAnimation<Color>(
                        over ? const Color(0xFFFFB74D) : Colors.white,
                      ),
                      strokeCap: StrokeCap.round,
                    ),
                    Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            consumed.toStringAsFixed(0),
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 20,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const Text(
                            'kkal',
                            style: TextStyle(
                              color: Colors.white70,
                              fontSize: 11,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 20),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Ringkasan Harian',
                      style: TextStyle(color: Colors.white70, fontSize: 13),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      over
                          ? 'Lebih ${(consumed - target).toStringAsFixed(0)} kkal'
                          : 'Sisa ${remaining.toStringAsFixed(0)} kkal',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Target: ${target.toStringAsFixed(0)} kkal',
                      style: const TextStyle(color: Colors.white70, fontSize: 12),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                _HeroMacroItem('Protein', protein),
                Container(width: 1, height: 24, color: Colors.white24),
                _HeroMacroItem('Karbo', carbs),
                Container(width: 1, height: 24, color: Colors.white24),
                _HeroMacroItem('Lemak', fat),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _HeroMacroItem extends StatelessWidget {
  const _HeroMacroItem(this.label, this.grams);

  final String label;
  final double grams;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(
          '${grams.toStringAsFixed(1)} g',
          style: const TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.bold,
            fontSize: 14,
          ),
        ),
        Text(
          label,
          style: const TextStyle(color: Colors.white70, fontSize: 11),
        ),
      ],
    );
  }
}
