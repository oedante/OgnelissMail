// lib/widgets/ui/settings_group.dart
// Карточки-группы настроек по принципам Ogneliss Dialer (docs/plan/
// UI_REDESIGN.md, Ф0/Ф4): заголовок раздела цветом акцента, группа строк на
// подложке AppColors.cardFill с тонкой границей, скругление 16 и разделителями от текста,
// строка — значок цвета акцента, название, пояснение, «›» если ведёт дальше.
// Раньше главный экран настроек был плоским списком с кружками-значками, а
// экран аккаунта — карточками: два вида в одном приложении.

import 'package:material_ui/material_ui.dart';
import '../../core/theme/app_icons.dart';
import '../../core/theme/app_theme.dart' show AppColors;
import '../../core/theme/ogneliss_look.dart';
import 'package:flutter/services.dart';

import '../../core/theme/tokens.dart';
import '../common/text_scale_cap.dart';
import '../common/ui_zoom.dart';
import 'help_hint.dart';
// «?» с пояснением нужен почти всем экранам настроек.
export 'help_hint.dart';

/// Заголовок раздела над группой.
class SettingsSectionTitle extends StatelessWidget {
  final String text;
  /// Пояснение к разделу — за значком «?» справа от заголовка.
  final String? help;

  /// Кнопка справа в полосе (например, «Добавить» над списком).
  final Widget? trailing;

  /// Число справа от заголовка (сколько участников, 1.7.2+106).
  final int? count;
  const SettingsSectionTitle(this.text, {super.key, this.help, this.trailing, this.count});

  @override
  Widget build(BuildContext context) {
    // Справка о разделе (18.11.2026): пояснение [help] и вопросы о разделе
    // из «Вопросов и ответов» — долгим нажатием на подпись или правой
    // кнопкой. Значок «?» — как раньше, только при [help]: подписи разделов
    // на главном экране настроек не обрастают значками.
    final show = settingHelpAction(context, text, help);
    final title = _build(context);
    return show == null ? title : GestureDetector(excludeFromSemantics: true, onLongPress: show, onSecondaryTap: show, child: title);
  }

  Widget _build(BuildContext context) {
    final theme = Theme.of(context);
    // «Воздушный» вид (1.8.0, как Ogneliss Dialer): подпись раздела обычным
    // регистром, без полосы — над карточкой, вровень с текстом строк. Цвета
    // текста, а не темы (концепция «Малахит»): цветным — то, что нажимают. Полоса — только в высококонтрастной теме.
    if (!OgnelissLook.of(context).outlined) {
      final style = theme.textTheme.titleSmall?.copyWith(
        color: theme.colorScheme.onSurface,
        fontWeight: FontWeight.w600,
      );
      final caption = Text(text, style: style);
      return Semantics(
        header: true,
        child: Container(
          margin: const EdgeInsets.only(top: Space.l, bottom: Space.xs),
          constraints: const BoxConstraints(minHeight: 28),
          padding: EdgeInsetsDirectional.fromSTEB(
              Space.l, 0, help == null && trailing == null ? Space.l : Space.xs, 0),
          alignment: AlignmentDirectional.centerStart,
          child: help == null && trailing == null && count == null
              ? caption
              : Row(children: [
                  Expanded(child: caption),
                  if (count != null)
                    Padding(
                      padding: EdgeInsetsDirectional.only(end: help == null && trailing == null ? 0 : Space.s),
                      child: Text('$count', style: style),
                    ),
                  if (help != null) HelpButton(text: help!, title: text, compact: true),
                  ?trailing,
                ]),
        ),
      );
    }
    // Высокий контраст: полоса раздела, как в боковом меню до 1.8.0 —
    // прописные серые буквы на чуть более тёмной подложке (10.10.2026).
    final title = Text(
      text.toUpperCase(),
      style: theme.textTheme.labelSmall?.copyWith(
        color: theme.colorScheme.onSurfaceVariant,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.8,
      ),
    );
    return Semantics(
      header: true,
      child: Container(
        margin: const EdgeInsets.only(top: Space.l, bottom: Space.s),
        constraints: const BoxConstraints(minHeight: 32),
        padding: EdgeInsets.fromLTRB(Space.l, 0, help == null && trailing == null ? Space.l : Space.xs, 0),
        decoration: BoxDecoration(
          color: theme.colorScheme.surfaceContainerHighest,
          borderRadius: Radii.chipAll,
          border: Border.all(color: theme.colorScheme.outlineVariant.withValues(alpha: 0.6)),
        ),
        alignment: Alignment.centerLeft,
        child: help == null && trailing == null && count == null
            ? title
            : Row(children: [
                Expanded(child: title),
                if (count != null)
                  Padding(
                    padding: EdgeInsets.only(right: help == null && trailing == null ? 0 : Space.s),
                    child: Text('$count', style: title.style),
                  ),
                if (help != null) HelpButton(text: help!, title: text, compact: true),
                ?trailing,
              ]),
      ),
    );
  }
}

