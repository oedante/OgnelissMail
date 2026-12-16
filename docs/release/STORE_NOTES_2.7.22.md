# «Что нового» — 2.7.22 (194), после 2.7.20 (192)

Версию 2.7.22 владелец попросил 15.12.2026 («Давай панель внутри письма и
контакта тоже сделаем островом. Подними версию и пришли потом архив,
пожалуйста»), тексты — «с версии 2.7.20» (там же: «Сделай файл что нового с
версии 2.7.20 пожалуйста»). Тег `v2.7.20` стоит на `b315420f` (PR #219,
13.12); 2.7.21 (193) отдельно не выходила, тег `v2.7.21` не ставился.
Поэтому 2.7.22 = всё из 2.7.21 (PR #221, #224, #225, #226 — разделы 4.32,
4.35, 4.36 HANDOFF, подробно — `STORE_NOTES_2.7.21.md`, «Сделано в 2.7.21»)
и панель под письмом и кнопки карточки контакта «островом» (PR #227,
раздел 4.37), а 16.12 — плотный остров над письмом, свои кнопки под письмом
и новое письмо островом (раздел 4.38: «Прозрачность нижней панели иногда не
позволяет разглядеть обозначение кнопок на ней. Так же эти кнопки нельзя
изменить, а только изменить порядок. В новом письме старая нижняя панель»).
Шаги владельца — `OWNER_STEPS_2.7.22.md`.

С 2.7.20 изменены код Dart (нижняя панель и её остров, очередь отправки,
окно письма, движок ActiveSync, «Ещё» открытого письма и его настройка,
открытое письмо, кнопки под ним и их настройка, карточка контакта, новое
письмо), Kotlin (`GraphicsMode.kt`, `BackgroundDiagnostics.kt`, новый
`Tombstone.kt`) и строки интерфейса (6 новых на 27 языках: 3 — в 2.7.21,
3 — 16.12, и 2 дополненных). Схема базы (31), библиотеки,
серверы, `Info.plist`, Swift, `AndroidManifest.xml` и файлы Xcode с 2.7.20
не менялись.

**Какие тексты брать.** Основные тексты ниже — «после 2.7.20», четыре
пункта: стекло нижней панели; острова под открытым и новым письмом и в
карточке контакта — вторым, рядом с нижней панелью; зависшая
«Отправляется…»; свои кнопки под письмом вместе с «Ещё» без повторов —
четвёртым. Если 2.7.21 всё же выходила — тексты «после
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
- **Над письмом остров почти непрозрачный** (16.12, владелец: «Прозрачность
  нижней панели иногда не позволяет разглядеть обозначение кнопок на ней»).
  Письмо показывает системный WebView, а его система под стеклом не
  размывает: яркий баннер или текст письма перебивали подписи кнопок. Над
  письмом и редактором подложка теперь 0,94 вместо 0,72; над лентой и
  карточкой контакта — прежнее стекло. Длинные подписи — в две строки. В
  тексты не входит (острова под письмом в магазине ещё не было).
- **Свои кнопки под письмом** (16.12, владелец: «эти кнопки нельзя
  изменить, а только изменить порядок»). «Настройки → Открытое письмо →
  Кнопки под письмом»: «⊖» убирает кнопку в «Ещё», «Добавить кнопку»
  ставит на панель любое действие из «Ещё»; до шести кнопок вместе с «Ещё»,
  «Ещё» не убирается; «Стандартно» и «Под правую руку» возвращают прежние
  шесть. «Ещё» не повторяет того, что стоит на панели. В текстах —
  четвёртый пункт, вместе с «Ещё» из 2.7.21.
- **Новое письмо — островом** (16.12, владелец: «В новом письме старая
  нижняя панель»). Панель редактора на телефоне — тот же остров, по тому же
  выключателю. В текстах — во втором пункте.
- **«Весь период» — вся почта, а не последний год** (16.12, отзыв
  пользователя на форуме: «поставил период синхронизации „весь период“, но
  показывает только за последний год»). Письма старше прежнего периода
  сервер присылал, а приложение их не сохраняло; после расширения периода
  Exchange загружает папки заново, IMAP догружает историю, на «Весь период»
  нет предела в 10 000 писем на папку (HANDOFF 4.39). В тексты не входит:
  в Google Play уже 481 знак из 500. Если захотите заменить им пункт —
  RU: «• „Весь период“ синхронизации загружает всю почту ящика, а не только
  последний год»; EN: «• The “All time” sync period now loads the whole
  mailbox, not just the last year».

