// lib/widgets/common/dictation_strip.dart
// Диктовка в поле письма: кнопка с микрофоном и полоска записи над панелью —
// что телефон слышит сейчас, язык и «Готово» (27.12.2026). Одна для нового
// письма и быстрого ответа. В новом письме — шагами: получатели, тема, текст,
// перевод (28.12.2026). В задаче — одной строкой со сроком (01.01.2027).

import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/logging/app_logger.dart';
import '../../core/permissions/app_permissions.dart';
import '../../core/theme/app_icons.dart';
import '../../core/theme/tokens.dart';
import '../../l10n/app_localizations.dart';
import '../../l10n/languages.g.dart';
import '../../data/providers/shared_prefs_provider.dart';
import '../../features/mail/providers/mail_providers.dart' show accountsProvider;
import '../../services/security/managed_config.dart';
import '../../services/speech/business_tone.dart';
import '../../services/speech/dictation.dart';
import '../../services/speech/dictation_doc.dart';
import '../../services/speech/dictation_text.dart';
import '../ui/action_sheet.dart';
import 'inline_notice.dart';
import '../ui/app_dialog.dart';
import '../ui/motion_widgets.dart';

/// Чей сервис распознаёт речь, когда телефон сам не умеет: [found] — что
/// ответил телефон ([SpeechSupport.service]).
String speechService(String? found) => found ?? (Platform.isIOS ? 'Apple' : 'Android');

/// Новое письмо: получатели, тема и перевод голосом (28.12.2026, просьба
/// владельца: «нельзя задать получателей, тему и перевод… можно сделать в
/// нескольких этапах»). Экран письма говорит, что уже есть, и выполняет.
class DictationLetter {
  final bool Function() hasPeople;
  final bool Function() hasSubject;

  /// Найти и добавить названных; false — похожих несколько или никого: выбор
  /// за человеком, [DictationField.peopleReady] — когда выбрал.
  final Future<bool> Function(String names, {required bool copy}) people;

  /// Поставить тему; [auto] — выведена из текста, только в пустую.
  final void Function(String text, {required bool auto}) subject;

  /// Перевести письмо; [to] null — язык спросить. null — перевода нет.
  final Future<void> Function({String? to, bool both})? translate;

  const DictationLetter({required this.hasPeople, required this.hasSubject, required this.people, required this.subject, this.translate});
}

/// Диктовка одного поля. Текст собирает [DictationDoc] — весь с начала
/// записи; в поле уходит только разница.
class DictationField {
  final Dictation dictation = Dictation();
  final Future<DictationPlace> Function() place;

  /// Вставить текст на место курсора, убрав перед ним `cut`; false — перед
  /// курсором уже другой текст, ничего не изменено. `live` — фразу ещё
  /// говорят: в «Отменить» такой шаг не нужен.
  final Future<bool> Function(String text, String cut, bool live) insert;

  /// Перед записью: запомнить место курсора, спрятать клавиатуру.
  final Future<void> Function()? prepare;
  final DictationLetter? letter;

  /// Ящик, из которого пишут: согласие на облачную речь — у каждого своё.
  final String? Function()? account;

  /// Название задачи: одна строка, дата и время цифрами, без «Делового стиля».
  final bool task;

  /// Запись закончена, всё сказанное — в поле.
  final VoidCallback? onDone;

  DictationField(
      {required this.place, required this.insert, this.prepare, this.letter, this.account, this.task = false, this.onDone});

