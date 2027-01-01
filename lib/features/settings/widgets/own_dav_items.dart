// lib/features/settings/widgets/own_dav_items.dart
// «Календарь» и «Контакты» в расширенных настройках ящика (01.01.2027, A5,
// просьба с форума о Nextcloud): откуда они берутся — вместе с почтой или со
// своего сервера. Службы независимы: у каждой своя строка и свой адрес; если
// сервер один, вторую можно взять с него же одним переключателем.
//
// Нет у ящиков Exchange (там календарь приходит с почтой) и у ящиков, сервер
// которых задала организация.

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mail_engine/mail_engine.dart' show ServiceState;
import 'package:material_ui/material_ui.dart';

import '../../../core/security/secure_storage_service.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/app_theme.dart' show AppColors;
import '../../../core/theme/tokens.dart';
import '../../../data/models/account_model.dart';
import '../../../l10n/app_localizations.dart';
import '../../../services/mail/account_services.dart';
import '../../../services/mail/dav/dav_credentials.dart';
import '../../../services/mail/dav/dav_pim_service.dart';
import '../../../services/mail/dav/own_dav_server.dart';
import '../../../services/security/managed_config.dart' show ManagedPolicy;
import '../../../services/sync/sync_service.dart';
import '../../../widgets/common/app_sheet.dart';
import '../../../widgets/ui/settings_group.dart';

class OwnDavItems extends ConsumerStatefulWidget {
  final AccountModel account;
  const OwnDavItems({super.key, required this.account});

  static bool available(AccountModel a) =>
      DavPimService.davAccount(a) &&
      !a.usesEas &&
      !a.usesEws &&
      !a.isOnlineArchive &&
      !ManagedPolicy.current.lockedAccount(a.email);

  @override
  ConsumerState<OwnDavItems> createState() => _OwnDavItemsState();
}

class _OwnDavItemsState extends ConsumerState<OwnDavItems> {
  AccountModel get _a => widget.account;

  @override
  void initState() {
    super.initState();
    unawaited(AccountServices.load().then((_) {
      if (mounted) setState(() {});
    }));
  }

  String _where(MailService s, AppLocalizations l10n) {
    final own = AccountServices.own(_a.id, s);
    final url = own?.url ?? AccountServices.endpoint(_a, s);
    final host = Uri.tryParse(url ?? '')?.host ?? '';
    if (own != null && AccountServices.paused(_a.id, s)) {
      return '$host\n${l10n.tr('ownDavRefused')}';
    }
    if (host.isNotEmpty) return host;
    final has = s == MailService.calendar ? DavPimService.hasCalendar(_a) : DavPimService.hasContacts(_a);
    return l10n.tr(has ? 'ownDavWithMail' : 'ownDavNone');
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return SettingsGroup(children: [
      for (final s in MailService.values)
        SettingsItem(
          icon: s == MailService.calendar ? AppIcons.event_note : AppIcons.contacts,
          title: l10n.tr(s == MailService.calendar ? 'calendar' : 'contacts'),
          subtitle: _where(s, l10n),
          hint: l10n.tr('ownDavHint'),
          onTap: () => unawaited(_open(s)),
        ),
    ]);
  }

  Future<void> _open(MailService s) async {
    final saved = await DavCredentials.ownServer(ref.read(secureStorageProvider), _a.id, s);
    if (!mounted) return;
    final changed = await showAppSheet<bool>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => OwnDavForm(account: _a, service: s, saved: saved),
    );
    if (changed != true || !mounted) return;
    setState(() {});
    final sync = ref.read(syncServiceProvider);
    sync.forcePimAll();
    unawaited(sync.syncAccount(_a));
  }
}

/// Адрес, логин и пароль своего сервера. Закрывается с true, когда что-то
/// изменилось; ошибка проверки остаётся на месте, под полями.
class OwnDavForm extends ConsumerStatefulWidget {
  final AccountModel account;
  final MailService service;
  final ({String url, String login, String password})? saved;
  const OwnDavForm({super.key, required this.account, required this.service, this.saved});

  @override
  ConsumerState<OwnDavForm> createState() => _OwnDavFormState();
}

class _OwnDavFormState extends ConsumerState<OwnDavForm> {
  late final _url = TextEditingController(text: widget.saved?.url ?? '');
  late final _login = TextEditingController(text: widget.saved?.login ?? '');
  late final _password = TextEditingController(text: widget.saved?.password ?? '');
  late final MailService _other =
      widget.service == MailService.calendar ? MailService.contacts : MailService.calendar;

  /// У второй службы уже свой, другой сервер — по умолчанию его не трогаем.
  late bool _both = switch (AccountServices.own(widget.account.id, _other)) {
    null => widget.saved == null,
    final o => Uri.tryParse(o.url)?.host == Uri.tryParse(widget.saved?.url ?? '')?.host,
  };
  bool _hidden = true;
  bool _busy = false;
  bool _changed = false;
  String? _error;

  @override
  void dispose() {
    _url.dispose();
    _login.dispose();
    _password.dispose();
    super.dispose();
  }

  String _name(MailService s, AppLocalizations l10n) =>
      l10n.tr(s == MailService.calendar ? 'calendar' : 'contacts');

