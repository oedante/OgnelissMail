// lib/features/contacts/phone_actions.dart
// Удержание номера телефона (2.7.2, просьба пользователя 24.11.2026): кроме
// звонка — SMS приложением по умолчанию и мессенджеры, с которыми этот
// номер связан в контактах телефона (Google или самого телефона): WhatsApp,
// Telegram, Viber и другие — те же пункты, что в системных «Контактах»
// («Сообщение +7 …», «Голосовой звонок …»; подписи задают сами приложения).
// Такие строки — только Android (на iPhone чужие приложения их не оставляют).
//
// 27.12.2026 (просьба пользователя: «выбирать, через что звонить»):
//  · «Позвонить» у номера со звонками в мессенджерах — карточка «Чем
//    позвонить»: телефон и эти звонки; «Всегда звонить так» — запомнить,
//    изменить — «Настройки → Контакты → Чем звонить». Системное окно Android
//    показывает только приложения, которые сами открывают ссылки tel:
//    (телефон, Viber), — WhatsApp, Telegram и Signal туда не попадают;
//  · у номера без таких строк — «Открыть чат» в установленных мессенджерах,
//    по номеру (на всех платформах).

import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb, visibleForTesting;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/logging/app_logger.dart';
import '../../core/theme/app_icons.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/mail_domains.dart' show kPublicMailDomains;
import '../../data/models/account_model.dart';
import '../mail/providers/mail_providers.dart' show accountsProvider;
import '../../l10n/app_localizations.dart';
import '../../widgets/ui/action_sheet.dart';
import '../../widgets/common/inline_notice.dart' show showInlineError;
import '../../widgets/ui/app_dialog.dart';

/// Мессенджер, связанный с номером в контактах телефона.
class PhoneApp {
  final int id;
  final String mime;

  /// Подпись действия от самого приложения («Сообщение +7 912 …»).
  final String label;

  /// Название приложения («WhatsApp»).
  final String app;
  const PhoneApp({required this.id, required this.mime, required this.label, required this.app});

  /// Звонок, а не сообщение: WhatsApp — `….voip.call`, `….video.call`,
  /// Telegram — `….call`, `….call.video`, Signal — `….call`, `….videocall`,
  /// Viber — `….viber_number_call`.
  bool get isCall => mime.toLowerCase().contains('call');
  bool get isVideo => mime.toLowerCase().contains('video');

  IconData get icon => isVideo ? AppIcons.videocam : (isCall ? AppIcons.phone : AppIcons.forum);
}

/// Чем звонить без вопроса: [mime] — [PhoneActions.viaPhone] или вид звонка
/// мессенджера ([PhoneApp.mime]), [app] — его название.
typedef CallVia = ({String mime, String app});

/// Мессенджер, который открывает чат по номеру.
typedef PhoneChat = ({String app, Uri uri});

abstract final class PhoneActions {
  static const _channel = MethodChannel('ogneliss/device_contacts');

  static final _extSplit = RegExp(r'(доб|ext|вн\.|#)', caseSensitive: false);

  /// Номер без добавочного — цифры и «+» (для SMS и проверки полноты).
  @visibleForTesting
  static String clean(String phone) => phone.split(_extSplit).first.replaceAll(RegExp(r'[^\d+]'), '');

  /// Добавочный из записи «… доб. 123» (цифры); пусто — его нет.
  static String _extOf(String phone) {
    final parts = phone.split(_extSplit);
    return parts.length < 2 ? '' : parts.sublist(1).join().replaceAll(RegExp(r'\D'), '');
  }

  /// Набор для tel: — номер, а добавочный — после паузы («,»): телефон
  /// наберёт его сам, когда ответят (2.7.5; прежде цифры добавочного
  /// дописывались к номеру).
  @visibleForTesting
  static String dialString(String phone) {
    final main = clean(phone);
    final ext = _extOf(phone);
    return ext.isEmpty || main.isEmpty ? main : '$main,$ext';
  }

