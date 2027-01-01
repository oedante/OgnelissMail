// lib/features/compose/widgets/compose_translate.dart
//
// Перевод своего письма на устройстве (1.9.x, просьба владельца 31.10.2026:
// «пользователь написал на русском и при нажатии кнопки перевёл на
// английский с возможностью оставить два текста»).
//
// «Перевести» в меню экрана «Написать» → язык (сначала язык собеседника —
// по цитате письма, на которое отвечают, затем недавние) → «Заменить текст»
// или «Оставить оба» (сначала оригинал или сначала перевод; выбор
// запоминается). Переводится свой текст с приветствием и подпись (01.12.2026,
// замечание владельца: «при переводе не переводится подпись отправителя»;
// при «Оставить оба» подпись — на обоих языках, в том же порядке, что текст;
// подпись уже на языке перевода не трогаем); цитата остаётся как есть.
// Вернуть исходный текст — кнопкой «Вернуть» в строке сообщения или
// «Отменить» редактора.

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/logging/app_logger.dart';
import '../../../data/providers/shared_prefs_provider.dart';
import '../../../l10n/app_localizations.dart';
import '../../../services/translation/translation_languages.dart';
import '../../../services/translation/translation_prefs.dart';
import '../../../services/translation/translation_text.dart';
import '../../../services/translation/translator.dart';
import '../../../widgets/common/inline_notice.dart';
import '../../translation/translation_ui.dart';

/// Перевести своё письмо. [readBody] — текущее тело (HTML редактора или
/// текст простого поля, [html]), [apply] — записать новое тело. [to] — язык
/// уже назван (диктовка: «переведи на английский»), [both] — «оставь оба».
Future<void> translateComposeBody(
  BuildContext context,
  WidgetRef ref, {
  required bool html,
  required Future<String> Function() readBody,
  required void Function(String body) apply,
  String? signaturePlain,
  String? quoteHtml,
  String? to,
  bool both = false,
}) async {
  final t = ref.read(translatorProvider);
  final l10n = AppLocalizations.of(context);
  if (!await t.isAvailable()) {
    showInlineError(l10n.tr(translateUnavailableKey()));
    return;
  }
  final before = await readBody();
  final split = html ? ComposeTranslation.splitOwn(before) : ComposeTranslation.splitOwnPlain(before, signaturePlain);
  final ownText = html ? visibleTextSample(split.own) : split.own.trim();
  if (!worthTranslating(ownText)) {
    showInlineNotice(l10n.tr('nothingToTranslate'));
    return;
  }
  final appLang = normalizeLang(l10n.locale.languageCode) ?? 'en';
  final source = await t.detectLanguage(ownText) ?? appLang;
  // Язык собеседника — по письму, на которое отвечают.
  String? quoteLang;
  final quote = quoteHtml == null ? '' : visibleTextSample(quoteHtml);
  if (quote.length >= 20) quoteLang = await t.detectLanguage(quote);
  final suggested = suggestRecipientLanguage(quoteLang: quoteLang, ownLang: source);
  if (!context.mounted) return;
  final said = to != null && (await t.supportedLanguages()).contains(to) ? to : null;
  if (!context.mounted) return;
  final target = said ?? await pickTranslationTarget(context, ref, source: source, suggested: suggested);
  if (target == null || target == source || !context.mounted) return;
  final mode = said == null
      ? await pickComposeTranslateMode(context, ref)
      : both
          ? ComposeTranslateMode.originalFirst
          : ComposeTranslateMode.replace;
  if (mode == null || !context.mounted) return;
  if (!await ensureTranslationModels(context, ref, from: source, to: target)) return;
  showInlineNotice(l10n.tr('translateWorking'));
  try {
    final translated = html
        ? await translateHtml(t, split.own, from: source, to: target)
        : await translatePlain(t, split.own, from: source, to: target);
    final translatedSignature = await translateComposeSignature(t, split.signature, html: html, from: source, to: target);
    await TranslationMemory.rememberTarget(ref.read(sharedPrefsProvider), target);
    // Подпись второго блока — на его языке («English», «Русский»): её
    // читает получатель.
    final labelLang = mode == ComposeTranslateMode.translationFirst ? source : target;
    final label = capitalizeLangName(await TranslationNames.one(t, labelLang, labelLang));
    final after = html
        ? ComposeTranslation.assemble(
            split: split, translated: translated, mode: mode, label: label, translatedSignature: translatedSignature)
        : ComposeTranslation.assemblePlain(
            split: split, translated: translated, mode: mode, label: label, translatedSignature: translatedSignature);
    apply(after);
    final targetName = capitalizeLangName(await TranslationNames.one(t, target, l10n.locale.languageCode));
    showInlineNotice(
      l10n.tr('translateComposeDone').replaceAll('{lang}', targetName),
      actionLabel: l10n.tr('translateRevert'),
      onAction: () => apply(before),
    );
  } catch (e) {
    AppLogger.warning('Перевод своего письма $source → $target: $e');
    showInlineError(l10n.tr('translateFailed'));
  }
}

/// Перевод подписи; null — переводить нечего, подпись уже на языке [to]
/// (например, английская подпись у русского текста) или перевод не удался —
/// тогда подпись остаётся как была, а текст письма всё равно переводится.
Future<String?> translateComposeSignature(Translator t, String? signature,
    {required bool html, required String from, required String to}) async {
  if (signature == null) return null;
  try {
    final sample = html ? visibleTextSample(signature) : signature.trim();
    if (!worthTranslating(sample)) return null;
    if (await t.detectLanguage(sample) == to) return null;
    final out = html
        ? await translateHtml(t, signature, from: from, to: to)
        : await translatePlain(t, signature, from: from, to: to);
    return out.trim() == signature.trim() ? null : out;
  } catch (e) {
    AppLogger.warning('Перевод подписи $from → $to: $e');
    return null;
  }
}
