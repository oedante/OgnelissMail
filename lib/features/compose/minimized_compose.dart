// lib/features/compose/minimized_compose.dart
// «Свернуть письмо» (2.7.18; просьба пользователя 08.12.2026 — «как в почте
// Samsung: переключиться назад на список и не потерять окно редактирования»,
// вариант владельца — внутри приложения, на Android и iPhone).
//
// Свёрнутое письмо — это его черновик: окно редактора сохраняет его, как при
// закрытии, и запоминает здесь. Кнопка «Создать» показывает число свёрнутых
// писем и по нажатию предлагает вернуться к ним или начать новое; на экране
// письма — плавающая кнопка «Вернуться к письму». Список переживает
// перезапуск приложения; письмо, черновика которого больше нет (отправлено
// или удалено в «Черновиках», в том числе на другом устройстве), из списка
// пропадает само.

import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/app_icons.dart';
import '../../data/providers/database_provider.dart';
import '../../data/providers/shared_prefs_provider.dart';
import '../../l10n/app_localizations.dart';
import '../../services/mail/draft_sync_service.dart';
import '../../services/mail/letter_plan.dart';
import '../../core/logging/app_logger.dart';
import '../../widgets/ui/action_sheet.dart';
import 'compose_window.dart';
import '../../widgets/common/glass_surface.dart';

/// Свёрнутое письмо: его черновик и то, чего черновик не хранит.
class MinimizedLetter {
  /// Черновик письма (своё «draft-…» или письмо серверной папки «Черновики»).
  final String draftId;
  final String accountId;
  final String subject;

  /// Адресаты для строки списка: имена или адреса через запятую.
  final String to;

  /// 'new', 'reply' или 'forward' — подпись в списке и заголовок окна.
  final String kind;
  final DateTime at;

  /// Длина цитаты исходного письма в конце текста черновика (ответ и
  /// пересылка в редакторе с оформлением): при возврате цитата снова под
  /// редактором, только для чтения, как до сворачивания. Без неё черновик
  /// открылся бы с цитатой внутри текста письма.
  final int? quoteLength;

  /// Важность и адрес «От» (псевдоним) — черновик их не хранит.
  final String? importance;
  final String? fromAlias;

  /// Запрос отчёта о доставке и уведомления о прочтении.
  final bool deliveryReport;
  final bool readReceipt;

  /// Письмо было запланировано на это время (27.12.2026): правка его не
  /// отменяет — «Отправить» снова ставит письмо на то же время.
  final DateTime? sendAt;

  /// Задача или встреча при письме (01.01.2027).
  final LetterPlan? plan;

  const MinimizedLetter({
    required this.draftId,
    required this.accountId,
    required this.subject,
    required this.to,
    required this.kind,
    required this.at,
    this.quoteLength,
    this.importance,
    this.fromAlias,
    this.deliveryReport = false,
    this.readReceipt = false,
    this.sendAt,
    this.plan,
  });

  Map<String, Object?> toJson() => {
        'id': draftId,
        'acc': accountId,
        'subj': subject,
        'to': to,
        'kind': kind,
        'at': at.millisecondsSinceEpoch,
        if (quoteLength != null) 'quote': quoteLength,
        if (importance != null) 'imp': importance,
        if (fromAlias != null) 'alias': fromAlias,
        if (deliveryReport) 'dsn': true,
        if (readReceipt) 'mdn': true,
        if (sendAt != null) 'send': sendAt!.millisecondsSinceEpoch,
        if (plan != null) 'plan': plan!.toJson(),
      };

  static MinimizedLetter? fromJson(Object? v) {
    if (v is! Map) return null;
    final id = v['id'], acc = v['acc'], at = v['at'];
    if (id is! String || id.isEmpty || acc is! String || at is! int) return null;
    return MinimizedLetter(
      draftId: id,
      accountId: acc,
      subject: v['subj'] is String ? v['subj'] as String : '',
      to: v['to'] is String ? v['to'] as String : '',
      kind: const {'new', 'reply', 'forward'}.contains(v['kind']) ? v['kind'] as String : 'new',
      at: DateTime.fromMillisecondsSinceEpoch(at),
      quoteLength: v['quote'] is int ? v['quote'] as int : null,
      importance: v['imp'] is String ? v['imp'] as String : null,
      fromAlias: v['alias'] is String ? v['alias'] as String : null,
      deliveryReport: v['dsn'] == true,
      readReceipt: v['mdn'] == true,
      sendAt: v['send'] is int ? DateTime.fromMillisecondsSinceEpoch(v['send'] as int) : null,
      plan: LetterPlan.fromJson(v['plan']),
    );
  }

