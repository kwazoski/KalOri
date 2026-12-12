import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/firebase/firebase_bootstrap.dart';
import '../../../core/theme/app_theme.dart';
import '../../../data/repositories/firebase_auth_repository.dart';
import '../../../domain/entities/app_user.dart';
import '../application/auth_controller.dart';

class AuthScreen extends ConsumerStatefulWidget {
  const AuthScreen({super.key});

  @override
  ConsumerState<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends ConsumerState<AuthScreen> {
  final _emailCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  bool _isRegisterMode = false;

  @override
  void dispose() {
    _emailCtrl.dispose();
    _passwordCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bootstrap = ref.watch(firebaseBootstrapProvider);
    final userAsync = ref.watch(authStateStreamProvider);
    final actionState = ref.watch(authControllerProvider);
    final controller = ref.read(authControllerProvider.notifier);
    final currentUser = userAsync.valueOrNull;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Akun & Sinkronisasi Cloud'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _CloudStatusBanner(isConfigured: bootstrap.isConfigured),
          const SizedBox(height: 16),

          if (actionState.errorMessage != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Card(
                color: Theme.of(context)
                    .colorScheme
                    .error
                    .withValues(alpha: 0.12),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(
                    actionState.errorMessage!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              ),
            ),

          if (actionState.statusMessage != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Card(
                color: AppTheme.primaryGreen.withValues(alpha: 0.12),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(
                    actionState.statusMessage!,
                    style: const TextStyle(
                      color: AppTheme.primaryGreen,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ),

          if (currentUser != null)
            _SignedInAccountCard(
              user: currentUser,
              isCloudConfigured: bootstrap.isConfigured,
              isBusy: actionState.isBusy,
              controller: controller,
            )
          else
            _SignInFormCard(
              emailCtrl: _emailCtrl,
              passwordCtrl: _passwordCtrl,
              isRegisterMode: _isRegisterMode,
              isBusy: actionState.isBusy,
              onToggleMode: () =>
                  setState(() => _isRegisterMode = !_isRegisterMode),
              onSubmit: () async {
                final email = _emailCtrl.text.trim();
                final password = _passwordCtrl.text;
                if (email.isEmpty || password.length < 6) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text(
                        'Masukkan email valid dan password minimal 6 karakter.',
                      ),
                    ),
                  );
                  return;
                }
                if (_isRegisterMode) {
                  await controller.register(email, password);
                } else {
                  await controller.signIn(email, password);
                }
              },
              onLocalAdmin: () async {
                await controller.signInLocalAdmin();
                if (context.mounted) {
                  context.push('/admin');
                }
              },
            ),

          const SizedBox(height: 16),
          const Card(
            child: ListTile(
              leading: Icon(Icons.offline_bolt_outlined),
              title: Text('Tetap 100% Offline-First'),
              subtitle: Text(
                'Pengguna biasa tidak wajib login untuk memindai makanan, melihat database gizi, dan mencatat jurnal harian di ${AppConstants.appName}.',
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CloudStatusBanner extends StatelessWidget {
  const _CloudStatusBanner({required this.isConfigured});

  final bool isConfigured;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: isConfigured
              ? const [Color(0xFF1B8A5A), Color(0xFF00897B)]
              : const [Color(0xFF37474F), Color(0xFF263238)],
        ),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        children: [
          Icon(
            isConfigured ? Icons.cloud_done_rounded : Icons.cloud_off_rounded,
            color: Colors.white,
            size: 32,
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isConfigured
                      ? 'Firebase Cloud Terhubung'
                      : 'Mode Offline-First (Lokal SQLite)',
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                    fontSize: 15,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  isConfigured
                      ? 'Autentikasi Cloud, Backup Jurnal, dan Sinkronisasi Katalog Gizi aktif.'
                      : 'google-services.json belum dipasang. Anda tetap bisa memakai Mode Admin Lokal atau mengikuti FIREBASE_SETUP.md.',
                  style: const TextStyle(color: Colors.white70, fontSize: 12),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SignInFormCard extends StatelessWidget {
  const _SignInFormCard({
    required this.emailCtrl,
    required this.passwordCtrl,
    required this.isRegisterMode,
    required this.isBusy,
    required this.onToggleMode,
    required this.onSubmit,
    required this.onLocalAdmin,
  });

  final TextEditingController emailCtrl;
  final TextEditingController passwordCtrl;
  final bool isRegisterMode;
  final bool isBusy;
  final VoidCallback onToggleMode;
  final VoidCallback onSubmit;
  final VoidCallback onLocalAdmin;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              isRegisterMode ? 'Buat Akun Cloud Baru' : 'Masuk ke Akun Cloud',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: emailCtrl,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(
                labelText: 'Email',
                prefixIcon: Icon(Icons.email_outlined),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: passwordCtrl,
              obscureText: true,
              decoration: const InputDecoration(
                labelText: 'Password',
                prefixIcon: Icon(Icons.lock_outline),
              ),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: isBusy ? null : onSubmit,
              icon: isBusy
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Icon(isRegisterMode ? Icons.person_add : Icons.login),
              label: Text(isRegisterMode ? 'Daftar Akun' : 'Masuk'),
            ),
            TextButton(
              onPressed: isBusy ? null : onToggleMode,
              child: Text(
                isRegisterMode
                    ? 'Sudah punya akun? Masuk di sini'
                    : 'Belum punya akun? Daftar baru',
              ),
            ),
            const Divider(height: 24),
            OutlinedButton.icon(
              onPressed: isBusy ? null : onLocalAdmin,
              icon: const Icon(Icons.admin_panel_settings_outlined),
              label: const Text('Masuk Mode Admin Lokal (Offline)'),
            ),
          ],
        ),
      ),
    );
  }
}

class _SignedInAccountCard extends StatelessWidget {
  const _SignedInAccountCard({
    required this.user,
    required this.isCloudConfigured,
    required this.isBusy,
    required this.controller,
  });

  final AppUser user;
  final bool isCloudConfigured;
  final bool isBusy;
  final AuthController controller;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                CircleAvatar(
                  backgroundColor:
                      AppTheme.primaryGreen.withValues(alpha: 0.14),
                  child: Icon(
                    user.isAdmin
                        ? Icons.verified_user_rounded
                        : Icons.person_rounded,
                    color: AppTheme.primaryGreen,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        user.email,
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      Text(
                        user.isLocalDemo
                            ? 'Peran: Admin Lokal (SQLite)'
                            : (user.isAdmin
                                ? 'Peran: Cloud Admin'
                                : 'Peran: Pengguna Terdaftar'),
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            if (user.isAdmin) ...[
              FilledButton.icon(
                onPressed: () => context.push('/admin'),
                icon: const Icon(Icons.admin_panel_settings),
                label: const Text('Buka Panel Admin KalOri'),
              ),
              const SizedBox(height: 10),
            ],
            if (!user.isLocalDemo && isCloudConfigured) ...[
              OutlinedButton.icon(
                onPressed:
                    isBusy ? null : () => controller.backupJournal(user.uid),
                icon: const Icon(Icons.cloud_upload_outlined),
                label: const Text('Backup Jurnal & Profil ke Cloud'),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed:
                    isBusy ? null : () => controller.restoreJournal(user.uid),
                icon: const Icon(Icons.cloud_download_outlined),
                label: const Text('Pulihkan Jurnal dari Cloud'),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: isBusy ? null : controller.pullLatestFoodCatalog,
                icon: const Icon(Icons.sync),
                label: const Text('Perbarui Katalog Gizi dari Server'),
              ),
              const SizedBox(height: 10),
            ],
            TextButton.icon(
              onPressed: isBusy ? null : controller.signOut,
              icon: const Icon(Icons.logout),
              label: const Text('Keluar Akun'),
            ),
          ],
        ),
      ),
    );
  }
}
