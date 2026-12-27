// lib/features/mail/widgets/categories_sheet.dart
// «Категории» письма (2.7.5, замечание владельца 27.11.2026: «тэги и
// категории — одно и то же, и не реализованы категории по цветам»).
//
// Одна кнопка вместо «Добавить тег» и «Категории Outlook». У ящиков Exchange
// категории уходят на сервер (видны в Outlook и веб-почте), у остальных —
// хранятся на телефоне. У каждой категории — цвет: стандартные категории
// Outlook («Красная категория»…) — своим цветом, категории из Outlook — его
// цветом, остальные — постоянным цветом палитры; цвет можно выбрать
// (кружок слева). Окно умеет и несколько писем сразу (выделение в ленте).
// 29.11.2026: два раздела — «Стандартные (цвета)» (категории Outlook) и
// «Категории Ogneliss» (свои категории приложения).

import 'dart:async';

import 'package:drift/drift.dart' show Variable;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_icons.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/logging/app_logger.dart';
import '../../../core/utils/category_colors.dart';
import '../../../data/models/email_model.dart';
import '../../../l10n/app_localizations.dart';
import '../../../data/models/account_model.dart';
import '../../../data/providers/database_provider.dart';
import '../../../services/mail/email_actions_service.dart' show EmailActionsService, emailActionsProvider;
import '../../../services/mail/engine/mail_engine_service.dart' show mailEngineServiceProvider;
import '../../../widgets/common/app_sheet.dart';
import '../../settings/providers/categories_provider.dart';
import '../providers/mail_providers.dart' show accountsProvider;
import '../../../core/theme/appearance.dart';

/// Категории письма: категории Exchange и прежние теги (без повторов).
List<String> mailCategoriesOf(EmailModel e) => [
      ...e.categories,
      for (final t in e.tags)
        if (!e.categories.contains(t)) t,
    ];

/// Записать категории письма: у Exchange — на сервер (прежние теги
/// переходят в категории), у остальных — теги на телефоне.
Future<void> saveMailCategories(WidgetRef ref, EmailModel email, List<String> names) =>
    saveMailCategoriesWith(ref.read(emailActionsProvider),
        ref.read(accountsProvider).where((a) => a.id == email.accountId).firstOrNull, email, names);

/// То же без ref — для массовой записи в фоне (экран мог уже закрыться).
Future<void> saveMailCategoriesWith(
    EmailActionsService actions, AccountModel? acc, EmailModel email, List<String> names) async {
  if (acc != null && acc.isMsExchange) {
    await actions.setCategories(acc, email.id, names);
    if (email.tags.isNotEmpty) await actions.setTags(email.id, const [], accountId: email.accountId);
  } else {
    await actions.setTags(email.id, names, accountId: email.accountId);
  }
}

/// Изменения категорий: true — поставить, false — снять; категорий, которых
/// нет в карте, изменение не касается.
typedef CategoryChanges = Map<String, bool>;

/// Применить изменения к категориям одного письма (порядок прежних
/// сохраняется, новые — в конец).
List<String> applyCategoryChanges(List<String> current, CategoryChanges changes) {
  final out = [for (final c in current) if (changes[c] != false) c];
  for (final e in changes.entries) {
    if (e.value && !out.contains(e.key)) out.add(e.key);
  }
  return out;
}

/// Окно «Категории»: отметить категории письма, добавить новую, выбрать
/// цвет. null — закрыли без изменений; иначе — новый список.
Future<List<String>?> showCategoriesSheet(BuildContext context, WidgetRef ref, EmailModel email) async {
  final changes = await pickCategoryChanges(context, ref, [email]);
  if (changes == null) return null;
  final current = mailCategoriesOf(email);
  final result = applyCategoryChanges(current, changes);
  if (result.length == current.length && result.every(current.contains)) return null;
  unawaited(HapticFeedback.selectionClick());
  await saveMailCategories(ref, email, result);
  return result;
}