  /// Адрес окна редактора для возврата к письму.
  String get location => Uri(path: '/compose', queryParameters: {'draftId': draftId, 'accountId': accountId}).toString();
}

/// Свёрнутые письма, последнее — первым.
class MinimizedComposeNotifier extends Notifier<List<MinimizedLetter>> {
  static const _k = 'minimized_compose_v1';

  /// Больше пяти в списке не держим: старые остаются в «Черновиках».
  static const max = 5;

  /// Сохранение черновика при сворачивании ещё идёт (окно закрыто, запись в
  /// базу — после): возврат к письму ждёт её, иначе открылась бы прежняя
  /// версия.
  static final _saving = <String, Future<void>>{};

  /// Окно редактора: черновик [draftId] сохраняется — [f].
  static void saving(String draftId, Future<void> f) {
    final done = f.catchError((Object _) {});
    _saving[draftId] = done;
    done.whenComplete(() {
      if (identical(_saving[draftId], done)) _saving.remove(draftId);
    }).ignore();
  }

  /// Дождаться сохранения черновика [draftId] (не дольше 5 с).
  static Future<void> saved(String draftId) async {
    final f = _saving[draftId];
    if (f == null) return;
    await f.timeout(const Duration(seconds: 5), onTimeout: () {});
  }

  @override
  List<MinimizedLetter> build() {
    final out = <MinimizedLetter>[];
    try {
      final raw = ref.read(sharedPrefsProvider).getString(_k);
      if (raw != null) {
        for (final v in (jsonDecode(raw) as List)) {
          final l = MinimizedLetter.fromJson(v);
          if (l != null && !out.any((o) => o.draftId == l.draftId)) out.add(l);
        }
      }
    } catch (_) {}
    return out;
  }

  Future<void> _save(List<MinimizedLetter> list) async {
    state = list;
    try {
      await ref.read(sharedPrefsProvider).setString(_k, jsonEncode([for (final l in list) l.toJson()]));
    } catch (e) {
      AppLogger.debug('Свёрнутые письма не записаны: $e');
    }
  }

  /// Письмо свернули — первым в списке (то же письмо — заменяется). Шестое
  /// вытесняет самое старое: оно остаётся в «Черновиках».
  Future<void> put(MinimizedLetter l) async {
    final all = [l, ...state.where((o) => o.draftId != l.draftId)];
    _release(all.skip(max));
    await _save(all.take(max).toList());
  }

  /// Письмо отправлено или удалено — из списка.
  Future<void> remove(Iterable<String> draftIds) async {
    final ids = draftIds.toSet();
    if (!state.any((l) => ids.contains(l.draftId))) return;
    await _save([for (final l in state) if (!ids.contains(l.draftId)) l]);
  }

  /// Окно редактора открывает черновик [draftId]: свёрнутое письмо (если
  /// это оно) — для возврата цитаты, важности и «От»; из списка убирается
  /// (после кадра: окно зовёт это при построении).
  MinimizedLetter? take(String draftId) {
    final l = state.where((o) => o.draftId == draftId).firstOrNull;
    if (l != null) unawaited(Future(() => remove([draftId])));
    return l;
  }

  /// «Убрать из списка» — письма остаются в «Черновиках».
  Future<void> clear() async {
    _release(state);
    await _save(const []);
  }

  /// Свёрнутый черновик «ещё правится» (окно редактора не выгружает его
  /// окончательно, см. ComposeScreen.dispose). Ушёл из списка, не открытым, —
  /// черновик снова обычный: синхронизация выгрузит его на сервер.
  void _release(Iterable<MinimizedLetter> letters) {
    if (letters.isEmpty) return;
    try {
      final sync = ref.read(draftSyncServiceProvider);
      for (final l in letters) {
        // Письмо открыто в отдельном окне (Android, compose_window.dart):
        // отметку снимет окно, когда закроется.
        if (ComposeWindow.editing.containsKey(l.draftId)) continue;
        sync.endEdit(l.draftId);
      }
    } catch (_) {}
  }

  /// Письма, черновиков которых больше нет (отправлены, удалены — здесь, в
  /// веб-почте или на другом устройстве), — из списка.
  Future<void> prune() async {
    final list = state;
    if (list.isEmpty) return;
    final gone = <String>[];
    try {
      final db = ref.read(databaseProvider);
      for (final l in list) {
        await saved(l.draftId);
        final row = await db.getEmailById(l.draftId, accountId: l.accountId);
        if (row == null) gone.add(l.draftId);
      }
    } catch (e) {
      AppLogger.debug('Свёрнутые письма не сверены с черновиками: $e');
      return;
    }
    if (gone.isNotEmpty) await remove(gone);
  }

