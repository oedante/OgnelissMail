# «Что нового» — 2.7.22 (194), после 2.7.20 (192)

Версию 2.7.22 владелец попросил 15.12.2026 («Давай панель внутри письма и
контакта тоже сделаем островом. Подними версию и пришли потом архив,
пожалуйста»), тексты — «с версии 2.7.20» (там же: «Сделай файл что нового с
версии 2.7.20 пожалуйста»). Тег `v2.7.20` стоит на `b315420f` (PR #219,
13.12); 2.7.21 (193) отдельно не выходила, тег `v2.7.21` не ставился.
Поэтому 2.7.22 = всё из 2.7.21 (PR #221, #224, #225, #226 — разделы 4.32,
4.35, 4.36 HANDOFF, подробно — `STORE_NOTES_2.7.21.md`, «Сделано в 2.7.21»)
и панель под письмом и кнопки карточки контакта «островом» (PR #227,
раздел 4.37). Шаги владельца — `OWNER_STEPS_2.7.22.md`.

С 2.7.20 изменены код Dart (нижняя панель и её остров, очередь отправки,
окно письма, движок ActiveSync, «Ещё» открытого письма и его настройка,
открытое письмо, карточка контакта), Kotlin (`GraphicsMode.kt`,
`BackgroundDiagnostics.kt`, новый `Tombstone.kt`) и строки интерфейса
(3 новые на 27 языках, все — в 2.7.21). Схема базы (31), библиотеки,
серверы, `Info.plist`, Swift, `AndroidManifest.xml` и файлы Xcode с 2.7.20
не менялись.

**Какие тексты брать.** Основные тексты ниже — «после 2.7.20», четыре
пункта: три из 2.7.21 (стекло нижней панели, зависшая «Отправляется…»,
«Ещё» в открытом письме) и остров под письмом и в карточке контакта —
вторым, рядом с нижней панелью. Если 2.7.21 всё же выходила — тексты «после
2.7.21» в конце файла.

## Сделано с 2.7.20

Из 2.7.21 (подробно — `STORE_NOTES_2.7.21.md`, «Сделано в 2.7.21»):

- **Нижняя панель — матовое стекло, чуть выше** (13.12). В текстах — первый
  пункт.
- **Отклик нажатия вкладок — по форме пилюли** (14.12). В тексты не входит.
- **Отправка, прерванная падением, больше не зависает** (14.12). В текстах —
  третий пункт.
- **Окно письма за шлюзом перед Exchange; HCPP после падения** (14.12). В
  тексты не входят.
- **«Ещё» в открытом письме — без кнопок панели и по настройке** (15.12,
  отзыв пользователя на форуме). В текстах — четвёртый пункт.

Из 2.7.22:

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
  второй пункт.
- **Кнопки карточки контакта — островом** (там же). «Редактировать»,
  «QR-код контакта», «Удалить» в карточке контакта (лист снизу на телефоне) —
  на таком же острове; карточка прокручивается под ним, внизу — отступ на
  высоту острова. По тому же выключателю; в правой панели на планшете —
  как было.

## Кратко (RU / EN), после 2.7.20

**RU.** Нижняя панель стала чуть выше и полупрозрачной: сквозь неё видна
размытая лента, как в Ogneliss Dialer. Таким же «островом» стали панель под
открытым письмом и кнопки в карточке контакта. Письмо больше не зависает в
«Отправляется…», если приложение закрылось во время отправки. «Ещё» в
открытом письме больше не повторяет кнопки панели, а что в нём показывать,
можно выбрать в настройках.

**EN.** The bottom bar is a little taller and now translucent: the list shows
through it, blurred, as in Ogneliss Dialer. The bar below an open email and
the contact card buttons are now the same island. A message no longer gets
stuck on “Sending…” if the app closed while sending it. More in an open email
no longer repeats the bar’s buttons, and you can choose what it shows in
Settings.

## Google Play — короткий текст (27 языков), после 2.7.20

Четыре пункта; все 27 текстов — до 500 знаков (самый длинный — 474,
немецкий). Слова «Отправляется…» — как в приложении (строка `sendingNow`).

