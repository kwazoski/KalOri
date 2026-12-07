import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/utils/calorie_calculator.dart';
import '../../../../data/datasource/local/app_database.dart';
import '../../../../data/repositories/database_providers.dart';
import '../../application/journal_controller.dart';

/// Bottom sheet for adding a new journal entry or editing an existing one.
class FoodEntrySheet extends ConsumerStatefulWidget {
  const FoodEntrySheet({
    super.key,
    required this.date,
    this.existingEntry,
    this.initialFood,
  });

  final DateTime date;
  final JournalEntry? existingEntry;
  final Food? initialFood;

  @override
  ConsumerState<FoodEntrySheet> createState() => _FoodEntrySheetState();
}

class _FoodEntrySheetState extends ConsumerState<FoodEntrySheet> {
  Food? _selectedFood;
  late MealTime _mealTime;
  final _gramsCtrl = TextEditingController();
  bool _initialized = false;

  @override
  void initState() {
    super.initState();
    _mealTime = widget.existingEntry != null
        ? MealTime.fromLabel(widget.existingEntry!.mealTime)
        : MealTime.lunch;
  }

  @override
  void dispose() {
    _gramsCtrl.dispose();
    super.dispose();
  }

  void _initFromFoods(List<Food> foods) {
    if (_initialized || foods.isEmpty) return;
    if (widget.existingEntry != null) {
      _selectedFood = foods.firstWhere(
        (f) => f.id == widget.existingEntry!.foodId,
        orElse: () => foods.first,
      );
      _gramsCtrl.text = widget.existingEntry!.portionGrams.toStringAsFixed(0);
    } else if (widget.initialFood != null) {
      _selectedFood = widget.initialFood;
      _gramsCtrl.text = widget.initialFood!.defaultPortionG.toStringAsFixed(0);
    } else {
      _selectedFood = foods.first;
      _gramsCtrl.text = foods.first.defaultPortionG.toStringAsFixed(0);
    }
    _initialized = true;
  }

  @override
  Widget build(BuildContext context) {
    final foodsAsync = ref.watch(foodsStreamProvider);
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 20, 20, 20 + bottomInset),
      child: foodsAsync.when(
        loading: () => const SizedBox(
          height: 180,
          child: Center(child: CircularProgressIndicator()),
        ),
        error: (err, _) => Text('Gagal memuat data: $err'),
        data: (foods) {
          _initFromFoods(foods);
          final food = _selectedFood;
          if (food == null) {
            return const Text('Data makanan kosong.');
          }

          final portionsAsync = ref.watch(portionSizesProvider(food.id));
          final grams = double.tryParse(_gramsCtrl.text) ?? food.defaultPortionG;
          final nutrition = CalorieCalculator.computeForPortion(
            portionGrams: grams,
            caloriesPer100g: food.caloriesPer100g,
            proteinPer100g: food.proteinPer100g,
            carbsPer100g: food.carbsPer100g,
            fatPer100g: food.fatPer100g,
            fiberPer100g: food.fiberPer100g,
          );

          final isEdit = widget.existingEntry != null;

          return SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isEdit ? 'Edit Catatan Makan' : 'Tambah Makanan Manual',
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                ),
                const SizedBox(height: 16),
                DropdownButtonFormField<int>(
                  initialValue: food.id,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Pilih Makanan'),
                  items: foods
                      .map((f) => DropdownMenuItem(value: f.id, child: Text(f.name)))
                      .toList(),
                  onChanged: (id) {
                    final picked = foods.where((f) => f.id == id).firstOrNull;
                    if (picked != null) {
                      setState(() {
                        _selectedFood = picked;
                        _gramsCtrl.text =
                            picked.defaultPortionG.toStringAsFixed(0);
                      });
                    }
                  },
                ),
                const SizedBox(height: 12),
                portionsAsync.when(
                  loading: () => const SizedBox.shrink(),
                  error: (_, _) => const SizedBox.shrink(),
                  data: (portions) => Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: portions.map((p) {
                      final selected = grams == p.grams;
                      return ChoiceChip(
                        label: Text(
                          '${p.label.split(' ').first} (${p.grams.toStringAsFixed(0)}g)',
                        ),
                        selected: selected,
                        onSelected: (_) => setState(() {
                          _gramsCtrl.text = p.grams.toStringAsFixed(0);
                        }),
                      );
                    }).toList(),
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _gramsCtrl,
                        keyboardType: TextInputType.number,
                        decoration:
                            const InputDecoration(labelText: 'Porsi (gram)'),
                        onChanged: (_) => setState(() {}),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: DropdownButtonFormField<MealTime>(
                        initialValue: _mealTime,
                        decoration:
                            const InputDecoration(labelText: 'Waktu Makan'),
                        items: MealTime.values
                            .map(
                              (m) => DropdownMenuItem(
                                value: m,
                                child: Text(m.label),
                              ),
                            )
                            .toList(),
                        onChanged: (m) {
                          if (m != null) setState(() => _mealTime = m);
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Theme.of(context)
                        .colorScheme
                        .primary
                        .withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    'Estimasi: ${nutrition.calories.toStringAsFixed(0)} kkal  •  '
                    'P ${nutrition.protein.toStringAsFixed(1)}g  •  '
                    'K ${nutrition.carbs.toStringAsFixed(1)}g  •  '
                    'L ${nutrition.fat.toStringAsFixed(1)}g',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: () async {
                      final parsedGrams =
                          double.tryParse(_gramsCtrl.text) ?? food.defaultPortionG;
                      if (parsedGrams <= 0) return;

                      final ctrl = ref.read(journalControllerProvider);
                      if (isEdit) {
                        await ctrl.updateEntry(
                          entry: widget.existingEntry!,
                          food: food,
                          mealTime: _mealTime,
                          portionGrams: parsedGrams,
                        );
                      } else {
                        await ctrl.addEntry(
                          date: widget.date,
                          mealTime: _mealTime,
                          food: food,
                          portionGrams: parsedGrams,
                        );
                      }
                      if (context.mounted) Navigator.of(context).pop(true);
                    },
                    icon: const Icon(Icons.check),
                    label: Text(isEdit ? 'Simpan Perubahan' : 'Simpan ke Jurnal'),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
