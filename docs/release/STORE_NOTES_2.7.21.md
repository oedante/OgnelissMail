# «Что нового» — 2.7.21 (193), после 2.7.20 (192)

Версию 2.7.21 владелец попросил 14.12.2026 («Подними версию,
пожалуйста»). Тег `v2.7.20` стоит на `b315420f` (PR #219, 13.12): в 2.7.20
вошли пункты до раздела 4.33 HANDOFF и нижняя панель «островом» по
умолчанию. После тега слиты PR #220 (тест резервной копии на Windows — в
приложение не входит), PR #221 (матовое стекло острова) и PR #224 (отклик
нажатия вкладок по форме пилюли) и исправления по диагностике 14.12
(отправка, прерванная падением приложения, окно письма за шлюзом, признаки
HCPP) и по отзыву на форуме 15.12 («Ещё» в открытом письме) — это и есть
2.7.21. Шаги владельца — `OWNER_STEPS_2.7.21.md`. Что и
почему — `docs/HANDOFF.md`, разделы 4.32 (пункт «Стекло»), 4.35 и 4.36.
Изменены код Dart (нижняя панель, очередь отправки, окно письма, движок
ActiveSync, «Ещё» открытого письма и его настройка), Kotlin
(`GraphicsMode.kt`, `BackgroundDiagnostics.kt`, новый `Tombstone.kt`) и
строки интерфейса (3 новые на 27 языках). Схема базы (31), библиотеки,
серверы, `Info.plist`, Swift, `AndroidManifest.xml` и файлы Xcode с 2.7.20
не менялись.

**Какие тексты брать.** Тексты ниже — «после 2.7.20» (тег `v2.7.20`
стоит). Если 2.7.20 к пользователям не выходила — взять тексты 2.7.20 в том
виде, в каком они были при теге (`STORE_NOTES_2.7.20.md`), и заменить в них
пункт о нижней панели на вариант «вместо пункта 2.7.20» ниже (у Google Play
предел 500 знаков на язык; с заменой самый длинный текст — 443 знака).
Пункты об отправке и о «Ещё» в сложенные тексты не помещаются (у 12 языков
больше 500 знаков уже с одним) — тогда их не добавлять: это исправления.
Пункт 2.7.20 о кнопках карточки («в «Ещё» они больше не повторяются») с
2.7.21 верен и для «Ещё» открытого письма.

## Сделано в 2.7.21

- **Нижняя панель — матовое стекло, чуть выше** (13.12, владелец: «Давай у
  нижней панели немного увеличим высоту и сделаем полупрозрачный фон как у
  Ogneliss Dialer»). Подложка острова — цвет панели темы с непрозрачностью
  0,72, под ней размытая лента, как у острова Dialer; тени больше нет (под
  полупрозрачной подложкой она просвечивала бы), край — тонкая линия. В
  высококонтрастной теме подложка плотная, без размытия. Остров выше на
  8 точек: больше поля сверху и снизу и зазор между значком и подписью.
  Панель во всю ширину (выключатель «Панель островом») — как была (раздел
  4.32 HANDOFF). В текстах для магазинов — единственный пункт.
- **Отклик нажатия вкладок — по форме пилюли** (14.12, владелец: «При
  нажатии на нижнюю панель прямоугольное затемнение, что не подходит
  закруглённым кнопкам»). Затемнение и волна — только на скруглённой пилюле
  над подписью, как у кнопки «Написать»; нажимается по-прежнему вся вкладка
  (раздел 4.32 HANDOFF, пункт «Отклик нажатия»). Мелочь вида — в тексты не
  входит.
- **Отправка, прерванная падением, больше не зависает** (14.12, владелец:
  «При плохой связи при отправке приложение закрылось и отправка зависла»,
  «И нельзя отменить никак»). Идущая отправка раз в 15 с отмечается в
  очереди; без отметки дольше минуты — прервана. ActiveSync отправляет её
  снова с тем же ClientId (принятое письмо сервер второй раз не отправит);
  IMAP, EWS — «не отправлено», проверьте «Отправленные». Прерванную можно
  удалить, вернуть в черновики, отправить сейчас (раньше — 15 минут без
  кнопок). В текстах для магазинов — второй пункт.
