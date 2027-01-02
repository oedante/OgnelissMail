// lib/features/notes/screens/notes_screen.dart
// Экран списка заметок. Соответствует эталону (Apps → Notes):
// заголовок, поиск, пустое состояние «No Notes», синяя FAB «+».

import '../../../widgets/ui/section_band.dart';
import 'package:material_ui/material_ui.dart';
import '../../../core/theme/app_icons.dart';
import '../../../widgets/navigation/app_bottom_bar.dart';
import '../../../core/theme/tokens.dart';
import '../../../widgets/ui/empty_state.dart';
import 'package:flutter/services.dart';
import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_theme.dart';
import '../../../l10n/app_localizations.dart';
import '../../../data/database/app_database.dart';
import '../providers/notes_provider.dart';
import '../../settings/providers/module_settings_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../../widgets/common/peek_card.dart';
import '../../../widgets/common/quick_long_press.dart';
import '../../../widgets/common/text_scale_cap.dart';
import '../../../widgets/common/adaptive_layout.dart' show Breakpoints;
import 'note_edit_screen.dart';
import '../../../widgets/common/section_search_button.dart';
import '../../../core/theme/ogneliss_look.dart';
import '../../../core/platform/app_share.dart';
import '../../../widgets/common/undo_strip.dart' show showUndoNotice;
import '../../../core/errors/error_text.dart';
import '../../../core/utils/clock_format.dart';
import '../../../widgets/common/glass_surface.dart';
import '../../../widgets/ui/motion_widgets.dart';
import '../../../widgets/common/inline_notice.dart' show copyText;
import '../../../core/utils/just_added.dart';
import '../../../widgets/ui/live_rows.dart';

class NotesScreen extends ConsumerStatefulWidget {
  const NotesScreen({super.key});

  @override
  ConsumerState<NotesScreen> createState() => _NotesScreenState();
}

class _NotesScreenState extends ConsumerState<NotesScreen> {
  String _search = '';

  /// Поле поиска — в шапке, как в «Задачах» (26.12.2026: отдельный экран
  /// поиска оставался пустым — найденное было под ним).
  bool _searchActive = false;
  final _searchCtrl = TextEditingController();

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  void _closeSearch() => setState(() {
        _searchActive = false;
        _search = '';
        _searchCtrl.clear();
      });

  /// Заметка в панели справа (планшет, широкое окно): id (null — новая) и
  /// номер открытия — новый номер пересоздаёт редактор.
  ({String? id, int gen})? _pane;
  int _gen = 0;
  double _bodyWidth = 0;

