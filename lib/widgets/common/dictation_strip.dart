// lib/widgets/common/dictation_strip.dart
// Диктовка в поле письма: кнопка с микрофоном и полоска записи над панелью —
// что телефон слышит сейчас, язык и «Готово» (27.12.2026). Одна для нового
// письма и быстрого ответа.

import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/permissions/app_permissions.dart';
import '../../core/theme/app_icons.dart';
import '../../core/theme/tokens.dart';
import '../../l10n/app_localizations.dart';
import '../../l10n/languages.g.dart';
import '../../services/speech/dictation.dart';
import '../../services/speech/dictation_text.dart';
import '../ui/action_sheet.dart';
import 'inline_notice.dart';
import '../../services/speech/business_tone.dart';

/// Чей сервис распознаёт речь, когда телефон сам не умеет.
String get speechService => Platform.isIOS ? 'Apple' : 'Google';

/// Диктовка одного поля. [before] — текст перед курсором в его абзаце,
/// [insert] — вставить готовый текст.
class DictationField {
  final Dictation dictation = Dictation();
  final Future<String> Function() before;
  final Future<void> Function(String text) insert;

  /// Перед записью: запомнить место курсора, спрятать клавиатуру.
  final Future<void> Function()? prepare;

  DictationField({required this.before, required this.insert, this.prepare});

  /// Обычное поле ввода: текст встаёт на место курсора или вместо
  /// выделенного. [untouched] — куда, если поля ещё не касались (по
  /// умолчанию — в конец).
  factory DictationField.text(TextEditingController c, {int Function(String text)? untouched}) {
    TextSelection place() {
      final s = c.selection;
      return s.isValid && s.end <= c.text.length
          ? s
          : TextSelection.collapsed(offset: untouched?.call(c.text) ?? c.text.length);
    }

    return DictationField(
      before: () async => c.text.substring(0, place().start).split('\n').last,
      insert: (text) async {
        final s = place();
        c.value = TextEditingValue(
          text: c.text.replaceRange(s.start, s.end, text),
          selection: TextSelection.collapsed(offset: s.start + text.length),
        );
      },
      prepare: () async => FocusManager.instance.primaryFocus?.unfocus(),
    );
  }

  /// Остановить сразу; что вставить в конец строки [line].
  String cut(String line) =>
      DictationText.format(dictation.cut(), lang: DictationLangs.codeOf(_tag), before: line, business: business);

  /// «Деловой стиль»: переключают и посреди записи — со следующей фразы.
  bool business = true;

  String _tag = 'ru-RU';
  String get tag => _tag;
  bool _starting = false;

  /// Начать или остановить.
  Future<void> toggle(BuildContext context, WidgetRef ref) async {
    if (dictation.listening) return dictation.stop();
    if (_starting) return;
    _starting = true;
    try {
      final l10n = AppLocalizations.of(context);
      _tag = ref.read(dictationLangProvider) ?? DictationLangs.tagOf(l10n.locale.languageCode);
      await _start(context, ref);
    } finally {
      _starting = false;
    }
  }

  Future<void> _start(BuildContext context, WidgetRef ref) async {
    final l10n = AppLocalizations.of(context);
    final s = await Dictation.support(_tag);
    if (!context.mounted) return;
    if (!s.available) {
      showInlineError(l10n.tr('dictationNone').replaceAll('{lang}', _langName(_tag)));
      return;
    }
    if (!s.onDevice && !ref.read(dictationCloudProvider)) {
      final ok = await _askCloud(context, l10n, downloadable: s.downloadable);
      if (ok != true) return;
      await ref.read(dictationCloudProvider.notifier).set(true);
      if (!context.mounted) return;
    }
    // Без пояснения перед вопросом системы: человек сам нажал на микрофон.
    if (!await AppPermissions.ensure(context, AppPermission.microphone, explain: false)) return;
    if (!await Dictation.permit()) {
      showInlineError(l10n.tr('dictationNoMic'));
      return;
    }
    if (!context.mounted) return;
    business = ref.read(dictationBusinessProvider);
    await prepare?.call();
    unawaited(HapticFeedback.mediumImpact());
    await dictation.start(
      locale: _tag,
      onDevice: s.onDevice,
      onPhrase: (phrase) async {
        final text = DictationText.format(phrase,
            lang: DictationLangs.codeOf(_tag), before: await before(), business: business);
        if (text.isNotEmpty) await insert(text);
      },
      onFailed: (reason) => showInlineError(l10n.tr(switch (reason) {
        'permission' => 'dictationNoMic',
        'language' => 'dictationNone',
        _ => 'dictationStopped',
      }).replaceAll('{lang}', _langName(_tag))),
    );
  }