- **Окно письма за шлюзом перед Exchange** (там же: поиск адресов в окне
  получал 403). Окно письма представлялось «Ogneliss/1.0.0» и не включало
  режим совместимости ящика — теперь как главное окно. После 403 шлюза
  подключённый движок больше не шлёт запросы до конца паузы. В тексты не
  входит (у пользователей без шлюза ничего не меняется).
- **HCPP после падения** (там же). Признаки сбоя HCPP ищутся только в
  упавшем потоке (разбор отчёта системы о падении); выключенный ложно HCPP
  включится сам один раз. В журнале — упавший поток и его стек. Окно письма
  пишет медленные кадры в свой журнал. В тексты не входит.
- **«Ещё» в открытом письме — без кнопок панели и по настройке** (15.12,
  отзыв пользователя на форуме на пункт 2.7.20 о кнопках карточки:
  «поправили только в списке писем, а если внутри письма на нижней панели
  нажать „ещё“ — остаётся полный набор иконок»). В «Ещё» под открытым
  письмом нет «Ответить», «Ответить всем» и «Позже» (они на самой панели),
  «Сохранить PDF» и «Печать» — одна кнопка «PDF и печать». Что показывать —
  на экране «Кнопки карточки письма», новый раздел «„Ещё“ в открытом
  письме» (туда же — «Настроить кнопки» внизу «Ещё» и пункт в «Открытое
  письмо»). Раздел 4.36 HANDOFF. В текстах для магазинов — третий пункт.
- Тест резервной копии с меньшим числом повторов PBKDF2 (PR #220: на Windows
  он не укладывался в 30 с) — только тесты; в приложении копия шифруется
  как раньше, 150 000 повторов. В тексты не входит.

## Кратко (RU / EN), после 2.7.20

**RU.** Нижняя панель стала чуть выше и полупрозрачной: сквозь неё видна
размытая лента, как в Ogneliss Dialer. Письмо больше не зависает в
«Отправляется…», если приложение закрылось во время отправки. «Ещё» в
открытом письме больше не повторяет кнопки панели, а что в нём показывать,
можно выбрать в настройках.

**EN.** The bottom bar is a little taller and now translucent: the list shows
through it, blurred, as in Ogneliss Dialer. A message no longer gets stuck on
“Sending…” if the app closed while sending it. More in an open email no
longer repeats the bar’s buttons, and you can choose what it shows in
Settings.

## Google Play — короткий текст (27 языков), после 2.7.20

Три пункта; все 27 текстов — до 500 знаков (самый длинный — 338, немецкий).
Слова «Отправляется…» — как в приложении (строка `sendingNow`).