  /// Добавочный без основного номера («39-397»): до 6 цифр, без «+».
  /// С мобильного на него звонят через основной номер организации
  /// (замечание владельца 28.11.2026) — у контактов своей организации
  /// ([orgDomainFor]): короткий номер приходит из адресной книги Exchange.
  static bool isExtension(String? phone) {
    final c = clean(phone ?? '');
    final digits = c.replaceAll('+', '').length;
    return !c.startsWith('+') && digits >= 2 && digits <= 6 && _extOf(phone ?? '').isEmpty;
  }

  /// Набор добавочного [ext] через основной номер [main].
  @visibleForTesting
  static String viaMain(String main, String ext) {
    final m = dialString(main);
    final e = clean(ext).replaceAll('+', '');
    return m.isEmpty ? e : '$m,$e';
  }

  // Основные номера организаций: домен почты → номер. Спрашиваются при
  // первом звонке на добавочный и запоминаются.
  static const _mainKey = 'org_main_phones_v1';

  static String _domainOf(String? email) {
    final e = (email ?? '').trim().toLowerCase();
    final at = e.lastIndexOf('@');
    return at < 0 || at == e.length - 1 ? '' : e.substring(at + 1);
  }

  static Future<Map<String, String>> _mains() async {
    try {
      final raw = (await SharedPreferences.getInstance()).getString(_mainKey);
      if (raw == null) return {};
      return {for (final e in (jsonDecode(raw) as Map).entries) '${e.key}': '${e.value}'};
    } catch (_) {
      return {};
    }
  }

  /// Домен организации контакта [email] — если это домен своего рабочего
  /// ящика (Exchange или отмеченного «рабочим»), не общедоступной почты
  /// (2.7.5, решение владельца 28.11.2026: короткий номер приходит из
  /// адресной книги Exchange; у остальных контакт и так с полным номером).
  /// null — основной номер не подставляется, добавочный набирается как есть.
  static String? orgDomainFor(String? email, Iterable<AccountModel> accounts) {
    final d = _domainOf(email);
    if (d.isEmpty || kPublicMailDomains.contains(d)) return null;
    for (final a in accounts) {
      if (a.isWork && _domainOf(a.email) == d) return d;
    }
    return null;
  }

  static List<AccountModel> _accountsOf(BuildContext context) {
    try {
      return ProviderScope.containerOf(context, listen: false).read(accountsProvider);
    } catch (_) {
      return const [];
    }
  }

  /// Основной номер организации для адреса [email] (по домену); null — не задан.
  static Future<String?> mainNumberFor(String? email) async {
    final d = _domainOf(email);
    if (d.isEmpty) return null;
    return (await _mains())[d];
  }

  /// Запомнить основной номер организации [email] (пусто — забыть).
  static Future<void> setMainNumber(String? email, String number) async {
    final m = await _mains();
    final key = _domainOf(email);
    if (key.isEmpty) return;
    if (number.trim().isEmpty) {
      m.remove(key);
    } else {
      m[key] = number.trim();
    }
    try {
      await (await SharedPreferences.getInstance()).setString(_mainKey, jsonEncode(m));
    } catch (e) {
      AppLogger.debug('Основной номер организации: $e');
    }
  }

  /// Полный номер — с кодом страны или города (2.7.5, просьба владельца
  /// 28.11.2026): на него можно позвонить с мобильного и написать SMS.
  /// Короткий внутренний («39-397») — нет.
  static bool isFull(String? phone) {
    final c = clean(phone ?? '');
    final digits = c.replaceAll('+', '').length;
    return digits >= 10 || (c.startsWith('+') && digits >= 8);
  }

  /// Номер для звонка: первый полный, иначе первый какой есть; null — нет.
  static String? callNumber(Iterable<String?> phones) {
    final list = [for (final p in phones) if ((p ?? '').trim().isNotEmpty) p!.trim()];
    return list.where(isFull).firstOrNull ?? list.firstOrNull;
  }

