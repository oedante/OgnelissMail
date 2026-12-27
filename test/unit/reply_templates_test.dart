// Готовые шаблоны ответов (1.8.0+118).
import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/features/compose/providers/templates_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('готовый шаблон хранится ссылкой, текст — на языке приложения', () {
    const t = ReplyTemplate(title: '', body: '', builtIn: 'tmplFyi');
    expect(t.toJson(), {'builtIn': 'tmplFyi'});
    final r = ReplyTemplate.fromJson(t.toJson()).resolve((k) => 'tr:$k');
    expect(r.title, 'tr:tmplFyiT');
    expect(r.body, 'tr:tmplFyiB');
    const own = ReplyTemplate(title: 'A', body: 'B');
    expect(own.resolve((k) => 'x'), same(own));
    expect(ReplyTemplate.fromJson(const {'builtIn': 'unknown', 'title': 'T', 'body': 'B'}).builtIn, isNull);
  });

  test('готовые шаблоны добавляются один раз, удалённые не возвращаются', () async {
    SharedPreferences.setMockInitialValues({});
    final p = await SharedPreferences.getInstance();
    final n = TemplatesNotifier(p);
    expect(n.state.length, builtInTemplateIds.length);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    await n.removeAt(0);
    final again = TemplatesNotifier(p);
    expect(again.state.length, builtInTemplateIds.length - 1);
  });

  test('ответы добавляются к прежнему списку; удалённый раньше не возвращается', () async {
    SharedPreferences.setMockInitialValues({
      'reply_templates_builtin_v1': true,
      'reply_templates_v1': '[{"title":"Своё","body":"Текст"},{"builtIn":"tmplFyi"}]',
    });
    final p = await SharedPreferences.getInstance();
    final n = TemplatesNotifier(p);
    expect([for (final t in n.state) t.builtIn], [
      null, 'tmplFyi', //
      for (final id in replyTemplateIds)
        if (id != 'tmplReceived') id,
    ]);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    await n.removeAt(2);
    expect(TemplatesNotifier(p).state.length, n.state.length);
  });

  test('«Письмо получено» из прежнего списка — не дважды', () async {
    SharedPreferences.setMockInitialValues({
      'reply_templates_builtin_v1': true,
      'reply_templates_v1': '[{"builtIn":"tmplReceived"}]',
    });
    final n = TemplatesNotifier(await SharedPreferences.getInstance());
    expect(n.state.where((t) => t.builtIn == 'tmplReceived').length, 1);
    expect(n.state.length, replyTemplateIds.length);
  });
}
