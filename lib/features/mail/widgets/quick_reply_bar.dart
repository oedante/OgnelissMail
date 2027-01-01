// lib/features/mail/widgets/quick_reply_bar.dart
// Строка «Ответить…» внизу письма (1.6.49, как поле ввода в Telegram):
// короткий ответ отправителю без редактора — письмом (приветствие, текст,
// подпись ящика для ответов), через очередь отправки (QuickReplyService, тот
// же, что у ответа из уведомления). Выключается в «Настройки → Почта».
//
// 1.7.3 (замечания тестировщиков 25.10.2026: строка сливалась с кнопками под
// письмом, подсказка с длинным именем переносилась на две строки, «Ответить»
// стояла прямо над «Удалить»):
//  · плавающая карточка — со скруглением и тенью, как карточка письма по
//    удержанию, с отступом от кнопок под письмом;
//  · в письме — только поле и «Очистить»: отправляют кнопки «Ответить» /
//    «Ответить всем» под письмом (текст набран — отправить быстрым ответом,
//    поле пусто — полный редактор), связь — [QuickReplyController];
//  · в беседе (кнопок под письмом нет) — своя круглая кнопка: поле пусто —
//    полный редактор, текст набран — отправить; слева — переключатель
//    «Ответить всем» (по умолчанию — только отправителю).
//
// 2.2.0 (план 08.11.2026, «из мессенджеров»): «+» слева — фото, файл,
// шаблон. Выбранное — плашками над полем, уходит с ответом; ответ может
// быть и без текста. Размер фото — как в редакторе письма: настройка
// «Размер фото при отправке» или шторка «Как есть / 75% / 50% / 25%».
//
// 01.01.2027 (ревью интерфейса, UI-03): «Ответить» и «Ответить всем» под
// письмом при наборе превращались в две похожие круглые кнопки отправки —
// «Всем» можно было нажать, желая только сменить адресатов. Теперь выбор
// «кому» — отдельной строкой над полем (нажатие ничего не отправляет), а
// кнопка «Отправить» одна, с подписью; ряд кнопок письма на время набора
// убран (остаётся «Ещё»). Недописанный ответ не теряется, если письмо
// закрыли или повернули экран ([quickReplyDraftsProvider]).
//
// 2.7.19: начали отвечать (поле в фокусе или набран текст) — над строкой
// подсказки Exchange об адресатах ответа: автоответ («в отпуске до …»),
// «нет на месте» по календарю, переполненный ящик — как в редакторе письма.

import 'dart:async';
import 'dart:math' show max;
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/logging/app_logger.dart';
import '../../../core/platform/file_pick.dart';
import '../../../core/security/attachment_safety.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/utils/format_bytes.dart';
import '../../../data/models/account_model.dart';
import '../../../data/models/email_model.dart';
import '../../../l10n/app_localizations.dart';
import '../../../services/mail/image_shrink.dart';
import '../../../services/mail/reply_builder.dart';
import '../../../services/mail/quick_reply_service.dart';
import '../../../services/mail/template_text.dart';
import '../../../widgets/common/dlp_warning_dialog.dart';
import '../../../widgets/common/haptic_wrapper.dart';
import '../../../widgets/common/ui_zoom.dart';
import '../../../widgets/ui/action_sheet.dart';
import '../../compose/providers/attachment_limit_provider.dart';
import '../../compose/providers/templates_provider.dart';
import '../../compose/widgets/dlp_check.dart';
import '../../../services/security/smime_service.dart' show smimeServiceProvider;
import '../../compose/widgets/image_size_sheet.dart';
import '../../compose/widgets/mail_tips_strip.dart';
import '../../compose/widgets/recipients_check.dart';
import '../../compose/widgets/template_sheet.dart';
import '../../settings/providers/feature_flags_provider.dart';
import '../providers/mail_providers.dart' show accountsProvider;
import '../../../core/errors/error_text.dart';
import '../../../core/theme/ui_font_loader.dart' show uiFontRevisionProvider;
import '../../../core/theme/ui_fonts.dart' show UiFonts;
import '../../../services/mail/compose_style_service.dart';
import '../../../services/mail/letter_fonts.dart';
import '../../settings/providers/settings_provider.dart' show settingsProvider;
import '../../../widgets/common/dictation_strip.dart';
import '../../../services/speech/dictation.dart';
import '../../../widgets/ui/motion_widgets.dart';
import '../../../widgets/common/inline_notice.dart' show showActionError;

