import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/utils/calorie_calculator.dart';
import '../../../core/widgets/state_views.dart';
import '../../../data/datasource/local/app_database.dart';
import '../../../data/repositories/database_providers.dart';
import '../../journal/application/journal_controller.dart';

class NutritionDetailScreen extends ConsumerStatefulWidget {
  const NutritionDetailScreen({super.key, required this.foodId});

  final int foodId;

  @override
  ConsumerState<NutritionDetailScreen> createState() =>
      _NutritionDetailScreenState();
}

class _NutritionDetailScreenState extends ConsumerState<NutritionDetailScreen> {
  double? _selectedGrams;

  @override
  Widget build(BuildContext context) {
    final foodsAsync = ref.watch(foodsStreamProvider);
    final portionsAsync = ref.watch(portionSizesProvider(widget.foodId));

    return Scaffold(
      appBar: AppBar(title: const Text('Detail Nutrisi')),
      body: foodsAsync.when(
        loading: () => const LoadingView(),
        error: (err, _) => ErrorView(message: err.toString()),
        data: (foods) {
          final Food? food =
              foods.where((f) => f.id == widget.foodId).firstOrNull;
          if (food == null) {
            return const ErrorView(message: 'Makanan tidak ditemukan.');
          }

          final grams = _selectedGrams ?? food.defaultPortionG;
          final computed = CalorieCalculator.computeForPortion(
            portionGrams: grams,
            caloriesPer100g: food.caloriesPer100g,
            proteinPer100g: food.proteinPer100g,
            carbsPer100g: food.carbsPer100g,
            fatPer100g: food.fatPer100g,
            fiberPer100g: food.fiberPer100g,
          );

          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text(
                food.name,
                style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
              ),
              const SizedBox(height: 4),
              Text(
                '${food.category} • Sumber: ${food.dataSource}',
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
              ),
              if (!food.verified) ...[
                const SizedBox(height: 12),
                Card(
                  color: Theme.of(context)
                      .colorScheme
                      .secondary
                      .withValues(alpha: 0.12),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Row(
                      children: [
                        Icon(
                          Icons.warning_amber_rounded,
                          color: Theme.of(context).colorScheme.secondary,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            food.notes.isNotEmpty
                                ? food.notes
                                : 'Nilai gizi merupakan perkiraan dan belum diverifikasi terhadap TKPI resmi.',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 20),
              Text(
                'Pilih Ukuran Porsi',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
              ),
              const SizedBox(height: 8),
              portionsAsync.when(
                loading: () => const LinearProgressIndicator(),
                error: (_, _) => const SizedBox.shrink(),
                data: (portions) => Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: portions.map((p) {
                    final selected = grams == p.grams;
                    return ChoiceChip(
                      label: Text('${p.label} (${p.grams.toStringAsFixed(0)}g)'),
                      selected: selected,
                      onSelected: (_) => setState(() => _selectedGrams = p.grams),
                    );
                  }).toList(),
                ),
              ),
              const SizedBox(height: 20),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Estimasi Gizi (${grams.toStringAsFixed(0)} g)',
                        style: Theme.of(context).textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.bold,
                            ),
                      ),
                      const Divider(height: 24),
                      _NutrientRow('Kalori', '${computed.calories.toStringAsFixed(0)} kkal'),
                      _NutrientRow('Protein', '${computed.protein.toStringAsFixed(1)} g'),
                      _NutrientRow('Karbohidrat', '${computed.carbs.toStringAsFixed(1)} g'),
                      _NutrientRow('Lemak', '${computed.fat.toStringAsFixed(1)} g'),
                      _NutrientRow('Serat', '${computed.fiber.toStringAsFixed(1)} g'),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 20),
              FilledButton.icon(
                onPressed: () async {
                  final selectedDate = ref.read(selectedJournalDateProvider);
                  await ref.read(journalControllerProvider).addEntry(
                        date: selectedDate,
                        mealTime: MealTime.lunch,
                        food: food,
                        portionGrams: grams,
                      );
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          '${food.name} (${grams.toStringAsFixed(0)}g) dicatat ke Jurnal!',
                        ),
                      ),
                    );
                    context.go('/journal');
                  }
                },
                icon: const Icon(Icons.add_task),
                label: const Text('Catat ke Jurnal'),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _NutrientRow extends StatelessWidget {
  const _NutrientRow(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label),
          Text(value, style: const TextStyle(fontWeight: FontWeight.bold)),
        ],
      ),
    );
  }
}