  /// Открыть заметку: на широком экране — справа от списка, на телефоне —
  /// отдельным экраном (как раньше).
  void _open(String? id) {
    if (_bodyWidth >= Breakpoints.tablet) {
      setState(() => _pane = (id: id, gen: ++_gen));
      return;
    }
    context.push('/notes/edit', extra: id);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final notesAsync = ref.watch(notesProvider);

    return Scaffold(
      appBar: TextScaleCapBar(child: AppBar(
        title: FadeOnChange(value: _searchActive, child: _searchActive
            ? TextField(
                key: const ValueKey('notes_search'),
                controller: _searchCtrl,
                autofocus: true,
                decoration: InputDecoration(hintText: l10n.tr('search'), border: InputBorder.none, filled: false),
                onChanged: (v) => setState(() => _search = v.trim().toLowerCase()),
              )
            : Text(l10n.tr('notes'))),
        actions: [
          FadeOnChange(value: _searchActive, child: _searchActive
            ? IconButton(tooltip: l10n.tr('close'), icon: const Icon(AppIcons.close), onPressed: _closeSearch)
            : SectionSearchButton(onTap: () => setState(() => _searchActive = true))),
        ],
      )),
      body: LayoutBuilder(builder: (context, c) {
        _bodyWidth = c.maxWidth;
        final wide = c.maxWidth >= Breakpoints.tablet;
        // Широкое окно (просьба владельца 12.11.2026): сразу две колонки, как
        // в «Контактах», — слева заметки карточками (как в Google Keep),
        // справа открытая заметка или приглашение выбрать.
        final list = _listBody(notesAsync, theme, l10n, grid: wide);
        if (!wide) return list;
        final pane = _pane;
        // stretch: сетка заметок ниже экрана вставала по центру высоты.
        return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(child: list),
          VerticalDivider(width: 1, thickness: 1, color: theme.dividerColor),
          SizedBox(
            width: (c.maxWidth * 0.45).clamp(360.0, 640.0),
            child: pane == null
                ? _panePlaceholder(theme, l10n)
                : FadeOnChange(value: pane.gen, child: NoteEditScreen(
                    key: ValueKey('note_pane_${pane.gen}'),
                    noteId: pane.id,
                    onDone: () => setState(() => _pane = null),
                  )),
          ),
        ]);
      }),
      // На телефоне «Новая заметка» — в центре нижней панели.
      floatingActionButton: AppBottomBar.inUse(context)
          ? null
          : AppFab(
              tooltip: AppLocalizations.of(context).tr('newNote'),
              onPressed: () => _open(null),
              icon: const Icon(AppIcons.add),
            ),
    );
  }

  Widget _panePlaceholder(ThemeData theme, AppLocalizations l10n) {
    final muted = theme.colorScheme.onSurfaceVariant;
    return ColoredBox(
      color: theme.scaffoldBackgroundColor,
      child: Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(AppIcons.sticky_note_2, size: 48, color: muted.withValues(alpha: 0.5)),
          const SizedBox(height: Space.m),
          Text(l10n.tr('noteSelectPrompt'),
              textAlign: TextAlign.center, style: theme.textTheme.bodyMedium?.copyWith(color: muted)),
          const SizedBox(height: Space.l),
          FilledButton.tonalIcon(
            onPressed: () => _open(null),
            icon: const Icon(AppIcons.add),
            label: Text(l10n.tr('newNote')),
          ),
        ]),
      ),
    );
  }

  /// Заметки карточками в несколько колонок разной высоты (как в Google
  /// Keep): карточка — в самую короткую колонку, по примерной высоте текста.
  Widget _grid(List<Note> notes, ThemeData theme, AppLocalizations l10n) {
    return LayoutBuilder(builder: (context, c) {
      const gap = Space.m;
      final n = ((c.maxWidth - gap) / (220 + gap)).floor().clamp(1, 6);
      final cols = List.generate(n, (_) => <Widget>[]);
      final heights = List.filled(n, 0.0);
      for (final note in notes) {
        var i = 0;
        for (var k = 1; k < n; k++) {
          if (heights[k] < heights[i]) i = k;
        }
        final body = note.body.trim();
        heights[i] += 80 + (body.length.clamp(0, 400) / 3) + gap;
        cols[i].add(Padding(
          padding: const EdgeInsets.only(bottom: gap),
          child: _noteCard(note, theme, l10n),
        ));
      }
      return SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(gap, gap, gap, AppBottomBar.scrollEnd(context, 88)),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (var i = 0; i < n; i++) ...[
            if (i > 0) const SizedBox(width: gap),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: cols[i])),
          ],
        ]),
      );
    });
  }

  Widget _noteCard(Note note, ThemeData theme, AppLocalizations l10n) {
    final scheme = theme.colorScheme;
    final titleText = note.title.trim();
    final body = note.body.trim();
    final selected = _pane != null && _pane!.id == note.id;
    final tint = note.colorValue != null ? Color(note.colorValue!) : null;
    final fill = tint != null
        ? Color.alphaBlend(tint.withValues(alpha: theme.brightness == Brightness.dark ? 0.28 : 0.18), scheme.surface)
        : scheme.surfaceContainerLow;
    final modified = ClockFormat.at('d MMM', l10n.localeCode).format(note.modifiedAt.toLocal());
    final title = titleText.isNotEmpty ? titleText : (body.isEmpty ? l10n.tr('untitled') : '');
    return Builder(builder: (tileCtx) => QuickLongPress(
      onLongPress: () => _peek(tileCtx, note, title.isNotEmpty ? title : body.split('\n').first, l10n),
      pressEffect: true,
      child: Material(
        color: fill,
        shape: RoundedRectangleBorder(
          borderRadius: Radii.cardAll,
          side: BorderSide(
            color: selected ? scheme.primary : scheme.outlineVariant,
            width: selected ? 2 : 1,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: JustAddedGlow(kind: Added.note, id: note.id, child: InkWell(
          onTap: () => _open(note.id),
          child: Padding(
            padding: const EdgeInsets.all(Space.m),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (title.isNotEmpty)
                Text(title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600)),
              if (title.isNotEmpty && body.isNotEmpty) const SizedBox(height: Space.xs),
              if (body.isNotEmpty)
                Text(body, maxLines: 10, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodyMedium),
              const SizedBox(height: Space.s),
              Text(modified, style: theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant)),
            ]),
          ),
        )),
      ),
    ));
  }

  Widget _listBody(AsyncValue<List<Note>> notesAsync, ThemeData theme, AppLocalizations l10n, {bool grid = false}) {
    return notesAsync.when(
        loading: () => const LoadingCenter(),
        error: (e, _) => Center(child: Text(shownErrorText(e, l10n))),
        data: (notes) {
          final filtered = _search.isEmpty
              ? notes
              : notes.where((n) =>
                  n.title.toLowerCase().contains(_search) ||
                  n.body.toLowerCase().contains(_search)).toList();

          if (filtered.isEmpty && (grid || notes.isNotEmpty)) {
            return _search.isEmpty
                ? _buildEmptyState(theme, l10n)
                : EmptyState(icon: AppIcons.search_off, title: l10n.tr('noResults'));
          }
          if (grid) return _grid(filtered, theme, l10n);

          // По времени правки — разделами-полосами, как в боковом меню
          // (10.10.2026): «Сегодня», «На этой неделе», «Раньше».
          final now = DateTime.now();
          final today = DateTime(now.year, now.month, now.day);
          final weekAgo = today.subtract(const Duration(days: 6));
          // Группы — по той же дате, по которой отсортирован список.
          final byModified = ref.watch(moduleSettingsProvider).notesSortByModified;
          String group(Note n) {
            final m = (byModified ? n.modifiedAt : n.createdAt).toLocal();
            if (!m.isBefore(today)) return l10n.tr('today');
            if (!m.isBefore(weekAgo)) return l10n.tr('thisWeek');
            return l10n.tr('notesEarlier');
          }
          final rows = <LiveRow>[];
          String? last;
          for (final n in filtered) {
            final g = group(n);
            if (g != last) {
              rows.add(LiveRow('band_$g', SectionBand(title: g, count: filtered.where((x) => group(x) == g).length)));
            }
            rows.add(LiveRow(n.id, Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (g == last) const RowDivider(indent: Space.l, endIndent: Space.l),
              KeyedSubtree(key: const ValueKey('note'), child: _noteTile(n, theme, l10n)),
            ])));
            last = g;
          }
          return LiveRows(
            scope: _search,
            rows: rows,
            builder: (context, rows) => rows.isEmpty
                ? _buildEmptyState(theme, l10n)
                : ListView(
                    padding: EdgeInsets.only(bottom: AppBottomBar.scrollEnd(context, 88)),
                    children: rows,
                  ),
          );
        },
      );
  }

  Widget _buildEmptyState(ThemeData theme, AppLocalizations l10n) =>
      EmptyState(icon: AppIcons.sticky_note_2, title: l10n.tr('noNotes'));

  Widget _noteTile(Note note, ThemeData theme, AppLocalizations l10n) {
    final title = note.title.trim().isNotEmpty
        ? note.title.trim()
        : (note.body.trim().split('\n').first.trim().isNotEmpty
            ? note.body.trim().split('\n').first.trim()
            : l10n.tr('untitled'));
    // Настройка «Предпросмотр текста» (раньше ни на что не влияла).
    final showPreview = ref.watch(moduleSettingsProvider).notesPreviewLines;
    final preview = showPreview ? note.body.replaceAll('\n', ' ').trim() : '';
    final modified = ClockFormat.at('d MMM', l10n.localeCode)
        .format(note.modifiedAt.toLocal());

    // Удержание — карточка заметки с кнопками (1.7.0, как у писем, встреч и
    // контактов); раньше — шторка «Изменить / Удалить».
    return Builder(builder: (tileCtx) => QuickLongPress(
      onLongPress: () => _peek(tileCtx, note, title, l10n),
      pressEffect: true,
      child: JustAddedGlow(kind: Added.note, id: note.id, child: ListTile(
      leading: CircleAvatar(
        backgroundColor: note.colorValue != null
            ? Color(note.colorValue!)
            : theme.colorScheme.primaryContainer,
        child: Icon(AppIcons.sticky_note_2,
            color: note.colorValue != null
                ? Colors.white
                : theme.colorScheme.onPrimaryContainer),
      ),
      title: Text(title, maxLines: context.textLines(1), overflow: TextOverflow.ellipsis),
      // Дата — своей строкой: длинный текст вытеснял её (26.12.2026).
      subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (preview.isNotEmpty) Text(preview, maxLines: 1, overflow: TextOverflow.ellipsis),
        Text(modified, maxLines: 1, overflow: TextOverflow.ellipsis),
      ]),
      selected: _pane?.id == note.id && _pane != null,
      onTap: () => _open(note.id),
    )),
    ));
  }

  /// Карточка заметки по удержанию: текст целиком (до 8 строк), кнопки —
  /// изменить, отправить письмом, поделиться, копировать; «Ещё» — по
  /// группам, с удалением.
  void _peek(BuildContext tileCtx, Note note, String title, AppLocalizations l10n) {
    unawaited(HapticFeedback.mediumImpact());
    final text = [if (note.title.trim().isNotEmpty) note.title.trim(), note.body.trim()]
        .where((t) => t.isNotEmpty)
        .join('\n\n');
    void edit() => _open(note.id);
    void mail() => context.push(Uri(path: '/compose', queryParameters: {
          if (note.title.trim().isNotEmpty) 'subject': note.title.trim(),
          if (note.body.trim().isNotEmpty) 'body': note.body.trim(),
        }).toString());
    void share() => unawaited(appShare(ShareParams(text: text, subject: title)));
    void copy() => copyText(text, l10n.tr('copied'));

    unawaited(showPeekCard(
      context,
      anchor: peekAnchorOf(tileCtx),
      onOpen: edit,
      card: _NotePeekCard(note: note, title: title, locale: l10n.localeCode),
      moreLabel: l10n.tr('peekMore'),
      actions: [
        PeekAction(icon: AppIcons.edit, label: l10n.tr('edit'), onTap: edit),
        PeekAction(icon: AppIcons.mail, label: l10n.tr('noteByEmail'), onTap: mail),
        PeekAction(icon: AppIcons.share, label: l10n.tr('share'), onTap: share),
        PeekAction(icon: AppIcons.content_copy, label: l10n.tr('copy'), onTap: copy),
      ],
      more: [
        PeekGroup(title: l10n.tr('peekGroupNote'), items: [
          PeekAction(icon: AppIcons.edit, label: l10n.tr('edit'), onTap: edit),
          PeekAction(icon: AppIcons.content_copy, label: l10n.tr('copy'), onTap: copy),
        ]),
        PeekGroup(title: l10n.tr('peekGroupSend'), items: [
          PeekAction(icon: AppIcons.mail, label: l10n.tr('noteByEmail'), onTap: mail),
          PeekAction(icon: AppIcons.share, label: l10n.tr('share'), onTap: share),
        ]),
        PeekGroup(items: [
          PeekAction(
            icon: AppIcons.delete,
            label: l10n.delete,
            color: AppColors.errorText(context),
            onTap: () => unawaited(_delete(note)),
          ),
        ]),
      ],
    ));
  }

  Future<void> _delete(Note note) async {
    final l10n = AppLocalizations.of(context);
    final notes = ref.read(notesNotifierProvider);
    if (_pane?.id == note.id) setState(() => _pane = null);
    unawaited(HapticFeedback.mediumImpact());
    final deleted = await notes.delete(note.id);
    if (deleted != null) showUndoNotice(l10n.tr('noteDeleted'), () => unawaited(notes.restore(deleted)));
  }
}

/// Содержимое карточки заметки по удержанию.
class _NotePeekCard extends StatelessWidget {
  final Note note;
  final String title;
  final String locale;
  const _NotePeekCard({required this.note, required this.title, required this.locale});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = AppColors.mutedText(context);
    final body = note.body.trim();
    final accent = note.colorValue != null ? Color(note.colorValue!) : theme.colorScheme.primary;
    return Padding(
      padding: const EdgeInsets.all(Space.l),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        Row(children: [
          Icon(AppIcons.sticky_note_2, size: Sizes.iconRow, color: accent),
          const SizedBox(width: Space.s),
          Expanded(
            child: Text(title,
                maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleMedium),
          ),
        ]),
        if (body.isNotEmpty && body != title) ...[
          const SizedBox(height: Space.s),
          Text(body, maxLines: 8, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodyMedium),
        ],
        const SizedBox(height: Space.s),
        Text(ClockFormat.at('d MMM yyyy', locale).format(note.modifiedAt.toLocal()),
            style: theme.textTheme.bodySmall?.copyWith(color: muted)),
      ]),
    );
  }
}