/// Окно «Категории» для одного или нескольких писем (2.7.5, выделение в
/// ленте). Категория, которая есть у части писем, отмечена чертой: её можно
/// поставить всем, снять у всех или оставить как есть. Возвращает изменения
/// (пусто — ничего не меняли); null — окно закрыли.
Future<CategoryChanges?> pickCategoryChanges(BuildContext context, WidgetRef ref, List<EmailModel> emails) async {
  if (emails.isEmpty) return null;
  final l10n = AppLocalizations.of(context);
  final accounts = {for (final a in ref.read(accountsProvider)) a.id: a};
  final exchange = [for (final e in emails) accounts[e.accountId]?.isMsExchange ?? false];
  final anyExchange = exchange.contains(true);
  final hint = !anyExchange
      ? 'categoriesLocalHint'
      : exchange.contains(false)
          ? 'categoriesMixedHint'
          : 'outlookCategoriesSynced';
  final own = mailCategoriesOrder(emails);
  final userList = ref.read(categoriesProvider);
  // Два раздела (29.11.2026, просьба владельца): «Стандартные (цвета)» — у
  // писем Exchange главный список категорий Outlook, если он получен, иначе
  // шесть цветных названиями на языке ящика («Красная категория» или «Red
  // category» — как называет их сам Exchange); «Категории Ogneliss» — свои
  // категории приложения и прочие, что стоят у писем.
  final exchangeAcc = [
    for (final e in emails)
      if (accounts[e.accountId] case final a? when a.isMsExchange) a,
  ].firstOrNull;
  final standard = <String>[
    if (anyExchange && CategoryColors.serverList.isNotEmpty)
      for (final c in CategoryColors.serverList) c.name
    else
      for (final p in CategoryColors.presetsIn(
          russian: exchangeAcc == null
              ? l10n.isRussian
              : await ref.read(mailEngineServiceProvider).mailboxRussian(exchangeAcc)))
        p.name,
  ];
  if (!context.mounted) return null;
  final custom = <String>[];
  void place(String c) {
    if (standard.contains(c) || custom.contains(c)) return;
    // Стандартная на другом языке (письмо из другого ящика) — тоже к цветам.
    (CategoryColors.isStandardName(c) ? standard : custom).add(c);
  }

  userList.forEach(place);
  own.forEach(place);
  // Категории, что уже стоят у писем этих ящиков Exchange (29.11.2026): у
  // ящика только с ActiveSync главного списка Outlook нет — поставленные в
  // Outlook категории берутся из самих писем.
  if (anyExchange) {
    (await _usedCategories(ref, {
      for (final e in emails)
        if (accounts[e.accountId]?.isMsExchange ?? false) e.accountId,
    }))
        .forEach(place);
    if (!context.mounted) return null;
  }
  final names = [...standard, ...custom];
  // Сколько писем с категорией: у всех — true, ни у одного — false, у части — null.
  final initial = <String, bool?>{
    for (final n in names)
      n: switch (emails.where((e) => mailCategoriesOf(e).contains(n)).length) {
        0 => false,
        final k when k == emails.length => true,
        _ => null,
      },
  };
  final state = {...initial};
  final input = TextEditingController();
  // Цвета — свежие из Outlook (не старше 10 минут).
  if (anyExchange) unawaited(refreshOutlookCategories(ref));
  final result = await showAppSheet<CategoryChanges>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) => Consumer(builder: (ctx, ref, _) {
      final colors = ref.watch(categoryColorsProvider);
      return StatefulBuilder(builder: (ctx, setSheet) {
        void add() {
          final t = input.text.trim();
          if (t.isEmpty) return;
          unawaited(ref.read(categoriesProvider.notifier).add(t));
          setSheet(() {
            if (!names.contains(t)) {
              names.add(t);
              custom.add(t);
            }
            initial.putIfAbsent(t, () => false);
            state[t] = true;
            input.clear();
          });
        }

        // Касание: всем → ни у кого → как было (черта — у части писем).
        void toggle(String n) => setSheet(() => state[n] = switch (state[n]) {
              null => true,
              true => false,
              false => initial[n] == null ? null : true,
            });

        // Плашки одного размера (29.11.2026, просьба владельца: «чтобы
        // использовать меньше места — плашками, одинакового размера, по две
        // или три в строке»): по три, если каждая не уже 150, иначе по две.
        Widget grid(List<String> list) => LayoutBuilder(builder: (ctx, c) {
              const gap = Space.s;
              final cols = c.maxWidth >= 3 * 150 + 2 * gap ? 3 : 2;
              final w = ((c.maxWidth - gap * (cols - 1)) / cols).floorToDouble();
              // Две строки названия при любом размере шрифта.
              final h = MediaQuery.textScalerOf(ctx).scale(40) + 16;
              return Wrap(spacing: gap, runSpacing: gap, children: [
                for (final n in list)
                  SizedBox(
                    width: w,
                    height: h,
                    child: CategoryTile(
                      key: ValueKey('category_$n'),
                      name: n,
                      color: categoryColor(n, colors),
                      value: state[n],
                      colorTooltip: l10n.tr('categoryColor'),
                      onTap: () => toggle(n),
                      onColor: () => unawaited(pickCategoryColor(ctx, ref, n)),
                    ),
                  ),
              ]);
            });

        return Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.8),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              ListTile(
                title: Text(
                    emails.length == 1
                        ? l10n.tr('categoriesTitle')
                        : '${l10n.tr('categoriesTitle')} · ${l10n.tr('selectedMailsN').replaceAll('{n}', '${emails.length}')}',
                    style: Theme.of(ctx).textTheme.titleMedium),
                subtitle: Text(l10n.tr(hint)),
                trailing: FilledButton(
                  key: const ValueKey('categories_done'),
                  onPressed: () => Navigator.pop(ctx, {
                    for (final n in names)
                      if (state[n] != null && state[n] != initial[n]) n: state[n]!,
                  }),
                  child: Text(l10n.tr('done')),
                ),
              ),
              const Divider(height: 1),
              Flexible(
                child: ListView(shrinkWrap: true, children: [
                  for (final (title, list) in [
                    (l10n.tr('categoriesStandard'), standard),
                    (l10n.tr('categoriesOgneliss'), custom),
                  ])
                    if (list.isNotEmpty) ...[
                      Semantics(
                        header: true,
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(Space.l, Space.m, Space.l, Space.xs),
                          child: Text(title,
                              style: Theme.of(ctx).textTheme.titleSmall?.copyWith(
                                  color: Theme.of(ctx).colorScheme.primary, fontWeight: FontWeight.w500)),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: Space.l),
                        child: grid(list),
                      ),
                    ],
                  const SizedBox(height: Space.s),
                ]),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(Space.l, Space.s, Space.s, Space.m),
                child: Row(children: [
                  Expanded(
                    child: TextField(
                      key: const ValueKey('category_new'),
                      controller: input,
                      decoration: InputDecoration(isDense: true, hintText: l10n.tr('customCategory')),
                      onSubmitted: (_) => add(),
                    ),
                  ),
                  IconButton(tooltip: l10n.tr('add'), icon: const Icon(AppIcons.add), onPressed: add),
                ]),
              ),
            ]),
          ),
        );
      });
    }),
  );
  input.dispose();
  return result;
}