```
<ru-RU>
• Нижняя панель стала чуть выше и полупрозрачной — сквозь неё видна лента
• Письмо больше не зависает в «Отправляется…», если приложение закрылось во время отправки
• «Ещё» в открытом письме больше не повторяет кнопки панели, а что в нём показывать, можно выбрать в настройках
</ru-RU>
<en-US>
• The bottom bar is a little taller and now translucent — the list shows through it
• A message no longer gets stuck on “Sending…” if the app closed while sending it
• More in an open email no longer repeats the bar’s buttons, and you can choose what it shows in Settings
</en-US>
<de-DE>
• Die untere Leiste ist etwas höher und jetzt durchscheinend – die Liste schimmert hindurch
• Eine Nachricht bleibt nicht mehr bei „Wird gesendet…“ hängen, wenn sich die App beim Senden geschlossen hat
• „Mehr“ in einer geöffneten Nachricht wiederholt die Schaltflächen der Leiste nicht mehr; was es zeigt, wählen Sie in den Einstellungen
</de-DE>
<fr-FR>
• La barre du bas est un peu plus haute et désormais translucide : la liste transparaît
• Un message ne reste plus bloqué sur « Envoi… » si l’app s’est fermée pendant l’envoi
• « Plus » dans un message ouvert ne répète plus les boutons de la barre ; son contenu se choisit dans les réglages
</fr-FR>
<ar>
• أصبح الشريط السفلي أطول قليلًا وشبه شفاف، وتظهر القائمة من خلاله
• لم تعد الرسالة تبقى عالقة عند «جارٍ الإرسال…» إذا أُغلق التطبيق أثناء إرسالها
• لم تعد «المزيد» في الرسالة المفتوحة تكرر أزرار الشريط، ويمكن اختيار ما تعرضه من الإعدادات
</ar>
<hu-HU>
• Az alsó sáv kicsit magasabb és áttetsző lett – átlátszik rajta a lista
• Az üzenet már nem ragad „Küldés…” állapotban, ha az alkalmazás küldés közben bezárult
• A megnyitott üzenet „Továbbiak” menüje már nem ismétli a sáv gombjait; a tartalma a beállításokban választható
</hu-HU>
<vi>
• Thanh dưới cùng cao hơn một chút và trong mờ — có thể thấy danh sách phía sau
• Thư không còn bị kẹt ở “Đang gửi…” nếu ứng dụng bị đóng trong lúc gửi
• «Thêm» trong thư đang mở không còn lặp lại các nút trên thanh; có thể chọn nội dung hiển thị trong Cài đặt
</vi>
<da-DK>
• Bundbjælken er lidt højere og nu gennemsigtig – listen skinner igennem
• En besked hænger ikke længere fast på “Sender…”, hvis appen lukkede under afsendelsen
• »Mere« i en åben besked gentager ikke længere bjælkens knapper; hvad den viser, vælger du i indstillingerne
</da-DK>
<iw-IL>
• הסרגל התחתון גבוה מעט יותר ושקוף למחצה – הרשימה נראית דרכו
• הודעה כבר לא נתקעת ב„שולח…” אם האפליקציה נסגרה בזמן השליחה
• „עוד” בהודעה פתוחה כבר לא חוזר על כפתורי הסרגל, ואפשר לבחור בהגדרות מה יוצג בו
</iw-IL>
<id>
• Bilah bawah kini sedikit lebih tinggi dan tembus pandang — daftar terlihat di baliknya
• Pesan tidak lagi tertahan di “Mengirim…” jika aplikasi tertutup saat mengirim
• «Lainnya» di pesan yang dibuka tidak lagi mengulang tombol bilah; isinya bisa dipilih di Setelan
</id>
<es-ES>
• La barra inferior es un poco más alta y ahora translúcida: la lista se ve a través de ella
• Un mensaje ya no se queda atascado en «Enviando…» si la app se cerró durante el envío
• «Más» en un mensaje abierto ya no repite los botones de la barra; lo que muestra se elige en Ajustes
</es-ES>
<it-IT>
• La barra inferiore è un po’ più alta e ora traslucida: l’elenco si intravede sotto
• Un messaggio non resta più bloccato su «Invio in corso…» se l’app si è chiusa durante l’invio
• «Altro» nel messaggio aperto non ripete più i pulsanti della barra; cosa mostra si sceglie nelle Impostazioni
</it-IT>
<zh-CN>
• 底部栏略微增高并改为半透明，可透过它看到列表
• 发送过程中应用关闭后，邮件不再卡在“正在发送…”
• 已打开邮件中的“更多”不再重复栏上的按钮，显示内容可在设置中选择
</zh-CN>
<ko-KR>
• 하단 바가 조금 더 높아지고 반투명해져 뒤의 목록이 비쳐 보입니다
• 보내는 도중 앱이 닫혀도 메일이 더 이상 '보내는 중…'에 멈추지 않습니다
• 열린 메일의 '더보기'에 막대 버튼이 더 이상 반복되지 않으며, 표시할 항목은 설정에서 고를 수 있습니다
</ko-KR>
<nl-NL>
• De onderste balk is iets hoger en nu doorschijnend – de lijst schemert erdoorheen
• Een bericht blijft niet meer hangen op ‘Verzenden…’ als de app tijdens het verzenden sloot
• ‘Meer’ in een geopend bericht herhaalt de knoppen van de balk niet meer; wat erin staat, kiest u in Instellingen
</nl-NL>
<no-NO>
• Bunnlinjen er litt høyere og nå gjennomskinnelig – listen skinner gjennom
• En melding blir ikke lenger hengende på «Sender…» hvis appen lukket seg under sending
• «Mer» i en åpen melding gjentar ikke lenger knappene på linjen; hva den viser, velger du i innstillingene
</no-NO>
<pl-PL>
• Dolny pasek jest nieco wyższy i półprzezroczysty – prześwituje przez niego lista
• Wiadomość nie zawiesza się już na „Wysyłanie…”, jeśli aplikacja zamknęła się w trakcie wysyłki
• „Więcej” w otwartej wiadomości nie powtarza już przycisków paska; co pokazuje, wybierzesz w ustawieniach
</pl-PL>
<pt-BR>
• A barra inferior ficou um pouco mais alta e translúcida: a lista aparece por trás
• A mensagem não fica mais presa em “Enviando…” se o app fechar durante o envio
• “Mais” na mensagem aberta não repete mais os botões da barra; o que aparece nele pode ser escolhido nas Configurações
</pt-BR>
<ro>
• Bara de jos este puțin mai înaltă și acum translucidă – lista se vede prin ea
• Un mesaj nu mai rămâne blocat la „Se trimite…” dacă aplicația s-a închis în timpul trimiterii
• „Mai multe” în mesajul deschis nu mai repetă butoanele barei; ce afișează se alege din setări
</ro>
<sk>
• Spodný panel je o niečo vyšší a priesvitný – presvitá cezeň zoznam
• Správa už neuviazne na „Odosiela sa…“, ak sa aplikácia počas odosielania zavrela
• „Viac“ v otvorenej správe už neopakuje tlačidlá lišty; čo v ňom bude, vyberiete v nastaveniach
</sk>
<th>
• แถบด้านล่างสูงขึ้นเล็กน้อยและโปร่งแสง มองเห็นรายการด้านหลังได้
• ข้อความจะไม่ค้างที่ "กำลังส่ง…" อีกต่อไป หากแอปปิดระหว่างการส่ง
• «เพิ่มเติม» ในอีเมลที่เปิดอยู่ไม่ซ้ำปุ่มบนแถบอีกต่อไป และเลือกได้ในการตั้งค่าว่าจะแสดงอะไร
</th>
<tr-TR>
• Alt çubuk biraz daha yüksek ve artık yarı saydam; liste arkasından görünür
• Gönderim sırasında uygulama kapanırsa ileti artık “Gönderiliyor…” durumunda takılı kalmaz
• Açık iletideki “Diğer” artık çubuktaki düğmeleri tekrarlamıyor; neyi göstereceğini Ayarlar’dan seçebilirsiniz
</tr-TR>
<fi-FI>
• Alapalkki on hieman korkeampi ja nyt läpikuultava – luettelo näkyy sen läpi
• Viesti ei enää jää jumiin tilaan ”Lähetetään…”, jos sovellus sulkeutui lähetyksen aikana
• Avatun viestin ”Lisää” ei enää toista palkin painikkeita; sen sisällön voi valita asetuksista
</fi-FI>
<hi-IN>
• नीचे की पट्टी थोड़ी ऊँची और पारभासी हो गई है — उसके पीछे सूची दिखती है
• भेजते समय ऐप बंद हो जाने पर संदेश अब "भेजा जा रहा है…" पर अटका नहीं रहता
• खुले संदेश में «और» अब बार के बटन नहीं दोहराता; उसमें क्या दिखे, यह सेटिंग्स में चुन सकते हैं
</hi-IN>
<cs-CZ>
• Spodní panel je o něco vyšší a průsvitný – prosvítá jím seznam
• Zpráva už nezůstane viset na „Odesílá se…“, pokud se aplikace během odesílání zavřela
• „Více“ v otevřené zprávě už neopakuje tlačítka lišty; co v něm bude, vyberete v nastavení
</cs-CZ>
<sv-SE>
• Bottenfältet är lite högre och nu genomskinligt – listan syns igenom
• Ett meddelande fastnar inte längre på ”Skickar…” om appen stängdes under sändningen
• ”Mer” i ett öppet meddelande upprepar inte längre fältets knappar; vad den visar väljer du i inställningarna
</sv-SE>
<ja-JP>
• 下部バーが少し高くなり、半透明になりました。一覧が透けて見えます
• 送信中にアプリが閉じても、メールが「送信中…」のまま止まらなくなりました
• 開いたメールの「その他」にバーのボタンが重複しなくなり、表示する項目を設定で選べるようになりました
</ja-JP>
```

