// lib/features/mail/widgets/folder_load_bar.dart
// Индикатор долгой загрузки открытой папки (2.7.23, владелец 17.12.2026:
// «Может ещё можно сделать полосу загрузки при длительной синхронизации,
// чтобы пользователь понимал, что загрузка ещё идёт. Или иной индикатор
// загрузки»).
//
// Тонкая полоса над лентой и «Загрузка писем: N» вместо «Обновлено…» под
// названием папки — пока загружается ИМЕННО открытая папка (открытие,
// свайп вниз, push, шаги догрузки большой папки) и только если загрузка
// идёт дольше [FolderLoadWatch.showAfter]: быстрые проверки (push во
// «Входящие» — 1–2 с) ничего не показывают. Общий значок синхронизации
// убрали в октябре — он крутился почти постоянно из-за фоновой догрузки
// истории; здесь фоновые проходы ящика не в счёт.

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../l10n/app_localizations.dart';
import '../../../services/sync/folder_load.dart';

/// Сколько писем пришло в загрузке открытой папки ([received]); null —
/// папка не загружается или загружается меньше [showAfter].
class FolderLoadWatch extends ConsumerStatefulWidget {
  const FolderLoadWatch({super.key, required this.accountId, required this.folderId, required this.builder});

  final String? accountId;
  final String? folderId;
  final Widget Function(BuildContext context, int? received) builder;

  /// Загрузка короче — индикатора нет.
  static const showAfter = Duration(seconds: 2);

  @override
  ConsumerState<FolderLoadWatch> createState() => _FolderLoadWatchState();
}

class _FolderLoadWatchState extends ConsumerState<FolderLoadWatch> {
  Timer? _timer;
  bool _shown = false;

  @override
  void didUpdateWidget(FolderLoadWatch old) {
    super.didUpdateWidget(old);
    if (old.accountId != widget.accountId || old.folderId != widget.folderId) _reset();
  }

  void _reset() {
    _timer?.cancel();
    _timer = null;
    _shown = false;
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final a = widget.accountId, f = widget.folderId;
    final key = a == null || f == null ? null : folderLoadKey(a, f);
    final n = key == null ? null : ref.watch(folderLoadsProvider.select((m) => m[key]));
    if (n == null) {
      _reset();
      return widget.builder(context, null);
    }
    if (!_shown) {
      _timer ??= Timer(FolderLoadWatch.showAfter, () {
        if (mounted) setState(() => _shown = true);
      });
      return widget.builder(context, null);
    }
    return widget.builder(context, n);
  }
}

/// Тонкая полоса над лентой, пока открытая папка долго загружается.
class FolderLoadBar extends StatelessWidget {
  const FolderLoadBar({super.key, required this.accountId, required this.folderId});

  final String? accountId;
  final String? folderId;

  @override
  Widget build(BuildContext context) => FolderLoadWatch(
        accountId: accountId,
        folderId: folderId,
        builder: (context, n) => n == null
            ? const SizedBox.shrink()
            : Semantics(
                liveRegion: true,
                label: AppLocalizations.of(context).tr('mailUpdating'),
                child: LinearProgressIndicator(
                  key: const ValueKey('folder_load_bar'),
                  minHeight: 2,
                  backgroundColor: Colors.transparent,
                  color: Theme.of(context).colorScheme.primary,
                ),
              ),
      );
}