## Кратко (RU / EN), после 2.7.20

**RU.** Нижняя панель стала чуть выше и полупрозрачной: сквозь неё видна
размытая лента, как в Ogneliss Dialer. Таким же «островом» стали панели под
открытым и новым письмом и кнопки в карточке контакта. Письмо больше не
зависает в «Отправляется…», если приложение закрылось во время отправки.
Кнопки под открытым письмом теперь можно выбрать, а «Ещё» больше не
повторяет кнопки панели.

**EN.** The bottom bar is a little taller and now translucent: the list shows
through it, blurred, as in Ogneliss Dialer. The bars in open and new emails
and the contact card buttons are now the same island. A message no longer
gets stuck on “Sending…” if the app closed while sending it. You can now
choose the buttons below an open email, and More no longer repeats the bar’s
buttons.

## Google Play — короткий текст (27 языков), после 2.7.20

Четыре пункта; все 27 текстов — до 500 знаков (самый длинный — 481,
немецкий). Слова «Отправляется…» — как в приложении (строка `sendingNow`).

```
<ru-RU>
• Нижняя панель стала чуть выше и полупрозрачной — сквозь неё видна лента
• Панели под открытым и новым письмом и кнопки в карточке контакта — тоже полупрозрачным «островом»
• Письмо больше не зависает в «Отправляется…», если приложение закрылось во время отправки
• Кнопки под открытым письмом теперь можно выбрать, а «Ещё» больше не повторяет кнопки панели
</ru-RU>
<en-US>
• The bottom bar is a little taller and now translucent — the list shows through it
• The bars in open and new emails and the contact card buttons now float as a translucent island too
• A message no longer gets stuck on “Sending…” if the app closed while sending it
• You can now choose the buttons below an open email, and More no longer repeats the bar’s buttons
</en-US>
<de-DE>
• Die untere Leiste ist etwas höher und jetzt durchscheinend – die Liste schimmert hindurch
• Die Leisten in geöffneten und neuen Nachrichten und die Schaltflächen der Kontaktkarte schweben jetzt ebenfalls als durchscheinende Insel
• Eine Nachricht bleibt nicht mehr bei „Wird gesendet…“ hängen, wenn sich die App beim Senden geschlossen hat
• Die Schaltflächen unter einer geöffneten Nachricht sind jetzt frei wählbar, und „Mehr“ wiederholt die Schaltflächen der Leiste nicht mehr
</de-DE>
<fr-FR>
• La barre du bas est un peu plus haute et désormais translucide : la liste transparaît
• Les barres des messages ouverts et des nouveaux messages et les boutons de la fiche contact flottent aussi en îlot translucide
• Un message ne reste plus bloqué sur « Envoi… » si l’app s’est fermée pendant l’envoi
• Les boutons sous un message ouvert se choisissent désormais, et « Plus » ne répète plus ceux de la barre
</fr-FR>
<ar>
• أصبح الشريط السفلي أطول قليلًا وشبه شفاف، وتظهر القائمة من خلاله
• أصبح الشريط في الرسالة المفتوحة والرسالة الجديدة وأزرار بطاقة جهة الاتصال جزيرة شبه شفافة أيضًا
• لم تعد الرسالة تبقى عالقة عند «جارٍ الإرسال…» إذا أُغلق التطبيق أثناء إرسالها
• يمكن الآن اختيار الأزرار أسفل الرسالة المفتوحة، ولم تعد «المزيد» تكرر أزرار الشريط
</ar>
<hu-HU>
• Az alsó sáv kicsit magasabb és áttetsző lett – átlátszik rajta a lista
• A megnyitott és az új üzenet sávja, valamint a névjegykártya gombjai is áttetsző szigetként lebegnek
• Az üzenet már nem ragad „Küldés…” állapotban, ha az alkalmazás küldés közben bezárult
• A megnyitott üzenet alatti gombok most már választhatók, és a „Továbbiak” nem ismétli a sáv gombjait
</hu-HU>
<vi>
• Thanh dưới cùng cao hơn một chút và trong mờ — có thể thấy danh sách phía sau
• Thanh trong thư đang mở và thư mới cùng các nút trong thẻ liên hệ giờ cũng nổi dạng đảo trong mờ
• Thư không còn bị kẹt ở “Đang gửi…” nếu ứng dụng bị đóng trong lúc gửi
• Giờ có thể chọn các nút bên dưới thư đang mở, và «Thêm» không còn lặp lại các nút trên thanh
</vi>
<da-DK>
• Bundbjælken er lidt højere og nu gennemsigtig – listen skinner igennem
• Bjælkerne i åbne og nye beskeder og knapperne på kontaktkortet svæver nu også som en gennemsigtig ø
• En besked hænger ikke længere fast på “Sender…”, hvis appen lukkede under afsendelsen
• Du kan nu selv vælge knapperne under en åben besked, og »Mere« gentager ikke længere bjælkens knapper
</da-DK>
<iw-IL>
• הסרגל התחתון גבוה מעט יותר ושקוף למחצה – הרשימה נראית דרכו
• גם הסרגלים בהודעה פתוחה ובהודעה חדשה וכפתורי כרטיס איש הקשר צפים עכשיו כאי שקוף למחצה
• הודעה כבר לא נתקעת ב„שולח…” אם האפליקציה נסגרה בזמן השליחה
• עכשיו אפשר לבחור את הכפתורים שמתחת להודעה פתוחה, ו„עוד” כבר לא חוזר על כפתורי הסרגל
</iw-IL>
<id>
• Bilah bawah kini sedikit lebih tinggi dan tembus pandang — daftar terlihat di baliknya
• Bilah di pesan yang dibuka dan pesan baru serta tombol kartu kontak kini juga melayang sebagai pulau tembus pandang
• Pesan tidak lagi tertahan di “Mengirim…” jika aplikasi tertutup saat mengirim
• Tombol di bawah pesan yang dibuka kini bisa dipilih sendiri, dan «Lainnya» tidak lagi mengulang tombol bilah
</id>
<es-ES>
• La barra inferior es un poco más alta y ahora translúcida: la lista se ve a través de ella
• Las barras de los mensajes abiertos y nuevos y los botones de la ficha de contacto también flotan ahora como una isla translúcida
• Un mensaje ya no se queda atascado en «Enviando…» si la app se cerró durante el envío
• Ahora puede elegir los botones bajo un mensaje abierto, y «Más» ya no repite los botones de la barra
</es-ES>
<it-IT>
• La barra inferiore è un po’ più alta e ora traslucida: l’elenco si intravede sotto
• Anche le barre dei messaggi aperti e nuovi e i pulsanti della scheda contatto ora fluttuano come un’isola traslucida
• Un messaggio non resta più bloccato su «Invio in corso…» se l’app si è chiusa durante l’invio
• Ora puoi scegliere i pulsanti sotto un messaggio aperto, e «Altro» non ripete più quelli della barra
</it-IT>
<zh-CN>
• 底部栏略微增高并改为半透明，可透过它看到列表
• 已打开邮件和新邮件中的栏以及联系人卡片的按钮现在也以半透明悬浮岛样式显示
• 发送过程中应用关闭后，邮件不再卡在“正在发送…”
• 现在可以自选已打开邮件下方的按钮，“更多”也不再重复栏上的按钮
</zh-CN>
<ko-KR>
• 하단 바가 조금 더 높아지고 반투명해져 뒤의 목록이 비쳐 보입니다
• 열린 메일과 새 메일의 막대, 연락처 카드 버튼도 이제 반투명한 섬 모양으로 떠 있습니다
• 보내는 도중 앱이 닫혀도 메일이 더 이상 '보내는 중…'에 멈추지 않습니다
• 이제 열린 메일 아래 버튼을 직접 고를 수 있고, '더보기'에 막대 버튼이 반복되지 않습니다
</ko-KR>
<nl-NL>
• De onderste balk is iets hoger en nu doorschijnend – de lijst schemert erdoorheen
• De balken in geopende en nieuwe berichten en de knoppen van de contactkaart zweven nu ook als doorschijnend eiland
• Een bericht blijft niet meer hangen op ‘Verzenden…’ als de app tijdens het verzenden sloot
• U kiest nu zelf de knoppen onder een geopend bericht, en ‘Meer’ herhaalt de knoppen van de balk niet meer
</nl-NL>
<no-NO>
• Bunnlinjen er litt høyere og nå gjennomskinnelig – listen skinner gjennom
• Linjene i åpne og nye meldinger og knappene på kontaktkortet svever nå også som en gjennomskinnelig øy
• En melding blir ikke lenger hengende på «Sender…» hvis appen lukket seg under sending
• Du kan nå velge knappene under en åpen melding selv, og «Mer» gjentar ikke lenger knappene på linjen
</no-NO>
<pl-PL>
• Dolny pasek jest nieco wyższy i półprzezroczysty – prześwituje przez niego lista
• Paski w otwartej i nowej wiadomości oraz przyciski karty kontaktu też unoszą się teraz jako półprzezroczysta wyspa
• Wiadomość nie zawiesza się już na „Wysyłanie…”, jeśli aplikacja zamknęła się w trakcie wysyłki
• Przyciski pod otwartą wiadomością można teraz wybrać, a „Więcej” nie powtarza już przycisków paska
</pl-PL>
<pt-BR>
• A barra inferior ficou um pouco mais alta e translúcida: a lista aparece por trás
• As barras da mensagem aberta e da nova mensagem e os botões do cartão de contato agora também flutuam como uma ilha translúcida
• A mensagem não fica mais presa em “Enviando…” se o app fechar durante o envio
• Agora você escolhe os botões abaixo da mensagem aberta, e “Mais” não repete mais os botões da barra
</pt-BR>
<ro>
• Bara de jos este puțin mai înaltă și acum translucidă – lista se vede prin ea
• Barele din mesajul deschis și din mesajul nou, precum și butoanele fișei de contact plutesc acum și ele ca o insulă translucidă
• Un mesaj nu mai rămâne blocat la „Se trimite…” dacă aplicația s-a închis în timpul trimiterii
• Butoanele de sub mesajul deschis se pot alege acum, iar „Mai multe” nu mai repetă butoanele barei
</ro>
<sk>
• Spodný panel je o niečo vyšší a priesvitný – presvitá cezeň zoznam
• Lišty v otvorenej a novej správe a tlačidlá karty kontaktu teraz tiež plávajú ako priesvitný ostrov
• Správa už neuviazne na „Odosiela sa…“, ak sa aplikácia počas odosielania zavrela
• Tlačidlá pod otvorenou správou si teraz môžete vybrať a „Viac“ už neopakuje tlačidlá lišty
</sk>
<th>
• แถบด้านล่างสูงขึ้นเล็กน้อยและโปร่งแสง มองเห็นรายการด้านหลังได้
• แถบในอีเมลที่เปิดอยู่และอีเมลใหม่ รวมถึงปุ่มในการ์ดผู้ติดต่อลอยเป็นเกาะโปร่งแสงแล้วเช่นกัน
• ข้อความจะไม่ค้างที่ "กำลังส่ง…" อีกต่อไป หากแอปปิดระหว่างการส่ง
• เลือกปุ่มใต้อีเมลที่เปิดอยู่ได้เองแล้ว และ «เพิ่มเติม» ไม่ซ้ำปุ่มบนแถบอีกต่อไป
</th>
<tr-TR>
• Alt çubuk biraz daha yüksek ve artık yarı saydam; liste arkasından görünür
• Açık ve yeni iletilerdeki çubuklar ile kişi kartının düğmeleri de artık yarı saydam bir ada gibi yüzüyor
• Gönderim sırasında uygulama kapanırsa ileti artık “Gönderiliyor…” durumunda takılı kalmaz
• Açık iletinin altındaki düğmeleri artık siz seçebilirsiniz; “Diğer” de çubuktaki düğmeleri tekrarlamıyor
</tr-TR>
<fi-FI>
• Alapalkki on hieman korkeampi ja nyt läpikuultava – luettelo näkyy sen läpi
• Avatun ja uuden viestin palkit sekä yhteystietokortin painikkeet leijuvat nyt myös läpikuultavana saarekkeena
• Viesti ei enää jää jumiin tilaan ”Lähetetään…”, jos sovellus sulkeutui lähetyksen aikana
• Avatun viestin alla olevat painikkeet voi nyt valita itse, eikä ”Lisää” enää toista palkin painikkeita
</fi-FI>
<hi-IN>
• नीचे की पट्टी थोड़ी ऊँची और पारभासी हो गई है — उसके पीछे सूची दिखती है
• खुले और नए संदेश की पट्टियाँ और संपर्क कार्ड के बटन भी अब पारभासी द्वीप की तरह तैरते हैं
• भेजते समय ऐप बंद हो जाने पर संदेश अब "भेजा जा रहा है…" पर अटका नहीं रहता
• खुले संदेश के नीचे के बटन अब आप खुद चुन सकते हैं, और «और» अब बार के बटन नहीं दोहराता
</hi-IN>
<cs-CZ>
• Spodní panel je o něco vyšší a průsvitný – prosvítá jím seznam
• Lišty v otevřené a nové zprávě a tlačítka karty kontaktu se teď také vznášejí jako průsvitný ostrov
• Zpráva už nezůstane viset na „Odesílá se…“, pokud se aplikace během odesílání zavřela
• Tlačítka pod otevřenou zprávou si teď můžete vybrat a „Více“ už neopakuje tlačítka lišty
</cs-CZ>
<sv-SE>
• Bottenfältet är lite högre och nu genomskinligt – listan syns igenom
• Fälten i öppna och nya meddelanden och knapparna på kontaktkortet svävar nu också som en genomskinlig ö
• Ett meddelande fastnar inte längre på ”Skickar…” om appen stängdes under sändningen
• Du kan nu själv välja knapparna under ett öppet meddelande, och ”Mer” upprepar inte längre fältets knappar
</sv-SE>
<ja-JP>
• 下部バーが少し高くなり、半透明になりました。一覧が透けて見えます
• 開いたメールと新規メールのバー、連絡先カードのボタンも、半透明の島のように浮かぶようになりました
• 送信中にアプリが閉じても、メールが「送信中…」のまま止まらなくなりました
• 開いたメールの下のボタンを自由に選べるようになり、「その他」にバーのボタンが重複しなくなりました
</ja-JP>
```

