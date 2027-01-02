// lib/features/settings/widgets/feature_settings_sections.dart
// Функции, которые до 1.6.1 жили на отдельном экране «Возможности»
// (бывшие «Экспериментальные функции»). Решение владельца 13.10.2026: всё
// проверено тестированием — это основные функции, их настройки — в общих
// разделах: работа с почтой и открытие писем — в «Почте», «Мой день» и
// календарь — в «Календаре». Ключи настроек прежние (ExperimentalKeys):
// выбор тестировщиков сохраняется.

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../widgets/ui/action_sheet.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/tokens.dart';
import '../../../data/providers/shared_prefs_provider.dart';
import '../../../l10n/app_localizations.dart';
import '../../../widgets/ui/settings_group.dart';
import '../../calendar/calendar_data.dart' show calendarHubProvider;
import '../../compose/widgets/mail_editor.dart' show MailEditorPool;
import '../../mail/widgets/mail_html_view.dart' show MailWebViewPool, mailDesktopWebViewSupported;
import '../../compose/compose_window.dart' show ComposeWindow;
import '../../mail/widgets/mail_header.dart' show RecipientsLayout;

/// Ключи выключателей, которых нет в других настройках (имена — с 1.5.x,
/// не менять: выбор пользователей сохраняется).
class ExperimentalKeys {
  ExperimentalKeys._();
  static const deviceRules = 'device_rules_on';
  static const easSession = 'eas_session_cache';
  /// «К встрече» в карточке встречи (MeetingPrep.prefKey).
  static const meetingPrep = 'meeting_prep_on';
  /// Окно письма заранее (1.5.9, MailWebViewPool).
  static const webViewSpare = 'webview_spare_on';
  /// Простые письма без WebView (1.5.9, MailNativeBody).
  static const nativeMail = 'native_mail_on';
  /// Встроенные картинки отдельно от документа письма (1.5.9).
  static const inlineByRequest = 'inline_by_request_on';
  /// Вид получателей в шапке письма (1.5.9): RecipientsLayout.name.
  static const recipientsLayout = 'recipients_layout';

  /// Mac и Windows: сложные письма — во встроенном окне браузера (Mac —
  /// 12.11.2026, Windows — 14.11.2026; DesktopMailWebView). С 2.5.4
  /// включено по умолчанию (владелец 15.11.2026: «не работал html
  /// просмотр писем»). С 2.6.2 — новое имя ключа (прежнее —
  /// 'mac_web_mail_on'): владелец 16.11.2026 «настройка не работает —
  /// исправим и включим по умолчанию»; выключенное до починки включается
  /// у всех один раз, дальше выбор пользователя сохраняется.
  static const macWebMail = 'desktop_web_mail_v2';

  /// Значение [macWebMail] по умолчанию — включено на всех компьютерах
  /// (решение владельца 17.11.2026: «встроенный просмотр с полным
  /// оформлением — по умолчанию на всех платформах»). Окно не загрузило
  /// письмо за 10 секунд (Mac — с 17.11.2026, Windows — с 2.5.4) —
  /// упрощённый вид, письмо открывается в программе в любом случае.
  static const desktopWebDefault = true;

  /// Выключатели показа письма ([macWebMail], [nativeMail]) изменились —
  /// открытое письмо перерисовывается сразу (16.11.2026: раньше выбор
  /// применялся только к следующему открытому письму, и казалось, что
  /// настройка не работает).
  static final mailViewChanged = ValueNotifier<int>(0);

  // ── «Экспериментальный функционал» (1.10.3): по умолчанию выключено ──

  /// Люди в шапках цитат — выключатель 1.10.3–1.10.4 (в «Экспериментальном»,
  /// по умолчанию выключено). С 1.10.5 — [quotePeopleNames]; выключенный
  /// вручную остаётся выключенным (quotePeopleMode).
  static const quotePeople = 'exp_quote_people';

  /// Люди в шапках цитат (1.10.5, «Почта → Работа с письмами»): имена
  /// «Фамилия И.О.», полностью или выключено — QuotePeopleMode.name.
  static const quotePeopleNames = 'quote_people_names';
}