  /// Обычное поле ввода: текст встаёт на место курсора или вместо
  /// выделенного. [untouched] — куда, если поля ещё не касались (по
  /// умолчанию — в конец).
  factory DictationField.text(TextEditingController c,
      {int Function(String text)? untouched,
      String Function()? greeting,
      String Function()? signature,
      String? Function()? account,
      bool task = false,
      VoidCallback? onDone}) {
    TextSelection at() {
      final s = c.selection;
      return s.isValid && s.end <= c.text.length
          ? s
          : TextSelection.collapsed(offset: untouched?.call(c.text) ?? c.text.length);
    }

    return DictationField(
      account: account,
      task: task,
      onDone: onDone,
      place: () async {
        final hello = greeting?.call() ?? '';
        final bye = signature?.call() ?? '';
        final own = c.text.replaceFirst(hello, '').replaceFirst(bye, '');
        return DictationPlace(
          before: c.text.substring(0, at().start).split('\n').last,
          after: c.text.substring(at().end).split('\n').first,
          greeting: hello,
          signature: bye,
          empty: own.trim().isEmpty,
        );
      },
      insert: (text, cut, _) async {
        final s = at();
        if (cut.isNotEmpty && !(s.isCollapsed && c.text.substring(0, s.start).endsWith(cut))) return false;
        final from = s.start - cut.length;
        c.value = TextEditingValue(
          text: c.text.replaceRange(from, s.end, text),
          selection: TextSelection.collapsed(offset: from + text.length),
        );
        return true;
      },
      prepare: () async => FocusManager.instance.primaryFocus?.unfocus(),
    );
  }

  /// Что сейчас диктуют: получатели → тема → текст.
  final ValueNotifier<DictationStep> step = ValueNotifier(DictationStep.text);

  /// Что «Деловой стиль» поменял в словах с начала записи.
  final ValueNotifier<List<({String said, String now})>> edits = ValueNotifier(const []);

  AppLocalizations? _l10n;
  bool _gone = false;

  /// Строка внизу экрана о последней записи: экран закрыли — и ей не место.
  AppNotice? _notice;

  /// Запись прервалась: об этом важнее, чем о правках стиля.
  bool _broke = false;

  void _say(String text, {required String log, String? action, VoidCallback? onAction}) {
    if (_gone) return;
    showInlineNotice(text,
        log: log, actionLabel: action, onAction: onAction, duration: const Duration(seconds: 12));
    _notice = appNotice.value;
  }

  DictationDoc? _doc;

  /// Что из [_doc] уже стоит в поле.
  String _shown = '';

  /// Недоговорённая фраза, слова которой уже стоят в поле (в конце [_shown]).
  String _live = '';

  /// «Деловой стиль». Переключили посреди записи — надиктованное меняется
  /// сразу, туда и обратно.
  bool business = true;

  String _tag = 'ru-RU';
  String get tag => _tag;
  bool _starting = false;

  DictationDoc _newDoc(DictationPlace p) => DictationDoc(
        lang: DictationLangs.codeOf(_tag),
        before: p.before,
        business: business,
        letter: letter != null,
        task: task,
        subjectOpen: letter != null && !letter!.hasSubject(),
        step: step.value,
        greeting: p.greeting,
        signature: p.signature,
      );

  static String _line(String s) => s.split('\n').last.replaceAll('\u00a0', ' ');

  /// Курсор там же, где кончается надиктованное: руками ничего не правили.
  bool _same(DictationPlace p) =>
      _doc != null && (_shown.isEmpty ? _line(p.before) == _line(_doc!.before) : _line(p.before).endsWith(_line(_shown)));

  /// Фразу ещё говорят — слова уже в письме (01.01.2027, владелец: «долго
  /// ждёшь результата»). Законченная фраза заменит их своей.
  Future<void> _partial(String partial) async {
    try {
      final p = await place();
      if (!_same(p)) {
        // Курсор увели посреди фразы: её начало осталось там.
        if (_live.isNotEmpty) return;
        _doc = _newDoc(p);
        _shown = '';
      }
      final doc = _doc!
        ..subjectOpen = letter != null && !letter!.hasSubject()
        ..step = step.value;
      final now = doc.preview(partial);
      if (now == null && _live.isEmpty) return;
      if (await _show(now ?? doc.text, live: true)) _live = now == null ? '' : partial;
    } catch (e) {
      // Не беда: фраза встанет целиком, когда закончится.
      AppLogger.debug('Диктовка: слова на ходу не вставлены — $e');
    }
  }

