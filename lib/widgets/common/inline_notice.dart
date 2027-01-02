// lib/widgets/common/inline_notice.dart
// Сообщения приложения: ошибки и сведения. С 27.12.2026 — внизу, в одном виде
// со строкой «Вернуть» (bottom_notices.dart); раньше — плашкой вверху.
//
// Чёрные плашки (SnackBar) в приложении выключены (QuietScaffoldMessenger),
// и вместе с «Удалено»/«Сохранено» пропадали и сообщения об ошибках: «Не
// удалось отправить», «Превышен размер вложений», «Ошибка: …» — нажал, и
// ничего не произошло (09.10.2026). Все сообщения — здесь:
//  · ошибка — [showInlineError] (сбой действия — [showActionError]), цвета
//    ошибки, 12 с;
//  · «почему ничего не произошло» и сведения, которых иначе не видно («Сохранено в Загрузки: файл»,
//    «Добавлено адресатов: 5», «Отправлено в очередь») — [showInlineNotice],
//    спокойного цвета, 5 с, может нести кнопку («Открыть», «Отменить»);
//  · подтверждение того, что и так видно на экране («Сохранено» в закрытой
//    форме, «Удалено» из списка) — только в журнал (решение владельца
//    07.10.2026: такие плашки мешают).

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/errors/error_text.dart';
import '../../core/logging/app_logger.dart';
import '../../core/utils/action_time.dart';
import '../../l10n/app_localizations.dart';
import 'bottom_notices.dart';

/// Вид строки: ошибка или сведения.
enum AppNoticeKind { error, info }

class AppNotice {
  final String text;
  final int id;
  final AppNoticeKind kind;

  /// Кнопка в строке (null — без кнопки).
  final String? actionLabel;
  final VoidCallback? onAction;

  const AppNotice(this.text, this.id, {this.kind = AppNoticeKind.error, this.actionLabel, this.onAction});
}

/// Текущее сообщение (null — нет). Доступно откуда угодно, без контекста.
final ValueNotifier<AppNotice?> appNotice = ValueNotifier<AppNotice?>(null);
int _seq = 0;
Timer? _hideTimer;

void _show(AppNotice n, Duration duration) {
  appNotice.value = n;
  _hideTimer?.cancel();
  _hideTimer = Timer(duration, () {
    if (appNotice.value?.id == n.id) appNotice.value = null;
  });
}

String _clip(String t) => t.length > 300 ? '${t.substring(0, 300)}…' : t;

/// Правило владельца (08.11.2026, уточнено 01.01.2027): человек нажал —
/// приложение отвечает всегда, одной короткой строкой; о том, чего он не
/// просил, — молча, только журнал ([AppLogger]), если его действия не нужны
/// и данные не в опасности. Подробно — docs/guides/ERRORS.md.

/// Действие, которое начал человек, не удалось: причина словами, а если слов
/// для неё нет — «попробуйте ещё раз». Полный текст — в журнал.
void showActionError(Object e, AppLocalizations l10n) {
  final why = knownErrorText(e, l10n);
  showInlineError(
    why == null ? l10n.tr('actionFailedRetry') : l10n.tr('actionFailed').replaceAll('{reason}', why),
    log: '$e',
  );
}

/// Показать ошибку строкой внизу экрана (см. правило выше).
///
/// [log] — что записать в журнал вместо текста, если в нём есть имя файла,
/// ссылка, телефон или другое содержимое: журнал уходит в поддержку.
void showInlineError(String text, {String? log}) {
  final t = text.trim();
  if (t.isEmpty) return;
  // И в журнал (1.7.2+106): по присланному журналу видно, что человек
  // увидел на экране.
  AppLogger.warning('Строка ошибки: ${log ?? t}');
  _show(AppNotice(_clip(t), ++_seq), const Duration(seconds: 12));
}

/// Показать сведения строкой внизу экрана: спокойный цвет, сама
/// уходит через [duration]. [actionLabel] и [onAction] — кнопка в строке.
/// Ошибку строкой сведений не заменяет: ошибка — [showInlineError].
/// [log] — как у [showInlineError].
void showInlineNotice(String text, {String? log, String? actionLabel, VoidCallback? onAction, Duration? duration}) {
  final t = text.trim();
  if (t.isEmpty) return;
  AppLogger.info('Строка сведений: ${log ?? t}');
  final hasAction = actionLabel != null && onAction != null;
  _show(
    AppNotice(_clip(t), ++_seq,
        kind: AppNoticeKind.info, actionLabel: hasAction ? actionLabel : null, onAction: hasAction ? onAction : null),
    hasAction ? ActionTime.of(duration ?? const Duration(seconds: 8)) : duration ?? const Duration(seconds: 5),
  );
}

/// Скопировать и сказать об этом ([notice] — «Скопировано»): пункты меню и
/// удержание. Кнопка на экране отвечает сама — TickButton.copy.
void copyText(String text, String notice) {
  Clipboard.setData(ClipboardData(text: text)).ignore();
  HapticFeedback.selectionClick().ignore();
  // В журнал — без самого текста: в нём бывает путь с именем пользователя.
  showInlineNotice(notice, log: 'скопировано', duration: const Duration(seconds: 2));
}

void hideInlineError() {
  _hideTimer?.cancel();
  appNotice.value = null;
}

/// Убрать строку (любого вида).
void hideInlineNotice() => hideInlineError();

/// Слой над навигатором: сообщение — строкой поверх окна внизу
/// ([BottomNoticeHost]). Приложение под строкой не двигается (1.10.2,
/// замечание владельца 02.11.2026: строка в разметке сдвигала письмо).
class InlineNoticeLayer extends StatelessWidget {
  final Widget child;
  const InlineNoticeLayer({super.key, required this.child});

  @override
  Widget build(BuildContext context) => Stack(children: [
        // Приложение — всегда на месте и не пересоздаётся при показе.
        Positioned.fill(child: child),
        const Positioned(left: 0, right: 0, bottom: 0, child: BottomNoticeHost()),
      ]);
}
