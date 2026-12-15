# «Что нового» — 2.7.22 (194), после 2.7.21 (193)

Версию 2.7.22 владелец попросил 15.12.2026 («Давай панель внутри письма и
контакта тоже сделаем островом. Подними версию и пришли потом архив,
пожалуйста»). Тег `v2.7.21` не стоит: 2.7.21 (193) — PR #225 и #226, слиты
15.12. После них — только панель под открытым письмом и кнопки карточки
контакта «островом» (PR этой версии) — это и есть 2.7.22. Шаги владельца —
`OWNER_STEPS_2.7.22.md`. Что и почему — `docs/HANDOFF.md`, раздел 4.37.
Изменён только код Dart (открытое письмо, карточка контакта, остров нижней
панели); новых строк интерфейса нет. Схема базы (31), библиотеки, серверы,
`Info.plist`, Swift, Kotlin, `AndroidManifest.xml` и файлы Xcode с 2.7.21 не
менялись.

**Какие тексты брать.** Тексты ниже — «после 2.7.21». Если 2.7.21 к
пользователям не выходила — взять тексты 2.7.21 (`STORE_NOTES_2.7.21.md`,
«после 2.7.20») и добавить к ним четвёртым пунктом строку своего языка
отсюда: все 27 текстов остаются до 500 знаков (самый длинный — 474,
немецкий). Если не выходила и 2.7.20 — этот пункт не добавлять: в сложенные
тексты 2.7.20 он не помещается, а пункт 2.7.20 о нижней панели «островом» его
почти покрывает.

## Сделано в 2.7.22

- **Панель под открытым письмом — островом** (15.12, владелец: «Давай панель
  внутри письма и контакта тоже сделаем островом»). Кнопки под открытым
  письмом — на том же полупрозрачном скруглённом острове с полями, что и
  нижняя панель списка: матовое стекло, письмо видно под ним и вокруг него,
  в конце письма — отступ, чтобы последние строки выходили из-под острова.
  Быстрый ответ (если включён) — карточкой над островом. Полоса системной
  навигации — цвета письма. Выключатель «Панель островом» действует и здесь:
  выключен — панель во всю ширину, как раньше. Во весь экран (планшет,
  компьютер), в положении «лёжа» на телефоне (там панель прячется при
  прокрутке) и в письме, встроенном в окно, — панель как была. При открытой
  клавиатуре письмо под остров не заходит. В текстах для магазинов —
  единственный пункт.
- **Кнопки карточки контакта — островом** (там же). «Редактировать»,
  «QR-код контакта», «Удалить» в карточке контакта (лист снизу на телефоне) —
  на таком же острове; карточка прокручивается под ним, внизу — отступ на
  высоту острова. По тому же выключателю; в правой панели на планшете —
  как было.

## Кратко (RU / EN), после 2.7.21

**RU.** Панель под открытым письмом и кнопки в карточке контакта стали
таким же полупрозрачным «островом», как нижняя панель: письмо и карточка
видны под ними. Вернуть панели во всю ширину можно тем же выключателем
«Панель островом».

**EN.** The bar below an open email and the contact card buttons are now the
same translucent island as the bottom bar: the email and the card show
through. The same “Floating panel” switch brings back full width.

## Google Play — короткий текст (27 языков), после 2.7.21

Один пункт; самый длинный — 135 знаков (немецкий). С текстами 2.7.21 —
до 474 знаков.