  /// На номер можно написать SMS: полный и без добавочного.
  static bool canSms(String? phone) => isFull(phone) && _extOf(phone ?? '').isEmpty;

  /// Номер для SMS: полный мобильный, иначе полный рабочий; null — некуда.
  static String? smsNumber({String? mobile, String? work}) =>
      [mobile, work].map((p) => (p ?? '').trim()).where(canSms).firstOrNull;

  // ── Чем звонить ──

  static const viaPhone = 'phone';
  static const _viaKey = 'call_via_v1';
  static const _viaAppKey = 'call_via_app_v1';

  /// Запомненный выбор; null — спрашивать.
  static CallVia? viaOf(SharedPreferences prefs) {
    final mime = prefs.getString(_viaKey);
    return mime == null ? null : (mime: mime, app: prefs.getString(_viaAppKey) ?? '');
  }

  static Future<void> setVia(SharedPreferences prefs, CallVia? via) async {
    if (via == null) {
      await prefs.remove(_viaKey);
      await prefs.remove(_viaAppKey);
    } else {
      await prefs.setString(_viaAppKey, via.app);
      await prefs.setString(_viaKey, via.mime);
    }
  }

  // ── Чат по номеру ──

  /// Номер с кодом страны, только цифры («79105214092»); null — код страны
  /// неизвестен. Запись через «8» — Россия и Казахстан.
  @visibleForTesting
  static String? international(String phone) {
    if (_extOf(phone).isNotEmpty) return null;
    var d = clean(phone);
    if (d.startsWith('+')) {
      d = d.substring(1);
    } else if (d.startsWith('00')) {
      d = d.substring(2);
    } else if (RegExp(r'^8[34789]\d{9}$').hasMatch(d)) {
      d = '7${d.substring(1)}';
    } else if (!RegExp(r'^7[34789]\d{9}$').hasMatch(d)) {
      return null;
    }
    return RegExp(r'^[1-9]\d{7,14}$').hasMatch(d) ? d : null;
  }

  static List<PhoneChat> _chats(String d) => [
        (app: 'WhatsApp', uri: Uri.parse('whatsapp://send?phone=$d')),
        (app: 'Telegram', uri: Uri.parse('tg://resolve?phone=$d')),
        (app: 'Viber', uri: Uri.parse('viber://chat?number=%2B$d')),
        (app: 'Signal', uri: Uri.parse('sgnl://signal.me/#p/+$d')),
      ];

  /// Установленные мессенджеры, где можно открыть чат по номеру, — кроме
  /// тех, что уже есть в [apps] (своими строками из контактов телефона).
  static Future<List<PhoneChat>> chatsFor(String phone, List<PhoneApp> apps) async {
    final d = international(phone);
    if (kIsWeb || d == null) return const [];
    final out = <PhoneChat>[];
    for (final c in _chats(d)) {
      if (apps.any((a) => a.app.toLowerCase().contains(c.app.toLowerCase()))) continue;
      try {
        if (debugCanLaunch?.call(c.uri) ?? await canLaunchUrl(c.uri)) out.add(c);
      } catch (_) {}
    }
    return out;
  }

  /// Подмена в тестах: мессенджеры номера, открытие ссылок.
  @visibleForTesting
  static List<PhoneApp> Function(String phone)? debugApps;
  @visibleForTesting
  static bool Function(Uri uri)? debugCanLaunch, debugLaunch;