/// Люди в шапках цитат (1.10.5, просьба владельца 03.11.2026: «режим
/// распознавания можно включить по умолчанию… два варианта "Фамилия И.О."
/// или "Фамилия И." и полный вариант. По умолчанию сокращённый»).
enum QuotePeopleMode { short, full, off }

QuotePeopleMode quotePeopleMode(SharedPreferences p) {
  final v = p.getString(ExperimentalKeys.quotePeopleNames);
  final m = QuotePeopleMode.values.where((e) => e.name == v).firstOrNull;
  if (m != null) return m;
  return p.getBool(ExperimentalKeys.quotePeople) == false ? QuotePeopleMode.off : QuotePeopleMode.short;
}

mixin _Prefs<T extends ConsumerStatefulWidget> on ConsumerState<T> {
  bool pref(String key, {bool def = true}) => ref.read(sharedPrefsProvider).getBool(key) ?? def;

  void setPref(String key, bool v) {
    unawaited(ref.read(sharedPrefsProvider).setBool(key, v).then((_) {
      if (key == ExperimentalKeys.macWebMail || key == ExperimentalKeys.nativeMail) {
        ExperimentalKeys.mailViewChanged.value++;
      }
    }));
    setState(() {});
  }
}

/// «Почта → Работа с письмами»: вид получателей, правила на телефоне,
/// расписание доставки («На контроле» — в «Разделах приложения»).
class MailWorkSection extends ConsumerStatefulWidget {
  const MailWorkSection({super.key});

  @override
  ConsumerState<MailWorkSection> createState() => _MailWorkSectionState();
}

class _MailWorkSectionState extends ConsumerState<MailWorkSection> with _Prefs {
  RecipientsLayout get _recipLayout {
    final v = ref.read(sharedPrefsProvider).getString(ExperimentalKeys.recipientsLayout);
    return RecipientsLayout.values.where((l) => l.name == v).firstOrNull ?? RecipientsLayout.overlap;
  }

  Future<void> _pickRecipLayout(AppLocalizations l10n) async {
    final cur = _recipLayout;
    // Карточкой по центру (1.8.8), как меню «⋮»; выбранное — с галочкой.
    final picked = await showActionSheet<RecipientsLayout>(
      context,
      title: l10n.tr('expRecipTitle'),
      items: [
        for (final l in RecipientsLayout.values)
          ActionSheetItem(
            icon: l == cur ? AppIcons.radio_button_checked : AppIcons.radio_button_unchecked,
            label: l10n.tr('recip_${l.name}'),
            subtitle: l10n.tr('recip_${l.name}_desc'),
            value: l,
          ),
      ],
    );
    if (picked == null || !mounted) return;
    await ref.read(sharedPrefsProvider).setString(ExperimentalKeys.recipientsLayout, picked.name);
    if (mounted) setState(() {});
  }

  static const _quoteModeLabel = {
    QuotePeopleMode.short: 'quotePeopleShort',
    QuotePeopleMode.full: 'quotePeopleFull',
    QuotePeopleMode.off: 'disabled',
  };
  static const _quoteModeDesc = {
    QuotePeopleMode.short: 'quotePeopleShortDesc',
    QuotePeopleMode.full: 'quotePeopleFullDesc',
    QuotePeopleMode.off: 'quotePeopleOffDesc',
  };

