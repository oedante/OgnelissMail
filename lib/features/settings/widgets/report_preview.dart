// lib/features/settings/widgets/report_preview.dart
// «Что в отчёте» (01.01.2027): состав пакета диагностики до отправки —
// файлы с размером и сведения целиком. Журнал виден на самом экране
// «Журнал».

import 'package:material_ui/material_ui.dart';

import '../../../core/logging/diagnostics_report.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/utils/format_bytes.dart';
import '../../../l10n/app_localizations.dart';
import '../../../widgets/common/app_sheet.dart';

/// Показать состав отчёта. true — человек нажал [action].
Future<bool> showReportPreview(BuildContext context, DiagnosticsPackage report, {required String action}) async =>
    await showAppSheet<bool>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => _ReportPreview(report: report, action: action),
    ) ??
    false;

class _ReportPreview extends StatelessWidget {
  final DiagnosticsPackage report;
  final String action;
  const _ReportPreview({required this.report, required this.action});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.85),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Flexible(
          child: ListView(shrinkWrap: true, padding: const EdgeInsets.symmetric(horizontal: Space.l), children: [
            Text(l10n.tr('reportContents'), style: theme.textTheme.titleLarge),
            const SizedBox(height: Space.s),
            Text(l10n.tr('reportContentsHint'), style: theme.textTheme.bodyMedium),
            for (final f in report.files)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(f.summary ? AppIcons.info : AppIcons.article),
                title: Text(l10n.tr(f.summary ? 'reportSummary' : 'logsTitle')),
                subtitle: Text('${f.name} · ${formatBytes(f.size, l10n)}'),
              ),
            SelectableText(report.summary, style: const TextStyle(fontFamily: 'monospace', fontSize: 12, height: 1.4)),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.all(Space.l),
          child: FilledButton(onPressed: () => Navigator.of(context).pop(true), child: Text(action)),
        ),
      ]),
    );
  }
}
