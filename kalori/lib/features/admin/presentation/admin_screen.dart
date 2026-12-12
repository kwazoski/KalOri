import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../core/firebase/firebase_bootstrap.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/state_views.dart';
import '../../../data/datasource/local/app_database.dart';
import '../../../data/repositories/database_providers.dart';
import '../../../data/repositories/firebase_auth_repository.dart';
import '../../../domain/entities/app_user.dart';
import '../../auth/application/auth_controller.dart';
import '../application/admin_controller.dart';
import 'widgets/edit_food_nutrition_sheet.dart';

class AdminScreen extends ConsumerWidget {
  const AdminScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final userAsync = ref.watch(authStateStreamProvider);
    final user = userAsync.valueOrNull;

    if (user == null || !user.isAdmin) {
      return Scaffold(
        appBar: AppBar(title: const Text('Panel Admin KalOri')),
        body: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Icon(
                Icons.admin_panel_settings_outlined,
                size: 64,
                color: AppTheme.primaryGreen,
              ),
              const SizedBox(height: 16),
              Text(
                'Akses Khusus Administrator',
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              Text(
                user == null
                    ? 'Silakan masuk menggunakan akun Cloud Admin atau aktifkan Mode Admin Lokal untuk mengelola nilai gizi TKPI & memantau akurasi model AI.'
                    : 'Akun ${user.email} belum terdaftar pada koleksi admins/{uid} di Firestore.',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 24),
              FilledButton.icon(
                onPressed: () => context.push('/auth'),
                icon: const Icon(Icons.login),
                label: const Text('Masuk Akun Cloud Admin'),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: () async {
                  await ref
                      .read(authControllerProvider.notifier)
                      .signInLocalAdmin();
                },
                icon: const Icon(Icons.offline_pin_outlined),
                label: const Text('Aktifkan Mode Admin Lokal (Offline)'),
              ),
            ],
          ),
        ),
      );
    }

    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Panel Admin KalOri'),
          actions: [
            IconButton(
              tooltip: 'Keluar Sesi Admin',
              icon: const Icon(Icons.logout),
              onPressed: () =>
                  ref.read(authControllerProvider.notifier).signOut(),
            ),
          ],
          bottom: const TabBar(
            tabs: [
              Tab(icon: Icon(Icons.fact_check_outlined), text: 'Gizi TKPI'),
              Tab(icon: Icon(Icons.analytics_outlined), text: 'Telemetri AI'),
              Tab(icon: Icon(Icons.cloud_sync_outlined), text: 'Cloud Sync'),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            _CatalogAdminTab(user: user),
            const _TelemetryAdminTab(),
            _CloudSyncAdminTab(user: user),
          ],
        ),
      ),
    );
  }
}

class _CatalogAdminTab extends ConsumerStatefulWidget {
  const _CatalogAdminTab({required this.user});

  final AppUser user;

  @override
  ConsumerState<_CatalogAdminTab> createState() => _CatalogAdminTabState();
}

class _CatalogAdminTabState extends ConsumerState<_CatalogAdminTab> {
  String _filter = 'Semua';