/// Группа строк в карточке. Пустые элементы (SizedBox.shrink) не нужны —
/// условные строки добавляйте через `if`.
class SettingsGroup extends StatelessWidget {
  final List<Widget> children;

  /// Отступ разделителя слева: по умолчанию — от текста строки со значком
  /// (16 + 24 + 16); у строк без значка — [Space.l] (поля ФИО в контакте).
  final double? dividerIndent;
  const SettingsGroup({super.key, required this.children, this.dividerIndent});

  @override
  Widget build(BuildContext context) {
    if (children.isEmpty) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    final look = OgnelissLook.of(context);
    // Подложка отличима от фона экрана (раньше surfaceContainerLow = фон
    // светлой темы, группы сливались — аудит цветов 10.10.2026). С 1.8.0
    // («воздушный» вид) — без рамки и без линий между строками: карточку
    // отделяет тон, строки — поля. Рамка — в высоком контрасте, AMOLED и
    // «Чтении», линии — в высоком контрасте.
    return Material(
      color: AppColors.cardFill(context),
      shape: RoundedRectangleBorder(
        borderRadius: Radii.cardAll,
        side: look.cardBorder
            ? BorderSide(color: AppColors.cardEdge(context).withValues(alpha: look.outlined ? 1 : 0.7))
            : BorderSide.none,
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0 && look.outlined)
              Divider(
                height: 1,
                indent: dividerIndent ?? Space.l + Sizes.icon + Space.l,
                color: scheme.outlineVariant.withValues(alpha: 0.5),
              ),
            children[i],
          ],
        ],
      ),
    );
  }
}

/// Строка группы. [color] — для опасных действий (значок и текст этим цветом,
/// без «›»). [leading] заменяет значок (например, фото аккаунта).
class SettingsItem extends StatelessWidget {
  final IconData? icon;
  final Widget? leading;
  final String title;
  final String? subtitle;
  final Color? color;
  final VoidCallback? onTap;
  final Widget? trailing;
  /// Подробное пояснение — за значком «?» после названия.
  final String? hint;

  /// Подпись в одну строку с многоточием (адрес ящика: при крупном шрифте
  /// он переносился посреди слова, 1.8.12). В списке разделов
  /// ([SettingsNavList]) остаётся только такая подпись.
  final bool subtitleOneLine;

  /// Что выбрано сейчас — коротко, справа: «30 дней», «Вкл.». Длинное
  /// значение и крупный шрифт — под названием, а не сжимает его.
  final String? value;

  /// Раздел открыт справа (настройки в две колонки, 2.3.0).
  final bool selected;
  const SettingsItem({
    super.key,
    this.icon,
    this.leading,
    required this.title,
    this.subtitle,
    this.color,
    required this.onTap,
    this.trailing,
    this.hint,
    this.subtitleOneLine = false,
    this.value,
    this.selected = false,
  });