## App Store — iPhone и iPad (ru, en, de, fr), после 2.7.20

Острова и кнопки под письмом — только на телефоне, а тексты App Store общие
для iPhone, iPad и Mac — первый, второй и четвёртый пункты начинаются с «На
iPhone». Предел App Store — 4000 знаков.

```
<ru-RU>
• На iPhone нижняя панель стала чуть выше и полупрозрачной — сквозь неё видна лента
• На iPhone панели под открытым и новым письмом и кнопки в карточке контакта — тоже полупрозрачным «островом»
• Письмо больше не зависает в «Отправляется…», если приложение закрылось во время отправки
• На iPhone кнопки под открытым письмом теперь можно выбрать, а «Ещё» больше не повторяет кнопки панели
</ru-RU>
<en-US>
• On iPhone the bottom bar is a little taller and now translucent — the list shows through it
• On iPhone the bars in open and new emails and the contact card buttons now float as a translucent island too
• A message no longer gets stuck on “Sending…” if the app closed while sending it
• On iPhone you can now choose the buttons below an open email, and More no longer repeats the bar’s buttons
</en-US>
<de-DE>
• Auf dem iPhone ist die untere Leiste etwas höher und jetzt durchscheinend – die Liste schimmert hindurch
• Auf dem iPhone schweben die Leisten in geöffneten und neuen Nachrichten und die Schaltflächen der Kontaktkarte jetzt ebenfalls als durchscheinende Insel
• Eine Nachricht bleibt nicht mehr bei „Wird gesendet…“ hängen, wenn sich die App beim Senden geschlossen hat
• Auf dem iPhone sind die Schaltflächen unter einer geöffneten Nachricht jetzt frei wählbar, und „Mehr“ wiederholt die Schaltflächen der Leiste nicht mehr
</de-DE>
<fr-FR>
• Sur iPhone, la barre du bas est un peu plus haute et désormais translucide : la liste transparaît
• Sur iPhone, les barres des messages ouverts et des nouveaux messages et les boutons de la fiche contact flottent aussi en îlot translucide
• Un message ne reste plus bloqué sur « Envoi… » si l’app s’est fermée pendant l’envoi
• Sur iPhone, les boutons sous un message ouvert se choisissent désormais, et « Plus » ne répète plus ceux de la barre
</fr-FR>
```