/// Категории, что стоят у писем ящиков [accountIds] (не больше 60).
Future<List<String>> _usedCategories(WidgetRef ref, Set<String> accountIds) async {
  if (accountIds.isEmpty) return const [];
  try {
    final rows = await ref.read(databaseProvider).customSelect(
      'SELECT DISTINCT categories_str AS c FROM emails '
      "WHERE categories_str IS NOT NULL AND categories_str <> '' "
      'AND account_id IN (${List.filled(accountIds.length, '?').join(',')}) LIMIT 300',
      variables: [for (final a in accountIds) Variable.withString(a)],
    ).get();
    final out = <String>{};
    for (final r in rows) {
      for (final c in (r.read<String>('c')).split(';')) {
        if (c.trim().isNotEmpty) out.add(c.trim());
      }
    }
    return (out.toList()..sort()).take(60).toList();
  } catch (_) {
    return const [];
  }
}

/// Категории писем по порядку первого появления (без повторов).
List<String> mailCategoriesOrder(Iterable<EmailModel> emails) {
  final out = <String>[];
  for (final e in emails) {
    for (final c in mailCategoriesOf(e)) {
      if (!out.contains(c)) out.add(c);
    }
  }
  return out;
}

/// Цвет категории — кружки палитры и «как в Outlook» (свой цвет снять).
Future<void> pickCategoryColor(BuildContext context, WidgetRef ref, String name) async {
  final l10n = AppLocalizations.of(context);
  final chosen = ref.read(categoryColorsProvider);
  final own = chosen[name];
  final byDefault = categoryColor(name, const {});
  final picked = await showAppSheet<Color>(
    context: context,
    showDragHandle: true,
    // 25 цветов — пять рядов: на низком экране (альбом) окно прокручивается.
    isScrollControlled: true,
    builder: (ctx) => SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.l),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${l10n.tr('categoryColor')} · $name', style: Theme.of(ctx).textTheme.titleMedium),
          const SizedBox(height: Space.m),
          // 25 цветов Outlook сеткой пять на пять, в его порядке
          // (01.12.2026): светлые и яркие сверху, тёмные снизу.
          Center(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              for (var row = 0; row * 5 < categoryPalette.length; row++)
                Padding(
                  padding: EdgeInsets.only(top: row == 0 ? 0 : Space.s),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    for (final c in categoryPalette.skip(row * 5).take(5))
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: Space.xs),
                        child: InkWell(
                          key: ValueKey('category_palette_${c.toARGB32()}'),
                          customBorder: const CircleBorder(),
                          onTap: () => Navigator.pop(ctx, c),
                          child: CircleAvatar(
                            radius: 21,
                            backgroundColor: c,
                            child: own != null && CategoryColors.canonical(own) == c.toARGB32()
                                ? Icon(AppIcons.check,
                                    size: 20,
                                    color: ThemeData.estimateBrightnessForColor(c) == Brightness.dark
                                        ? Colors.white
                                        : Colors.black87)
                                : null,
                          ),
                        ),
                      ),
                  ]),
                ),
            ]),
          ),
          if (own != null) ...[
            const SizedBox(height: Space.m),
            TextButton.icon(
              key: const ValueKey('category_color_default'),
              onPressed: () => Navigator.pop(ctx, Colors.transparent),
              icon: Icon(AppIcons.label, fill: 1, color: byDefault),
              label: Text(l10n.tr('categoryColorDefault')),
            ),
          ],
        ]),
      ),
    ),
  );
  if (picked == null) return;
  final notifier = ref.read(categoryColorsProvider.notifier);
  if (picked == Colors.transparent) {
    await notifier.clear(name);
    return;
  }
  // Сразу — в приложении; следом — в Outlook (2.7.5).
  await notifier.set(name, picked);
  unawaited(pushCategoryColorToOutlook(ref, name, picked));
}

