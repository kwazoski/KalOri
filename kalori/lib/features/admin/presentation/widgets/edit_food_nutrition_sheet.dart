import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../data/datasource/local/app_database.dart';
import '../../application/admin_controller.dart';

class EditFoodNutritionSheet extends ConsumerStatefulWidget {
  const EditFoodNutritionSheet({super.key, required this.food});

  final Food food;

  @override
  ConsumerState<EditFoodNutritionSheet> createState() =>
      _EditFoodNutritionSheetState();
}

class _EditFoodNutritionSheetState
    extends ConsumerState<EditFoodNutritionSheet> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _catCtrl;
  late final TextEditingController _portionCtrl;
  late final TextEditingController _calCtrl;
  late final TextEditingController _protCtrl;
  late final TextEditingController _carbCtrl;
  late final TextEditingController _fatCtrl;
  late final TextEditingController _fiberCtrl;
  late final TextEditingController _sourceCtrl;
  late final TextEditingController _notesCtrl;
  late bool _verified;

  @override
  void initState() {
    super.initState();
    final f = widget.food;
    _nameCtrl = TextEditingController(text: f.name);
    _catCtrl = TextEditingController(text: f.category);
    _portionCtrl = TextEditingController(text: f.defaultPortionG.toString());
    _calCtrl = TextEditingController(text: f.caloriesPer100g.toString());
    _protCtrl = TextEditingController(text: f.proteinPer100g.toString());
    _carbCtrl = TextEditingController(text: f.carbsPer100g.toString());
    _fatCtrl = TextEditingController(text: f.fatPer100g.toString());
    _fiberCtrl = TextEditingController(text: (f.fiberPer100g ?? 0.0).toString());
    _sourceCtrl = TextEditingController(text: f.dataSource);
    _notesCtrl = TextEditingController(text: f.notes);
    _verified = f.verified;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _catCtrl.dispose();
    _portionCtrl.dispose();
    _calCtrl.dispose();
    _protCtrl.dispose();
    _carbCtrl.dispose();
    _fatCtrl.dispose();
    _fiberCtrl.dispose();
    _sourceCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 20, 20, 20 + bottomInset),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Edit Gizi: ${widget.food.modelClassName}',
              style: Theme.of(context).textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _nameCtrl,
                    decoration:
                        const InputDecoration(labelText: 'Nama Tampilan'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextField(
                    controller: _catCtrl,
                    decoration: const InputDecoration(labelText: 'Kategori'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _calCtrl,
                    keyboardType: TextInputType.number,
                    decoration:
                        const InputDecoration(labelText: 'Kalori / 100g'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextField(
                    controller: _portionCtrl,
                    keyboardType: TextInputType.number,
                    decoration:
                        const InputDecoration(labelText: 'Porsi Default (g)'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _protCtrl,
                    keyboardType: TextInputType.number,
                    decoration:
                        const InputDecoration(labelText: 'Protein (g)'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _carbCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'Karbo (g)'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _fatCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'Lemak (g)'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _fiberCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'Serat (g)'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _sourceCtrl,
              decoration: const InputDecoration(
                labelText: 'Sumber Data (mis. TKPI 2020 / USDA)',
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _notesCtrl,
              maxLines: 2,
              decoration: const InputDecoration(labelText: 'Catatan Verifikasi'),
            ),
            const SizedBox(height: 8),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text(
                'Sudah Diverifikasi Resmi (TKPI / USDA)',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              value: _verified,
              onChanged: (v) => setState(() => _verified = v),
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: () async {
                final f = widget.food;
                await ref.read(adminControllerProvider).updateFoodNutrition(
                      foodId: f.id,
                      name: _nameCtrl.text.isEmpty ? f.name : _nameCtrl.text,
                      category:
                          _catCtrl.text.isEmpty ? f.category : _catCtrl.text,
                      defaultPortionG:
                          double.tryParse(_portionCtrl.text) ?? f.defaultPortionG,
                      caloriesPer100g:
                          double.tryParse(_calCtrl.text) ?? f.caloriesPer100g,
                      proteinPer100g:
                          double.tryParse(_protCtrl.text) ?? f.proteinPer100g,
                      carbsPer100g:
                          double.tryParse(_carbCtrl.text) ?? f.carbsPer100g,
                      fatPer100g:
                          double.tryParse(_fatCtrl.text) ?? f.fatPer100g,
                      fiberPer100g: double.tryParse(_fiberCtrl.text),
                      dataSource: _sourceCtrl.text.isEmpty
                          ? f.dataSource
                          : _sourceCtrl.text,
                      verified: _verified,
                      notes: _notesCtrl.text,
                    );
                if (context.mounted) Navigator.of(context).pop(true);
              },
              icon: const Icon(Icons.save_outlined),
              label: const Text('Simpan Perubahan Data Gizi'),
            ),
          ],
        ),
      ),
    );
  }
}
