// Категории и правила «из коробки» — на языке приложения (01.01.2027).

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/core/utils/category_colors.dart';
import 'package:ogneliss/data/providers/shared_prefs_provider.dart';
import 'package:ogneliss/features/settings/providers/categories_provider.dart';
import 'package:ogneliss/l10n/app_localizations.dart';
import 'package:ogneliss/services/rules/auto_rules_service.dart';
import 'package:ogneliss/services/rules/starter_set.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final russian = RegExp('[а-яё]', caseSensitive: false);

  Future<ProviderContainer> start(Map<String, Object> saved, String lang) async {
    SharedPreferences.setMockInitialValues(saved);
    final prefs = await SharedPreferences.getInstance();
    await StarterSet.seed(prefs, await AppLocalizations.load(lang));
    final c = ProviderContainer(overrides: [sharedPrefsProvider.overrideWithValue(prefs)]);
    addTearDown(c.dispose);
    return c;
  }

  test('новая установка на любом языке: без русских названий и повторов', () async {
    for (final lang in AppLocalizations.supportedCodes.where((l) => l != 'ru')) {
      final c = await start({}, lang);
      final cats = c.read(categoriesProvider);
      expect(cats, hasLength(10), reason: lang);
      expect(cats.join(), isNot(matches(russian)), reason: lang);
      expect({for (final n in cats) CategoryColors.nameColor(n)}, hasLength(10), reason: '$lang: цвета разные');
      final rules = c.read(autoRulesProvider);
      expect(rules, hasLength(4), reason: lang);
      expect([for (final r in rules) r.toMap()].toString(), isNot(matches(russian)), reason: lang);
    }
  });

  test('по-русски — прежний набор', () async {
    final c = await start({}, 'ru');
    expect(c.read(categoriesProvider), defaultCategories);
    expect([for (final n in defaultCategories) CategoryColors.nameColor(n)],
        [for (final i in CategoryColors.starterIndices) CategoryColors.outlookColor(i)]);
    expect(c.read(autoRulesProvider).map((r) => r.id), contains('default_1c'));
  });

  test('уже пользуются: ничего не переименовывается', () async {
    for (final saved in [
      <String, Object>{'s_active_account': 'a1'},
      <String, Object>{'auto_rules': '[]'},
    ]) {
      expect((await start(saved, 'de')).read(categoriesProvider), defaultCategories);
    }
    expect((await start({'user_categories_v1': ['Eigene']}, 'de')).read(categoriesProvider), ['Eigene']);
  });
}