```
<ru-RU>
• Нижняя панель стала чуть выше и полупрозрачной — сквозь неё видна лента
• Панель под открытым письмом и кнопки в карточке контакта — тоже полупрозрачным «островом»
• Письмо больше не зависает в «Отправляется…», если приложение закрылось во время отправки
• «Ещё» в открытом письме больше не повторяет кнопки панели, а что в нём показывать, можно выбрать в настройках
</ru-RU>
<en-US>
• The bottom bar is a little taller and now translucent — the list shows through it
• The bar below an open email and the contact card buttons now float as a translucent island too
• A message no longer gets stuck on “Sending…” if the app closed while sending it
• More in an open email no longer repeats the bar’s buttons, and you can choose what it shows in Settings
</en-US>
<de-DE>
• Die untere Leiste ist etwas höher und jetzt durchscheinend – die Liste schimmert hindurch
• Die Leiste unter einer geöffneten Nachricht und die Schaltflächen der Kontaktkarte schweben jetzt ebenfalls als durchscheinende Insel
• Eine Nachricht bleibt nicht mehr bei „Wird gesendet…“ hängen, wenn sich die App beim Senden geschlossen hat
• „Mehr“ in einer geöffneten Nachricht wiederholt die Schaltflächen der Leiste nicht mehr; was es zeigt, wählen Sie in den Einstellungen
</de-DE>
<fr-FR>
• La barre du bas est un peu plus haute et désormais translucide : la liste transparaît
• La barre sous un message ouvert et les boutons de la fiche contact flottent aussi en îlot translucide
• Un message ne reste plus bloqué sur « Envoi… » si l’app s’est fermée pendant l’envoi
• « Plus » dans un message ouvert ne répète plus les boutons de la barre ; son contenu se choisit dans les réglages
</fr-FR>
<ar>
• أصبح الشريط السفلي أطول قليلًا وشبه شفاف، وتظهر القائمة من خلاله
• أصبح الشريط أسفل الرسالة المفتوحة وأزرار بطاقة جهة الاتصال جزيرة شبه شفافة أيضًا
• لم تعد الرسالة تبقى عالقة عند «جارٍ الإرسال…» إذا أُغلق التطبيق أثناء إرسالها
• لم تعد «المزيد» في الرسالة المفتوحة تكرر أزرار الشريط، ويمكن اختيار ما تعرضه من الإعدادات
</ar>
<hu-HU>
• Az alsó sáv kicsit magasabb és áttetsző lett – átlátszik rajta a lista
• A megnyitott üzenet alatti sáv és a névjegykártya gombjai is áttetsző szigetként lebegnek
• Az üzenet már nem ragad „Küldés…” állapotban, ha az alkalmazás küldés közben bezárult
• A megnyitott üzenet „Továbbiak” menüje már nem ismétli a sáv gombjait; a tartalma a beállításokban választható
</hu-HU>
<vi>
• Thanh dưới cùng cao hơn một chút và trong mờ — có thể thấy danh sách phía sau
• Thanh dưới thư đang mở và các nút trong thẻ liên hệ giờ cũng nổi dạng đảo trong mờ
• Thư không còn bị kẹt ở “Đang gửi…” nếu ứng dụng bị đóng trong lúc gửi
• «Thêm» trong thư đang mở không còn lặp lại các nút trên thanh; có thể chọn nội dung hiển thị trong Cài đặt
</vi>
<da-DK>
• Bundbjælken er lidt højere og nu gennemsigtig – listen skinner igennem
• Bjælken under en åben besked og knapperne på kontaktkortet svæver nu også som en gennemsigtig ø
• En besked hænger ikke længere fast på “Sender…”, hvis appen lukkede under afsendelsen
• »Mere« i en åben besked gentager ikke længere bjælkens knapper; hvad den viser, vælger du i indstillingerne
</da-DK>
<iw-IL>
• הסרגל התחתון גבוה מעט יותר ושקוף למחצה – הרשימה נראית דרכו
• גם הסרגל שמתחת להודעה פתוחה וכפתורי כרטיס איש הקשר צפים עכשיו כאי שקוף למחצה
• הודעה כבר לא נתקעת ב„שולח…” אם האפליקציה נסגרה בזמן השליחה
• „עוד” בהודעה פתוחה כבר לא חוזר על כפתורי הסרגל, ואפשר לבחור בהגדרות מה יוצג בו
</iw-IL>
<id>
• Bilah bawah kini sedikit lebih tinggi dan tembus pandang — daftar terlihat di baliknya
• Bilah di bawah pesan yang dibuka dan tombol kartu kontak kini juga melayang sebagai pulau tembus pandang
• Pesan tidak lagi tertahan di “Mengirim…” jika aplikasi tertutup saat mengirim
• «Lainnya» di pesan yang dibuka tidak lagi mengulang tombol bilah; isinya bisa dipilih di Setelan
</id>
<es-ES>
• La barra inferior es un poco más alta y ahora translúcida: la lista se ve a través de ella
• La barra bajo un mensaje abierto y los botones de la ficha de contacto también flotan ahora como una isla translúcida
• Un mensaje ya no se queda atascado en «Enviando…» si la app se cerró durante el envío
• «Más» en un mensaje abierto ya no repite los botones de la barra; lo que muestra se elige en Ajustes
</es-ES>
<it-IT>
• La barra inferiore è un po’ più alta e ora traslucida: l’elenco si intravede sotto
• Anche la barra sotto un messaggio aperto e i pulsanti della scheda contatto ora fluttuano come un’isola traslucida
• Un messaggio non resta più bloccato su «Invio in corso…» se l’app si è chiusa durante l’invio
• «Altro» nel messaggio aperto non ripete più i pulsanti della barra; cosa mostra si sceglie nelle Impostazioni
</it-IT>
<zh-CN>
• 底部栏略微增高并改为半透明，可透过它看到列表
• 已打开邮件下方的栏和联系人卡片的按钮现在也以半透明悬浮岛样式显示
• 发送过程中应用关闭后，邮件不再卡在“正在发送…”
• 已打开邮件中的“更多”不再重复栏上的按钮，显示内容可在设置中选择
</zh-CN>
<ko-KR>
• 하단 바가 조금 더 높아지고 반투명해져 뒤의 목록이 비쳐 보입니다
• 열린 메일 아래 막대와 연락처 카드 버튼도 이제 반투명한 섬 모양으로 떠 있습니다
• 보내는 도중 앱이 닫혀도 메일이 더 이상 '보내는 중…'에 멈추지 않습니다
• 열린 메일의 '더보기'에 막대 버튼이 더 이상 반복되지 않으며, 표시할 항목은 설정에서 고를 수 있습니다
</ko-KR>
<nl-NL>
• De onderste balk is iets hoger en nu doorschijnend – de lijst schemert erdoorheen
• De balk onder een geopend bericht en de knoppen van de contactkaart zweven nu ook als doorschijnend eiland
• Een bericht blijft niet meer hangen op ‘Verzenden…’ als de app tijdens het verzenden sloot
• ‘Meer’ in een geopend bericht herhaalt de knoppen van de balk niet meer; wat erin staat, kiest u in Instellingen
</nl-NL>
<no-NO>
• Bunnlinjen er litt høyere og nå gjennomskinnelig – listen skinner gjennom
• Linjen under en åpen melding og knappene på kontaktkortet svever nå også som en gjennomskinnelig øy
• En melding blir ikke lenger hengende på «Sender…» hvis appen lukket seg under sending
• «Mer» i en åpen melding gjentar ikke lenger knappene på linjen; hva den viser, velger du i innstillingene
</no-NO>
<pl-PL>
• Dolny pasek jest nieco wyższy i półprzezroczysty – prześwituje przez niego lista
• Pasek pod otwartą wiadomością i przyciski karty kontaktu też unoszą się teraz jako półprzezroczysta wyspa
• Wiadomość nie zawiesza się już na „Wysyłanie…”, jeśli aplikacja zamknęła się w trakcie wysyłki
• „Więcej” w otwartej wiadomości nie powtarza już przycisków paska; co pokazuje, wybierzesz w ustawieniach
</pl-PL>
<pt-BR>
• A barra inferior ficou um pouco mais alta e translúcida: a lista aparece por trás
• A barra abaixo da mensagem aberta e os botões do cartão de contato agora também flutuam como uma ilha translúcida
• A mensagem não fica mais presa em “Enviando…” se o app fechar durante o envio
• “Mais” na mensagem aberta não repete mais os botões da barra; o que aparece nele pode ser escolhido nas Configurações
</pt-BR>
<ro>
• Bara de jos este puțin mai înaltă și acum translucidă – lista se vede prin ea
• Bara de sub mesajul deschis și butoanele fișei de contact plutesc acum și ele ca o insulă translucidă
• Un mesaj nu mai rămâne blocat la „Se trimite…” dacă aplicația s-a închis în timpul trimiterii
• „Mai multe” în mesajul deschis nu mai repetă butoanele barei; ce afișează se alege din setări
</ro>
<sk>
• Spodný panel je o niečo vyšší a priesvitný – presvitá cezeň zoznam
• Lišta pod otvorenou správou a tlačidlá karty kontaktu teraz tiež plávajú ako priesvitný ostrov
• Správa už neuviazne na „Odosiela sa…“, ak sa aplikácia počas odosielania zavrela
• „Viac“ v otvorenej správe už neopakuje tlačidlá lišty; čo v ňom bude, vyberiete v nastaveniach
</sk>
<th>
• แถบด้านล่างสูงขึ้นเล็กน้อยและโปร่งแสง มองเห็นรายการด้านหลังได้
• แถบใต้อีเมลที่เปิดอยู่และปุ่มในการ์ดผู้ติดต่อลอยเป็นเกาะโปร่งแสงแล้วเช่นกัน
• ข้อความจะไม่ค้างที่ "กำลังส่ง…" อีกต่อไป หากแอปปิดระหว่างการส่ง
• «เพิ่มเติม» ในอีเมลที่เปิดอยู่ไม่ซ้ำปุ่มบนแถบอีกต่อไป และเลือกได้ในการตั้งค่าว่าจะแสดงอะไร
</th>
<tr-TR>
• Alt çubuk biraz daha yüksek ve artık yarı saydam; liste arkasından görünür
• Açık iletinin altındaki çubuk ve kişi kartının düğmeleri de artık yarı saydam bir ada gibi yüzüyor
• Gönderim sırasında uygulama kapanırsa ileti artık “Gönderiliyor…” durumunda takılı kalmaz
• Açık iletideki “Diğer” artık çubuktaki düğmeleri tekrarlamıyor; neyi göstereceğini Ayarlar’dan seçebilirsiniz
</tr-TR>
<fi-FI>
• Alapalkki on hieman korkeampi ja nyt läpikuultava – luettelo näkyy sen läpi
• Avatun viestin alla oleva palkki ja yhteystietokortin painikkeet leijuvat nyt myös läpikuultavana saarekkeena
• Viesti ei enää jää jumiin tilaan ”Lähetetään…”, jos sovellus sulkeutui lähetyksen aikana
• Avatun viestin ”Lisää” ei enää toista palkin painikkeita; sen sisällön voi valita asetuksista
</fi-FI>
<hi-IN>
• नीचे की पट्टी थोड़ी ऊँची और पारभासी हो गई है — उसके पीछे सूची दिखती है
• खुले संदेश के नीचे की पट्टी और संपर्क कार्ड के बटन भी अब पारभासी द्वीप की तरह तैरते हैं
• भेजते समय ऐप बंद हो जाने पर संदेश अब "भेजा जा रहा है…" पर अटका नहीं रहता
• खुले संदेश में «और» अब बार के बटन नहीं दोहराता; उसमें क्या दिखे, यह सेटिंग्स में चुन सकते हैं
</hi-IN>
<cs-CZ>
• Spodní panel je o něco vyšší a průsvitný – prosvítá jím seznam
• Lišta pod otevřenou zprávou a tlačítka karty kontaktu se teď také vznášejí jako průsvitný ostrov
• Zpráva už nezůstane viset na „Odesílá se…“, pokud se aplikace během odesílání zavřela
• „Více“ v otevřené zprávě už neopakuje tlačítka lišty; co v něm bude, vyberete v nastavení
</cs-CZ>
<sv-SE>
• Bottenfältet är lite högre och nu genomskinligt – listan syns igenom
• Fältet under ett öppet meddelande och knapparna på kontaktkortet svävar nu också som en genomskinlig ö
• Ett meddelande fastnar inte längre på ”Skickar…” om appen stängdes under sändningen
• ”Mer” i ett öppet meddelande upprepar inte längre fältets knappar; vad den visar väljer du i inställningarna
</sv-SE>
<ja-JP>
• 下部バーが少し高くなり、半透明になりました。一覧が透けて見えます
• 開いたメールの下のバーと連絡先カードのボタンも、半透明の島のように浮かぶようになりました
• 送信中にアプリが閉じても、メールが「送信中…」のまま止まらなくなりました
• 開いたメールの「その他」にバーのボタンが重複しなくなり、表示する項目を設定で選べるようになりました
</ja-JP>
```

