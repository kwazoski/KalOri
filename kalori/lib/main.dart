import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'app.dart';
import 'data/repositories/database_providers.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('id_ID', null);

  final container = ProviderContainer();
  await container.read(databaseSeederProvider).seedIfEmpty();

  runApp(
    UncontrolledProviderScope(
      container: container,
      child: const KalOriApp(),
    ),
  );
}
