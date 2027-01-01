// lib/features/settings/widgets/translation_settings_section.dart
// Настройки → Почта → «Перевод» (1.9.x, просьба владельца 31.10.2026):
// предлагать ли перевод писем, с каких языков не переводить, скачивание
// языков только по Wi-Fi, скачанные языки (Android; на iPhone ими управляет
// iOS). На компьютере и в вебе перевода нет — раздела тоже.
//
// 1.12.x (просьба владельца 04.11.2026): «Языки телефона — не предлагать
// перевод» (по умолчанию включено) и «Всегда переводить с языков» — письмо
// на них переводится сразу при открытии.

import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/logging/app_logger.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/tokens.dart';
import '../../../data/providers/shared_prefs_provider.dart';
import '../../../l10n/app_localizations.dart';
import '../../../services/translation/android_translator.dart';
import '../../../services/translation/translation_languages.dart';
import '../../../services/translation/translation_prefs.dart';
import '../../../services/translation/translation_text.dart' show ComposeTranslateMode;
import '../../../services/translation/translator.dart';
import '../../../widgets/common/app_sheet.dart';
import '../../../widgets/common/inline_notice.dart';
import '../../../widgets/ui/action_sheet.dart';
import '../../../widgets/ui/settings_group.dart';
import '../../translation/translation_ui.dart';
import '../providers/settings_provider.dart';

class TranslationSettingsSection extends ConsumerStatefulWidget {
  const TranslationSettingsSection({super.key});

  @override
  ConsumerState<TranslationSettingsSection> createState() => _TranslationSettingsSectionState();
}

class _TranslationSettingsSectionState extends ConsumerState<TranslationSettingsSection> {
  bool? _available;
  List<String> _languages = const [];
  Map<String, String> _names = const {};
  Set<String>? _downloaded;

  /// Android: чем переводить и есть ли выбор (01.01.2027).
  TranslateEngine? _engine;

  @override
  void initState() {
    super.initState();
    if (translationPlatformSupported) unawaited(_load());
  }

  Future<void> _load() async {
    final t = ref.read(translatorProvider);
    try {
      final ok = await t.isAvailable();
      if (!ok) {
        if (mounted) setState(() => _available = false);
        return;
      }
      final langs = await t.supportedLanguages();
      final display = ref.read(settingsProvider).locale.languageCode;
      final names = await TranslationNames.load(t, langs, display);
      final downloaded = t.canManageModels ? await t.downloadedModels() : null;
      final engine = t is AndroidTranslator && await t.canChooseEngine() ? await t.engine() : null;
      if (!mounted) return;
      setState(() {
        _available = true;
        _engine = engine;
        _languages = [...langs]..sort((a, b) => (names[a] ?? a).compareTo(names[b] ?? b));
        _names = names;
        _downloaded = downloaded;
      });
    } catch (e) {
      AppLogger.debug('Перевод: настройки: $e');
      if (mounted) setState(() => _available = false);
    }
  }

  String _name(String c) => capitalizeLangName(_names[c] ?? c);

