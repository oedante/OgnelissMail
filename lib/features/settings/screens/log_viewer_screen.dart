// lib/features/settings/screens/log_viewer_screen.dart
// Просмотр последних логов приложения для диагностики (вход Exchange/IMAP и пр.).
//
// Для ИТ-поддержки — пакет диагностики (ZIP: журнал + сводка об устройстве,
// ящиках и политике): «Отправить в поддержку» открывает письмо с вложением
// в самом приложении, «Сохранить» — системный диалог сохранения файла,
// «Поделиться» (Android) — любая почта или мессенджер.
// «Подробный журнал» на 24 часа добавляет протокольные записи движка.

import 'dart:async';
import 'dart:io';
import '../../../core/theme/app_icons.dart';
import '../../../core/platform/file_pick.dart' show FilePick;
import 'package:flutter/foundation.dart' show kIsWeb;

import 'package:material_ui/material_ui.dart';
import '../../../core/theme/tokens.dart';
import '../../../widgets/ui/help_hint.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/logging/app_logger.dart';
import '../../../core/logging/diagnostics_report.dart';
import '../../../data/providers/shared_prefs_provider.dart';
import '../../mail/providers/mail_providers.dart' show accountsProvider;
import '../../../l10n/app_localizations.dart';
import '../../../widgets/common/text_scale_cap.dart';
import '../../../widgets/common/inline_notice.dart' show copyText, showInlineError, showInlineNotice;
import '../../../widgets/ui/confirm_dialog.dart';
import '../widgets/report_preview.dart';
import '../../../widgets/ui/app_menu_button.dart';
import '../../../core/utils/app_date_format.dart';
import '../../../widgets/ui/motion_widgets.dart';

class LogViewerScreen extends ConsumerStatefulWidget {
  const LogViewerScreen({super.key});

  @override
  ConsumerState<LogViewerScreen> createState() => _LogViewerScreenState();
}