  /// Мессенджеры, связанные с номером в контактах телефона (Android).
  static Future<List<PhoneApp>> appsFor(String phone) async {
    if (debugApps != null) return debugApps!(phone);
    if (kIsWeb || !Platform.isAndroid) return const [];
    try {
      final list = await _channel
          .invokeListMethod<Object?>('phoneApps', {'phone': phone})
          .timeout(const Duration(seconds: 2));
      return [
        for (final e in list ?? const <Object?>[])
          if (e is Map && e['id'] is num && e['mime'] is String && e['label'] is String)
            PhoneApp(
              id: (e['id'] as num).toInt(),
              mime: e['mime'] as String,
              label: e['label'] as String,
              app: (e['app'] as String?) ?? '',
            ),
      ];
    } catch (e) {
      // Старая сборка без метода, нет разрешения — просто без мессенджеров.
      AppLogger.debug('Мессенджеры номера: $e');
      return const [];
    }
  }

  /// Позвонить. У номера есть звонки в мессенджерах — спросить, чем
  /// ([context]), или запомненным способом. Добавочный («39-397») —
  /// через основной номер организации адреса [email]: его набор, после
  /// ответа — добавочный. Основной номер не задан — спросить ([context]).
  static Future<void> call(String phone, AppLocalizations l10n, {BuildContext? context, String? email}) async {
    if (isExtension(phone) && context != null && context.mounted && orgDomainFor(email, _accountsOf(context)) != null) {
      var main = await mainNumberFor(email);
      if (main == null) {
        if (!context.mounted) return;
        final asked = await askMainNumber(context, phone, email);
        if (asked == null) return; // отмена
        main = asked.isEmpty ? null : asked; // пусто — «Набрать как есть»
      }
      if (main != null) return _open(Uri.parse('tel:${viaMain(main, phone)}'), phone, l10n);
    } else if (context != null && canSms(phone)) {
      final prefs = await SharedPreferences.getInstance();
      final via = viaOf(prefs);
      if (via?.mime == viaPhone) return _dial(phone, l10n);
      final calls = [for (final a in await appsFor(phone)) if (a.isCall) a];
      if (via != null) {
        // У номера такого звонка нет — обычный.
        final a = calls.where((a) => a.mime == via.mime).firstOrNull;
        return a == null ? _dial(phone, l10n) : _openApp(a, l10n);
      }
      if (calls.isNotEmpty && context.mounted) return _askVia(context, phone, calls, prefs);
    }
    return _open(Uri.parse('tel:${dialString(phone)}'), phone, l10n);
  }

  /// Карточка «Чем позвонить»: телефон и звонки мессенджеров.
  static Future<void> _askVia(
      BuildContext context, String phone, List<PhoneApp> calls, SharedPreferences prefs) async {
    final l10n = AppLocalizations.of(context);
    final dialer = await _dialerName();
    if (!context.mounted) return;
    var always = false;
    final picked = await showActionSheet<int>(
      context,
      title: l10n.tr('callVia'),
      subtitle: phone.trim(),
      leading: const Icon(AppIcons.phone),
      items: [
        ActionSheetItem(icon: AppIcons.smartphone, label: l10n.tr('callViaPhone'), subtitle: dialer, value: -1),
        for (var i = 0; i < calls.length; i++)
          ActionSheetItem(
            icon: calls[i].icon,
            label: calls[i].app.isEmpty ? calls[i].label : calls[i].app,
            subtitle: calls[i].app.isEmpty ? null : calls[i].label,
            value: i,
          ),
      ],
      footer: StatefulBuilder(
        builder: (_, setLocal) => CheckboxListTile(
          key: const ValueKey('call_via_always'),
          controlAffinity: ListTileControlAffinity.leading,
          contentPadding: const EdgeInsetsDirectional.only(start: Space.s, end: Space.l),
          title: Text(l10n.tr('callViaAlways')),
          value: always,
          onChanged: (v) => setLocal(() => always = v ?? false),
        ),
      ),
    );
    if (picked == null) return;
    final app = picked < 0 ? null : calls[picked];
    if (always) await setVia(prefs, app == null ? (mime: viaPhone, app: '') : (mime: app.mime, app: app.app));
    return app == null ? _dial(phone, l10n) : _openApp(app, l10n);
  }

