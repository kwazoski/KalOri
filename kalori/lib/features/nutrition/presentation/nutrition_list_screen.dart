import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/widgets/state_views.dart';
import '../../../data/repositories/database_providers.dart';

class NutritionListScreen extends ConsumerWidget {
  const NutritionListScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final foodsAsync = ref.watch(foodsStreamProvider);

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

          return ListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: foods.length,
            itemBuilder: (context, index) {
              final food = foods[index];
              return Card(
                margin: const EdgeInsets.only(bottom: 10),
                child: ListTile(
                  onTap: () => context.push('/nutrition/${food.id}'),
                  title: Row(
                    children: [
                      Expanded(
                        child: Text(
                          food.name,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ),
                      if (!food.verified)
                        Tooltip(
                          message: 'Perkiraan — perlu verifikasi TKPI',
                          child: Icon(
                            Icons.info_outline,
                            size: 18,
                            color: Theme.of(context).colorScheme.secondary,
                          ),
                        ),
                    ],
                  ),
                  subtitle: Text(
                    '${food.category} • ${food.caloriesPer100g.toStringAsFixed(0)} kkal / 100g',
                  ),
                  trailing: const Icon(Icons.chevron_right),
                ),
              );
            },
          );
        },
      ),
    );
  }
}
