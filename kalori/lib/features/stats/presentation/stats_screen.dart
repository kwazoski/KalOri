import 'package:flutter/material.dart';
import '../../../core/widgets/state_views.dart';

class StatsScreen extends StatelessWidget {
  const StatsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Statistik & Grafik')),
      body: const EmptyView(
        icon: Icons.bar_chart_rounded,
        title: 'Analitik Nutrisi (Fase 4)',
        subtitle:
            'Grafik tren kalori mingguan/bulanan dan rasio makronutrien menggunakan fl_chart akan tersedia di Fase 4.',
      ),
    );
  }
}