  /// Звонок самим приложением «Телефон», выбранным на устройстве, — без
  /// системного окна «Открыть с помощью» (способ уже выбран).
  static Future<void> _dial(String phone, AppLocalizations l10n) async {
    final uri = 'tel:${dialString(phone)}';
    if (!kIsWeb && Platform.isAndroid) {
      try {
        if (await _channel.invokeMethod<bool>('dial', {'uri': uri}) == true) return;
      } catch (e) {
        AppLogger.debug('Звонок через «Телефон»: $e');
      }
    }
    return _open(Uri.parse(uri), phone, l10n);
  }

  /// Название приложения «Телефон» («True Phone»); null — неизвестно.
  static Future<String?> _dialerName() async {
    if (kIsWeb || !Platform.isAndroid) return null;
    try {
      return await _channel.invokeMethod<String>('dialerName').timeout(const Duration(seconds: 1));
    } catch (_) {
      return null;
    }
  }

  /// Действие мессенджера у номера (строка контактов телефона).
  static Future<void> _openApp(PhoneApp a, AppLocalizations l10n) async {
    var ok = false;
    try {
      ok = await _channel.invokeMethod<bool>('openData', {'id': a.id, 'mime': a.mime}) == true;
    } catch (_) {}
    if (!ok) showInlineError(l10n.tr('cannotOpenFile').replaceAll('{e}', a.app));
  }

  /// Окно «Добавочный номер»: основной номер организации (запоминается).
  /// Возвращает номер; '' — набрать добавочный как есть; null — отмена.
  static Future<String?> askMainNumber(BuildContext context, String ext, String? email) async {
    final l10n = AppLocalizations.of(context);
    final domain = _domainOf(email);
    final current = await mainNumberFor(email);
    if (!context.mounted) return null;
    final result = await showAppDialog<String>(
      context: context,
      builder: (ctx) => _MainNumberDialog(
        body: l10n
            .tr('phoneExtBody')
            .replaceAll('{ext}', ext.trim())
            .replaceAll('{org}', domain.isEmpty ? '' : ' ($domain)'),
        initial: current ?? '',
      ),
    );
    if (result == null) return null;
    // Пустое поле у «Позвонить» — как «Набрать как есть»; номер — запомнить.
    if (result.isNotEmpty && clean(result).replaceAll('+', '').length >= 5) {
      await setMainNumber(email, result);
      return result;
    }
    return '';
  }

  /// SMS приложением по умолчанию.
  static Future<void> sms(String phone, AppLocalizations l10n) => _open(Uri.parse('sms:${clean(phone)}'), phone, l10n);

  static Future<void> _open(Uri uri, String phone, AppLocalizations l10n) async {
    if (uri.path.isEmpty && uri.host.isEmpty) return;
    try {
      final ok = debugLaunch?.call(uri) ?? await launchUrl(uri, mode: LaunchMode.externalApplication);
      // Нечем открыть — нужно действие человека (поставить приложение).
      if (!ok) showInlineError(l10n.tr('cannotOpenFile').replaceAll('{e}', phone), log: 'нечем открыть (${uri.scheme})');
    } catch (_) {
      showInlineError(l10n.tr('cannotOpenFile').replaceAll('{e}', phone), log: 'нечем открыть (${uri.scheme})');
    }
  }