/// Недописанный быстрый ответ: текст, «всем» и файлы.
typedef QuickReplyDraft = ({String text, bool all, List<ChosenFile> files});

/// Недописанные ответы по письмам («ящик|письмо») — пока приложение открыто.
/// Только в памяти: текст писем в настройках не хранится.
final quickReplyDraftsProvider = Provider<Map<String, QuickReplyDraft>>((ref) => {});

/// Связь строки быстрого ответа с кнопками под письмом (1.7.3): пока человек
/// отвечает, панель письма убирается.
class QuickReplyController extends ChangeNotifier {
  _QuickReplyBarState? _bar;

  /// В поле есть текст или вложения («+», 2.2.0).
  bool get hasText => _bar?._hasContent ?? false;

  /// Человек отвечает: поле в фокусе, идёт диктовка или есть что отправить.
  bool get active => _bar?._active ?? false;

  /// Забрать набранный текст (для полного редактора) — поле очищается.
  String take() => _bar?._take() ?? '';

  void _changed() => notifyListeners();
}

class QuickReplyBar extends ConsumerStatefulWidget {
  final EmailModel email;

  /// Под строкой — панель письма. null — беседа: панели нет, у пустого поля
  /// кнопка «Открыть в редакторе».
  final QuickReplyController? controller;

  /// «Ещё»: действия с письмом, пока его панель убрана.
  final VoidCallback? onMore;

  const QuickReplyBar({super.key, required this.email, this.controller, this.onMore});

  @override
  ConsumerState<QuickReplyBar> createState() => _QuickReplyBarState();
}

class _QuickReplyBarState extends ConsumerState<QuickReplyBar> {
  final _text = TextEditingController();

  /// Диктовка ответа (27.12.2026).
  late final DictationField _dictation = DictationField.text(_text, account: () => widget.email.accountId);

  /// Поле в фокусе — человек начал отвечать: показать подсказки Exchange.
  final _focus = FocusNode();
  bool _sending = false;
  String? _error;

  /// «Ответить всем» (1.6.49).
  bool _all = false;

  /// Как было при прошлой перерисовке — панели письма сообщается только смена.
  bool _wasActive = false;

  /// Отвечают: видны адресаты и «Отправить».
  bool get _active => _focus.hasFocus || _hasContent || _sending || _dictation.dictation.listening;

  /// Недописанный ответ — чтобы сохранить и после закрытия экрана.
  late final Map<String, QuickReplyDraft> _drafts = ref.read(quickReplyDraftsProvider);
  String get _draftKey => '${widget.email.accountId}|${widget.email.id}';

  /// Фото и файлы ответа («+», 2.2.0).
  final List<ChosenFile> _files = [];

  /// Было ли что отправить при прошлой проверке — кнопкам под письмом
  /// сообщается только смена «пусто ↔ есть текст», а не каждая буква.
  bool _hadText = false;

  bool get _hasText => _text.text.trim().isNotEmpty;

  /// Есть что отправить: текст или вложения.
  bool get _hasContent => _hasText || _files.isNotEmpty;