/// Ящики Exchange — у них есть главный список категорий Outlook (EWS,
/// Microsoft 365; у ActiveSync — EWS того же сервера, если открыт: 2.7.19,
/// раньше такие ящики пропускались, и цвет в Outlook не уходил).
List<AccountModel> _outlookAccounts(WidgetRef ref) {
  try {
    return [for (final a in ref.read(accountsProvider)) if (a.isMsExchange) a];
  } catch (_) {
    return const []; // ящики ещё не загружены — в Outlook нечего писать
  }
}

/// Цвет категории — в главный список категорий Outlook ящиков Exchange
/// (2.7.5, решение владельца 28.11.2026: «свой цвет категории — в
/// Outlook»). Категории там нет — добавляется. Записано хоть в один ящик —
/// свой цвет в приложении больше не нужен: цвет берётся из Outlook. Не
/// записано (нет связи, сервер отказал) — остаётся свой цвет в приложении,
/// без сообщения (только журнал).
Future<void> pushCategoryColorToOutlook(WidgetRef ref, String name, Color color) async {
  final accounts = _outlookAccounts(ref);
  if (accounts.isEmpty) return;
  final engine = ref.read(mailEngineServiceProvider);
  final notifier = ref.read(categoryColorsProvider.notifier);
  final index = CategoryColors.outlookIndexOf(color);
  var ok = false;
  for (final a in accounts) {
    try {
      ok = await engine.setMasterCategoryColor(a, name, index) || ok;
    } catch (e) {
      AppLogger.debug('Цвет категории в Outlook: $e');
    }
  }
  if (ok && CategoryColors.serverColor(name)?.toARGB32() == CategoryColors.outlookColor(index)?.toARGB32()) {
    await notifier.clear(name);
  } else {
    notifier.touch();
  }
}