class _LogViewerScreenState extends ConsumerState<LogViewerScreen> {
  String _logs = '';
  bool _loading = true;
  bool _busy = false; // собирается пакет диагностики
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  bool get _desktop => !kIsWeb && (Platform.isWindows || Platform.isLinux || Platform.isMacOS);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final logs = await AppLogger.readRecentLogs(maxLines: 800);
    if (!mounted) return;
    setState(() { _logs = logs; _loading = false; });
    // Свежие записи — внизу: открываем сразу на них.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _scroll.hasClients) _scroll.jumpTo(_scroll.position.maxScrollExtent);
    });
  }

  Future<T?> _withBusy<T>(Future<T> Function() job) async {
    if (_busy) return null;
    setState(() => _busy = true);
    try {
      return await job();
    } catch (e, st) {
      AppLogger.error('Пакет диагностики', e, st);
      if (mounted) {
            showInlineError(AppLocalizations.of(context).tr('logPackageFailed'));
      }
      return null;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Пакет, состав которого человек увидел и согласился отправить
  /// ([action] — надпись на кнопке). null — передумал или не собрался.
  Future<File?> _confirmed(String action) async {
    final report = await _withBusy(() => DiagnosticsReport.build(ref));
    if (report == null || !mounted) return null;
    if (!await showReportPreview(context, report, action: action)) return null;
    return _withBusy(() => DiagnosticsReport.write(report));
  }

  /// Письмо в поддержку из самого приложения: адресат — SUPPORT_EMAIL,
  /// вложение — пакет диагностики. Без ящиков (вход не удался) писать не
  /// из чего — тогда «Поделиться» на Android и «Сохранить» на Windows.
  Future<void> _sendToSupport() async {
    final l10n = AppLocalizations.of(context);
    if (ref.read(accountsProvider).isEmpty) {
      _desktop ? await _saveFile() : await _sharePackage();
      return;
    }
    final file = await _confirmed(l10n.tr('logSendSupport'));
    if (file == null || !mounted) return;
    final q = <String, String>{
      if (AppConstants.supportEmail.isNotEmpty) 'to': AppConstants.supportEmail,
      'subject': l10n.tr('logSupportSubject').replaceAll('{app}', AppConstants.appName),
      'body': l10n.tr('logSupportBody'),
      'attachments': file.path,
    };
    unawaited(context.push(Uri(path: '/compose', queryParameters: q).toString()));
  }

  /// Сохранить пакет через системный диалог (Windows — «Сохранить как»,
  /// Android — выбор папки, например «Загрузки»).
  Future<void> _saveFile() async {
    final l10n = AppLocalizations.of(context);
    final report = await _withBusy(() => DiagnosticsReport.build(ref));
    if (report == null) return;
    final data = Uint8List.fromList(report.bytes);
    final saved = await FilePick.save(
      dialogTitle: l10n.tr('logSave'),
      fileName: DiagnosticsReport.fileName(),
      bytes: data,
    );
    if (saved == null) return;
    showInlineNotice(l10n.tr('logSaved').replaceAll('{path}', saved.shown));
  }

  /// Android: системное «Поделиться» — почта, мессенджер, диск.
  Future<void> _sharePackage() async {
    final l10n = AppLocalizations.of(context);
    final file = await _confirmed(l10n.tr('shareFile'));
    if (file == null) return;
    // Журнал (без текста писем) — для поддержки: политика «Поделиться»
    // организации его не запрещает, иначе ИТ не получит журнал.
    await SharePlus.instance.share(ShareParams(
      files: [XFile(file.path)],
      subject: l10n.tr('logSupportSubject').replaceAll('{app}', AppConstants.appName),
    ));
  }

  /// Windows: открыть папку журнала в Проводнике с выделенным файлом.
  Future<void> _openFolder() async {
    final l10n = AppLocalizations.of(context);
    final path = AppLogger.logFilePath;
    if (path == null) return;
    try {
      if (Platform.isWindows) {
        // Проводник понимает /select только с обратными слэшами.
        await Process.start('explorer.exe', ['/select,', path.replaceAll('/', r'\')]);
      } else {
        await Process.start(Platform.isMacOS ? 'open' : 'xdg-open', [File(path).parent.path]);
      }
    } catch (e) {
      AppLogger.warning('Не удалось открыть папку журнала: $e');
      copyText(path, '${l10n.tr('logPathCopied')} $path');
    }
  }

  Future<void> _toggleDetailed(bool on) async {
    final until = AppLogger.setDetailed(on ? const Duration(hours: 24) : null);
    final prefs = ref.read(sharedPrefsProvider);
    if (until == null) {
      await prefs.remove(AppLogger.detailedPrefsKey);
    } else {
      await prefs.setInt(AppLogger.detailedPrefsKey, until);
    }
    if (mounted) setState(() {});
  }

  Future<void> _clearLogs() async {
    final l10n = AppLocalizations.of(context);
    final ok = await confirmDestructive(context,
        title: l10n.tr('clearLogsQ'),
        message: l10n.tr('clearLogsWarn'),
        action: l10n.tr('clear'));
    if (!ok) return;
    await AppLogger.clearLogs();
    await _load();
    AppLogger.info(l10n.tr('logsCleared'));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);

    return Scaffold(
      appBar: TextScaleCapBar(child: AppBar(
        title: BarTitle(l10n.tr('logsTitle')),
        actions: [
          HelpButton(text: l10n.tr('logsHelp'), title: l10n.tr('logsTitle')),
          IconButton(
            icon: const Icon(AppIcons.support_agent),
            tooltip: l10n.tr('logSendSupport'),
            onPressed: _busy ? null : _sendToSupport,
          ),
          // Остальное — в меню (26.12.2026): семь значков подряд сжимали
          // заголовок до пары букв, а «Очистить» стояла рядом с «Поделиться».
          AppMenuButton<String>(
            tooltip: l10n.tr('more'),
            onSelected: (v) {
              switch (v) {
                case 'refresh':
                  unawaited(_load());
                case 'copy':
                  unawaited(Clipboard.setData(ClipboardData(text: _logs)));
                  showInlineNotice(l10n.tr('logsCopied'), duration: const Duration(seconds: 2));
                case 'save':
                  if (!_busy) unawaited(_saveFile());
                case 'share':
                  if (!_busy) unawaited(_sharePackage());
                case 'folder':
                  unawaited(_openFolder());
                case 'clear':
                  unawaited(_clearLogs());
              }
            },
            itemBuilder: (_) => [
              AppMenuEntry(value: 'refresh', icon: AppIcons.refresh, label: l10n.tr('refresh')),
              AppMenuEntry(value: 'copy', icon: AppIcons.content_copy, label: l10n.tr('copy')),
              AppMenuEntry(value: 'save', icon: AppIcons.save_alt, label: l10n.tr('logSave')),
              if (!_desktop) AppMenuEntry(value: 'share', icon: AppIcons.share, label: l10n.tr('shareFile')),
              if (_desktop) AppMenuEntry(value: 'folder', icon: AppIcons.folder_open, label: l10n.tr('logOpenFolder')),
              const AppMenuEntry.divider(),
              AppMenuEntry(value: 'clear', icon: AppIcons.delete_sweep, label: l10n.tr('clear'), destructive: true),
            ],
          ),
        ],
      )),
      body: _loading
          ? const LoadingCenter()
          : Column(
              children: [
                SizedBox(height: Space.xs, child: _busy ? const LinearProgressIndicator() : null),
                SwitchListTile(
                  dense: true,
                  value: AppLogger.detailed,
                  onChanged: _toggleDetailed,
                  title: Text(l10n.tr('logDetailed')),
                  subtitle: Text(AppLogger.detailed
                      ? l10n.tr('logDetailedOn').replaceAll(
                          '{until}',
                          AppDateFormat.time(context, AppLogger.detailedUntil!))
                      : l10n.tr('logDetailedHint')),
                ),
                const Divider(height: 1),
                Expanded(
                  child: SingleChildScrollView(
                    controller: _scroll,
                    padding: const EdgeInsets.all(Space.m),
                    child: SelectableText(
                      _logs.isEmpty ? (l10n.tr('logsEmpty')) : _logs,
                      style: const TextStyle(fontFamily: 'monospace', fontSize: 12, height: 1.4),
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}