### Вместо пункта 2.7.20 о нижней панели (если 2.7.20 не выходила)

Четвёртый пункт текстов 2.7.20 («Нижняя панель — «островом»…»)
заменить строкой своего языка; первые три пункта — без изменений.

```
<ru-RU>
• Нижняя панель — полупрозрачным «островом», со скруглением и полями; вернуть во всю ширину можно в настройках
</ru-RU>
<en-US>
• The bottom bar floats as a translucent rounded island; switch back to full width in Settings
</en-US>
<de-DE>
• Die untere Leiste schwebt als durchscheinende, abgerundete Insel; volle Breite in den Einstellungen
</de-DE>
<fr-FR>
• La barre du bas flotte en îlot arrondi et translucide ; pleine largeur dans les réglages
</fr-FR>
<ar>
• يطفو الشريط السفلي كجزيرة شبه شفافة مستديرة الحواف؛ ويمكن إعادته بعرض كامل من الإعدادات
</ar>
<hu-HU>
• Az alsó sáv áttetsző, lekerekített szigetként lebeg; a teljes szélesség a beállításokban állítható vissza
</hu-HU>
<vi>
• Thanh dưới cùng nổi dạng đảo bo tròn trong mờ; có thể đổi lại toàn chiều rộng trong Cài đặt
</vi>
<da-DK>
• Bundbjælken svæver som en gennemsigtig, afrundet ø; fuld bredde kan vælges i indstillingerne
</da-DK>
<iw-IL>
• הסרגל התחתון צף כאי מעוגל ושקוף למחצה; אפשר להחזיר אותו לרוחב מלא בהגדרות
</iw-IL>
<id>
• Bilah bawah melayang sebagai pulau membulat yang tembus pandang; kembali ke lebar penuh lewat Setelan
</id>
<es-ES>
• La barra inferior flota como una isla redondeada y translúcida; vuelve al ancho completo en Ajustes
</es-ES>
<it-IT>
• La barra inferiore fluttua come un’isola arrotondata e traslucida; larghezza piena nelle Impostazioni
</it-IT>
<zh-CN>
• 底部栏以半透明圆角悬浮岛样式显示；可在设置中恢复为全宽
</zh-CN>
<ko-KR>
• 하단 바가 반투명한 둥근 섬 모양으로 떠 있으며, 설정에서 전체 너비로 되돌릴 수 있습니다
</ko-KR>
<nl-NL>
• De onderste balk zweeft als doorschijnend, afgerond eiland; volle breedte kan terug via Instellingen
</nl-NL>
<no-NO>
• Bunnlinjen svever som en gjennomskinnelig, avrundet øy; full bredde kan velges i innstillingene
</no-NO>
<pl-PL>
• Dolny pasek unosi się jako półprzezroczysta, zaokrąglona wyspa; pełną szerokość przywrócisz w ustawieniach
</pl-PL>
<pt-BR>
• A barra inferior flutua como uma ilha arredondada e translúcida; volte à largura total nas Configurações
</pt-BR>
<ro>
• Bara de jos plutește ca o insulă rotunjită și translucidă; lățimea completă se poate alege din setări
</ro>
<sk>
• Spodný panel pláva ako priesvitný zaoblený ostrov; plnú šírku vrátite v nastaveniach
</sk>
<th>
• แถบด้านล่างลอยเป็นเกาะขอบมนแบบโปร่งแสง เปลี่ยนกลับเป็นเต็มความกว้างได้ในการตั้งค่า
</th>
<tr-TR>
• Alt çubuk yarı saydam, yuvarlak köşeli bir ada gibi yüzer; tam genişliğe Ayarlar’dan dönebilirsiniz
</tr-TR>
<fi-FI>
• Alapalkki leijuu läpikuultavana, pyöristettynä saarekkeena; täyden leveyden saa takaisin asetuksista
</fi-FI>
<hi-IN>
• नीचे की पट्टी गोल किनारों वाले पारभासी द्वीप की तरह तैरती है; सेटिंग्स में पूरी चौड़ाई पर लौट सकते हैं
</hi-IN>
<cs-CZ>
• Spodní panel se vznáší jako průsvitný zaoblený ostrov; plnou šířku vrátíte v nastavení
</cs-CZ>
<sv-SE>
• Bottenfältet svävar som en genomskinlig, rundad ö; full bredd går att välja i inställningarna
</sv-SE>
<ja-JP>
• 下部バーは角の丸い半透明の島のように浮かびます。設定で全幅に戻せます
</ja-JP>
```