  Future<void> _openEdit(BuildContext context, Food food) async {
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (_) => EditFoodNutritionSheet(food: food),
    );
    if (saved == true && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Data gizi ${food.name} diperbarui!')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final foodsAsync = ref.watch(foodsStreamProvider);
    final adminCtrl = ref.read(adminControllerProvider);

    return foodsAsync.when(
      loading: () => const LoadingView(),
      error: (err, _) => ErrorView(message: err.toString()),
      data: (foods) {
        final verifiedCount = foods.where((f) => f.verified).length;
        final filtered = foods.where((f) {
          if (_filter == 'Terverifikasi') return f.verified;
          if (_filter == 'Perkiraan') return !f.verified;
          return true;
        }).toList();

        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Status Verifikasi TKPI: $verifiedCount / ${foods.length} Terverifikasi',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: ['Semua', 'Perkiraan', 'Terverifikasi'].map((label) {
                  return Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(label),
                      selected: _filter == label,
                      onSelected: (_) => setState(() => _filter = label),
                    ),
                  );
                }).toList(),
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: ListView.builder(
                padding: const EdgeInsets.all(16),
                itemCount: filtered.length,
                itemBuilder: (context, i) {
                  final food = filtered[i];
                  return Card(
                    margin: const EdgeInsets.only(bottom: 10),
                    child: ListTile(
                      onTap: () => _openEdit(context, food),
                      title: Text(
                        food.name,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      subtitle: Text(
                        '${food.caloriesPer100g.toStringAsFixed(0)} kkal • '
                        'P:${food.proteinPer100g}g K:${food.carbsPer100g}g L:${food.fatPer100g}g\n'
                        'Sumber: ${food.dataSource}',
                      ),
                      isThreeLine: true,
                      trailing: IconButton(
                        tooltip: food.verified
                            ? 'Tandai belum verifikasi'
                            : 'Verifikasi TKPI sekarang',
                        icon: Icon(
                          food.verified
                              ? Icons.verified_rounded
                              : Icons.pending_actions_rounded,
                          color: food.verified
                              ? AppTheme.primaryGreen
                              : AppTheme.secondaryOrange,
                        ),
                        onPressed: () => adminCtrl.toggleFoodVerified(food),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        );
      },
    );
  }
}

class _TelemetryAdminTab extends ConsumerWidget {
  const _TelemetryAdminTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final telemetryAsync = ref.watch(adminTelemetryProvider);

    return telemetryAsync.when(
      loading: () => const LoadingView(message: 'Memuat telemetri model AI...'),
      error: (err, _) => ErrorView(
        message: err.toString(),
        onRetry: () => ref.invalidate(adminTelemetryProvider),
      ),
      data: (summary) {
        if (summary.totalScans == 0) {
          return EmptyView(
            icon: Icons.analytics_outlined,
            title: 'Belum Ada Data Telemetri Scan',
            subtitle:
                'Lakukan scan makanan di tab Scan agar log akurasi dan latensi inferensi muncul di sini.',
            action: OutlinedButton.icon(
              onPressed: () => ref.invalidate(adminTelemetryProvider),
              icon: const Icon(Icons.refresh),
              label: const Text('Muat Ulang'),
            ),
          );
        }

        return RefreshIndicator(
          onRefresh: () async => ref.invalidate(adminTelemetryProvider),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Row(
                children: [
                  Expanded(
                    child: _AdminMetricCard(
                      label: 'Total Scan',
                      value: '${summary.totalScans}',
                      color: AppTheme.primaryGreen,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _AdminMetricCard(
                      label: 'Akurasi Lapangan',
                      value: '${summary.accuracyPercent.toStringAsFixed(1)}%',
                      color: AppTheme.tertiaryTeal,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: _AdminMetricCard(
                      label: 'Rata-rata Latensi',
                      value: '${summary.avgInferenceMs.toStringAsFixed(0)} ms',
                      color: AppTheme.proteinColor,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _AdminMetricCard(
                      label: 'Koreksi Manual',
                      value: '${summary.manualCorrections}',
                      color: AppTheme.secondaryOrange,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              if (summary.topConfusions.isNotEmpty) ...[
                Text(
                  'Kelas Paling Sering Dikoreksi Pengguna',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                ),
                const SizedBox(height: 8),
                ...summary.topConfusions.map(
                  (c) => Card(
                    margin: const EdgeInsets.only(bottom: 8),
                    child: ListTile(
                      leading: const Icon(
                        Icons.swap_horiz_rounded,
                        color: AppTheme.secondaryOrange,
                      ),
                      title: Text('${c.predictedLabel} → ${c.finalLabel}'),
                      trailing: Chip(label: Text('${c.count}x')),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
              ],
              Text(
                'Riwayat Inferensi Terbaru',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
              ),
              const SizedBox(height: 8),
              ...summary.records.take(20).map(
                (r) => Card(
                  margin: const EdgeInsets.only(bottom: 8),
                  child: ListTile(
                    dense: true,
                    leading: Icon(
                      r.wasCorrected
                          ? Icons.edit_note_rounded
                          : Icons.check_circle_outline,
                      color: r.wasCorrected
                          ? AppTheme.secondaryOrange
                          : AppTheme.primaryGreen,
                    ),
                    title: Text(
                      r.wasCorrected
                          ? '${r.predictedLabel} → ${r.finalLabel}'
                          : r.finalLabel,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: Text(
                      '${DateFormat('dd/MM HH:mm').format(r.timestamp)} • '
                      'Conf ${(r.confidence * 100).toStringAsFixed(0)}% • '
                      '${r.inferenceMs} ms',
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _AdminMetricCard extends StatelessWidget {
  const _AdminMetricCard({
    required this.label,
    required this.value,
    required this.color,
  });

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              value,
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.bold,
                color: color,
              ),
            ),
            const SizedBox(height: 4),
            Text(label, style: Theme.of(context).textTheme.bodySmall),
          ],
        ),
      ),
    );
  }
}

class _CloudSyncAdminTab extends ConsumerStatefulWidget {
  const _CloudSyncAdminTab({required this.user});

  final AppUser user;

  @override
  ConsumerState<_CloudSyncAdminTab> createState() => _CloudSyncAdminTabState();
}

class _CloudSyncAdminTabState extends ConsumerState<_CloudSyncAdminTab> {
  bool _busy = false;
  String? _message;

  Future<void> _runSync(Future<String> Function() action) async {
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final msg = await action();
      if (mounted) setState(() => _message = msg);
    } catch (e) {
      if (mounted) {
        setState(() => _message = e.toString().replaceFirst('Bad state: ', ''));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bootstrap = ref.watch(firebaseBootstrapProvider);
    final adminCtrl = ref.read(adminControllerProvider);

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          child: ListTile(
            leading: Icon(
              bootstrap.isConfigured ? Icons.cloud_done : Icons.cloud_off,
              color: bootstrap.isConfigured
                  ? AppTheme.primaryGreen
                  : AppTheme.secondaryOrange,
            ),
            title: Text(
              bootstrap.isConfigured
                  ? 'Terhubung ke Cloud Firebase'
                  : 'Mode Lokal (Firebase Belum Dikonfigurasi)',
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            subtitle: Text(
              'Sesi aktif: ${widget.user.email} '
              '(${widget.user.isLocalDemo ? "Offline Admin" : "Cloud Admin"})',
            ),
          ),
        ),
        const SizedBox(height: 16),
        if (_message != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: Card(
              color: AppTheme.primaryGreen.withValues(alpha: 0.1),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Text(_message!),
              ),
            ),
          ),
        FilledButton.icon(
          onPressed: _busy
              ? null
              : () => _runSync(() async {
                    final r = await adminCtrl.publishCatalogToCloud(
                      adminEmail: widget.user.email,
                    );
                    return r.message;
                  }),
          icon: const Icon(Icons.publish_rounded),
          label: const Text('Publikasikan Katalog Gizi TKPI ke Cloud'),
        ),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          onPressed: _busy
              ? null
              : () => _runSync(() async {
                    final r = await adminCtrl.pullCatalogFromCloud();
                    return r.message;
                  }),
          icon: const Icon(Icons.download_rounded),
          label: const Text('Tarik Katalog Gizi dari Cloud ke SQLite'),
        ),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          onPressed: _busy
              ? null
              : () => _runSync(() async {
                    final r = await adminCtrl
                        .uploadTelemetryToCloud(widget.user.uid);
                    ref.invalidate(adminTelemetryProvider);
                    return r.message;
                  }),
          icon: const Icon(Icons.upload_file_outlined),
          label: const Text('Unggah Log Telemetri Model AI ke Cloud'),
        ),
      ],
    );
  }
}