  /// Фраза без начала [had], которое уже стоит в письме на прежнем месте.
  static String _rest(String phrase, String had) {
    if (had.isEmpty) return phrase;
    List<String> words(String s) => s.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    String plain(String s) => s.toLowerCase().replaceAll(RegExp(r'[^\p{L}\p{N}]', unicode: true), '');
    final (all, first) = (words(phrase), words(had));
    for (final (i, w) in first.indexed) {
      if (i >= all.length || plain(all[i]) != plain(w)) return phrase;
    }
    return all.skip(first.length).join(' ');
  }

  Future<void> _phrase(String phrase, [Heard heard = Heard.sure]) async {
    var taken = false;
    try {
      await _take(phrase, heard, () => taken = true);
    } catch (e) {
      AppLogger.warning('Диктовка: фраза не вставлена — $e');
      _notInserted(() => taken ? _again() : _phrase(phrase, heard));
      return;
    }
    if (heard != Heard.broken) return;
    _broke = true;
    _say(_l10n?.tr('dictationUnsure').replaceAll('{text}', _tail(phrase.trim())) ?? '',
        log: 'Диктовка прервалась на последней фразе');
  }

  void _notInserted(Future<void> Function() again) => _say(_l10n?.tr('dictationNotInserted') ?? '',
      log: 'Сказанное не попало в письмо',
      action: _l10n?.tr('dictationInsertAgain'),
      onAction: () => unawaited(dictation.enqueue(() async {
            if (!_gone) await again();
          })));

  /// Ещё раз вставить то, что уже собрано.
  Future<void> _again() async {
    final doc = _doc;
    if (doc == null) return;
    try {
      if (await _show(dictation.listening ? doc.text : doc.finished)) return;
      // Пока ждали, письмо поправили руками — всё сказанное после курсора.
      _shown = '';
      await _show(dictation.listening ? doc.text : doc.finished);
    } catch (e) {
      AppLogger.warning('Диктовка: снова не вставлено — $e');
      _notInserted(_again);
    }
  }

  Future<void> _take(String phrase, Heard heard, void Function() taken) async {
    final p = await place();
    final had = _live;
    _live = '';
    if (!_same(p)) {
      phrase = _rest(phrase, had);
      _doc = _newDoc(p);
      _shown = '';
    }
    final doc = _doc!
      ..subjectOpen = letter != null && !letter!.hasSubject()
      ..step = step.value
      // Приветствие меняется вслед за получателями.
      ..greeting = p.greeting
      ..signature = p.signature;
    final commands = doc.add(phrase, heard: heard);
    taken();
    step.value = doc.step;
    if (!await _show(doc.text)) {
      // Поправили в тот же миг — прежнее не трогаем, фраза — после курсора.
      _doc = _newDoc(await place())..add(_rest(phrase, had), heard: heard);
      _shown = '';
      await _show(_doc!.text);
    }
    for (final c in commands) {
      switch (c) {
        case SaidPeople(:final names, :final copy):
          final ok = await letter!.people(names, copy: copy);
          if (ok && !copy) peopleReady();
        case SaidSubject(:final text):
          letter!.subject(text, auto: false);
        case SaidTranslate(:final lang, :final both):
          unawaited(translate(to: lang, both: both));
        case SaidStop():
          unawaited(dictation.stop());
      }
    }
  }

  /// Заменить в поле только то, что изменилось.
  Future<bool> _show(String now, {bool live = false}) async {
    if (!live) edits.value = business ? _doc?.edits ?? const [] : const [];
    if (now == _shown) return true;
    var same = 0;
    while (same < now.length && same < _shown.length && now[same] == _shown[same]) {
      same++;
    }
    final ok = await insert(now.substring(same), _shown.substring(same), live);
    if (ok) _shown = now;
    return ok;
  }

  /// Запись закончена: закрыть предложение; темы нет — из текста.
  Future<void> _finish() async {
    await _close();
    if (!_gone) onDone?.call();
  }