## App Store — iPhone и iPad (ru, en, de, fr), после 2.7.20

На Mac нижней панели нет (остров только на телефоне), но тексты App Store
общие для iPhone, iPad и Mac — пункт начинается с «На iPhone».

```
<ru-RU>
• На iPhone нижняя панель стала чуть выше и полупрозрачной — сквозь неё видна лента
• Письмо больше не зависает в «Отправляется…», если приложение закрылось во время отправки
• «Ещё» в открытом письме больше не повторяет кнопки панели, а что в нём показывать, можно выбрать в настройках
</ru-RU>
<en-US>
• On iPhone the bottom bar is a little taller and now translucent — the list shows through it
• A message no longer gets stuck on “Sending…” if the app closed while sending it
• More in an open email no longer repeats the bar’s buttons, and you can choose what it shows in Settings
</en-US>
<de-DE>
• Auf dem iPhone ist die untere Leiste etwas höher und jetzt durchscheinend – die Liste schimmert hindurch
• Eine Nachricht bleibt nicht mehr bei „Wird gesendet…“ hängen, wenn sich die App beim Senden geschlossen hat
• „Mehr“ in einer geöffneten Nachricht wiederholt die Schaltflächen der Leiste nicht mehr; was es zeigt, wählen Sie in den Einstellungen
</de-DE>
<fr-FR>
• Sur iPhone, la barre du bas est un peu plus haute et désormais translucide : la liste transparaît
• Un message ne reste plus bloqué sur « Envoi… » si l’app s’est fermée pendant l’envoi
• « Plus » dans un message ouvert ne répète plus les boutons de la barre ; son contenu se choisit dans les réglages
</fr-FR>
```

Если 2.7.20 в App Store не выходила — в текстах 2.7.20 четвёртый пункт
(«Нижняя панель на iPhone — «островом»…») заменить:

```
<ru-RU>
• Нижняя панель на iPhone — полупрозрачным «островом», со скруглением и полями; вернуть во всю ширину можно в настройках
</ru-RU>
<en-US>
• On iPhone the bottom bar floats as a translucent rounded island; switch back to full width in Settings
</en-US>
<de-DE>
• Auf dem iPhone schwebt die untere Leiste als durchscheinende, abgerundete Insel; volle Breite lässt sich in den Einstellungen wiederherstellen
</de-DE>
<fr-FR>
• Sur iPhone, la barre du bas flotte en îlot arrondi et translucide ; la pleine largeur se rétablit dans les réglages
</fr-FR>
```
