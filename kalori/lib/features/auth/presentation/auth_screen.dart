import 'package:flutter/material.dart';
import '../../../core/constants/app_constants.dart';

class AuthScreen extends StatelessWidget {
  const AuthScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Masuk Akun')),
      body: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.lock_outline_rounded,
              size: 56,
              color: Theme.of(context).colorScheme.primary,
            ),
            const SizedBox(height: 16),
            Text(
              'Autentikasi Firebase (Fase 5)',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
            ),
            const SizedBox(height: 8),
            const Text(
              'Untuk pengguna biasa, ${AppConstants.appName} berjalan penuh secara offline. Login hanya dibutuhkan untuk sinkronisasi cloud & Panel Admin pada Fase 5.',
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}
