// lib/features/settings/widgets/box_services.dart
// «Службы ящика» (A7, 01.01.2027): что из почты, отправки, календаря,
// контактов и фильтров работает, а что — нет и почему. Нажатие на строку
// проверяет одну службу, кнопка внизу — все. Сама шторка ничего не проверяет:
// лишние входы с неверным паролем блокируют учётную запись.

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mail_engine/mail_engine.dart' show ServiceState;
import 'package:material_ui/material_ui.dart';

import '../../../core/errors/error_text.dart' show shownErrorText;
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/app_theme.dart' show AppColors;
import '../../../core/theme/tokens.dart';
import '../../../core/utils/app_date_format.dart';
import '../../../data/models/account_model.dart';
import '../../../l10n/app_localizations.dart';
import '../../../services/mail/account_services.dart';
import '../../../services/mail/service_check.dart';
import '../../../services/sync/sync_service.dart';
import '../../../widgets/common/app_sheet.dart';
import '../../../widgets/ui/settings_group.dart';

Future<void> showBoxServices(BuildContext context, AccountModel account) => showAppSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => BoxServicesSheet(account: account),
    );

/// Состояние службы словами.
String serviceStateText(ServiceReport r, BoxService s, AppLocalizations l10n) {
  if (r.error case final e?) {
    final t = shownErrorText(e, l10n);
    return t.isEmpty ? l10n.tr('svcSilent') : t[0].toUpperCase() + t.substring(1);
  }
  final dav = s == BoxService.calendar || s == BoxService.contacts;
  return l10n.tr(switch (r.state) {
    ServiceState.available => 'svcOk',
    ServiceState.needsAuth => 'svcNeedsAuth',
    ServiceState.forbidden => 'svcForbidden',
    ServiceState.unreachable => 'svcSilent',
    ServiceState.blockedByPolicy => 'mdmBlocked',
    ServiceState.unsupported => 'svcNone',
    ServiceState.unknown => r.at == null ? 'svcUnknown' : (dav ? 'svcNone' : 'svcSilent'),
  });
}

class BoxServicesSheet extends ConsumerStatefulWidget {
  final AccountModel account;
  const BoxServicesSheet({super.key, required this.account});

  @override
  ConsumerState<BoxServicesSheet> createState() => _BoxServicesSheetState();
}

class _BoxServicesSheetState extends ConsumerState<BoxServicesSheet> {
  AccountModel get _a => widget.account;
  bool _all = false;

  @override
  void initState() {
    super.initState();
    unawaited(AccountServices.load().then((_) => _redraw()));
  }

  void _redraw() {
    if (mounted) setState(() {});
  }

  Future<void> _run(Future<void> Function(ServiceCheck c) body) async {
    final check = ref.read(serviceCheckProvider);
    final sync = ref.read(syncServiceProvider);
    bool bad(BoxService s) => !const {ServiceState.available, ServiceState.unknown}.contains(check.known(_a, s).state);
    final services = ServiceCheck.servicesOf(_a);
    final before = services.where(bad).toSet();
    final running = body(check);
    _redraw();
    await running;
    _redraw();
    // Служба снова отвечает — сразу забрать, что накопилось.
    if (before.any((s) => check.known(_a, s).state == ServiceState.available)) unawaited(sync.syncAccount(_a));
  }

  Future<void> _checkAll() async {
    _all = true;
    await _run((c) => c.checkAll(_a, onStep: _redraw));
    _all = false;
    _redraw();
  }

  String _title(BoxService s, AppLocalizations l10n) => l10n.tr(switch (s) {
        BoxService.mail => ServiceCheck.coversPim(_a) ? 'svcMailPim' : 'mail',
        BoxService.sending => 'sending',
        BoxService.calendar => 'calendar',
        BoxService.contacts => 'contacts',
        BoxService.filters => 'sieveTitle',
      });

  static IconData _icon(BoxService s) => switch (s) {
        BoxService.mail => AppIcons.mail,
        BoxService.sending => AppIcons.send,
        BoxService.calendar => AppIcons.event_note,
        BoxService.contacts => AppIcons.contacts,
        BoxService.filters => AppIcons.filter_list,
      };

  /// Сегодня — только время.
  String _time(DateTime at) => DateUtils.isSameDay(at.toLocal(), DateTime.now())
      ? AppDateFormat.time(context, at)
      : AppDateFormat.dayMonthTime(context, at);

  Widget _row(BoxService s, ServiceCheck check, AppLocalizations l10n) {
    final r = check.known(_a, s);
    final busy = check.running(_a, s);
    final host = check.hostOf(_a, s);
    final when = r.at == null
        ? ''
        : ' · ${l10n.tr('mailCheckLast').replaceAll('{time}', _time(r.at!))}';
    final state = busy ? l10n.tr('graphChecking') : '${serviceStateText(r, s, l10n)}$when';
    return SettingsItem(
      key: ValueKey('svc_${s.name}'),
      icon: _icon(s),
      title: _title(s, l10n),
      subtitle: [if (host.isNotEmpty) host, state].join('\n'),
      trailing: busy
          ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
          : switch (r.state) {
              ServiceState.available => const Icon(AppIcons.check_circle),
              ServiceState.unknown when r.at == null => const Icon(AppIcons.refresh),
              ServiceState.unknown || ServiceState.unsupported when r.error == null => const Icon(AppIcons.refresh),
              _ => Icon(AppIcons.error, color: AppColors.errorText(context)),
            },
      onTap: busy ? null : () => unawaited(_run((c) => c.check(_a, s))),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final check = ref.read(serviceCheckProvider);
    final muted = AppColors.mutedText(context);
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(Space.m, 0, Space.m, Space.l),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.s),
            child: Text(l10n.tr('svcTitle'), style: theme.textTheme.titleLarge),
          ),
          const SizedBox(height: Space.xs),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.s),
            child: Text(_a.email, style: theme.textTheme.bodyMedium?.copyWith(color: muted)),
          ),
          const SizedBox(height: Space.m),
          SettingsGroup(children: [
            for (final s in ServiceCheck.servicesOf(_a)) _row(s, check, l10n),
          ]),
          const SizedBox(height: Space.m),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: FilledButton(
              onPressed: _all ? null : () => unawaited(_checkAll()),
              child: Text(l10n.tr('svcCheckAll')),
            ),
          ),
        ]),
      ),
    );
  }
}