```
<ru-RU>
• Панель под открытым письмом и кнопки в карточке контакта — тоже полупрозрачным «островом», как нижняя панель
</ru-RU>
<en-US>
• The bar below an open email and the contact card buttons now float as a translucent island too
</en-US>
<de-DE>
• Die Leiste unter einer geöffneten Nachricht und die Schaltflächen der Kontaktkarte schweben jetzt ebenfalls als durchscheinende Insel
</de-DE>
<fr-FR>
• La barre sous un message ouvert et les boutons de la fiche contact flottent aussi en îlot translucide
</fr-FR>
<ar>
• أصبح الشريط أسفل الرسالة المفتوحة وأزرار بطاقة جهة الاتصال جزيرة شبه شفافة أيضًا
</ar>
<hu-HU>
• A megnyitott üzenet alatti sáv és a névjegykártya gombjai is áttetsző szigetként lebegnek
</hu-HU>
<vi>
• Thanh dưới thư đang mở và các nút trong thẻ liên hệ giờ cũng nổi dạng đảo trong mờ
</vi>
<da-DK>
• Bjælken under en åben besked og knapperne på kontaktkortet svæver nu også som en gennemsigtig ø
</da-DK>
<iw-IL>
• גם הסרגל שמתחת להודעה פתוחה וכפתורי כרטיס איש הקשר צפים עכשיו כאי שקוף למחצה
</iw-IL>
<id>
• Bilah di bawah pesan yang dibuka dan tombol kartu kontak kini juga melayang sebagai pulau tembus pandang
</id>
<es-ES>
• La barra bajo un mensaje abierto y los botones de la ficha de contacto también flotan ahora como una isla translúcida
</es-ES>
<it-IT>
• Anche la barra sotto un messaggio aperto e i pulsanti della scheda contatto ora fluttuano come un’isola traslucida
</it-IT>
<zh-CN>
• 已打开邮件下方的栏和联系人卡片的按钮现在也以半透明悬浮岛样式显示
</zh-CN>
<ko-KR>
• 열린 메일 아래 막대와 연락처 카드 버튼도 이제 반투명한 섬 모양으로 떠 있습니다
</ko-KR>
<nl-NL>
• De balk onder een geopend bericht en de knoppen van de contactkaart zweven nu ook als doorschijnend eiland
</nl-NL>
<no-NO>
• Linjen under en åpen melding og knappene på kontaktkortet svever nå også som en gjennomskinnelig øy
</no-NO>
<pl-PL>
• Pasek pod otwartą wiadomością i przyciski karty kontaktu też unoszą się teraz jako półprzezroczysta wyspa
</pl-PL>
<pt-BR>
• A barra abaixo da mensagem aberta e os botões do cartão de contato agora também flutuam como uma ilha translúcida
</pt-BR>
<ro>
• Bara de sub mesajul deschis și butoanele fișei de contact plutesc acum și ele ca o insulă translucidă
</ro>
<sk>
• Lišta pod otvorenou správou a tlačidlá karty kontaktu teraz tiež plávajú ako priesvitný ostrov
</sk>
<th>
• แถบใต้อีเมลที่เปิดอยู่และปุ่มในการ์ดผู้ติดต่อลอยเป็นเกาะโปร่งแสงแล้วเช่นกัน
</th>
<tr-TR>
• Açık iletinin altındaki çubuk ve kişi kartının düğmeleri de artık yarı saydam bir ada gibi yüzüyor
</tr-TR>
<fi-FI>
• Avatun viestin alla oleva palkki ja yhteystietokortin painikkeet leijuvat nyt myös läpikuultavana saarekkeena
</fi-FI>
<hi-IN>
• खुले संदेश के नीचे की पट्टी और संपर्क कार्ड के बटन भी अब पारभासी द्वीप की तरह तैरते हैं
</hi-IN>
<cs-CZ>
• Lišta pod otevřenou zprávou a tlačítka karty kontaktu se teď také vznášejí jako průsvitný ostrov
</cs-CZ>
<sv-SE>
• Fältet under ett öppet meddelande och knapparna på kontaktkortet svävar nu också som en genomskinlig ö
</sv-SE>
<ja-JP>
• 開いたメールの下のバーと連絡先カードのボタンも、半透明の島のように浮かぶようになりました
</ja-JP>
```

## App Store — iPhone и iPad (ru, en, de, fr), после 2.7.21

Остров только на телефоне (на iPad и Mac письмо — во весь экран, контакт — в
правой панели), а тексты App Store общие — пункт начинается с «На iPhone».
Если 2.7.21 в App Store не выходила — добавить его четвёртым пунктом к
текстам 2.7.21.

```
<ru-RU>
• На iPhone панель под открытым письмом и кнопки в карточке контакта — тоже полупрозрачным «островом», как нижняя панель
</ru-RU>
<en-US>
• On iPhone the bar below an open email and the contact card buttons now float as a translucent island too
</en-US>
<de-DE>
• Auf dem iPhone schweben die Leiste unter einer geöffneten Nachricht und die Schaltflächen der Kontaktkarte jetzt ebenfalls als durchscheinende Insel
</de-DE>
<fr-FR>
• Sur iPhone, la barre sous un message ouvert et les boutons de la fiche contact flottent aussi en îlot translucide
</fr-FR>
```
