// Мост к старому Material для пакетов, ещё не перешедших на material_ui.
//
// С 20.12.2026 приложение на material_ui (HANDOFF 4.51): его Theme, Material
// и MaterialLocalizations — другие классы, чем у package:flutter/material.dart.
// Из наших зависимостей тему старого Material читает только flutter_html 3.0:
// тег <details> он рисует через ExpansionTile (нужны старые Theme, Material и
// MaterialLocalizations). Поэтому запасной показ письма через flutter_html
// оборачиваем здесь, а не всё приложение.
//
// Когда flutter_html перейдёт на material_ui — обёртку убрать.

// ignore: deprecated_member_use
import 'package:flutter/material.dart' as legacy;
import 'package:material_ui/material_ui.dart';

class LegacyMaterialScope extends StatelessWidget {
  const LegacyMaterialScope({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    // ignore: deprecated_member_use
    return MaterialUiCompatibilityBridge(
      child: legacy.Material(type: legacy.MaterialType.transparency, child: child),
    );
  }
}