## Если 2.7.21 выходила — тексты «после 2.7.21»

### Кратко (RU / EN), после 2.7.21

**RU.** Панели под открытым и новым письмом и кнопки в карточке контакта
стали таким же полупрозрачным «островом», как нижняя панель. Вернуть панели
во всю ширину можно тем же выключателем «Панель островом». Кнопки под
открытым письмом теперь можно выбрать в настройках.

**EN.** The bars in open and new emails and the contact card buttons are now
the same translucent island as the bottom bar. The same “Floating panel”
switch brings back full width. You can now choose the buttons below an open
email in Settings.

### Google Play (27 языков), после 2.7.21

Два пункта; самый длинный — 237 знаков (немецкий).

```
<ru-RU>
• Панели под открытым и новым письмом и кнопки в карточке контакта — тоже полупрозрачным «островом»
• Кнопки под открытым письмом теперь можно выбрать в настройках
</ru-RU>
<en-US>
• The bars in open and new emails and the contact card buttons now float as a translucent island too
• You can now choose the buttons below an open email in Settings
</en-US>
<de-DE>
• Die Leisten in geöffneten und neuen Nachrichten und die Schaltflächen der Kontaktkarte schweben jetzt ebenfalls als durchscheinende Insel
• Die Schaltflächen unter einer geöffneten Nachricht sind jetzt in den Einstellungen frei wählbar
</de-DE>
<fr-FR>
• Les barres des messages ouverts et des nouveaux messages et les boutons de la fiche contact flottent aussi en îlot translucide
• Les boutons sous un message ouvert se choisissent désormais dans les réglages
</fr-FR>
<ar>
• أصبح الشريط في الرسالة المفتوحة والرسالة الجديدة وأزرار بطاقة جهة الاتصال جزيرة شبه شفافة أيضًا
• يمكن الآن اختيار الأزرار أسفل الرسالة المفتوحة من الإعدادات
</ar>
<hu-HU>
• A megnyitott és az új üzenet sávja, valamint a névjegykártya gombjai is áttetsző szigetként lebegnek
• A megnyitott üzenet alatti gombok most már a beállításokban választhatók
</hu-HU>
<vi>
• Thanh trong thư đang mở và thư mới cùng các nút trong thẻ liên hệ giờ cũng nổi dạng đảo trong mờ
• Giờ có thể chọn các nút bên dưới thư đang mở trong Cài đặt
</vi>
<da-DK>
• Bjælkerne i åbne og nye beskeder og knapperne på kontaktkortet svæver nu også som en gennemsigtig ø
• Du kan nu selv vælge knapperne under en åben besked i indstillingerne
</da-DK>
<iw-IL>
• גם הסרגלים בהודעה פתוחה ובהודעה חדשה וכפתורי כרטיס איש הקשר צפים עכשיו כאי שקוף למחצה
• עכשיו אפשר לבחור בהגדרות את הכפתורים שמתחת להודעה פתוחה
</iw-IL>
<id>
• Bilah di pesan yang dibuka dan pesan baru serta tombol kartu kontak kini juga melayang sebagai pulau tembus pandang
• Tombol di bawah pesan yang dibuka kini bisa dipilih di Setelan
</id>
<es-ES>
• Las barras de los mensajes abiertos y nuevos y los botones de la ficha de contacto también flotan ahora como una isla translúcida
• Ahora puede elegir en Ajustes los botones bajo un mensaje abierto
</es-ES>
<it-IT>
• Anche le barre dei messaggi aperti e nuovi e i pulsanti della scheda contatto ora fluttuano come un’isola traslucida
• Ora puoi scegliere nelle Impostazioni i pulsanti sotto un messaggio aperto
</it-IT>
<zh-CN>
• 已打开邮件和新邮件中的栏以及联系人卡片的按钮现在也以半透明悬浮岛样式显示
• 现在可以在设置中自选已打开邮件下方的按钮
</zh-CN>
<ko-KR>
• 열린 메일과 새 메일의 막대, 연락처 카드 버튼도 이제 반투명한 섬 모양으로 떠 있습니다
• 이제 설정에서 열린 메일 아래 버튼을 직접 고를 수 있습니다
</ko-KR>
<nl-NL>
• De balken in geopende en nieuwe berichten en de knoppen van de contactkaart zweven nu ook als doorschijnend eiland
• U kiest nu zelf in Instellingen de knoppen onder een geopend bericht
</nl-NL>
<no-NO>
• Linjene i åpne og nye meldinger og knappene på kontaktkortet svever nå også som en gjennomskinnelig øy
• Du kan nå velge knappene under en åpen melding i innstillingene
</no-NO>
<pl-PL>
• Paski w otwartej i nowej wiadomości oraz przyciski karty kontaktu też unoszą się teraz jako półprzezroczysta wyspa
• Przyciski pod otwartą wiadomością można teraz wybrać w ustawieniach
</pl-PL>
<pt-BR>
• As barras da mensagem aberta e da nova mensagem e os botões do cartão de contato agora também flutuam como uma ilha translúcida
• Agora você escolhe nas Configurações os botões abaixo da mensagem aberta
</pt-BR>
<ro>
• Barele din mesajul deschis și din mesajul nou, precum și butoanele fișei de contact plutesc acum și ele ca o insulă translucidă
• Butoanele de sub mesajul deschis se pot alege acum din setări
</ro>
<sk>
• Lišty v otvorenej a novej správe a tlačidlá karty kontaktu teraz tiež plávajú ako priesvitný ostrov
• Tlačidlá pod otvorenou správou si teraz môžete vybrať v nastaveniach
</sk>
<th>
• แถบในอีเมลที่เปิดอยู่และอีเมลใหม่ รวมถึงปุ่มในการ์ดผู้ติดต่อลอยเป็นเกาะโปร่งแสงแล้วเช่นกัน
• เลือกปุ่มใต้อีเมลที่เปิดอยู่ได้เองในการตั้งค่าแล้ว
</th>
<tr-TR>
• Açık ve yeni iletilerdeki çubuklar ile kişi kartının düğmeleri de artık yarı saydam bir ada gibi yüzüyor
• Açık iletinin altındaki düğmeleri artık Ayarlar’dan siz seçebilirsiniz
</tr-TR>
<fi-FI>
• Avatun ja uuden viestin palkit sekä yhteystietokortin painikkeet leijuvat nyt myös läpikuultavana saarekkeena
• Avatun viestin alla olevat painikkeet voi nyt valita asetuksista
</fi-FI>
<hi-IN>
• खुले और नए संदेश की पट्टियाँ और संपर्क कार्ड के बटन भी अब पारभासी द्वीप की तरह तैरते हैं
• खुले संदेश के नीचे के बटन अब आप सेटिंग्स में खुद चुन सकते हैं
</hi-IN>
<cs-CZ>
• Lišty v otevřené a nové zprávě a tlačítka karty kontaktu se teď také vznášejí jako průsvitný ostrov
• Tlačítka pod otevřenou zprávou si teď můžete vybrat v nastavení
</cs-CZ>
<sv-SE>
• Fälten i öppna och nya meddelanden och knapparna på kontaktkortet svävar nu också som en genomskinlig ö
• Du kan nu själv välja knapparna under ett öppet meddelande i inställningarna
</sv-SE>
<ja-JP>
• 開いたメールと新規メールのバー、連絡先カードのボタンも、半透明の島のように浮かぶようになりました
• 開いたメールの下のボタンを設定で自由に選べるようになりました
</ja-JP>
```

### App Store (ru, en, de, fr), после 2.7.21

Пункты начинаются с «На iPhone» — как в текстах «после 2.7.20» выше.

```
<ru-RU>
• На iPhone панели под открытым и новым письмом и кнопки в карточке контакта — тоже полупрозрачным «островом»
• На iPhone кнопки под открытым письмом теперь можно выбрать в настройках
</ru-RU>
<en-US>
• On iPhone the bars in open and new emails and the contact card buttons now float as a translucent island too
• On iPhone you can now choose the buttons below an open email in Settings
</en-US>
<de-DE>
• Auf dem iPhone schweben die Leisten in geöffneten und neuen Nachrichten und die Schaltflächen der Kontaktkarte jetzt ebenfalls als durchscheinende Insel
• Auf dem iPhone sind die Schaltflächen unter einer geöffneten Nachricht jetzt in den Einstellungen frei wählbar
</de-DE>
<fr-FR>
• Sur iPhone, les barres des messages ouverts et des nouveaux messages et les boutons de la fiche contact flottent aussi en îlot translucide
• Sur iPhone, les boutons sous un message ouvert se choisissent désormais dans les réglages
</fr-FR>
```
