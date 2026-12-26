// lib/features/mail/widgets/outbox_feed_row.dart
// Письмо из «Исходящих» в ленте (01.12.2026, предложение владельца: «после
// отправки в ленте появляется письмо из исходящих. Может добавим на это
// письмо кнопку „Отменить“ и сделаем анимацию отправки (волна по письму)»).
//
// Пока идёт отсчёт перед отправкой («Отправка через 5 с») и пока письмо
// уходит, по строке бежит мягкая волна цвета темы, а внизу тонкая полоса
// показывает, сколько осталось до отправки. Под строкой — состояние и
// «Отменить»: письмо не уходит и возвращается в «Черновики» (как в папке
// «Исходящие» и свайпом). Ушло — строка пропадает сама (письмо убирает
// очередь отправки). «Уменьшить движение» в системе — без волны, полоса
// остаётся. Отложенное на часы письмо — без волны: она нужна только перед
// самой отправкой, а не часами впустую.

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' show DateFormat;

import '../../../core/theme/app_icons.dart';
import '../../../core/theme/tokens.dart';
import '../../../data/models/email_model.dart';
import '../../../l10n/app_localizations.dart';
import '../screens/outbox_screen.dart' show OutboxItem, outboxItemsProvider;
import 'pending_send_strip.dart' show sendingInText;

/// Письмо — строка «Исходящих» в ленте: отсчёт перед отправкой (Undo Send).
bool isOutboxFeedEmail(EmailModel e) => e.folderId == 'outbox' && e.id.startsWith('undosend_');

/// Состояние письма «Исходящих» для строки ленты: отсчёт, отложено на
/// время, уходит, ждёт сети (время вышло, а очередь его ещё не взяла), не
/// отправлено.
enum OutboxRowState { waiting, scheduled, sending, queued, failed }

class OutboxFeedRow extends ConsumerStatefulWidget {
  /// Строка письма (EmailListTile).
  final Widget child;
  final EmailModel email;

  /// «Отменить» — письмо в «Черновики»; строка ждёт завершения.
  final Future<void> Function() onCancel;

  const OutboxFeedRow({super.key, required this.child, required this.email, required this.onCancel});

  /// Волна бежит только последний час до отправки (отсчёт и «вот-вот»).
  static const waveWithin = Duration(hours: 1);

  /// Состояние по записи очереди [item] (null — запись ещё не прочитана:
  /// считаем, что идёт отсчёт) и времени отправки [at].
  static OutboxRowState stateOf(OutboxItem? item, DateTime? at, DateTime now) {
    if (item != null && item.failed) return OutboxRowState.failed;
    if (item != null && item.sending) return OutboxRowState.sending;
    final when = item?.scheduledAt ?? at;
    if (when != null && when.isAfter(now)) {
      return when.difference(now) > waveWithin ? OutboxRowState.scheduled : OutboxRowState.waiting;
    }
    // Время вышло: первые секунды очередь берёт письмо — «Отправляется…»;
    // дольше — ждёт сети или следующей попытки.
    if (item == null || when == null || now.difference(when) < const Duration(seconds: 5)) {
      return OutboxRowState.sending;
    }
    return OutboxRowState.queued;
  }

  @override
  ConsumerState<OutboxFeedRow> createState() => _OutboxFeedRowState();
}