  @override
  void initState() {
    super.initState();
    widget.controller?._bar = this;
    if (_drafts.remove(_draftKey) case final d?) {
      _text.text = d.text;
      _all = d.all;
      _files.addAll(d.files);
      _hadText = _wasActive = _hasContent;
      if (_wasActive) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) widget.controller?._changed();
        });
      }
    }
    _text.addListener(_onText);
    _focus.addListener(_onFocus);
    _dictation.dictation.addListener(_onFocus);
  }

  void _onFocus() {
    if (!mounted) return;
    setState(() {});
    _tellActive();
  }

  void _tellActive() {
    if (_wasActive == _active) return;
    _wasActive = _active;
    widget.controller?._changed();
  }

  @override
  void didUpdateWidget(covariant QuickReplyBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      if (oldWidget.controller?._bar == this) oldWidget.controller?._bar = null;
      widget.controller?._bar = this;
    }
  }

  @override
  void dispose() {
    if (widget.controller?._bar == this) widget.controller?._bar = null;
    // Сначала отписаться: cut() сообщает об остановке записи, а перерисовать
    // закрытую строку уже нельзя (закрыли письмо посреди диктовки).
    _dictation.dictation.removeListener(_onFocus);
    // Отправка уже идёт — ответ уходит, восстанавливать нечего.
    if (_hasContent && !_sending) {
      _drafts[_draftKey] = (text: _dictation.cut(_text.text), all: _all, files: List.of(_files));
    }
    _dictation.dispose();
    _text.removeListener(_onText);
    _text.dispose();
    _focus.removeListener(_onFocus);
    _focus.dispose();
    super.dispose();
  }

  void _onText() {
    final has = _hasContent;
    if (has == _hadText) return;
    _hadText = has;
    if (mounted) setState(() {});
    _wasActive = _active;
    widget.controller?._changed();
  }

  /// Кому: отправителю (или адресу «Ответить на»); своё письмо — его
  /// адресатам. «Всем» — плюс остальные адресаты и копия, без своих адресов.
  ({List<EmailAddress> to, List<EmailAddress> cc}) _recipients(bool all) {
    final e = widget.email;
    final account = ref.read(accountsProvider).where((a) => a.id == e.accountId).firstOrNull;
    return ReplyBuilder.forEmail(e, account, all: all);
  }

  /// Что человек должен видеть, пока отвечает (01.01.2027): письмо уйдёт от
  /// имени общего ящика; адрес — не из организации. В редакторе об этом
  /// говорят строка «От» и проверка получателей, а здесь видно только имя.
  List<String> _whoLines(AppLocalizations l10n, AccountModel? account, Iterable<EmailAddress> to) {
    if (account == null) return const [];
    final outside = _outside(account, to);
    return [
      if (account.isSharedMailbox) l10n.tr('sendingFromShared').replaceAll('{mailbox}', account.email),
      if (outside.isNotEmpty)
        l10n.tr('quickReplyOutside').replaceAll(
            '{emails}', '${outside.take(3).join(', ')}${outside.length > 3 ? ' +${outside.length - 3}' : ''}'),
    ];
  }

  /// Адреса вне организации — если проверка получателей не выключена.
  List<String> _outside(AccountModel account, Iterable<EmailAddress> to) =>
      ref.read(featureFlagsProvider).confirmRecipients
          ? [
              for (final a in to)
                if (externalDomainsOf(account, [a.email]).isNotEmpty) a.email,
            ]
          : const [];

  /// Ящик письма, если он Exchange (подсказки MailTips); иначе null.
  AccountModel? _tipsAccount() {
    final a = ref.read(accountsProvider).where((a) => a.id == widget.email.accountId).firstOrNull;
    return a != null && (a.usesEas || a.hasEwsExtras || a.isExchange) ? a : null;
  }

  /// Есть ли кому «ответить всем» кроме отправителя.
  bool _canAll() {
    final one = _recipients(false);
    final all = _recipients(true);
    return all.to.length + all.cc.length > one.to.length;
  }

  /// Отправить тем, кто показан над полем.
  Future<void> _send() async {
    final l10n = AppLocalizations.of(context);
    // Последняя фраза — тоже в ответ, микрофон выключить.
    await _dictation.dictation.stop();
    if (!mounted) return;
    final text = _text.text.trim();
    if ((text.isEmpty && _files.isEmpty) || _sending) return;
    final e = widget.email;
    final account = ref.read(accountsProvider).where((a) => a.id == e.accountId).firstOrNull;
    final r = _recipients(_all && _canAll());
    final to = r.to;
    if (account == null || to.isEmpty) return;
    // Организация разрешает только подписанные или зашифрованные письма, а
    // этим адресатам так не отправить: текст остаётся в строке.
    final unmet = await ref.read(smimeServiceProvider).unmet(account, [for (final a in [...to, ...r.cc]) a.email]);
    if (!mounted) return;
    if (unmet != null) {
      setState(() => _error = shownErrorText(unmet, l10n));
      return;
    }
    // «Защита данных» — как в новом письме (26.12.2026).
    final dlp = checkDlp(
      ref.read,
      l10n: l10n,
      account: account,
      recipients: [...to, ...r.cc],
      subject: e.subject,
      body: text,
      attachmentNames: [for (final f in _files) f.name],
    );
    if (dlp != null && !await showDlpWarningDialog(context, dlp)) return;
    if (!mounted) return;
    final scale = await _photoScale();
    if (scale == null || !mounted) return;
    setState(() {
      _sending = true;
      _error = null;
    });
    widget.controller?._changed();
    try {
      final files = await _collect(scale);
      if (files == null) return;
      await ref.read(quickReplyServiceProvider).send(
            account: account,
            to: to,
            cc: r.cc,
            subject: e.subject,
            text: text,
            originalEmailId: e.id,
            attachments: files,
            undo: Duration(seconds: max(0, ref.read(featureFlagsProvider).undoSendSeconds)),
          );
      if (!mounted) return;
      _text.clear();
      setState(() {
        _files.clear();
        _all = false;
      });
      _onText();
      FocusScope.of(context).unfocus();
      unawaited(HapticHelper.success());
    } catch (err) {
      if (mounted) setState(() => _error = '${l10n.tr('sendError')}: ${shownErrorText(err, l10n)}');
    } finally {
      // Экран могли закрыть, пока шла отправка: тогда и связь уже снята.
      if (mounted) {
        setState(() => _sending = false);
        widget.controller?._changed();
      }
    }
  }

  /// Размер фото (1 — как есть), как в редакторе письма (1.7.2+109):
  /// «Размер фото при отправке» в настройках или шторка. Фото мало (меньше
  /// [ImageShrink.askFromBytes] вместе) — как есть. null — шторку смахнули.
  Future<double?> _photoScale() async {
    final images = [
      for (final f in _files)
        if (ImageShrink.isShrinkable(f.name)) (name: f.name, size: f.size),
    ];
    final total = images.fold<int>(0, (s, f) => s + f.size);
    if (images.isEmpty || total < ImageShrink.askFromBytes) return 1;
    final fixed = ref.read(featureFlagsProvider).photoSize;
    if (fixed != 0) return fixed / 100;
    final other = _files.fold<int>(0, (s, f) => s + f.size) - total;
    return showImageSizeSheet(context, images,
        other: other, limit: ref.read(attachmentLimitProvider).limitFor(widget.email.accountId));
  }

  /// Байты вложений для отправки, фото — уменьшенные до [scale]. Файла уже
  /// нет на устройстве — строка под полем, ответ не уходит (null).
  Future<List<({String name, String? contentType, Uint8List bytes})>?> _collect(double scale) async {
    final l10n = AppLocalizations.of(context);
    final out = <({String name, String? contentType, Uint8List bytes})>[];
    for (final f in List.of(_files)) {
      Uint8List bytes;
      try {
        bytes = await f.readBytes();
      } catch (_) {
        if (mounted) setState(() => _error = l10n.tr('attachFileMissing').replaceAll('{file}', f.name));
        return null;
      }
      var name = f.name;
      if (scale < 1 && ImageShrink.isShrinkable(name)) {
        final r = await ImageShrink.shrink(name, bytes, scale);
        name = r.name;
        bytes = r.bytes;
      }
      out.add((name: name, contentType: AttachmentSafety.mimeOf(name), bytes: bytes));
    }
    return out;
  }

  /// «+»: фото, файл или шаблон.
  Future<void> _plus() async {
    final l10n = AppLocalizations.of(context);
    final what = await showChoiceSheet<String>(
      context,
      entries: [
        AppMenuEntry(value: 'photo', label: l10n.tr('quickReplyPhoto'), icon: AppIcons.photo_library),
        AppMenuEntry(value: 'file', label: l10n.tr('attachFile'), icon: AppIcons.attach_file),
        AppMenuEntry(value: 'template', label: l10n.tr('insertTemplate'), icon: AppIcons.article),
        // Кнопка с микрофоном — в пустом поле; продолжить диктовку — здесь.
        if (Dictation.supported && _hasContent)
          AppMenuEntry(value: 'dictate', label: l10n.tr('dictate'), icon: AppIcons.mic),
      ],
    );
    if (!mounted || what == null) return;
    if (what == 'template') return _template();
    if (what == 'dictate') return _dictation.toggle(context, ref);
    List<ChosenFile> picked;
    try {
      picked = await FilePick.files(type: what == 'photo' ? FileType.media : FileType.any);
    } catch (e) {
      if (mounted) showActionError(e, AppLocalizations.of(context));
      return;
    }
    await _addFiles(picked);
  }

  /// Добавить файлы: суммарно — не больше лимита ящика (фото — можно, их
  /// уменьшит выбор размера при отправке), как в редакторе письма.
  Future<void> _addFiles(List<ChosenFile> picked) async {
    final l10n = AppLocalizations.of(context);
    final limit = ref.read(attachmentLimitProvider).limitFor(widget.email.accountId);
    var total = _files.fold<int>(0, (s, f) => s + f.size);
    String? error;
    for (final chosen in picked) {
      if (limit != null && total + chosen.size > limit && !ImageShrink.isShrinkable(chosen.name)) {
        final mb = (limit / (1024 * 1024)).toStringAsFixed(0);
        error = l10n.tr('attachLimitExceeded').replaceAll('{mb}', mb).replaceAll('{file}', chosen.name);
        continue;
      }
      final ChosenFile file;
      try {
        file = await chosen.keepable();
      } catch (e) {
        AppLogger.warning('Быстрый ответ: файл (${AppLogger.file(chosen.name)}) не прочитан — $e');
        error = l10n.tr('attachFileMissing').replaceAll('{file}', chosen.name);
        continue;
      }
      total += file.size;
      if (!mounted) return;
      setState(() => _files.add(file));
    }
    if (!mounted) return;
    setState(() => _error = error);
    _onText();
  }

  void _removeFile(ChosenFile f) {
    setState(() => _files.remove(f));
    _onText();
  }

  /// Шаблон ответа (с подстановкой полей) — в поле, на место курсора.
  Future<void> _template() async {
    final l10n = AppLocalizations.of(context);
    final all = ref.read(templatesProvider);
    if (all.isEmpty) {
      setState(() => _error = l10n.tr('noTemplates'));
      return;
    }
    final chosen = await showTemplateSheet(context, all, reply: true, manage: true);
    if (chosen == null || !mounted) return;
    final account = ref.read(accountsProvider).where((a) => a.id == widget.email.accountId).firstOrNull;
    // Приветствие и подпись быстрый ответ добавляет сам (QuickReplyService).
    final body = account == null
        ? chosen.body
        : await replyTemplateText(ref, chosen, account: account, to: widget.email.from, signed: true);
    if (!mounted) return;
    final v = _text.value;
    final sel = v.selection;
    final start = sel.isValid ? sel.start : v.text.length;
    final end = sel.isValid ? sel.end : v.text.length;
    final text = TemplateText.beside(body,
        before: v.text.substring(0, start).split('\n').last, after: v.text.substring(end).split('\n').first);
    _text.value = TextEditingValue(
      text: v.text.replaceRange(start, end, text),
      selection: TextSelection.collapsed(offset: start + text.length),
    );
  }

  /// Набранный текст — забрать и очистить поле.
  String _take() {
    // Диктуют прямо сейчас — с последней фразой (27.12.2026).
    final text = _dictation.cut(_text.text).trim();
    _text.clear();
    return text;
  }

  void _clear() {
    _text.clear();
    setState(() {
      _files.clear();
      _error = null;
    });
    _onText();
  }

  /// Полный редактор ответа — с набранным текстом, файлами и адресатами.
  void _expand() {
    final e = widget.email;
    final all = _all && _canAll();
    final text = _take();
    // Файл без пути (выбран из облака) редактору не передать — остаётся здесь.
    final paths = [for (final f in _files) ?f.path];
    setState(() => _files.removeWhere((f) => f.path != null));
    _onText();
    unawaited(context.push(Uri(path: '/compose', queryParameters: {
      'replyToId': e.id,
      'accountId': e.accountId,
      if (all) 'replyAll': 'true',
      if (text.isNotEmpty) 'quick': text,
      if (paths.isNotEmpty) 'attachments': paths.join('|'),
    }).toString()));
  }

  /// Кому ответить: выбор только меняет адресатов, письмо не уходит.
  Future<void> _pickWho() async {
    final l10n = AppLocalizations.of(context);
    final one = _recipients(false);
    final everyone = _recipients(true);
    String list(({List<EmailAddress> to, List<EmailAddress> cc}) r) =>
        [for (final a in [...r.to, ...r.cc]) _full(a)].join('\n');
    final picked = await showChoiceSheet<bool>(
      context,
      title: l10n.tr('quickReplyWho'),
      selected: _all && _canAll(),
      entries: [
        AppMenuEntry(value: false, label: _whoLabel(one, all: false, l10n), subtitle: list(one), icon: AppIcons.reply),
        if (_canAll())
          AppMenuEntry(
              value: true, label: _whoLabel(everyone, all: true, l10n), subtitle: list(everyone), icon: AppIcons.reply_all),
      ],
    );
    if (picked != null && mounted) setState(() => _all = picked);
  }

  /// Имя и адрес: фактический Reply-To видно по адресу.
  static String _full(EmailAddress a) {
    final name = (a.displayName ?? '').trim();
    return name.isEmpty || name.toLowerCase() == a.email.toLowerCase() ? a.email : '$name · ${a.email}';
  }

  static String _whoLabel(({List<EmailAddress> to, List<EmailAddress> cc}) r, AppLocalizations l10n, {required bool all}) {
    final n = r.to.length + r.cc.length;
    if (all) return l10n.tr('quickReplyAllN').replaceAll('{n}', '$n');
    if (n == 0) return '';
    return n == 1 ? r.to.first.label : '${r.to.first.label} +${n - 1}';
  }

  /// Строка «кому» над полем, «Открыть в редакторе» и «Ещё».
  Widget _whoRow(ThemeData theme, AppLocalizations l10n, {required bool all, required bool canAll}) {
    final r = _recipients(all);
    final one = !all && r.to.length == 1 ? r.to.first : null;
    final address = one != null && _full(one) != one.label ? one.email : null;
    return Row(children: [
      Expanded(
        child: Semantics(
          button: true,
          // Сменили адресатов — диктор называет новых.
          liveRegion: true,
          label: '${l10n.tr('to')}: ${_whoLabel(r, l10n, all: all)}${address == null ? '' : ', $address'}',
          excludeSemantics: true,
          onTap: _sending ? null : () => unawaited(_pickWho()),
          child: ChangeGlow(value: all, child: InkWell(
            key: const ValueKey('quick_reply_who'),
            onTap: _sending ? null : () => unawaited(_pickWho()),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: UiZoom.tap(context)),
              child: Padding(
                padding: const EdgeInsetsDirectional.only(start: Space.m, top: Space.xs),
                child: Row(children: [
                  Icon(all ? AppIcons.reply_all : AppIcons.reply,
                      size: Sizes.iconRow, color: theme.colorScheme.onSurfaceVariant),
                  const SizedBox(width: Space.s),
                  Flexible(
                    child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(_whoLabel(r, l10n, all: all),
                          maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleSmall),
                      if (address != null)
                        Text(address,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(color: AppColors.mutedText(context))),
                    ]),
                  ),
                  if (canAll || r.to.length + r.cc.length > 1)
                    Icon(AppIcons.arrow_drop_down, color: theme.colorScheme.onSurfaceVariant),
                ]),
              ),
            ),
          )),
        ),
      ),
      IconButton(
        tooltip: l10n.tr('quickReplyExpand'),
        icon: const Icon(AppIcons.open_in_full),
        onPressed: _sending ? null : _expand,
      ),
      if (widget.onMore case final more?)
        IconButton(tooltip: l10n.tr('more'), icon: const Icon(AppIcons.more_horiz), onPressed: _sending ? null : more),
    ]);
  }

  Widget _sendButton(AppLocalizations l10n) => FilledButton.icon(
        key: const ValueKey('quick_reply_send'),
        onPressed: _sending || !_hasContent ? null : () => unawaited(_send()),
        icon: BusyIcon(busy: _sending, icon: const Icon(AppIcons.send, size: Sizes.iconInline)),
        label: Text(l10n.tr('send')),
      );

  /// Шрифт писем ящика (27.12.2026): ответ набирается тем же, чем уйдёт.
  String? _letterFont(BuildContext context) {
    ref.watch(uiFontRevisionProvider);
    final platform = Theme.of(context).platform;
    final own = ref.watch(settingsProvider.select((s) => !s.dyslexiaFont && s.uiFont == UiFonts.customId));
    final style = ComposeStylesNotifier.styleFor(ref.watch(composeStylesProvider), widget.email.accountId);
    return LetterFonts.fieldFamily(style.font, platform, ownUi: own);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final external = widget.controller != null;
    final canAll = _canAll();
    final all = _all && canAll;
    final active = _active;
    final r = _recipients(all);
    final who = r.to.isEmpty ? '' : r.to.first.label;
    final hasText = _hasContent;
    final account = ref.watch(accountsProvider).where((a) => a.id == widget.email.accountId).firstOrNull;
    final hint = all
        ? l10n.tr('quickReplyHintAll').replaceAll('{n}', '${r.to.length + r.cc.length}')
        : who.isEmpty
            ? l10n.tr('quickReplyHintNoName')
            : l10n.tr('quickReplyHint').replaceAll('{name}', who);
    return Padding(
      // Плавающая карточка: отступ от краёв и от кнопок под письмом.
      padding: const EdgeInsets.fromLTRB(Space.m, Space.s, Space.m, Space.s),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        // Подсказки Exchange об адресатах ответа (2.7.19) — когда начали
        // отвечать, а не при каждом открытии письма.
        if (active && _tipsAccount() != null)
          MailTipsStrip(
            account: _tipsAccount(),
            emails: [for (final a in [...r.to, ...r.cc]) a.email],
            maxLines: 2,
            solid: true,
            margin: const EdgeInsets.only(bottom: Space.xs),
          ),
        Material(
          color: AppColors.cardFill(context),
          elevation: 6,
          shadowColor: Colors.black.withValues(alpha: 0.3),
          borderRadius: Radii.cardAll,
          clipBehavior: Clip.antiAlias,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          DictationStrip(field: _dictation),
          if (active) _whoRow(theme, l10n, all: all, canAll: canAll),
          if (active)
            for (final line in _whoLines(l10n, account, [...r.to, ...r.cc]))
              Padding(
                padding: const EdgeInsets.fromLTRB(Space.m, Space.s, Space.m, 0),
                child: Text(line, style: theme.textTheme.bodySmall),
              ),
          // Фото и файлы ответа — плашками над полем.
          if (_files.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(Space.s, Space.s, Space.s, 0),
              child: Wrap(spacing: Space.xs, runSpacing: Space.xs, children: [
                for (final f in _files)
                  InputChip(
                    avatar: Icon(ImageShrink.isShrinkable(f.name) ? AppIcons.image : AppIcons.attach_file,
                        size: Sizes.iconRow),
                    label: Text('${f.name} · ${formatBytes(f.size, l10n)}', overflow: TextOverflow.ellipsis),
                    onDeleted: _sending ? null : () => _removeFile(f),
                    deleteButtonTooltipMessage: l10n.tr('quickReplyRemoveFile'),
                  ),
              ]),
            ),
          // Ключ: строка «кому» появляется над полем, а поле остаётся собой.
          Row(key: const ValueKey('quick_reply_field'), crossAxisAlignment: CrossAxisAlignment.end, children: [
            // «+»: фото, файл, шаблон (2.2.0).
            Padding(
              padding: const EdgeInsets.only(left: Space.xs, bottom: Space.xs),
              child: IconButton(
                tooltip: l10n.tr('quickReplyAdd'),
                icon: const Icon(AppIcons.add),
                onPressed: _sending ? null : () => unawaited(_plus()),
              ),
            ),
            Expanded(
              child: TextField(
                controller: _text,
                focusNode: _focus,
                style: TextStyle(fontFamily: _letterFont(context)),
                minLines: 1,
                maxLines: 5,
                textCapitalization: TextCapitalization.sentences,
                keyboardType: TextInputType.multiline,
                onChanged: (_) {
                  if (_error != null) setState(() => _error = null);
                },
                decoration: InputDecoration(
                  isDense: true,
                  filled: false,
                  hintText: hint,
                  // Длинное имя — многоточием, а не второй строкой.
                  hintMaxLines: 1,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  contentPadding: const EdgeInsets.fromLTRB(Space.xs, Space.m, Space.s, Space.m),
                ),
              ),
            ),
            // Поле пусто — микрофон на месте «Очистить» (27.12.2026).
            if (Dictation.supported && (!hasText || _dictation.dictation.listening))
              Padding(
                padding: const EdgeInsets.only(bottom: Space.xs),
                child: DictationButton(field: _dictation, enabled: !_sending),
              ),
            if (hasText)
              Padding(
                padding: const EdgeInsets.only(bottom: Space.xs),
                child: IconButton(
                  tooltip: l10n.tr('quickReplyClear'),
                  icon: const Icon(AppIcons.close),
                  onPressed: _sending ? null : _clear,
                ),
              ),
            // Беседа, не отвечают: полный редактор одним касанием (панели с
            // «Ответить» под ней нет).
            if (!external && !active)
              Padding(
                padding: const EdgeInsets.only(bottom: Space.xs),
                child: IconButton(
                    tooltip: l10n.tr('quickReplyExpand'), onPressed: _expand, icon: const Icon(AppIcons.open_in_full)),
              ),
          ]),
          if (active)
            Padding(
              // Справа и снизу поровну: кнопка стоит в углу карточки ровно.
              padding: const EdgeInsets.fromLTRB(Space.s, 0, Space.s, Space.s),
              child: Align(alignment: AlignmentDirectional.centerEnd, child: _sendButton(l10n)),
            ),
          ]),
        ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(top: Space.xs, left: Space.s),
            child: Text(_error!, style: theme.textTheme.bodySmall?.copyWith(color: AppColors.errorText(context))),
          ),
      ]),
    );
  }
}
