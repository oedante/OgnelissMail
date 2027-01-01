// lib/features/storage/screens/storage_screen.dart
// Хранилище/квота: размер локального кэша ящика + очистка по возрасту и по размеру.
// Размер ящика на телефоне — фактический объём текстов писем (с 1.5.6; раньше
// — колонка emails.size, которую ActiveSync не заполняет: было «0 Б»).
// «Тяжёлые письма» — по размеру с сервера, а без него — по тексту и списку
// вложений письма.
//
// 22.12.2026 (снимки владельца и отзыв пользователя: «5.0 МБ или 50.0?»,
// «квота — чем занято?»): наверху — всё место приложения на телефоне, как
// на плитке «Хранилище» (база и вложения), и «Оптимизировать хранилище»
// при базе, а не при кэше; у кэша — только занятое, порог — у ползунка
// (было «0 Б / 50.0 МБ», порог читали как размер). Квота, размер ящика и
// очистка — для выбранного ящика (выбор, если ящиков несколько; раньше —
// молча для открытого), у квоты — что она значит у Google и iCloud.

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/tokens.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/database/app_database.dart';
import '../../../data/models/account_model.dart';
import '../../../l10n/app_localizations.dart';
import '../../mail/providers/mail_providers.dart';
import '../../../services/mail/email_actions_service.dart';
import '../../../data/providers/database_provider.dart';
import '../../../data/models/mail_quota.dart';
import '../../../services/mail/imap/imap_service.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/logging/app_logger.dart';
import '../../../services/maintenance/maintenance_service.dart';
import '../../../services/mail/attachment_cache_service.dart';
import '../../../widgets/common/text_scale_cap.dart';
import '../../../widgets/ui/settings_group.dart' show SettingsSectionTitle;
import '../../../core/utils/format_bytes.dart';
import '../../../widgets/ui/confirm_dialog.dart';
import '../../../widgets/ui/motion_widgets.dart';
import '../../../widgets/ui/app_dialog.dart';
import '../../../widgets/common/inline_notice.dart' show showActionError;

/// Ящик Google: его 15 ГБ — общие с Google Диском и Фото.
@visibleForTesting
bool storageIsGoogle(AccountModel a) =>
    a.type == AccountType.google || _hostIn(a.imapServer, const ['gmail.com', 'googlemail.com']) ||
    _domainIn(a.email, const ['gmail.com', 'googlemail.com']);

/// Ящик iCloud: почта занимает общее место iCloud (с iCloud Drive и Фото).
@visibleForTesting
bool storageIsICloud(AccountModel a) =>
    _hostIn(a.imapServer, const ['mail.me.com']) || _domainIn(a.email, const ['icloud.com', 'me.com', 'mac.com']);

bool _hostIn(String? host, List<String> domains) {
  final h = (host ?? '').trim().toLowerCase();
  return h.isNotEmpty && domains.any((d) => h == d || h.endsWith('.$d'));
}

bool _domainIn(String email, List<String> domains) {
  final at = email.lastIndexOf('@');
  return at >= 0 && domains.contains(email.substring(at + 1).trim().toLowerCase());
}

class StorageScreen extends ConsumerStatefulWidget {
  const StorageScreen({super.key});
  @override
  ConsumerState<StorageScreen> createState() => _StorageScreenState();
}

class _StorageScreenState extends ConsumerState<StorageScreen> {
  ({int count, int bytes, int withText})? _stats;
  bool _loading = true;
  bool _busy = false;

  /// Итог последнего действия — строкой на экране: «Подходящих писем не
  /// найдено», «Перемещено…». Раньше нажатие без результата выглядело
  /// неработающим (26.12.2026).
  String? _note;

  /// Сжатие закончено — под кнопкой «Хранилище оптимизировано».
  bool _optimized = false;
  MailQuota? _quota;          // квота на сервере (IMAP QUOTA); null — недоступна
  bool _quotaLoading = true;
  int _cacheBytes = 0;        // сколько занимают скачанные вложения
  int _cacheFiles = 0;
  int _cacheMax = AttachmentCacheService.defaultMaxBytes;
  int _dbBytes = 0;           // файл базы целиком (как на плитке «Хранилище»)
  int _dbFree = 0;            // свободно внутри базы — вернёт сжатие

  /// Выбранный ящик (квота, размер, очистка); сначала — открытый.
  String? _accountId;

  /// Для какого ящика загружены размер и квота: список ящиков может прийти
  /// позже экрана, а выбранный ящик — исчезнуть (удалили, отключили).
  String? _loadedFor;