  /// Лист действий номера: позвонить, SMS, мессенджеры, скопировать. У
  /// добавочного — без SMS и с основным номером организации [email].
  static Future<void> show(BuildContext context, String phone, {String? email}) async {
    final l10n = AppLocalizations.of(context);
    final number = phone.trim();
    if (number.isEmpty) return;
    unawaited(HapticFeedback.mediumImpact());
    final ext = isExtension(number);
    // Основной номер — только для добавочных своей организации.
    final org = ext && orgDomainFor(email, _accountsOf(context)) != null;
    final apps = ext ? const <PhoneApp>[] : await appsFor(number);
    final chats = ext ? const <PhoneChat>[] : await chatsFor(number, apps);
    final main = org ? await mainNumberFor(email) : null;
    if (!context.mounted) return;
    final picked = await showActionSheet<String>(
      context,
      title: number,
      leading: const Icon(AppIcons.smartphone),
      items: [
        ActionSheetItem(icon: AppIcons.phone, label: l10n.tr('call'), subtitle: main, value: 'call'),
        if (!ext && _extOf(number).isEmpty)
          ActionSheetItem(icon: AppIcons.chat_bubble, label: l10n.tr('phoneSms'), value: 'sms'),
        if (org)
          ActionSheetItem(
              icon: AppIcons.business, label: l10n.tr('phoneExtMain'), subtitle: main, value: 'main'),
        for (var i = 0; i < apps.length; i++)
          ActionSheetItem(icon: apps[i].icon, label: apps[i].label, subtitle: apps[i].app, value: 'app$i'),
        for (var i = 0; i < chats.length; i++)
          ActionSheetItem(
              icon: AppIcons.forum, label: l10n.tr('phoneOpenChat'), subtitle: chats[i].app, value: 'chat$i'),
        ActionSheetItem(icon: AppIcons.content_copy, label: l10n.tr('copyPhone'), value: 'copy'),
      ],
    );
    switch (picked) {
      case null:
        return;
      case 'call':
        // Способы — в этом же листе: «Позвонить» — телефоном, без вопроса.
        if (apps.any((a) => a.isCall)) {
          await _dial(number, l10n);
        } else if (context.mounted) {
          await call(number, l10n, context: context, email: email);
        }
      case 'main':
        if (!context.mounted) return;
        final main = await askMainNumber(context, number, email);
        if (main == null) return;
        await _open(Uri.parse('tel:${main.isEmpty ? dialString(number) : viaMain(main, number)}'), number, l10n);
      case 'sms':
        await sms(number, l10n);
      case 'copy':
        await Clipboard.setData(ClipboardData(text: number));
      default:
        if (picked.startsWith('chat')) {
          final c = chats[int.parse(picked.substring(4))];
          await _open(c.uri, c.app, l10n);
        } else {
          await _openApp(apps[int.parse(picked.substring(3))], l10n);
        }
    }
  }
}

/// Окно «Добавочный номер»: поле основного номера, «Набрать как есть»,
/// «Отмена», «Позвонить». Поле живёт, пока окно не закрылось совсем.
class _MainNumberDialog extends StatefulWidget {
  final String body;
  final String initial;
  const _MainNumberDialog({required this.body, required this.initial});

  @override
  State<_MainNumberDialog> createState() => _MainNumberDialogState();
}

class _MainNumberDialogState extends State<_MainNumberDialog> {
  late final _field = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      title: Text(l10n.tr('phoneExtTitle')),
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(widget.body),
          const SizedBox(height: 12),
          TextField(
            key: const ValueKey('phone_ext_main'),
            controller: _field,
            autofocus: true,
            keyboardType: TextInputType.phone,
            decoration: InputDecoration(labelText: l10n.tr('phoneExtMain'), hintText: '+7 …'),
            onSubmitted: (v) => Navigator.pop(context, v.trim()),
          ),
        ]),
      ),
      actions: [
        TextButton(
          key: const ValueKey('phone_ext_as_is'),
          onPressed: () => Navigator.pop(context, ''),
          child: Text(l10n.tr('phoneExtDialAsIs')),
        ),
        TextButton(onPressed: () => Navigator.pop(context), child: Text(l10n.tr('cancel'))),
        FilledButton(
          key: const ValueKey('phone_ext_call'),
          onPressed: () => Navigator.pop(context, _field.text.trim()),
          child: Text(l10n.tr('call')),
        ),
      ],
    );
  }
}
