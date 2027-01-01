// lib/features/settings/widgets/domain_dialog.dart
// Окно «Добавить домен» — одно для «Защиты данных», «Блокировки трекеров» и
// «Безопасности соединения» (26.12.2026: у каждого экрана было своё, и на
// неверный домен одно молчало, а другое закрывалось, ничего не добавив).

import 'package:material_ui/material_ui.dart';

import '../../../l10n/app_localizations.dart';
import '../../../widgets/ui/app_dialog.dart';

/// Домен из введённого: без «@», «https://», пути и точки в конце; null —
/// на домен не похоже.
String? cleanDomain(String raw) {
  final d = raw
      .trim()
      .toLowerCase()
      .replaceFirst(RegExp(r'^[a-z][a-z0-9+.-]*://'), '')
      .replaceFirst(RegExp(r'^.*@'), '')
      .split(RegExp(r'[/:?#\s]'))
      .first
      .replaceFirst(RegExp(r'\.+$'), '');
  return RegExp(r'^[^.\s]+(\.[^.\s]+)+$').hasMatch(d) ? d : null;
}

/// Спросить домен. Неверный — подсказка под полем, окно остаётся.
Future<String?> askDomain(BuildContext context, {required String title, String hint = 'example.com'}) =>
    showAppDialog<String>(context: context, builder: (_) => _DomainDialog(title: title, hint: hint));

class _DomainDialog extends StatefulWidget {
  final String title;
  final String hint;
  const _DomainDialog({required this.title, required this.hint});

  @override
  State<_DomainDialog> createState() => _DomainDialogState();
}

class _DomainDialogState extends State<_DomainDialog> {
  final _ctrl = TextEditingController();
  bool _bad = false;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _done() {
    final d = cleanDomain(_ctrl.text);
    if (d == null) {
      setState(() => _bad = true);
    } else {
      Navigator.of(context).pop(d);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      scrollable: true,
      title: Text(widget.title),
      content: TextField(
        controller: _ctrl,
        autofocus: true,
        keyboardType: TextInputType.url,
        textInputAction: TextInputAction.done,
        onSubmitted: (_) => _done(),
        onChanged: (_) {
          if (_bad) setState(() => _bad = false);
        },
        decoration: InputDecoration(hintText: widget.hint, errorText: _bad ? l10n.tr('domainInvalid') : null),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(l10n.cancel)),
        FilledButton(onPressed: _done, child: Text(l10n.tr('add'))),
      ],
    );
  }
}