## App Store — iPhone и iPad (ru, en, de, fr), после 2.7.20

Острова — только на телефоне, а тексты App Store общие для iPhone, iPad и
Mac — первые два пункта начинаются с «На iPhone». Предел App Store — 4000 знаков.

```
<ru-RU>
• На iPhone нижняя панель стала чуть выше и полупрозрачной — сквозь неё видна лента
• На iPhone панель под открытым письмом и кнопки в карточке контакта — тоже полупрозрачным «островом»
• Письмо больше не зависает в «Отправляется…», если приложение закрылось во время отправки
• «Ещё» в открытом письме больше не повторяет кнопки панели, а что в нём показывать, можно выбрать в настройках
</ru-RU>
<en-US>
• On iPhone the bottom bar is a little taller and now translucent — the list shows through it
• On iPhone the bar below an open email and the contact card buttons now float as a translucent island too
• A message no longer gets stuck on “Sending…” if the app closed while sending it
• More in an open email no longer repeats the bar’s buttons, and you can choose what it shows in Settings
</en-US>
<de-DE>
• Auf dem iPhone ist die untere Leiste etwas höher und jetzt durchscheinend – die Liste schimmert hindurch
• Auf dem iPhone schweben die Leiste unter einer geöffneten Nachricht und die Schaltflächen der Kontaktkarte jetzt ebenfalls als durchscheinende Insel
• Eine Nachricht bleibt nicht mehr bei „Wird gesendet…“ hängen, wenn sich die App beim Senden geschlossen hat
• „Mehr“ in einer geöffneten Nachricht wiederholt die Schaltflächen der Leiste nicht mehr; was es zeigt, wählen Sie in den Einstellungen
</de-DE>
<fr-FR>
• Sur iPhone, la barre du bas est un peu plus haute et désormais translucide : la liste transparaît
• Sur iPhone, la barre sous un message ouvert et les boutons de la fiche contact flottent aussi en îlot translucide
• Un message ne reste plus bloqué sur « Envoi… » si l’app s’est fermée pendant l’envoi
• « Plus » dans un message ouvert ne répète plus les boutons de la barre ; son contenu se choisit dans les réglages
</fr-FR>
```

## Если 2.7.21 выходила — тексты «после 2.7.21»

### Кратко (RU / EN), после 2.7.21

**RU.** Панель под открытым письмом и кнопки в карточке контакта стали
таким же полупрозрачным «островом», как нижняя панель: письмо и карточка
видны под ними. Вернуть панели во всю ширину можно тем же выключателем
«Панель островом».

**EN.** The bar below an open email and the contact card buttons are now the
same translucent island as the bottom bar: the email and the card show
through. The same “Floating panel” switch brings back full width.

### Google Play (27 языков), после 2.7.21

Один пункт; самый длинный — 135 знаков (немецкий).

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

### App Store (ru, en, de, fr), после 2.7.21

Пункт начинается с «На iPhone» — как в текстах «после 2.7.20» выше.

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
