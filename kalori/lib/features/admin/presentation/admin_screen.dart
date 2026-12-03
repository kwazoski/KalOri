import 'package:flutter/material.dart';
import '../../../core/widgets/state_views.dart';

class AdminScreen extends StatelessWidget {
  const AdminScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Panel Admin')),
      body: const EmptyView(
        icon: Icons.admin_panel_settings_outlined,
        title: 'Panel Admin KalOri (Fase 5)',
        subtitle:
            'Manajemen data nutrisi terpusat, monitoring log akurasi model, dan sinkronisasi Firebase akan tersedia di Fase 5.',
      ),
    );
  }
}