  /// Выбор языков списком с галочками: «не переводить» и (1.12.x)
  /// «всегда переводить» — одно окно. Язык не бывает в обоих списках:
  /// отмеченный здесь уходит из другого (SettingsNotifier).
  Future<void> _pickLangs(AppLocalizations l10n,
      {required String title,
      required List<String> selected,
      required Future<void> Function(List<String>) save}) async {
    final picked = {...selected};
    await showAppSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSt) => ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.75),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            SettingsSectionTitle(title),
            Flexible(
              child: ListView(shrinkWrap: true, children: [
                for (final c in _languages)
                  CheckboxListTile(
                    title: Text(_name(c)),
                    value: picked.contains(c),
                    onChanged: (v) {
                      setSt(() => v == true ? picked.add(c) : picked.remove(c));
                      unawaited(save(picked.toList()..sort()));
                    },
                  ),
              ]),
            ),
          ]),
        ),
      ),
    );
  }

  /// Подпись «Языки телефона»: какие это языки (кроме языка приложения и
  /// тех, что переводчик не знает — с них перевод и так не предлагается).
  String _phoneLangsSubtitle(AppLocalizations l10n, String? app) {
    final names = [
      for (final c in deviceLanguages())
        if (c != app && _languages.contains(c)) _name(c),
    ];
    return names.isEmpty ? l10n.tr('translatePhoneLangsDesc') : names.join(', ');
  }

  /// Скачанные языки: удалить или скачать ещё один.
  Future<void> _models(AppLocalizations l10n) async {
    await showAppSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setSt) {
        final have = (_downloaded ?? const <String>{}).toList()..sort((a, b) => _name(a).compareTo(_name(b)));
        return ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.75),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            SettingsSectionTitle(l10n.tr('translateModelsSetting')),
            Flexible(
              child: ListView(shrinkWrap: true, children: [
                if (have.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(Space.l),
                    child: Text(l10n.tr('translateNoModels')),
                  ),
                for (final c in have)
                  ListTile(
                    leading: const Icon(AppIcons.translate),
                    title: Text(_name(c)),
                    trailing: IconButton(
                      tooltip: l10n.tr('delete'),
                      icon: const Icon(AppIcons.delete),
                      onPressed: () async {
                        try {
                          await ref.read(translatorProvider).deleteModel(c);
                        } catch (e) {
                          AppLogger.warning('Перевод: удаление языка $c: $e');
                          showInlineError(l10n.tr('translateFailed'));
                        }
                        // Лист или раздел могли закрыть, пока шло удаление
                        // (журнал 02.11.2026: setState после закрытия).
                        if (!mounted) return;
                        await _load();
                        if (ctx.mounted) setSt(() {});
                      },
                    ),
                  ),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.all(Space.l),
              child: FilledButton.icon(
                icon: const Icon(AppIcons.download),
                label: Text(l10n.tr('translateAddModel')),
                onPressed: () async {
                  final lang = await pickTranslationTarget(ctx, ref);
                  if (lang == null || !ctx.mounted) return;
                  // Модели скачиваются парой; английский — опорный язык ML Kit.
                  final app = normalizeLang(ref.read(settingsProvider).locale.languageCode) ?? 'en';
                  final other = lang == 'en' ? (app == 'en' ? 'ru' : app) : 'en';
                  await ensureTranslationModels(ctx, ref, from: lang, to: other);
                  // Скачивание долгое — лист могли закрыть (журнал 02.11.2026).
                  if (!mounted) return;
                  await _load();
                  if (ctx.mounted) setSt(() {});
                },
              ),
            ),
          ]),
        );
      }),
    );
  }

  static String _modeKey(ComposeTranslateMode m) => switch (m) {
        ComposeTranslateMode.replace => 'translateModeReplace',
        ComposeTranslateMode.originalFirst => 'translateModeOrigFirst',
        ComposeTranslateMode.translationFirst => 'translateModeTransFirst',
      };

  // Названия движков не переводятся.
  static String _engineName(TranslateEngine e) =>
      e == TranslateEngine.google ? 'Google Translate (ML Kit)' : 'Bergamot (Mozilla)';

  Future<void> _pickEngine(AppLocalizations l10n) async {
    final picked = await showActionSheet<TranslateEngine>(
      context,
      title: l10n.tr('translateEngineSetting'),
      items: [
        for (final e in TranslateEngine.values)
          ActionSheetItem(
            icon: e == _engine ? AppIcons.radio_button_checked : AppIcons.radio_button_unchecked,
            label: _engineName(e),
            subtitle: l10n.tr(e == TranslateEngine.google ? 'translateEngineGoogleDesc' : 'translateEngineBergamotDesc'),
            value: e,
          ),
      ],
    );
    if (picked == null || picked == _engine || !mounted) return;
    await TranslationMemory.setEngine(ref.read(sharedPrefsProvider), picked);
    if (mounted) await _load();
  }

  Future<void> _pickReadMode(AppLocalizations l10n) async {
    final prefs = ref.read(sharedPrefsProvider);
    final cur = TranslationMemory.readMode(prefs);
    final picked = await showActionSheet<ComposeTranslateMode>(
      context,
      title: l10n.tr('translateReadMode'),
      items: [
        for (final m in ComposeTranslateMode.values)
          ActionSheetItem(
            icon: m == cur ? AppIcons.radio_button_checked : AppIcons.radio_button_unchecked,
            label: l10n.tr(_modeKey(m)),
            value: m,
          ),
      ],
    );
    if (picked == null || !mounted) return;
    await TranslationMemory.setReadMode(prefs, picked);
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    if (!translationPlatformSupported || _available == null) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context);
    final settings = ref.watch(settingsProvider);
    final notifier = ref.read(settingsProvider.notifier);
    final t = ref.read(translatorProvider);
    if (_available == false) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SettingsSectionTitle(l10n.tr('translateSection')),
        SettingsIntro(l10n.tr(translateUnavailableKey())),
      ]);
    }
    final never = settings.translateNever;
    final always = settings.translateAlways;
    final app = normalizeLang(settings.locale.languageCode);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SettingsSectionTitle(l10n.tr('translateSection')),
      // Условия ML Kit: в справке приложения — что перевод от Google.
      SettingsIntro(l10n.tr(t.googleAttribution
          ? 'translateEngineGoogle'
          : !kIsWeb && Platform.isWindows
              ? 'translateEngineBergamot'
              : t is AndroidTranslator
                  ? 'translateEngineBergamotPhone'
                  : 'translateEngineApple')),
      SettingsGroup(children: [
        if (_engine case final e?)
          SettingsItem(
            key: const ValueKey('translate_engine'),
            icon: AppIcons.language,
            title: l10n.tr('translateEngineSetting'),
            subtitle: _engineName(e),
            onTap: () => unawaited(_pickEngine(l10n)),
          ),
        SettingsSwitchItem(
          icon: AppIcons.translate,
          title: l10n.tr('translateOfferSetting'),
          subtitle: l10n.tr('translateOfferDesc'),
          value: settings.translateOffer,
          onChanged: notifier.setTranslateOffer,
        ),
        // Языки телефона — как язык приложения (1.12.x): человек их знает,
        // предлагать перевод с них незачем. Только для предложения —
        // «Всегда переводить с …» работает и для них.
        SettingsSwitchItem(
          key: const ValueKey('translate_phone_langs'),
          icon: AppIcons.language,
          title: l10n.tr(kIsWeb
              ? 'translatePhoneLangs'
              : Platform.isMacOS
                  ? 'translatePhoneLangsMac'
                  : Platform.isWindows
                      ? 'translatePhoneLangsWindows'
                      : 'translatePhoneLangs'),
          subtitle: _phoneLangsSubtitle(l10n, app),
          value: settings.translatePhoneLangs,
          onChanged: settings.translateOffer ? notifier.setTranslatePhoneLangs : null,
        ),
        // Показ перевода входящего письма (1.10.5, просьба владельца
        // 03.11.2026: «оставлять два варианта, если пользователь это
        // выбирает») — тема и текст.
        SettingsItem(
          key: const ValueKey('translate_read_mode'),
          icon: AppIcons.view_agenda,
          title: l10n.tr('translateReadMode'),
          subtitle: l10n.tr(_modeKey(TranslationMemory.readMode(ref.read(sharedPrefsProvider)))),
          onTap: () => unawaited(_pickReadMode(l10n)),
        ),
        SettingsItem(
          icon: AppIcons.block,
          title: l10n.tr('translateNeverSetting'),
          subtitle: never.isEmpty ? l10n.tr('none') : never.map(_name).join(', '),
          onTap: () => unawaited(_pickLangs(l10n,
              title: l10n.tr('translateNeverSetting'), selected: never, save: notifier.setTranslateNever)),
        ),
        // «Всегда переводить с языков» (1.12.x): перевод сразу при открытии
        // письма, «Показать оригинал» — на плашке.
        SettingsItem(
          key: const ValueKey('translate_always'),
          icon: AppIcons.auto_mode,
          title: l10n.tr('translateAlwaysSetting'),
          subtitle: always.isEmpty ? l10n.tr('translateAlwaysDesc') : always.map(_name).join(', '),
          onTap: () => unawaited(_pickLangs(l10n,
              title: l10n.tr('translateAlwaysSetting'), selected: always, save: notifier.setTranslateAlways)),
        ),
        if (t.canManageModels) ...[
          SettingsSwitchItem(
            icon: AppIcons.wifi,
            title: l10n.tr('translateWifiOnly'),
            value: settings.translateWifiOnly,
            onChanged: notifier.setTranslateWifiOnly,
          ),
          SettingsItem(
            icon: AppIcons.download,
            title: l10n.tr('translateModelsSetting'),
            subtitle: (_downloaded ?? const <String>{}).isEmpty
                ? l10n.tr('translateModelsDesc')
                : (_downloaded!.map(_name).toList()..sort()).join(', '),
            onTap: () => unawaited(_models(l10n)),
          ),
        ],
      ]),
      if (!t.canManageModels)
        SettingsIntro(l10n.tr(!kIsWeb && Platform.isMacOS ? 'translateModelsMac' : 'translateModelsIos')),
    ]);
  }
}