  Future<void> _pickQuotePeople(AppLocalizations l10n) async {
    final cur = quotePeopleMode(ref.read(sharedPrefsProvider));
    final picked = await showActionSheet<QuotePeopleMode>(
      context,
      title: l10n.tr('quotePeopleTitle'),
      items: [
        for (final m in QuotePeopleMode.values)
          ActionSheetItem(
            icon: m == cur ? AppIcons.radio_button_checked : AppIcons.radio_button_unchecked,
            label: l10n.tr(_quoteModeLabel[m]!),
            subtitle: l10n.tr(_quoteModeDesc[m]!),
            value: m,
          ),
      ],
    );
    if (picked == null || !mounted) return;
    await ref.read(sharedPrefsProvider).setString(ExperimentalKeys.quotePeopleNames, picked.name);
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final quoteMode = quotePeopleMode(ref.read(sharedPrefsProvider));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SettingsSectionTitle(l10n.tr('expSectionMail')),
      SettingsGroup(children: [
        SettingsItem(
          icon: AppIcons.group,
          title: l10n.tr('expRecipTitle'),
          subtitle: l10n.tr('recip_${_recipLayout.name}'),
          hint: l10n.tr('expRecipHint'),
          onTap: () => unawaited(_pickRecipLayout(l10n)),
        ),
        // Люди в шапках цитат (1.10.5: из «Экспериментального», включено).
        SettingsItem(
          key: const ValueKey('quote_people_names'),
          icon: AppIcons.groups,
          title: l10n.tr('quotePeopleTitle'),
          subtitle: l10n.tr(_quoteModeLabel[quoteMode]!),
          hint: l10n.tr('quotePeopleDesc'),
          onTap: () => unawaited(_pickQuotePeople(l10n)),
        ),
        SettingsSwitchItem(
          icon: AppIcons.rule,
          title: l10n.tr('expRulesTitle'),
          subtitle: l10n.tr('expRulesDesc'),
          hint: l10n.tr('expRulesHint'),
          value: pref(ExperimentalKeys.deviceRules),
          onChanged: (v) => setPref(ExperimentalKeys.deviceRules, v),
        ),
        // «Расписание доставки» — в «Расширенных» (синхронизация) и у ящика
        // при выборе «по расписанию» (перегруппировка 08.11.2026).
      ]),
    ]);
  }
}

/// Многооконный режим (2.5.4, просьба владельца 15.11.2026: «как в
/// Outlook»): новое письмо, ответ, пересылка — отдельным окном. Компьютер —
/// «Написание и подписи» (с 05.12.2026; было в «Открытии писем»); Android —
/// [ComposeWindowSwitch] в «Открытом письме».
class ComposeWindowSection extends StatelessWidget {
  const ComposeWindowSection({super.key});

  @override
  Widget build(BuildContext context) {
    if (!ComposeWindow.supported || ComposeWindow.android) return const SizedBox.shrink();
    return const Padding(
      padding: EdgeInsets.only(top: Space.s),
      child: SettingsGroup(children: [ComposeWindowSwitch()]),
    );
  }
}

/// Переключатель «Письма — в отдельном окне». Android (2.7.18, владелец
/// 08.12.2026: «Включаем по умолчанию для андроид, но размещаем настройку в
/// "Открытое письмо"») — включён по умолчанию, рядом с быстрым ответом:
/// ответ из открытого письма — самый частый путь в окно.
class ComposeWindowSwitch extends ConsumerStatefulWidget {
  const ComposeWindowSwitch({super.key});

  @override
  ConsumerState<ComposeWindowSwitch> createState() => _ComposeWindowSwitchState();
}

class _ComposeWindowSwitchState extends ConsumerState<ComposeWindowSwitch> with _Prefs {
  @override
  Widget build(BuildContext context) {
    if (!ComposeWindow.supported) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context);
    return SettingsSwitchItem(
      key: const ValueKey('compose_window'),
      icon: AppIcons.open_in_new,
      title: l10n.tr('composeWindowTitle'),
      // Android (2.7.18): своя задача в «Недавних», «Назад» прячет окно.
      subtitle: l10n.tr(ComposeWindow.android ? 'composeWindowDescAndroid' : 'composeWindowDesc'),
      value: pref(ComposeWindow.prefKey, def: ComposeWindow.onByDefault),
      onChanged: (v) {
        // Письма — в окне со своим движком: запасной редактор этого движка
        // больше не нужен (12.12.2026).
        if (v) unawaited(MailEditorPool.release());
        setPref(ComposeWindow.prefKey, v);
      },
    );
  }
}

/// «Открытое письмо → Скорость открытия писем» (с 02.01.2027; было в «Для
/// опытных»): окно письма заранее, простые письма без браузера, картинки
/// письма отдельно. Каждое — выключатель на случай,
/// если на каком-то телефоне ведёт себя не так.
class MailOpeningSection extends ConsumerStatefulWidget {
  const MailOpeningSection({super.key});

  @override
  ConsumerState<MailOpeningSection> createState() => _MailOpeningSectionState();
}