  Future<void> _close() async {
    final doc = _doc;
    if (doc == null) return;
    final p = await place();
    if (_same(p) && p.after.trim().isEmpty) {
      try {
        await _show(doc.finished);
      } catch (e) {
        AppLogger.warning('Диктовка: конец не вставлен — $e');
        _notInserted(_again);
        return;
      }
      if (doc.business && doc.edits.isNotEmpty && !_broke) _offerSaid(doc);
    }
    if (letter != null && !letter!.hasSubject()) {
      final s = doc.subjectFromText();
      if (s.isNotEmpty) letter!.subject(s, auto: true);
    }
    _doc = null;
    _shown = '';
  }

  /// Запись закончена, а слова изменены: вернуть сказанные одним нажатием.
  void _offerSaid(DictationDoc doc) {
    final shown = _shown;
    _say(_l10n?.tr('dictationEdited').replaceAll('{style}', _l10n!.tr('dictationBusiness')) ?? '',
        log: 'Деловой стиль изменил слова',
        action: _l10n?.tr('dictationAsSaid'),
        onAction: () => unawaited(dictation.enqueue(() async {
              // Уже диктуют снова или письмо закрыто.
              if (_doc != null || _gone) return;
              _doc = doc;
              _shown = shown;
              if (_same(await place())) {
                doc.business = false;
                await _show(doc.finished);
              }
              _doc = null;
              _shown = '';
            })));
  }

  /// Правки «Делового стиля»: что стоит в письме и как сказано; нажатие
  /// возвращает сказанное.
  Future<void> showEdits(BuildContext context) async {
    final l10n = AppLocalizations.of(context);
    final list = edits.value;
    final i = await showActionSheet<int>(
      context,
      title: l10n.tr('dictationBusiness'),
      subtitle: l10n.tr('dictationEditsHint'),
      items: [
        for (final (i, e) in list.indexed) 
          ActionSheetItem(
              value: i, label: e.now, subtitle: '${l10n.tr('dictationAsSaid')}: ${e.said}', icon: AppIcons.undo),
      ],
    );
    if (i == null) return;
    await dictation.enqueue(() async {
      final doc = _doc;
      if (doc == null || !_same(await place())) return;
      doc.keepSaid(list[i].said);
      await _show(doc.text);
    });
  }

  /// Получатель добавлен (найден или выбран из подсказок) — дальше тема.
  void peopleReady() {
    if (step.value != DictationStep.to) return;
    setStep(letter?.hasSubject() ?? true ? DictationStep.text : DictationStep.subject);
  }

  void setStep(DictationStep s) {
    step.value = s;
    _doc?.step = s;
  }

  void setBusiness(bool on) {
    business = on;
    unawaited(dictation.enqueue(() async {
      final doc = _doc;
      if (doc == null || !_same(await place())) return;
      doc.business = on;
      await _show(doc.text);
    }));
  }

  /// Звук сейчас уходит этой службе; [_viaCloud] false — распознаёт телефон.
  String? _service;
  bool _viaCloud = false;

  /// Письмо теперь из другого ящика: согласия для него нет — запись
  /// закончена, следующее нажатие на микрофон спросит.
  void accountChanged(WidgetRef ref) {
    if (!dictation.listening || !_viaCloud) return;
    if (!ref.read(dictationCloudProvider.notifier).allowed(account?.call() ?? '', _service)) unawaited(dictation.stop());
  }

  /// Перевод меняет весь текст — сначала закончить запись.
  Future<void> translate({String? to, bool both = false}) async {
    await dictation.stop();
    await letter?.translate?.call(to: to, both: both);
  }

