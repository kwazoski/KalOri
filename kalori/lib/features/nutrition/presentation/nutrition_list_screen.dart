import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/widgets/state_views.dart';
import '../../../data/repositories/database_providers.dart';

class NutritionListScreen extends ConsumerStatefulWidget {
  const NutritionListScreen({super.key});

  @override
  ConsumerState<NutritionListScreen> createState() =>
      _NutritionListScreenState();
}

class _NutritionListScreenState extends ConsumerState<NutritionListScreen> {
  String _search = '';
  String _selectedCategory = 'Semua';

  IconData _categoryIcon(String category) {
    if (category.contains('Berkuah')) return Icons.soup_kitchen_outlined;
    if (category.contains('Cepat Saji')) return Icons.fastfood_outlined;
    if (category.contains('Sayuran')) return Icons.eco_outlined;
    if (category.contains('Pokok')) return Icons.rice_bowl_outlined;
    return Icons.set_meal_outlined;
  }

  @override
  Widget build(BuildContext context) {
    final foodsAsync = ref.watch(foodsStreamProvider);
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Database Gizi Makanan'),
      ),
      body: foodsAsync.when(
        loading: () => const LoadingView(),
        error: (err, _) => ErrorView(message: err.toString()),
        data: (foods) {
          if (foods.isEmpty) {
            return const EmptyView(
              title: 'Data Makanan Kosong',
              subtitle: 'Seed database belum terisi.',
            );
          }

          final categories = <String>{
            'Semua',
            ...foods.map((f) => f.category),
          }.toList();

          final filtered = foods.where((f) {
            final matchesCat =
                _selectedCategory == 'Semua' || f.category == _selectedCategory;
            final matchesQuery = _search.isEmpty ||
                f.name.toLowerCase().contains(_search.toLowerCase());
            return matchesCat && matchesQuery;
          }).toList();

          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: TextField(
                  decoration: InputDecoration(
                    hintText: 'Cari makanan (mis. Rendang, Soto)...',
                    prefixIcon: const Icon(Icons.search),
                    suffixIcon: _search.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.clear),
                            onPressed: () => setState(() => _search = ''),
                          )
                        : null,
                  ),
                  onChanged: (v) => setState(() => _search = v.trim()),
                ),
              ),
              SizedBox(
                height: 44,
                child: ListView.separated(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  scrollDirection: Axis.horizontal,
                  itemCount: categories.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 8),
                  itemBuilder: (context, i) {
                    final cat = categories[i];
                    return ChoiceChip(
                      label: Text(cat),
                      selected: _selectedCategory == cat,
                      onSelected: (_) =>
                          setState(() => _selectedCategory = cat),
                    );
                  },
                ),
              ),
              const SizedBox(height: 8),
              Expanded(
                child: filtered.isEmpty
                    ? const EmptyView(
                        icon: Icons.search_off,
                        title: 'Tidak ditemukan',
                        subtitle: 'Coba kata kunci atau kategori lain.',
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                        itemCount: filtered.length,
                        itemBuilder: (context, index) {
                          final food = filtered[index];
                          return Card(
                            margin: const EdgeInsets.only(bottom: 10),
                            child: ListTile(
                              onTap: () =>
                                  context.push('/nutrition/${food.id}'),
                              leading: CircleAvatar(
                                backgroundColor: theme.colorScheme.primary
                                    .withValues(alpha: 0.12),
                                child: Icon(
                                  _categoryIcon(food.category),
                                  color: theme.colorScheme.primary,
                                ),
                              ),
                              title: Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      food.name,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 3,
                                    ),
                                    decoration: BoxDecoration(
                                      color: theme.colorScheme.secondary
                                          .withValues(alpha: 0.12),
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: Text(
                                      '${food.caloriesPer100g.toStringAsFixed(0)} kkal',
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.bold,
                                        color: theme.colorScheme.secondary,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              subtitle: Text(
                                '${food.category} • per 100g',
                              ),
                              trailing: const Icon(Icons.chevron_right),
                            ),
                          );
                        },
                      ),
              ),
            ],
          );
        },
      ),
    );
  }
}
