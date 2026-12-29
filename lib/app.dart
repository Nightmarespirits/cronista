import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/theme/cronista_theme.dart';
import 'features/shell/cronista_shell.dart';
import 'state/cronista_providers.dart';

class CronistaApp extends ConsumerWidget {
  const CronistaApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themeMode = ref.watch(
      cronistaProvider.select((s) => s.readerPrefs.themeMode),
    );

    return MaterialApp(
      title: 'Cronista',
      debugShowCheckedModeBanner: false,
      theme: CronistaTheme.build(themeMode),
      home: const CronistaShell(),
    );
  }
}