class _MailOpeningSectionState extends ConsumerState<MailOpeningSection> with _Prefs {
  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SettingsSectionTitle(l10n.tr('speedSection')),
      SettingsGroup(children: [
        SettingsSwitchItem(
          icon: AppIcons.bolt,
          title: l10n.tr('expSpareTitle'),
          subtitle: l10n.tr('expSpareDesc'),
          hint: l10n.tr('expSpareHint'),
          value: pref(ExperimentalKeys.webViewSpare),
          onChanged: (v) {
            MailWebViewPool.enabled = v;
            if (!v) unawaited(MailWebViewPool.release());
            setPref(ExperimentalKeys.webViewSpare, v);
          },
        ),
        SettingsSwitchItem(
          icon: AppIcons.article,
          title: l10n.tr('expNativeTitle'),
          subtitle: l10n.tr('expNativeDesc'),
          hint: l10n.tr('expNativeHint'),
          value: pref(ExperimentalKeys.nativeMail),
          onChanged: (v) => setPref(ExperimentalKeys.nativeMail, v),
        ),
        // «Новое письмо отдельным окном» — в «Написании и подписях» (05.12.2026).
        if (mailDesktopWebViewSupported)
          SettingsSwitchItem(
            icon: AppIcons.language,
            title: l10n.tr('expMacWebTitle'),
            subtitle: l10n.tr('expMacWebDesc'),
            value: pref(ExperimentalKeys.macWebMail, def: ExperimentalKeys.desktopWebDefault),
            onChanged: (v) => setPref(ExperimentalKeys.macWebMail, v),
          ),
        SettingsSwitchItem(
          icon: AppIcons.image,
          title: l10n.tr('expInlineReqTitle'),
          subtitle: l10n.tr('expInlineReqDesc'),
          hint: l10n.tr('expInlineReqHint'),
          value: pref(ExperimentalKeys.inlineByRequest, def: false),
          onChanged: (v) => setPref(ExperimentalKeys.inlineByRequest, v),
        ),
      ]),
    ]);
  }
}

/// Сеанс Exchange (ActiveSync) между проверками — «Синхронизация»
/// (02.01.2027; было в «Скорости открытия писем»).
class EasSessionSwitch extends ConsumerStatefulWidget {
  const EasSessionSwitch({super.key});

  @override
  ConsumerState<EasSessionSwitch> createState() => _EasSessionSwitchState();
}

class _EasSessionSwitchState extends ConsumerState<EasSessionSwitch> with _Prefs {
  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return SettingsSwitchItem(
          icon: AppIcons.sync,
          title: l10n.tr('expEasSessionTitle'),
          subtitle: l10n.tr('expEasSessionDesc'),
          hint: l10n.tr('expEasSessionHint'),
          value: pref(ExperimentalKeys.easSession),
          onChanged: (v) => setPref(ExperimentalKeys.easSession, v),
        );
  }
}

/// «Календарь → Мой день и календарь»: доска «Моего дня», «К встрече»,
/// общий календарь («Мой день» и утренняя сводка — в «Разделах приложения»).
class DayFeaturesSection extends ConsumerStatefulWidget {
  const DayFeaturesSection({super.key});

  @override
  ConsumerState<DayFeaturesSection> createState() => _DayFeaturesSectionState();
}

class _DayFeaturesSectionState extends ConsumerState<DayFeaturesSection> with _Prefs {
  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final hub = ref.watch(calendarHubProvider);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SettingsSectionTitle(l10n.tr('expSectionDay')),
      SettingsGroup(children: [
        SettingsSwitchItem(
          icon: AppIcons.groups,
          title: l10n.tr('meetingPrepTitle'),
          subtitle: l10n.tr('expMeetingPrepDesc'),
          hint: l10n.tr('meetingPrepHelp'),
          value: pref(ExperimentalKeys.meetingPrep),
          onChanged: (v) => setPref(ExperimentalKeys.meetingPrep, v),
        ),
        SettingsSwitchItem(
          icon: AppIcons.calendar_today,
          title: l10n.tr('expHubTitle'),
          subtitle: l10n.tr('expHubDesc'),
          hint: l10n.tr('expHubHint'),
          value: hub,
          onChanged: (v) => ref.read(calendarHubProvider.notifier).set(v),
        ),
      ]),
    ]);
  }
}
