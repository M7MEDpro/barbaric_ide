import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:simple_ide/app/ide_controller.dart';
import 'package:simple_ide/app/ide_shell.dart';
import 'package:simple_ide/features/settings/settings.dart';
import 'package:simple_ide/shared/tokens.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  PaintingBinding.instance.imageCache.maximumSize = 64;
  PaintingBinding.instance.imageCache.maximumSizeBytes = 16 << 20;
  final ide = IdeController(Settings.load());
  runApp(BarbaricIdeApp(controller: ide));
  ide.restoreSession();
}

typedef SimpleIdeApp = BarbaricIdeApp;

class BarbaricIdeApp extends StatelessWidget {
  const BarbaricIdeApp({super.key, required this.controller});

  final IdeController controller;

  @override
  Widget build(BuildContext context) {
    return ProviderScope(
      overrides: [ideProvider.overrideWith((ref) => controller)],
      child: MaterialApp(
        title: 'Barbaric IDE',
        debugShowCheckedModeBanner: false,
        theme: buildTheme(),
        home: const IdeShell(),
      ),
    );
  }
}
