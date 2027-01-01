// lib/services/rules/starter_set.dart
// Категории и правила «из коробки» на языке приложения (проверка языков
// 01.01.2027: немецкое и арабское меню показывало «Работа», «Финансы»).
// Название категории хранится в письмах и уходит на сервер, поэтому набор
// выдаётся один раз, новой установке; у тех, кто уже пользуется, ничего не
// переименовывается. Русский набор — прежний.

import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../core/utils/category_colors.dart';
import '../../features/settings/providers/categories_provider.dart';
import '../../l10n/app_localizations.dart';
import 'auto_rules_service.dart';

abstract final class StarterSet {
  static bool _russian(AppLocalizations l10n) => l10n.locale.languageCode == 'ru';

  static List<String> categories(AppLocalizations l10n) => _russian(l10n)
      ? List.of(defaultCategories)
      : <String>{
          for (final k in const [
            'catWork', 'catFinance', 'catProjects', 'catTasks', 'catTravel',
            'catShopping', 'catPersonal', 'catNewsletters',
          ])
            l10n.tr(k),
          'IT',
          l10n.tr('catImportant'),
        }.toList();

  static List<AutoRule> rules(AppLocalizations l10n) {
    if (_russian(l10n)) return AutoRulesNotifier.defaultRules;
    RuleCondition subject(String key) => RuleCondition(type: RuleConditionType.subjectContains, value: l10n.tr(key));
    return [
      AutoRule(
        id: 'default_finance', name: l10n.tr('catFinance'), priority: 0, matchAll: false,
        conditions: [subject('ruleWordInvoice'), subject('ruleWordContract')],
        actions: [RuleAction(type: RuleActionType.addTag, value: l10n.tr('catFinance'))],
      ),
      AutoRule(
        id: 'default_meetings', name: l10n.tr('catMeetings'), priority: 1, matchAll: false,
        conditions: [subject('ruleWordMeeting'), subject('ruleWordInvitation')],
        actions: [RuleAction(type: RuleActionType.addTag, value: l10n.tr('catMeetings'))],
      ),
      AutoRule(
        id: 'default_newsletters', name: l10n.tr('catNewsletters'), priority: 2, matchAll: false,
        conditions: [
          for (final w in {l10n.tr('ruleWordUnsubscribe'), 'unsubscribe'})
            RuleCondition(type: RuleConditionType.bodyContains, value: w),
        ],
        actions: [RuleAction(type: RuleActionType.setCategory, value: l10n.tr('catNewsletters'))],
      ),
      AutoRule(
        id: 'default_high_priority', name: l10n.tr('ruleNameFlagHigh'), priority: 3,
        conditions: const [RuleCondition(type: RuleConditionType.priorityHigh)],
        actions: const [RuleAction(type: RuleActionType.markFlagged)],
      ),
    ];
  }

  /// Первый запуск: ни ящика, ни сохранённых правил и категорий.
  static Future<void> seed(SharedPreferences prefs, AppLocalizations l10n) async {
    if (_russian(l10n)) return;
    const taken = ['s_active_account', CategoriesNotifier.key, AutoRulesNotifier.key];
    if (taken.any(prefs.containsKey)) return;
    await write(prefs, l10n);
  }

  static Future<void> write(SharedPreferences prefs, AppLocalizations l10n) async {
    final names = categories(l10n);
    await prefs.setStringList(CategoriesNotifier.key, names);
    await CategoryColors.saveStarter(prefs, names);
    await prefs.setString(AutoRulesNotifier.key, jsonEncode([for (final r in rules(l10n)) r.toMap()]));
  }
}
