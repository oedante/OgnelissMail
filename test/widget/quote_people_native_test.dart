// «Люди в цитатах» (1.10.4, замечание владельца 03.11.2026: «новая функция
// делает письмо очень мелким… сделать аналогично заголовку письма»). Простое
// письмо Outlook с цитатами после разбора остаётся «простым» (показ
// виджетами, в обычном размере), а люди в шапках цитат — плашками с тем же
// портретом, что в шапке письма. Нажатие — карточка человека.

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/core/utils/quote_people.dart';
import 'package:ogneliss/features/mail/widgets/mail_native_body.dart';
import 'package:ogneliss/features/mail/widgets/quote_person_chip.dart';
import 'package:ogneliss/widgets/common/hero_email_transition.dart';
import 'package:ogneliss/widgets/common/person_photo.dart';

const _outlook = '<div class="WordSection1"><p class="MsoNormal">Добрый день!</p>'
    '<p class="MsoNormal">&nbsp;</p>'
    '<div style="border:none;border-top:solid #E1E1E1 1.0pt;padding:3.0pt 0cm 0cm 0cm">'
    '<p class="MsoNormal"><b>From:</b> Полякова Ирина Юрьевна &lt;polyakova@northlng.example&gt;<br>'
    '<b>Sent:</b> Monday, November 2, 2026 1:42 PM<br>'
    '<b>To:</b> Гарипов Ренат Фанильевич &lt;r.garipov@northlng.example&gt;<br>'
    '<b>Cc:</b> Рябинин Олег Андреевич &lt;o.ryabinin@northlng.example&gt;; Мазура Артем Александрович '
    '&lt;a.mazura@northlng.example&gt;<br><b>Subject:</b> RE: история</p></div>'
    '<p class="MsoNormal">Добрый день, в прошлом году делал Олег.</p></div>';

void main() {
  test('после разбора письмо остаётся простым (без окна браузера)', () {
    expect(buildNativeMail(_outlook), isNotNull);
    expect(buildNativeMail(QuotePeople.enrich(_outlook)), isNotNull);
  });

  testWidgets('люди в шапке цитаты — плашки с портретом; нажатие — ссылка человека', (t) async {
    final links = <String>[];
    final mail = buildNativeMail(QuotePeople.enrich(_outlook))!;
    await t.pumpWidget(ProviderScope(
      overrides: [personPhotosProvider.overrideWith((ref) => const Stream<Map<String, String>>.empty())],
      child: MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(child: MailNativeBody(mail: mail, onLink: (u, _) => links.add(u))),
        ),
      ),
    ));
    await t.pump();
    expect(find.byType(QuotePersonChip), findsNWidgets(4));
    expect(find.byType(HeroEmailAvatar), findsNWidgets(4));
    expect(find.text('Мазура Артем Александрович'), findsOneWidget);
    // Строки шапки, которые не люди, — как были.
    expect(find.textContaining('RE: история', findRichText: true), findsOneWidget);
    await t.tap(find.text('Гарипов Ренат Фанильевич'));
    expect(links.single, startsWith('ogperson:r.garipov%40northlng.example'));
  });

  testWidgets('кратко (1.10.5, по умолчанию): «Фамилия И.О.», карточке — полное имя', (t) async {
    final links = <String>[];
    final mail = buildNativeMail(QuotePeople.enrichShort(_outlook))!;
    await t.pumpWidget(ProviderScope(
      overrides: [personPhotosProvider.overrideWith((ref) => const Stream<Map<String, String>>.empty())],
      child: MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(child: MailNativeBody(mail: mail, onLink: (u, _) => links.add(u))),
        ),
      ),
    ));
    await t.pump();
    expect(find.byType(QuotePersonChip), findsNWidgets(4));
    expect(find.text('Мазура А.А.'), findsOneWidget);
    expect(find.text('Полякова И.Ю.'), findsOneWidget);
    expect(find.text('Мазура Артем Александрович'), findsNothing);
    expect(find.byTooltip('Мазура Артем Александрович'), findsOneWidget);
    await t.tap(find.text('Гарипов Р.Ф.'));
    expect(QuotePeople.nameOf(links.single), 'Гарипов Ренат Фанильевич');
  });
}