/// Перечитать главный список категорий Outlook, если он старше [maxAge]
/// (открыли «Категории» — 2.7.5: раньше раз в сутки), и перерисовать цвета.
Future<void> refreshOutlookCategories(WidgetRef ref, {Duration maxAge = const Duration(minutes: 10)}) async {
  final accounts = _outlookAccounts(ref);
  if (accounts.isEmpty) return;
  final engine = ref.read(mailEngineServiceProvider);
  final notifier = ref.read(categoryColorsProvider.notifier);
  var changed = false;
  for (final a in accounts) {
    try {
      changed = await engine.refreshCategoryList(a, maxAge: maxAge) || changed;
    } catch (e) {
      AppLogger.debug('Категории Outlook: $e');
    }
  }
  if (changed) notifier.touch();
}

/// Плашка категории в окне «Категории» (29.11.2026): цветной значок
/// (касание или удержание плашки — выбор цвета), название в две строки.
/// Отмечена — фон и рамка цветом категории и галочка; у части писем — черта.
class CategoryTile extends StatelessWidget {
  final String name;
  final Color color;

  /// true — у всех писем, false — ни у одного, null — у части.
  final bool? value;
  final String colorTooltip;
  final VoidCallback onTap;
  final VoidCallback onColor;
  const CategoryTile({
    super.key,
    required this.name,
    required this.color,
    required this.value,
    required this.colorTooltip,
    required this.onTap,
    required this.onColor,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final v = value;
    return Semantics(
      button: true,
      checked: v == true,
      mixed: v == null,
      child: Material(
        color: switch (v) {
          true => color.withValues(alpha: dark ? 0.30 : 0.18),
          null => color.withValues(alpha: dark ? 0.15 : 0.08),
          false => Colors.transparent,
        },
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Radii.chip),
          side: v == true
              ? BorderSide(color: color, width: 1.5)
              : BorderSide(color: scheme.outlineVariant),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          onLongPress: onColor,
          child: Row(children: [
            Tooltip(
              message: colorTooltip,
              child: InkWell(
                key: ValueKey('category_color_$name'),
                onTap: onColor,
                child: SizedBox(
                  width: 40,
                  height: double.infinity,
                  child: Icon(AppIcons.label, fill: 1, size: 20, color: color),
                ),
              ),
            ),
            Expanded(
              child: Text(
                name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyMedium?.copyWith(fontWeight: v == true ? FontWeight.w600 : null),
              ),
            ),
            SizedBox(
              width: 26,
              child: v == false ? null : Icon(v == true ? AppIcons.check : AppIcons.remove, size: 18),
            ),
          ]),
        ),
      ),
    );
  }
}

/// Метка категории: название её цветом на светлой подложке.
class CategoryChip extends ConsumerWidget {
  final String name;
  const CategoryChip(this.name, {super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final color = categoryColor(name, ref.watch(categoryColorsProvider));
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: Space.s, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: color.withValues(alpha: 0.6), width: 0.5),
      ),
      // Светлые цвета Outlook (жёлтый, светло-серый) — текст темнее.
      child: Text(name,
          style: theme.textTheme.labelSmall?.copyWith(
              fontWeight: FontWeight.w600,
              // Самая трудная подложка — выбранная строка.
              color: AccentFit.textOn(
                  color, Color.alphaBlend(color.withValues(alpha: 0.18), theme.colorScheme.secondaryContainer)))),
    );
  }
}