  Future<void> _save() async {
    final l10n = AppLocalizations.of(context);
    final address = OwnDavServer.parse(_url.text);
    if (address == null) return setState(() => _error = l10n.tr('ownDavBadAddress'));
    if (_login.text.trim().isEmpty || _password.text.isEmpty) {
      return setState(() => _error = l10n.tr('ownDavBadLogin'));
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    Map<MailService, ServiceState> got;
    try {
      got = await OwnDavServer.connect(widget.account, ref.read(secureStorageProvider),
          address: address,
          login: _login.text.trim(),
          password: _password.text,
          services: {widget.service, if (_both) _other});
    } catch (_) {
      got = {widget.service: ServiceState.unreachable};
    }
    if (!mounted) return;
    final missing = [for (final e in got.entries) if (e.value != ServiceState.available) e.key];
    if (missing.isEmpty) return Navigator.pop(context, true);
    setState(() {
      _busy = false;
      _changed = _changed || missing.length < got.length;
      _error = switch (got[missing.first]) {
        ServiceState.needsAuth => l10n.tr('ownDavBadLogin'),
        ServiceState.unreachable => l10n.tr('ownDavSilent'),
        _ => l10n
            .tr(missing.length < got.length ? 'ownDavPartly' : 'ownDavNotHere')
            .replaceAll('{what}', missing.map((s) => _name(s, l10n)).join(', ')),
      };
      // Вторую службу здесь не нашли — второй раз не ищем.
      if (missing.length < got.length && missing.first == _other) _both = false;
    });
  }

  Future<void> _reset() async {
    setState(() => _busy = true);
    await OwnDavServer.disconnect(widget.account, ref.read(secureStorageProvider), widget.service);
    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final muted = AppColors.mutedText(context);
    Widget field(TextEditingController c, String label, IconData icon, {bool password = false, TextInputType? type}) =>
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.l, vertical: Space.xs),
          child: Row(children: [
            Icon(icon, color: muted),
            const SizedBox(width: Space.l),
            Expanded(
              child: TextField(
                controller: c,
                enabled: !_busy,
                obscureText: password && _hidden,
                keyboardType: type,
                autocorrect: false,
                enableSuggestions: false,
                decoration: InputDecoration(
                  labelText: label,
                  filled: false,
                  isDense: true,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  disabledBorder: InputBorder.none,
                  focusedBorder:
                      UnderlineInputBorder(borderSide: BorderSide(color: theme.colorScheme.primary, width: 1.5)),
                  contentPadding: const EdgeInsets.symmetric(vertical: Space.s),
                  suffixIcon: !password
                      ? null
                      : IconButton(
                          tooltip: l10n.tr(_hidden ? 'showPassword' : 'hidePassword'),
                          icon: Icon(_hidden ? AppIcons.visibility : AppIcons.visibility_off),
                          onPressed: () => setState(() => _hidden = !_hidden),
                        ),
                ),
              ),
            ),
          ]),
        );
    return PopScope(
      // Закрыли жестом, когда часть служб уже перешла, — это тоже изменение.
      canPop: !_changed && !_busy,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_busy) Navigator.pop(context, true);
      },
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(Space.m, 0, Space.m, Space.l),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: Space.s),
                  child: Text(_name(widget.service, l10n), style: theme.textTheme.titleLarge),
                ),
                const SizedBox(height: Space.xs),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: Space.s),
                  child: Text(widget.account.email, style: theme.textTheme.bodyMedium?.copyWith(color: muted)),
                ),
                const SizedBox(height: Space.m),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: Space.s),
                  child: Text(l10n.tr('ownDavHint'), style: theme.textTheme.bodyMedium?.copyWith(height: 1.4)),
                ),
                const SizedBox(height: Space.m),
                SettingsGroup(children: [
                  field(_url, l10n.tr('serverHostLbl'), AppIcons.dns, type: TextInputType.url),
                  field(_login, l10n.tr('username'), AppIcons.person),
                  field(_password, l10n.tr('password'), AppIcons.key, password: true),
                  SettingsSwitchItem(
                    icon: _other == MailService.calendar ? AppIcons.event_note : AppIcons.contacts,
                    title: l10n.tr(_other == MailService.calendar ? 'ownDavAlsoCalendar' : 'ownDavAlsoContacts'),
                    value: _both,
                    onChanged: _busy ? null : (v) => setState(() => _both = v),
                  ),
                ]),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(Space.s, Space.m, Space.s, 0),
                    child: Semantics(
                      liveRegion: true,
                      child: Text(_error!,
                          style: theme.textTheme.bodyMedium?.copyWith(color: AppColors.errorText(context))),
                    ),
                  ),
                const SizedBox(height: Space.m),
                if (widget.saved != null)
                  TextButton(
                    onPressed: _busy ? null : _reset,
                    child: Text(l10n.tr('ownDavReset')),
                  ),
                // Крупный шрифт — кнопки друг под другом.
                OverflowBar(
                    alignment: MainAxisAlignment.end,
                    overflowAlignment: OverflowBarAlignment.end,
                    spacing: Space.s,
                    overflowSpacing: Space.xs,
                    children: [
                  TextButton(
                    onPressed: _busy ? null : () => Navigator.pop(context, _changed),
                    child: Text(l10n.tr('cancel')),
                  ),
                  FilledButton(
                    onPressed: _busy ? null : _save,
                    child: _busy
                        ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                        : Text(l10n.tr('save')),
                  ),
                ]),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