  /// Размер с единицами на языке интерфейса.
  String _fb(int bytes) => formatBytes(bytes, AppLocalizations.of(context));

  AppDatabase get _db => ref.read(databaseProvider);

  List<AccountModel> get _accounts => [for (final a in ref.read(accountsProvider)) if (a.isActive) a];

  AccountModel? get _account {
    final list = _accounts;
    return list.where((a) => a.id == _accountId).firstOrNull ??
        list.where((a) => a.id == ref.read(activeAccountProvider)?.id).firstOrNull ??
        list.firstOrNull;
  }

  @override
  void initState() {
    super.initState();
    _accountId = ref.read(activeAccountProvider)?.id;
    ref.listenManual(accountsProvider, (_, _) => _loadAccount());
    _loadAccount(force: true);
    unawaited(_loadCache());
    unawaited(_loadDb());
  }

  Future<void> _loadDb() async {
    try {
      final total = await _db.fileBytes();
      final free = await _db.freeBytes();
      if (mounted) setState(() { _dbBytes = total; _dbFree = free; });
    } catch (e) {
      AppLogger.debug('Хранилище: размер базы — $e');
    }
  }

  void _selectAccount(String id) {
    if (id == _account?.id) return;
    setState(() => _accountId = id);
    _loadAccount();
  }

  /// Размер ящика и квота — для выбранного ящика, если ещё не загружены.
  void _loadAccount({bool force = false}) {
    final id = _account?.id;
    if (!force && id == _loadedFor) return;
    _loadedFor = id;
    if (!force && mounted) {
      setState(() {
        _stats = null;
        _quota = null;
        _quotaLoading = true;
      });
    }
    _loadStats();
    _loadQuota();
  }