  /// Согласие отправлять звук; «Скачать язык» — распознавать на телефоне.
  Future<bool?> _askCloud(BuildContext context, AppLocalizations l10n, {required bool downloadable}) =>
      showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(l10n.tr('dictationCloudTitle').replaceAll('{service}', speechService)),
          content: Text(l10n.tr('dictationCloudBody').replaceAll('{service}', speechService)),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(l10n.cancel)),
            if (downloadable)
              TextButton(
                onPressed: () {
                  unawaited(Dictation.download(_tag));
                  Navigator.pop(ctx, false);
                },
                child: Text(l10n.tr('dictationDownload')),
              ),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(l10n.tr('permAllow'))),
          ],
        ),
      );

  Future<void> pickLanguage(BuildContext context, WidgetRef ref) async {
    final l10n = AppLocalizations.of(context);
    final picked = await showChoiceSheet<String>(
      context,
      title: l10n.tr('dictationLanguage'),
      selected: _tag,
      entries: [
        for (final t in DictationLangs.options(l10n.locale.languageCode, chosen: _tag))
          AppMenuEntry(value: t, label: _langName(t)),
      ],
    );
    if (picked == null || picked == _tag || !context.mounted) return;
    await ref.read(dictationLangProvider.notifier).set(picked);
    final was = dictation.listening;
    await dictation.stop();
    if (was && context.mounted) await toggle(context, ref);
  }

  void dispose() => dictation.dispose();
}

/// Конец длинной фразы — то, что говорят сейчас: две строки полоски.
String _tail(String s) {
  if (s.length <= 80) return s;
  final cut = s.indexOf(' ', s.length - 80);
  return '… ${s.substring(cut < 0 ? s.length - 80 : cut + 1)}';
}

String _langName(String tag) {
  final code = DictationLangs.codeOf(tag);
  for (final l in kAppLanguages) {
    if (l.code == code) return l.name;
  }
  return tag;
}

/// Кнопка с микрофоном; на компьютере её нет.
class DictationButton extends ConsumerWidget {
  final DictationField field;
  final bool enabled;
  const DictationButton({super.key, required this.field, this.enabled = true});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!Dictation.supported) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context);
    return ListenableBuilder(
      listenable: field.dictation,
      builder: (context, _) => IconButton(
        tooltip: l10n.tr('dictate'),
        isSelected: field.dictation.listening,
        icon: const Icon(AppIcons.mic),
        selectedIcon: Icon(AppIcons.mic, fill: 1, color: Theme.of(context).colorScheme.primary),
        onPressed: enabled ? () => unawaited(field.toggle(context, ref)) : null,
      ),
    );
  }
}

/// Полоска записи; пока не диктуют — ничего.
class DictationStrip extends ConsumerWidget {
  final DictationField field;
  const DictationStrip({super.key, required this.field});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return ListenableBuilder(
      listenable: field.dictation,
      builder: (context, _) {
        final d = field.dictation;
        if (!d.listening) return const SizedBox.shrink();
        final lang = DictationLangs.codeOf(field.tag);
        final signs = DictationText.examples(lang);
        final hint = [
          l10n.tr('dictationSpeak'),
          if (signs.isNotEmpty) l10n.tr('dictationSigns').replaceAll('{words}', [for (final s in signs) '«$s»'].join(', ')),
        ].join(' ');
        return Material(
          key: const ValueKey('dictation_strip'),
          color: scheme.surfaceContainer,
          child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(Space.l, Space.xs, Space.s, Space.xs),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Icon(AppIcons.mic, size: Sizes.iconRow, fill: 1, color: scheme.primary),
                const SizedBox(width: Space.m),
                Expanded(
                  // Диктор молчит: вслух прочитанная фраза попала бы обратно в
                  // микрофон.
                  child: ExcludeSemantics(
                    child: Text(
                      d.partial.isEmpty ? hint : _tail(d.partial),
                      maxLines: d.partial.isEmpty ? 3 : 2,
                      overflow: TextOverflow.ellipsis,
                      style: d.partial.isEmpty
                          ? theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant)
                          : theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurface),
                    ),
                  ),
                ),
              ]),
              Row(children: [
                if (!BusinessTone.supports(lang))
                  const Spacer()
                else
                  Expanded(
                    child: Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: FilterChip(
                        key: const ValueKey('dictation_business'),
                        label: Text(l10n.tr('dictationBusiness')),
                        selected: ref.watch(dictationBusinessProvider),
                        onSelected: (on) {
                          field.business = on;
                          unawaited(ref.read(dictationBusinessProvider.notifier).set(on));
                        },
                      ),
                    ),
                  ),
                Tooltip(
                  message: l10n.tr('dictationLanguage'),
                  child: TextButton(
                    onPressed: () => unawaited(field.pickLanguage(context, ref)),
                    child: Text(lang.toUpperCase()),
                  ),
                ),
                const SizedBox(width: Space.xs),
                FilledButton.tonal(onPressed: () => unawaited(d.stop()), child: Text(l10n.tr('done'))),
              ]),
            ]),
          ),
        );
      },
    );
  }
}