  /// Остановить сразу и вернуть текст поля [all] с последней фразой: поле
  /// забирают в другой экран, и ждать нельзя.
  String cut(String all) {
    final last = dictation.cut();
    final doc = _doc ?? (last.trim().isEmpty ? null : _newDoc(DictationPlace(before: all.split('\n').last)));
    if (doc == null) return all;
    if (last.trim().isNotEmpty) doc.add(last, heard: Heard.partial);
    final was = _shown;
    _doc = null;
    _shown = _live = '';
    final at = was.isEmpty ? all.length : all.lastIndexOf(was);
    return at < 0 ? '$all ${last.trim()}' : all.replaceRange(at, at + was.length, doc.finished);
  }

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
    final mode = ref.read(managedPolicyProvider).dictation;
    if (mode == ManagedDictation.off) {
      showInlineError(l10n.tr('mdmBlocked'));
      return;
    }
    final s = await Dictation.support(_tag);
    if (!context.mounted) return;
    if (!s.available) {
      showInlineError(l10n.tr('dictationNone').replaceAll('{lang}', _langName(_tag)));
      return;
    }
    final who = account?.call() ?? '';
    final cloud = ref.read(dictationCloudProvider.notifier);
    final deviceOnly = mode == ManagedDictation.device;
    if (!s.onDevice && (deviceOnly || !cloud.allowed(who, s.service))) {
      final prefs = ref.read(sharedPrefsProvider);
      final accounts = ref.read(accountsProvider);
      final ok = await _askCloud(context, l10n,
          prefs: prefs,
          downloadable: s.downloadable && (deviceOnly || prefs.getString(kDictationDownloadAsked) != _tag),
          service: speechService(s.service),
          deviceOnly: deviceOnly,
          email: accounts.length > 1 ? accounts.where((a) => a.id == who).firstOrNull?.email : null);
      if (ok != true || deviceOnly) return;
      await cloud.allow(who, s.service);
      if (!context.mounted) return;
    }
    _viaCloud = !s.onDevice;
    _service = s.service;
    // Без пояснения перед вопросом системы: человек сам нажал на микрофон.
    if (!await AppPermissions.ensure(context, AppPermission.microphone, explain: false)) return;
    if (!await Dictation.permit()) {
      showInlineError(l10n.tr('dictationNoMic'));
      return;
    }
    if (!context.mounted) return;
    business = !task && ref.read(dictationBusinessProvider);
    await prepare?.call();
    _l10n = l10n;
    _broke = false;
    _doc = null;
    _shown = _live = '';
    edits.value = const [];
    // Пустое новое письмо — по шагам; текст уже начат — сразу текст.
    final l = letter;
    step.value = l == null || !(await place()).empty
        ? DictationStep.text
        : !l.hasPeople()
            ? DictationStep.to
            : !l.hasSubject()
                ? DictationStep.subject
                : DictationStep.text;
    unawaited(HapticFeedback.mediumImpact());
    await dictation.start(
      locale: _tag,
      onDevice: s.onDevice,
      onPhrase: _phrase,
      onPartial: _partial,
      onDone: _finish,
      onFailed: (reason) => showInlineError(l10n.tr(switch (reason) {
        'permission' => 'dictationNoMic',
        'language' => 'dictationNone',
        _ => 'dictationStopped',
      }).replaceAll('{lang}', _langName(_tag))),
    );
  }

  /// Согласие отправлять звук; «Скачать язык» — распознавать на телефоне.
  /// [deviceOnly] — организация отправлять не разрешает: только скачать.
  Future<bool?> _askCloud(BuildContext context, AppLocalizations l10n,
          {required SharedPreferences prefs,
          required bool downloadable,
          required String service,
          required bool deviceOnly,
          String? email}) =>
      showAppDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(deviceOnly ? l10n.tr('mdmBlocked') : l10n.tr('dictationCloudTitle').replaceAll('{service}', service)),
          content: SingleChildScrollView(
            child: Text(deviceOnly
                ? l10n.tr('dictationDeviceOnly')
                : [
                    l10n.tr('dictationCloudBody').replaceAll('{service}', service),
                    if (email != null) l10n.tr('dictationCloudAccount').replaceAll('{email}', email),
                  ].join('\n\n')),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(l10n.cancel)),
            if (downloadable)
              TextButton(
                onPressed: () {
                  unawaited(Dictation.download(_tag));
                  unawaited(prefs.setString(kDictationDownloadAsked, _tag));
                  Navigator.pop(ctx, false);
                },
                child: Text(l10n.tr('dictationDownload')),
              ),
            if (!deviceOnly) FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(l10n.tr('permAllow'))),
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

  void dispose() {
    _gone = true;
    // После разборки экрана: строка внизу перерисовывается сама.
    if (_notice case final n?) {
      scheduleMicrotask(() {
        if (identical(appNotice.value, n)) hideInlineError();
      });
    }
    dictation.dispose();
    edits.dispose();
    step.dispose();
  }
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
    final letter = field.letter;
    return ListenableBuilder(
      listenable: Listenable.merge([field.dictation, field.step, field.edits]),
      builder: (context, _) {
        final d = field.dictation;
        if (!d.listening) return const SizedBox.shrink();
        final lang = DictationLangs.codeOf(field.tag);
        final step = field.step.value;
        final examples = DictationText.examples(lang, letter: letter?.translate != null, task: field.task);
        final hint = switch (step) {
          DictationStep.to => l10n.tr('dictationSayTo'),
          DictationStep.subject => l10n.tr('dictationSaySubject'),
          DictationStep.text => [
              l10n.tr('dictationSpeak'),
              if (examples.isNotEmpty)
                l10n.tr('dictationSigns').replaceAll('{words}', [for (final s in examples) '«$s»'].join(', ')),
            ].join(' '),
        };
        return Material(
          key: const ValueKey('dictation_strip'),
          color: scheme.surfaceContainer,
          child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(Space.l, Space.xs, Space.s, Space.xs),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                // Микрофон включается доли секунды: до этого не слышно.
                BusyIcon(
                  busy: !d.ready,
                  size: Sizes.iconRow,
                  icon: Icon(AppIcons.mic, size: Sizes.iconRow, fill: 1, color: scheme.primary),
                ),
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
              // Шаги нового письма: идут сами, любой можно выбрать.
              if (letter != null)
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(children: [
                      for (final (s, label) in [
                        (DictationStep.to, l10n.tr('to')),
                        (DictationStep.subject, l10n.tr('subject')),
                        (DictationStep.text, l10n.tr('dictationText')),
                      ])
                        Padding(
                          padding: const EdgeInsetsDirectional.only(end: Space.s),
                          child: ChoiceChip(
                            key: ValueKey('dictation_step_${s.name}'),
                            label: Text(label),
                            selected: step == s,
                            onSelected: (_) => field.setStep(s),
                          ),
                        ),
                      if (letter.translate != null)
                        ActionChip(
                          key: const ValueKey('dictation_translate'),
                          avatar: const Icon(AppIcons.translate, size: Sizes.iconRow),
                          label: Text(l10n.tr('translate')),
                          onPressed: () => unawaited(field.translate()),
                        ),
                    ]),
                  ),
                ),
              Row(children: [
                if (field.task || !BusinessTone.supports(lang) || step != DictationStep.text)
                  const Spacer()
                else
                  Expanded(
                    child: Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: Wrap(spacing: Space.s, children: [
                        FilterChip(
                          key: const ValueKey('dictation_business'),
                          label: Text(l10n.tr('dictationBusiness')),
                          selected: ref.watch(dictationBusinessProvider),
                          onSelected: (on) {
                            field.setBusiness(on);
                            unawaited(ref.read(dictationBusinessProvider.notifier).set(on));
                          },
                        ),
                        if (field.edits.value.isNotEmpty)
                          ActionChip(
                            key: const ValueKey('dictation_edits'),
                            label: Text(l10n.tr('dictationEdits').replaceAll('{n}', '${field.edits.value.length}')),
                            onPressed: () => unawaited(field.showEdits(context)),
                          ),
                      ]),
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