  /// Текст черновика [body] без цитаты длиной [quoteLength] в конце и сама
  /// цитата. null — цитаты нет на ожидаемом месте (черновик правили в другом
  /// месте): текст открывается целиком, как обычный черновик.
  static ({String body, String quote})? splitQuote(String body, int? quoteLength) {
    if (quoteLength == null || quoteLength <= 0) return null;
    const gap = '<div><br></div>';
    final at = body.length - quoteLength;
    if (at < gap.length) return null;
    final quote = body.substring(at);
    if (!quote.startsWith('<div id="divRplyFwdMsg"') || !body.startsWith(gap, at - gap.length)) return null;
    return (body: body.substring(0, at - gap.length), quote: quote);
  }
}

final minimizedComposeProvider =
    NotifierProvider<MinimizedComposeNotifier, List<MinimizedLetter>>(MinimizedComposeNotifier.new);

/// Вернуться к свёрнутому письму [l].
Future<void> openMinimized(BuildContext context, MinimizedLetter l) async {
  await MinimizedComposeNotifier.saved(l.draftId);
  if (!context.mounted) return;
  unawaited(context.push(l.location));
}

/// «Создать» при свёрнутых письмах: вернуться к одному из них или начать
/// новое. Свёрнутых нет (или их черновики пропали) — сразу новое письмо.
/// [withNew] — false у кнопки «Вернуться к письму»: одно письмо открывается
/// сразу, без выбора.
Future<void> showMinimizedLetters(BuildContext context, WidgetRef ref, {bool withNew = true, Rect? anchor}) async {
  final n = ref.read(minimizedComposeProvider.notifier);
  await n.prune();
  if (!context.mounted) return;
  final list = ref.read(minimizedComposeProvider);
  if (list.isEmpty) {
    if (withNew) unawaited(context.push('/compose'));
    return;
  }
  if (!withNew && list.length == 1) {
    await openMinimized(context, list.single);
    return;
  }
  final l10n = AppLocalizations.of(context);
  final picked = await showActionSheet<String>(
    context,
    anchor: anchor,
    title: l10n.tr('minimizedTitle'),
    subtitle: l10n.tr('minimizedSaved'),
    items: [
      for (final l in list)
        ActionSheetItem(
          icon: switch (l.kind) {
            'reply' => AppIcons.reply,
            'forward' => AppIcons.forward,
            _ => AppIcons.edit_note,
          },
          label: l.subject.trim().isEmpty ? l10n.tr('noSubject') : l.subject.trim(),
          subtitle: minimizedSubtitle(l10n, l),
          value: 'open:${l.draftId}',
        ),
      if (withNew) ActionSheetItem(icon: AppIcons.edit, label: l10n.tr('newMessage'), value: 'new'),
      ActionSheetItem(
        icon: AppIcons.clear_all,
        label: l10n.tr('minimizedClear'),
        subtitle: l10n.tr('minimizedClearHint'),
        value: 'clear',
      ),
    ],
  );
  if (picked == null || !context.mounted) return;
  if (picked == 'new') {
    unawaited(context.push('/compose'));
  } else if (picked == 'clear') {
    await n.clear();
  } else if (picked.startsWith('open:')) {
    final id = picked.substring(5);
    final l = list.where((o) => o.draftId == id).firstOrNull;
    if (l != null) await openMinimized(context, l);
  }
}

/// Строка под темой: «Ответ · Иван Петров», «Кому: …».
String minimizedSubtitle(AppLocalizations l10n, MinimizedLetter l) {
  final to = l.to.trim();
  final kind = switch (l.kind) {
    'reply' => l10n.tr('replyTitle'),
    'forward' => l10n.tr('forwardTitle'),
    _ => null,
  };
  if (kind == null) return to.isEmpty ? l10n.tr('draft') : '${l10n.tr('to')}: $to';
  return to.isEmpty ? kind : '$kind · $to';
}

/// Плавающая кнопка «Вернуться к письму» — на экранах без кнопки «Создать»
/// (открытое письмо, беседа), пока есть свёрнутые письма. При открытой
/// клавиатуре (быстрый ответ) не показывается.
class MinimizedComposeButton extends ConsumerWidget {
  const MinimizedComposeButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = ref.watch(minimizedComposeProvider);
    if (list.isEmpty || MediaQuery.viewInsetsOf(context).bottom > 0) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context);
    return AppFab.small(
      key: const ValueKey('minimized_compose_button'),
      tooltip: l10n.tr('minimizedReturn'),
      overWeb: true,
      onPressed: () => unawaited(showMinimizedLetters(context, ref, withNew: false)),
      icon: Badge(
        isLabelVisible: list.length > 1,
        label: Text('${list.length}'),
        child: const Icon(AppIcons.edit_note),
      ),
    );
  }
}
