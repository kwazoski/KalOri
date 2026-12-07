import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/calorie_calculator.dart';
import '../../../core/widgets/state_views.dart';
import '../../../data/datasource/local/app_database.dart';
import '../../../data/repositories/database_providers.dart';

class ProfileScreen extends ConsumerStatefulWidget {
  const ProfileScreen({super.key});

  @override
  ConsumerState<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends ConsumerState<ProfileScreen> {
  final _ageCtrl = TextEditingController();
  final _weightCtrl = TextEditingController();
  final _heightCtrl = TextEditingController();

  String _gender = 'Laki-laki';
  ActivityLevel _activity = ActivityLevel.moderate;
  NutritionGoal _goal = NutritionGoal.maintain;
  bool _initialized = false;

  @override
  void dispose() {
    _ageCtrl.dispose();
    _weightCtrl.dispose();
    _heightCtrl.dispose();
    super.dispose();
  }

  void _syncFromProfile(UserProfile profile) {
    if (_initialized) return;
    _ageCtrl.text = profile.age.toString();
    _weightCtrl.text = profile.weightKg.toStringAsFixed(0);
    _heightCtrl.text = profile.heightCm.toStringAsFixed(0);
    _gender = profile.gender;
    _activity = ActivityLevel.values.firstWhere(
      (e) => e.name == profile.activityLevel,
      orElse: () => ActivityLevel.moderate,
    );
    _goal = NutritionGoal.values.firstWhere(
      (e) => e.name == profile.goal,
      orElse: () => NutritionGoal.maintain,
    );
    _initialized = true;
  }

  Future<void> _saveProfile(int profileId) async {
    final age = int.tryParse(_ageCtrl.text) ?? 25;
    final weight = double.tryParse(_weightCtrl.text) ?? 65;
    final height = double.tryParse(_heightCtrl.text) ?? 170;

    final target = CalorieCalculator.calculateDailyTarget(
      age: age,
      weightKg: weight,
      heightCm: height,
      gender: _gender,
      activityLevel: _activity,
      goal: _goal,
    );

    final db = ref.read(appDatabaseProvider);
    await (db.update(db.userProfiles)..where((t) => t.id.equals(profileId)))
        .write(
      UserProfilesCompanion(
        age: Value(age),
        weightKg: Value(weight),
        heightCm: Value(height),
        gender: Value(_gender),
        activityLevel: Value(_activity.name),
        goal: Value(_goal.name),
        targetCalories: Value(target),
        updatedAt: Value(DateTime.now()),
      ),
    );

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Profil disimpan! Target kalori: ${target.toStringAsFixed(0)} kkal/hari',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final profileAsync = ref.watch(userProfileProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Profil & Target Kalori'),
        actions: [
          IconButton(
            tooltip: 'Masuk / Akun',
            icon: const Icon(Icons.login),
            onPressed: () => context.push('/auth'),
          ),
        ],
      ),
      body: profileAsync.when(
        loading: () => const LoadingView(),
        error: (err, _) => ErrorView(message: err.toString()),
        data: (profile) {
          if (profile == null) {
            return const EmptyView(
              title: 'Profil belum tersedia',
              subtitle: 'Silakan restart aplikasi untuk inisialisasi profil.',
            );
          }

          _syncFromProfile(profile);

          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              // Hero Target Banner
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFF1B8A5A), Color(0xFF00897B)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.2),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.track_changes,
                        color: Colors.white,
                        size: 30,
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Target Kalori Harian',
                            style: TextStyle(color: Colors.white70, fontSize: 13),
                          ),
                          Text(
                            '${profile.targetCalories.toStringAsFixed(0)} kkal / hari',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 22,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Data Fisik',
                        style: Theme.of(context).textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.bold,
                            ),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _ageCtrl,
                              keyboardType: TextInputType.number,
                              decoration:
                                  const InputDecoration(labelText: 'Usia (thn)'),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: DropdownButtonFormField<String>(
                              initialValue: _gender,
                              decoration: const InputDecoration(
                                labelText: 'Jenis Kelamin',
                              ),
                              items: const [
                                DropdownMenuItem(
                                  value: 'Laki-laki',
                                  child: Text('Laki-laki'),
                                ),
                                DropdownMenuItem(
                                  value: 'Perempuan',
                                  child: Text('Perempuan'),
                                ),
                              ],
                              onChanged: (v) {
                                if (v != null) setState(() => _gender = v);
                              },
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _weightCtrl,
                              keyboardType: TextInputType.number,
                              decoration:
                                  const InputDecoration(labelText: 'Berat (kg)'),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: TextField(
                              controller: _heightCtrl,
                              keyboardType: TextInputType.number,
                              decoration:
                                  const InputDecoration(labelText: 'Tinggi (cm)'),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),

              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Aktivitas & Tujuan',
                        style: Theme.of(context).textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.bold,
                            ),
                      ),
                      const SizedBox(height: 12),
                      DropdownButtonFormField<ActivityLevel>(
                        initialValue: _activity,
                        isExpanded: true,
                        decoration:
                            const InputDecoration(labelText: 'Level Aktivitas'),
                        items: ActivityLevel.values
                            .map(
                              (a) => DropdownMenuItem(
                                value: a,
                                child: Text(a.label),
                              ),
                            )
                            .toList(),
                        onChanged: (v) {
                          if (v != null) setState(() => _activity = v);
                        },
                      ),
                      const SizedBox(height: 12),
                      DropdownButtonFormField<NutritionGoal>(
                        initialValue: _goal,
                        isExpanded: true,
                        decoration: const InputDecoration(labelText: 'Tujuan'),
                        items: NutritionGoal.values
                            .map(
                              (g) => DropdownMenuItem(
                                value: g,
                                child: Text(g.label),
                              ),
                            )
                            .toList(),
                        onChanged: (v) {
                          if (v != null) setState(() => _goal = v);
                        },
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),

              FilledButton.icon(
                onPressed: () => _saveProfile(profile.id),
                icon: const Icon(Icons.save_outlined),
                label: const Text('Hitung & Simpan Target'),
              ),
              const SizedBox(height: 20),
              Card(
                child: ListTile(
                  leading: CircleAvatar(
                    backgroundColor:
                        AppTheme.primaryGreen.withValues(alpha: 0.12),
                    child: const Icon(
                      Icons.eco_rounded,
                      color: AppTheme.primaryGreen,
                    ),
                  ),
                  title: const Text(
                    AppConstants.appName,
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  subtitle: const Text(
                    '${AppConstants.appTagline}\nVersi ${AppConstants.appVersion}',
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