  /// Длиннее — строкой под названием.
  static const _valueFits = 16;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final nav = SettingsNavList.of(context);
    final value = this.value ?? '';
    final beside = value.isNotEmpty && value.length <= _valueFits && !context.isLargeText;
    final sub = [
      if (!nav || subtitleOneLine) ?subtitle,
      if (value.isNotEmpty && !beside) value,
    ].where((e) => e.isNotEmpty).join('\n');
    final chevron = color == null && onTap != null && !nav ? const Icon(AppIcons.chevron_right) : null;
    // Справка (18.11.2026): долгое нажатие, на компьютере — правая кнопка.
    final help = settingHelpAction(context, title, hint);
    final tile = ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: Space.l),
      minTileHeight: UiZoom.tap(context),
      selected: selected,
      selectedTileColor: scheme.secondaryContainer,
      selectedColor: scheme.onSecondaryContainer,
      leading: leading ?? (icon == null ? null : Icon(icon, color: color ?? scheme.primary)),
      title: TitleWithHelp(title, hint: nav ? null : hint, style: color == null ? null : TextStyle(color: color)),
      subtitle: sub.isEmpty
          ? null
          : Text(sub,
              maxLines: subtitleOneLine ? (value.isEmpty || beside ? 1 : 2) : null,
              overflow: subtitleOneLine ? TextOverflow.ellipsis : null,
              softWrap: !subtitleOneLine || value.isNotEmpty),
      trailing: trailing ??
          (!beside
              ? chevron
              : Row(mainAxisSize: MainAxisSize.min, children: [
                  Text(value, style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: selected ? null : AppColors.mutedText(context))),
                  if (chevron != null) ...[const SizedBox(width: Space.xs), chevron],
                ])),
      onTap: onTap == null
          ? null
          : () {
              HapticFeedback.selectionClick();
              onTap!();
            },
      onLongPress: help,
    );
    // Вслух — сама строка: обёртка мыши давала второй, безымянный элемент
    // на весь пункт, и нажатие в TalkBack ничего не открывало (01.01.2027).
    return help == null ? tile : GestureDetector(excludeFromSemantics: true, onSecondaryTap: help, child: tile);
  }
}

/// Список разделов настроек слева в две колонки (2.3.0): строки
/// [SettingsItem] — только название (адрес ящика остаётся), без «?» и «›»:
/// раздел открывается рядом, справа.
class SettingsNavList extends InheritedWidget {
  const SettingsNavList({super.key, required super.child});

  static bool of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<SettingsNavList>() != null;

  @override
  bool updateShouldNotify(SettingsNavList oldWidget) => false;
}

/// Переключатель в группе.
class SettingsSwitchItem extends StatelessWidget {
  final IconData? icon;
  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;
  /// Подробное пояснение — за значком «?» после названия.
  final String? hint;
  const SettingsSwitchItem({
    super.key,
    this.icon,
    required this.title,
    this.subtitle,
    required this.value,
    required this.onChanged,
    this.hint,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tile = SwitchListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: Space.l),
      secondary: icon == null ? null : Icon(icon, color: scheme.primary),
      title: TitleWithHelp(title, hint: hint),
      subtitle: subtitle == null || subtitle!.isEmpty || SettingsNavList.of(context) ? null : Text(subtitle!),
      value: value,
      onChanged: onChanged,
    );
    // Справка (18.11.2026): долгое нажатие не переключает, а объясняет.
    final help = settingHelpAction(context, title, hint);
    return help == null ? tile : GestureDetector(excludeFromSemantics: true, onLongPress: help, onSecondaryTap: help, child: tile);
  }
}

/// Короткая строка-пояснение под заголовком экрана или раздела, со значком
/// «?» для подробностей. Вместо абзаца текста на входе в экран.
class SettingsIntro extends StatelessWidget {
  final String text;
  final String? more;
  final String? moreTitle;
  const SettingsIntro(this.text, {super.key, this.more, this.moreTitle});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(Space.l, Space.xs, Space.s, Space.xs),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Text(text,
                style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
          ),
          if (more != null && more!.isNotEmpty) HelpButton(text: more!, title: moreTitle, compact: true),
        ],
      ),
    );
  }
}

