// lib/widgets/common/changed_on_server.dart
// Одно и то же изменили и здесь, и на сервере — событие или контакт.

import 'package:material_ui/material_ui.dart';

import '../../l10n/app_localizations.dart';
import '../ui/app_dialog.dart';

/// true — моя правка, false — как на сервере, null — вернуться к правке.
/// [rows] — поле и что в нём на сервере.
Future<bool?> askChangedOnServer(BuildContext context,
    {required String title, required List<(String, String)> rows}) {
  final l10n = AppLocalizations.of(context);
  return showAppDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(l10n.tr('eventChangedBody')),
          for (final (name, value) in rows) ...[
            const SizedBox(height: 12),
            Text(name, style: Theme.of(ctx).textTheme.labelMedium),
            Text(value, maxLines: 5, overflow: TextOverflow.ellipsis),
          ],
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: Text(l10n.tr('cancel'))),
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(l10n.tr('eventChangedTheirs'))),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(l10n.tr('eventChangedMine'))),
      ],
    ),
  );
}