  Future<void> _loadCache() async {
    final cache = ref.read(attachmentCacheProvider);
    // Сначала сверить индекс с диском (1.7.2): после очистки кэша системой
    // экран показывал размер и число файлов, которых уже нет.
    try {
      await cache.reconcile();
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _cacheBytes = cache.currentBytes;
      _cacheFiles = cache.fileCount;
      _cacheMax = cache.maxBytes;
    });
  }

  /// Очистка кэша вложений. Предупреждаем честно: данные не теряются —
  /// файлы лежат на сервере и скачаются снова при открытии.
  Future<void> _clearCache() async {
    final l10n = AppLocalizations.of(context);
    final ok = await showAppDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.tr('clearCacheQ')),
        content: Text(
          l10n.tr('clearCacheDesc').replaceAll('{size}', _fb(_cacheBytes)),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(l10n.tr('cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(l10n.tr('clear')),
          ),
        ],
      ),
    );
    if (ok != true) return;

    await ref.read(attachmentCacheProvider).clear();
    if (!mounted) return;
    await _loadCache();
    if (!mounted) return;
    AppLogger.info(l10n.tr('cacheCleared'));
  }

  /// Сжатие базы (VACUUM) — освобождает место на диске после удалений. Операция
  /// перезаписывает файл БД целиком, поэтому с индикатором занятости.
  Future<void> _optimizeDb() async {
    final l10n = AppLocalizations.of(context);
    setState(() => _busy = true);
    try {
      await ref.read(maintenanceServiceProvider).runNow();
    } catch (e) {
      showActionError(e, l10n);
    }
    if (!mounted) return;
    setState(() => _busy = false);
    await _loadStats();
    await _loadDb();
    if (mounted) setState(() => _optimized = true);
    AppLogger.info(l10n.tr('storageOptimized'));
  }

  /// Квота на сервере — сеть, поэтому грузим отдельно и молча (не мешаем экрану).
  Future<void> _loadQuota() async {
    final acc = _account;
    // QUOTA — только для IMAP-аккаунтов (как в sync: не EAS и не EWS/Exchange).
    if (acc == null || acc.usesEas || acc.usesEws || acc.isExchange) {
      if (mounted) setState(() => _quotaLoading = false);
      return;
    }
    MailQuota? q;
    try {
      q = await ref.read(imapServiceProvider).getServerQuota(acc);
    } catch (e) {
      // Без сети: раздел просто не показывается, а не грузится вечно.
      AppLogger.warning('Квота ящика не получена: $e');
    }
    // Пока шёл запрос, выбрали другой ящик — ответ уже не про него.
    if (mounted && _account?.id == acc.id) setState(() { _quota = q; _quotaLoading = false; });
  }

  Future<void> _loadStats() async {
    final acc = _account;
    if (acc == null) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    final s = await _db.mailboxStats(acc.id);
    if (mounted && _account?.id == acc.id) setState(() { _stats = s; _loading = false; });
  }

  int _epochSecDaysAgo(int days) =>
      DateTime.now().subtract(Duration(days: days)).millisecondsSinceEpoch ~/ 1000;

  /// Показать предпросмотр и, при подтверждении, выполнить очистку.
  Future<void> _cleanup(AppLocalizations l10n, {int? olderThanDays, int? largerThanBytes, required String title}) async {
    final acc = _account;
    if (acc == null) return;
    final olderSec = olderThanDays != null ? _epochSecDaysAgo(olderThanDays) : null;

    setState(() {
      _busy = true;
      _note = null;
    });
    final st = await _db.cleanupStats(acc.id, olderThanEpochSec: olderSec, largerThanBytes: largerThanBytes);
    if (mounted) setState(() => _busy = false);
    if (!mounted) return;

    if (st.count == 0) {
      setState(() => _note = l10n.tr('noMatchingMail'));
      return;
    }

    final ok = await confirmDestructive(context,
        title: title,
        message: l10n.tr('moveToTrashConfirm').replaceAll('{count}', '${st.count}').replaceAll('{size}', _fb(st.bytes)),
        action: l10n.tr('cleanUp'));
    if (!ok) return;

    setState(() => _busy = true);
    final items = await _db.cleanupCandidates(acc.id, olderThanEpochSec: olderSec, largerThanBytes: largerThanBytes);
    final done = await ref.read(emailActionsProvider).cleanupDelete(acc, items);
    await ref.read(emailsProvider.notifier).refresh();
    await _loadStats();
    await _loadDb();
    if (!mounted) return;
    setState(() => _busy = false);
    setState(() => _note = l10n.tr('movedToTrashN').replaceAll('{done}', '$done'));
  }

  Future<void> _customDays(AppLocalizations l10n) async {
    final ctrl = TextEditingController(text: '90');
    final days = await showAppDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.tr('olderThanDaysField')),
        content: TextField(controller: ctrl, keyboardType: TextInputType.number, autofocus: true,
            onSubmitted: (v) => Navigator.pop(ctx, int.tryParse(v)),
            decoration: InputDecoration(labelText: l10n.tr('daysField'))),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(l10n.tr('cancel'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, int.tryParse(ctrl.text)), child: Text(l10n.tr('next'))),
        ],
      ),
    );
    if (days != null && days > 0) {
      await _cleanup(l10n, olderThanDays: days, title: l10n.tr('olderThanNDays').replaceAll('{n}', '$days'));
    }
  }

  Future<void> _customSize(AppLocalizations l10n) async {
    final ctrl = TextEditingController(text: '1');
    final mb = await showAppDialog<double>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.tr('largerThanMbField')),
        content: TextField(controller: ctrl, keyboardType: TextInputType.number, autofocus: true,
            onSubmitted: (v) => Navigator.pop(ctx, double.tryParse(v.replaceAll(',', '.'))),
            decoration: InputDecoration(labelText: l10n.tr('mbUnit'))),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(l10n.tr('cancel'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, double.tryParse(ctrl.text.replaceAll(',', '.'))), child: Text(l10n.tr('next'))),
        ],
      ),
    );
    if (mb != null && mb > 0) {
      await _cleanup(l10n, largerThanBytes: (mb * 1024 * 1024).round(), title: l10n.tr('largerThanNMb').replaceAll('{n}', formatDecimal(mb, l10n)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    ref.watch(accountsProvider);
    final accounts = _accounts;
    final acc = _account;

    return Scaffold(
      appBar: TextScaleCapBar(child: AppBar(title: BarTitle(l10n.tr('storage')))),
      body: _loading
          ? const LoadingCenter()
          : ListView(
              padding: const EdgeInsets.all(Space.l),
              children: [
                // Разделы — серыми полосами, содержимое — на подложке группы
                // настроек (как остальные экраны настроек, 11.10.2026).
                // Всё место приложения на телефоне — те же числа, что на
                // плитке «Хранилище» в «Моих аккаунтах».
                SettingsSectionTitle(l10n.tr('storageOnDevice')),
                _Panel(
                  key: const ValueKey('storage_on_device'),
                  child: Padding(
                    padding: const EdgeInsets.all(Space.l),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _fb(_cacheBytes + _dbBytes),
                          style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: Space.s),
                        _SplitBar(parts: [
                          (theme.colorScheme.primary, _cacheBytes),
                          (theme.colorScheme.tertiary, _dbBytes),
                        ]),
                        const SizedBox(height: Space.s),
                        _Legend(color: theme.colorScheme.primary, label: l10n.tr('boardStorageFiles'), value: _fb(_cacheBytes)),
                        _Legend(color: theme.colorScheme.tertiary, label: l10n.tr('boardStorageDb'), value: _fb(_dbBytes)),
                        const SizedBox(height: Space.xs),
                        Text(
                          l10n.tr('storageOnDeviceNote'),
                          style: theme.textTheme.bodySmall?.copyWith(color: AppColors.mutedText(context)),
                        ),
                        // Свободное после удалений место внутри базы — меньше
                        // мегабайта не стоит упоминания.
                        if (_dbFree >= 1024 * 1024) ...[
                          const SizedBox(height: Space.xs),
                          Text(
                            l10n.tr('storageReclaimable').replaceAll('{size}', _fb(_dbFree)),
                            style: theme.textTheme.bodySmall,
                          ),
                        ],
                        const SizedBox(height: Space.m),
                        // Сжатие БД (VACUUM): после удаления писем/очистки Корзины
                        // файл SQLite не уменьшается сам — место освобождается
                        // только VACUUM. Раньше метод db.vacuum() не вызывался
                        // нигде, и БД росла на диске без сжатия.
                        SizedBox(
                          width: double.infinity,
                          child: OutlinedButton.icon(
                            icon: const Icon(AppIcons.compress, size: 18),
                            label: Text(l10n.tr('optimizeStorage')),
                            onPressed: _busy ? null : _optimizeDb,
                          ),
                        ),
                        if (_optimized) ...[
                          const SizedBox(height: Space.s),
                          Semantics(
                            liveRegion: true,
                            child: Text(l10n.tr('storageOptimized'),
                                style: theme.textTheme.bodySmall?.copyWith(color: AppColors.mutedText(context))),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),

                SettingsSectionTitle(l10n.tr('attachmentCache')),
                _Panel(
                  child: Padding(
                    padding: const EdgeInsets.all(Space.l),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Только занятое: порог — у ползунка ниже. Было
                        // «0 Б / 50.0 МБ», и порог читали как размер.
                        Text(
                          _fb(_cacheBytes),
                          key: const ValueKey('storage_cache_used'),
                          style: theme.textTheme.headlineSmall
                              ?.copyWith(fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: Space.xs),
                        Text(
                          l10n.tr('cacheFilesDesc').replaceAll('{n}', '$_cacheFiles'),
                          style: theme.textTheme.bodySmall,
                        ),
                        const SizedBox(height: Space.s),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: LinearProgressIndicator(
                            value: _cacheMax > 0
                                ? (_cacheBytes / _cacheMax).clamp(0.0, 1.0)
                                : 0,
                            minHeight: 6,
                            backgroundColor: theme.colorScheme.surfaceContainerHighest,
                          ),
                        ),
                        const SizedBox(height: Space.l),

                        // Порог автоочистки
                        Text(l10n.tr('autoCleanupThreshold'),
                            style: theme.textTheme.bodyMedium),
                        Text(
                          l10n.tr('cacheOverflowHint'),
                          style: theme.textTheme.bodySmall
                              ?.copyWith(color: AppColors.mutedText(context)),
                        ),
                        Row(
                          children: [
                            Expanded(
                              child: Slider(
                                value: _cacheMax.toDouble(),
                                min: AttachmentCacheService.minBytes.toDouble(),
                                max: AttachmentCacheService.maxAllowedBytes.toDouble(),
                                divisions: (AttachmentCacheService.maxAllowedBytes -
                                        AttachmentCacheService.minBytes) ~/
                                    AttachmentCacheService.stepBytes,
                                label: _fb(_cacheMax),
                                onChanged: (v) =>
                                    setState(() => _cacheMax = v.round()),
                                onChangeEnd: (v) async {
                                  final cache = ref.read(attachmentCacheProvider);
                                  await cache.setMaxBytes(v.round());
                                  await _loadCache();
                                },
                              ),
                            ),
                            SizedBox(
                              width: 74,
                              child: Text(_fb(_cacheMax),
                                  key: const ValueKey('storage_cache_threshold'),
                                  textAlign: TextAlign.end,
                                  style: theme.textTheme.bodyMedium),
                            ),
                          ],
                        ),
                        const SizedBox(height: Space.xs),
                        SizedBox(
                          width: double.infinity,
                          child: OutlinedButton.icon(
                            icon: const Icon(AppIcons.delete_sweep, size: 18),
                            label: Text(l10n.tr('clearCache')),
                            onPressed: _cacheBytes == 0 ? null : _clearCache,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

                // Дальше — для одного ящика: какого, видно и можно выбрать
                // (раньше — молча для открытого в ленте).
                if (accounts.length > 1) ...[
                  SettingsSectionTitle(l10n.tr('storageMailbox')),
                  Wrap(
                    spacing: Space.s,
                    runSpacing: Space.s,
                    children: [
                      for (final a in accounts)
                        ChoiceChip(
                          key: ValueKey('storage_account_${a.id}'),
                          label: Text(a.displayName.trim().isNotEmpty ? a.displayName : a.email),
                          tooltip: a.email,
                          selected: a.id == acc?.id,
                          onSelected: _busy ? null : (_) => _selectAccount(a.id),
                        ),
                    ],
                  ),
                ],

                // Квота на сервере (IMAP QUOTA)
                if (_quotaLoading || _quota != null) SettingsSectionTitle(l10n.tr('serverQuota')),
                if (_quotaLoading || _quota != null)
                  _Panel(
                    key: const ValueKey('storage_quota'),
                    child: Padding(
                      padding: const EdgeInsets.all(Space.l),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (_quotaLoading)
                            const LinearProgressIndicator(minHeight: 2)
                          else if (_quota != null) ...[
                            Text(
                              _quota!.limitBytes != null
                                  ? l10n.tr('quotaOfLimit')
                                      .replaceAll('{used}', _fb(_quota!.usedBytes))
                                      .replaceAll('{limit}', _fb(_quota!.limitBytes!))
                                  : _fb(_quota!.usedBytes),
                              style: theme.textTheme.headlineSmall
                                  ?.copyWith(fontWeight: FontWeight.bold),
                            ),
                            if (_quota!.usedFraction != null) ...[
                              const SizedBox(height: Space.s),
                              ClipRRect(
                                borderRadius: BorderRadius.circular(4),
                                child: LinearProgressIndicator(
                                  value: _quota!.usedFraction,
                                  minHeight: 8,
                                  backgroundColor: theme.colorScheme.surfaceContainerHighest,
                                  color: _quota!.isNearLimit
                                      ? AppColors.errorRed
                                      : theme.colorScheme.primary,
                                ),
                              ),
                              const SizedBox(height: Space.xs),
                              Text(
                                l10n.tr('quotaUsedFree')
                                    .replaceAll('{pct}', formatDecimal(_quota!.usedFraction! * 100, l10n))
                                    .replaceAll('{free}', _fb(_quota!.freeBytes ?? 0)),
                                style: theme.textTheme.bodySmall,
                              ),
                              if (_quota!.isNearLimit) ...[
                                const SizedBox(height: Space.s),
                                Row(
                                  children: [
                                    const Icon(AppIcons.warning,
                                        size: 16, color: AppColors.errorRed),
                                    const SizedBox(width: Space.xs),
                                    Expanded(
                                      child: Text(
                                        l10n.tr('mailboxAlmostFull'),
                                        style: Theme.of(context).textTheme.bodySmall
                                            ?.copyWith(color: AppColors.errorText(context)),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ] else
                              Text(l10n.tr('noLimitSet'),
                                  style: theme.textTheme.bodySmall),
                            // Что это за место и как его освободить
                            // (отзыв: «чем занято? где посмотреть, чтобы
                            // очистить?»). У Google и iCloud место общее с
                            // файлами и фото — письма могут быть малой его
                            // частью.
                            if (acc != null) ...[
                              const SizedBox(height: Space.s),
                              Text(
                                storageIsGoogle(acc)
                                    ? l10n.tr('quotaHintGoogle')
                                    : storageIsICloud(acc)
                                        ? l10n.tr('quotaHintICloud')
                                        : l10n.tr('quotaHintMail'),
                                key: const ValueKey('storage_quota_hint'),
                                style: theme.textTheme.bodySmall?.copyWith(color: AppColors.mutedText(context)),
                              ),
                            ],
                          ],
                        ],
                      ),
                    ),
                  ),

                // Размер ящика (локальный кэш)
                SettingsSectionTitle(l10n.tr('mailboxSizeLocal')),
                _Panel(
                  child: Padding(
                    padding: const EdgeInsets.all(Space.l),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(_stats != null ? _fb(_stats!.bytes) : '—',
                            style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold)),
                        Text(
                            l10n
                                .tr('mailboxTextStored')
                                .replaceAll('{n}', '${_stats?.count ?? 0}')
                                .replaceAll('{m}', '${_stats?.withText ?? 0}'),
                            style: TextStyle(color: AppColors.mutedText(context))),
                        const SizedBox(height: Space.xs),
                        Text(
                          l10n.tr('mailboxSizeNote'),
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(color: AppColors.mutedText(context)),
                        ),
                      ],
                    ),
                  ),
                ),

                if (_busy) const Padding(padding: EdgeInsets.only(top: Space.m), child: LinearProgressIndicator()),
                if (_note != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(Space.l, Space.m, Space.l, 0),
                    child: Semantics(
                      liveRegion: true,
                      child: Text(_note!, key: const ValueKey('storage_note'), style: theme.textTheme.bodyMedium),
                    ),
                  ),

                // Очистка по возрасту
                SettingsSectionTitle(l10n.tr('deleteOldMail')),
                Text(l10n.tr('deleteOldMailDesc'),
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(color: AppColors.mutedText(context))),
                const SizedBox(height: Space.s),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final d in [30, 90, 180, 365])
                      ActionChip(
                        label: Text(l10n.tr('olderThanNDaysShort').replaceAll('{n}', '$d')),
                        onPressed: _busy ? null : () => _cleanup(l10n, olderThanDays: d, title: l10n.tr('olderThanNDays').replaceAll('{n}', '$d')),
                      ),
                    ActionChip(
                      avatar: const Icon(AppIcons.tune, size: 16),
                      label: Text(l10n.tr('customValue')),
                      onPressed: _busy ? null : () => _customDays(l10n),
                    ),
                  ],
                ),

                // Очистка по размеру
                SettingsSectionTitle(l10n.tr('deleteLargeMail')),
                Text(l10n.tr('deleteLargeMailDesc'),
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(color: AppColors.mutedText(context))),
                const SizedBox(height: Space.s),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final mb in [1, 5, 10, 25])
                      ActionChip(
                        label: Text(l10n.tr('largerThanNMbShort').replaceAll('{n}', '$mb')),
                        onPressed: _busy ? null : () => _cleanup(l10n, largerThanBytes: mb * 1024 * 1024, title: l10n.tr('largerThanNMb').replaceAll('{n}', '$mb')),
                      ),
                    ActionChip(
                      avatar: const Icon(AppIcons.tune, size: 16),
                      label: Text(l10n.tr('customValue')),
                      onPressed: _busy ? null : () => _customSize(l10n),
                    ),
                  ],
                ),
              ],
            ),
    );
  }
}

/// Подложка раздела — как у групп настроек (SettingsGroup): цвет карточки,
/// тонкая граница, скругление 16.
class _Panel extends StatelessWidget {
  final Widget child;
  const _Panel({super.key, required this.child});

  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        decoration: BoxDecoration(
          color: AppColors.cardFill(context),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Theme.of(context).colorScheme.outlineVariant.withValues(alpha: 0.6)),
        ),
        child: child,
      );
}

/// Полоса из частей по размеру (цвета — как на плитке «Хранилище»).
class _SplitBar extends StatelessWidget {
  final List<(Color, int)> parts;
  const _SplitBar({required this.parts});

  @override
  Widget build(BuildContext context) {
    final total = parts.fold<int>(0, (s, p) => s + p.$2);
    return ClipRRect(
      borderRadius: BorderRadius.circular(4),
      child: SizedBox(
        height: 8,
        child: total <= 0
            ? ColoredBox(color: Theme.of(context).colorScheme.surfaceContainerHighest)
            : Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                for (final (color, bytes) in parts)
                  if (bytes > 0) Expanded(flex: (bytes * 1000 ~/ total).clamp(1, 1000), child: ColoredBox(color: color)),
              ]),
      ),
    );
  }
}

/// Строка подписи полосы: цвет, что это, сколько.
class _Legend extends StatelessWidget {
  final Color color;
  final String label;
  final String value;
  const _Legend({required this.color, required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: Space.xxs),
      child: Row(children: [
        Container(width: 8, height: 8, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
        const SizedBox(width: Space.s),
        Expanded(child: Text(label, style: theme.textTheme.bodyMedium)),
        Text(value, style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
      ]),
    );
  }
}