class _OutboxFeedRowState extends ConsumerState<OutboxFeedRow> with SingleTickerProviderStateMixin {
  late final AnimationController _wave =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 1600));
  Timer? _tick;
  bool _busy = false;

  @override
  void dispose() {
    _tick?.cancel();
    _wave.dispose();
    super.dispose();
  }

  /// Волна — пока ждём отправки или письмо уходит; секундный счётчик — для
  /// надписи «Отправка через N с».
  void _sync(OutboxRowState state, bool reduceMotion) {
    final waving = !reduceMotion && (state == OutboxRowState.waiting || state == OutboxRowState.sending);
    if (waving && !_wave.isAnimating) {
      unawaited(_wave.repeat());
    } else if (!waving && _wave.isAnimating) {
      _wave
        ..stop()
        ..value = 0;
    }
    // Секундный счётчик — и для отсчёта, и чтобы «Отправляется…» сменилось
    // на «Ждёт отправки», если сети нет.
    final ticking = state == OutboxRowState.waiting || state == OutboxRowState.sending;
    if (ticking && _tick == null) {
      _tick = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() {});
      });
    } else if (!ticking && _tick != null) {
      _tick!.cancel();
      _tick = null;
    }
  }

  Future<void> _cancel() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await widget.onCancel();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final e = widget.email;
    final item = ref.watch(outboxItemsProvider.select(
        (v) => v.value?.where((i) => i.targetId == e.id && i.accountId == e.accountId).firstOrNull));
    final now = DateTime.now();
    final at = item?.scheduledAt ?? e.sentAt;
    final state = OutboxFeedRow.stateOf(item, e.sentAt, now);
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    _sync(state, reduceMotion);

    final left = at == null ? 0 : at.difference(now).inMilliseconds;
    final String status = switch (state) {
      OutboxRowState.failed => _capital(l10n.tr('queueNotSent')),
      OutboxRowState.sending => l10n.tr('sendingNow'),
      OutboxRowState.queued => _capital((item?.retryCount ?? 0) > 0
          ? l10n.tr('queueRetryN').replaceAll('{n}', '${item!.retryCount}')
          : l10n.tr('queueWaiting')),
      OutboxRowState.scheduled => _capital(l10n
          .tr('queueScheduledAt')
          .replaceAll('{time}', DateFormat('d MMM, HH:mm', l10n.localeCode).format(at!))),
      OutboxRowState.waiting => sendingInText(l10n, (left / 1000).ceil()),
    };
    final color = state == OutboxRowState.failed ? scheme.error : scheme.primary;
    // Полоса отсчёта: от «Отправить» (время строки) до отправки.
    final start = e.receivedAt;
    final total = at == null ? 0 : at.difference(start).inMilliseconds;
    double? progress() {
      if (state == OutboxRowState.sending) return 1;
      if (state != OutboxRowState.waiting || total <= 0) return null;
      return (DateTime.now().difference(start).inMilliseconds / total).clamp(0.0, 1.0);
    }

    final strip = Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(Space.l, 0, Space.s, Space.xxs),
      child: Row(children: [
        Icon(
          switch (state) {
            OutboxRowState.failed => AppIcons.error,
            OutboxRowState.scheduled || OutboxRowState.queued => AppIcons.schedule_send,
            _ => AppIcons.send,
          },
          size: 16,
          color: color,
        ),
        const SizedBox(width: Space.xs),
        Expanded(
          child: Text(
            status,
            key: ValueKey('outbox_row_status_${e.id}'),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.labelMedium?.copyWith(color: color),
          ),
        ),
        // Письмо уже уходит — отменить нельзя.
        if (state != OutboxRowState.sending)
          TextButton.icon(
            key: ValueKey('outbox_row_cancel_${e.id}'),
            style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
            onPressed: _busy ? null : _cancel,
            icon: const Icon(AppIcons.undo, size: 18),
            label: Text(l10n.tr('undo')),
          )
        else
          const SizedBox(height: kMinInteractiveDimension),
      ]),
    );

    return Semantics(
      container: true,
      liveRegion: state == OutboxRowState.sending || state == OutboxRowState.failed,
      child: CustomPaint(
        foregroundPainter: _SendWavePainter(
          wave: _wave,
          color: color,
          track: scheme.outlineVariant.withValues(alpha: 0.5),
          progress: progress,
          rtl: Directionality.of(context) == TextDirection.rtl,
        ),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          widget.child,
          strip,
        ]),
      ),
    );
  }

  static String _capital(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);
}

/// Волна по строке и полоса отсчёта внизу. Перерисовка — по ходу волны,
/// без перестроения строки.
class _SendWavePainter extends CustomPainter {
  final AnimationController wave;
  final Color color;
  final Color track;
  final double? Function() progress;
  final bool rtl;

  _SendWavePainter({
    required this.wave,
    required this.color,
    required this.track,
    required this.progress,
    required this.rtl,
  }) : super(repaint: wave);

  @override
  void paint(Canvas canvas, Size size) {
    if (wave.isAnimating) {
      // Мягкая полоса шире трети строки, от начала строки к концу (в
      // письме справа налево — справа налево).
      final band = size.width * 0.4;
      final t = Curves.easeInOut.transform(wave.value);
      final x0 = -band + (size.width + band) * t;
      final x = rtl ? size.width - x0 - band : x0;
      final rect = Rect.fromLTWH(x, 0, band, size.height);
      final paint = Paint()
        ..shader = LinearGradient(colors: [
          color.withValues(alpha: 0),
          color.withValues(alpha: 0.14),
          color.withValues(alpha: 0),
        ]).createShader(rect);
      canvas.drawRect(rect.intersect(Offset.zero & size), paint);
    }
    final p = progress();
    if (p != null) {
      const h = 2.0;
      canvas.drawRect(Rect.fromLTWH(0, size.height - h, size.width, h), Paint()..color = track);
      final w = size.width * p;
      canvas.drawRect(
          Rect.fromLTWH(rtl ? size.width - w : 0, size.height - h, w, h), Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(_SendWavePainter old) =>
      old.color != color || old.track != track || old.rtl != rtl || old.progress != progress;
}
