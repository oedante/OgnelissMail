# «Что нового» — 2.7.20 (192), после 2.7.19 (191)

> **Тег `v2.7.20` стоит на `b315420f` (PR #219, 13.12).** Всё ниже вошло в
> 2.7.20 (192). Матовое стекло нижней панели-острова и остров чуть выше
> (PR #221, 13.12, после тега) — в 2.7.21 (193): `STORE_NOTES_2.7.21.md`
> («после 2.7.20»; там же замена пункта о панели, если 2.7.20 не выходила).

Версию 2.7.20 владелец попросил 13.12.2026 («Подними версию, пожалуйста»).
Тег `v2.7.19` стоит на `e650f879` (PR #209, 08.12): в 2.7.19 вошли пункты
до раздела 4.23 HANDOFF. Всё, что слито после тега (PR #210–#217, разделы
4.24–4.32), и режим совместимости на Mac через сетевой стек macOS (4.33) —
в 2.7.20. Шаги владельца — `OWNER_STEPS_2.7.20.md`. Что и почему —
`docs/HANDOFF.md`, разделы 4.24–4.33. Схема базы — 31; библиотеки, серверы,
`Info.plist`, Kotlin, `AndroidManifest.xml` и файлы Xcode с 2.7.19 не
менялись; код Swift — только плагин `ogneliss_native_http` для Mac (код
iPhone, перенесённый на macOS). Новые строки интерфейса — 11 строк настройки
«Кнопки карточки письма», три вопроса справки и три строки подсказок об
отсутствии адресата, две строки выключателя «Панель островом», новое
пояснение режима совместимости на Mac, на 27 языках.

**Какие тексты брать.** Тексты ниже — «после 2.7.19» (тег `v2.7.19`
стоит). Если 2.7.19 к пользователям не выходила — сложить с текстами 2.7.19
в том виде, в каком они были при теге (`git show
v2.7.19:docs/release/STORE_NOTES_2.7.19.md`; у Google Play предел 500 знаков
на язык: тогда пункты сократить).

## Сделано в 2.7.20

- **Кнопки карточки письма** (12.12, отзыв пользователя: «Порядок изменить
  и/или отключить ненужные (много места занимают)»; владелец: «Оптимизирует
  значки и дадим возможность пользователям настроить значки»). В «Ещё»
  карточки, которая открывается удержанием письма, больше нет кнопок, уже
  стоящих под карточкой (было 21 кнопка, 5 из них повторялись; теперь 15),
  кнопки в «Ещё» стоят плотнее, подписи не рвутся посреди слова. «Настройки →
  Список писем → Кнопки карточки письма» (или «Настроить кнопки» внизу «Ещё»):
  до пяти кнопок под карточкой — выбрать, убрать, переставить; ненужное в
  «Ещё» — выключить; «Вернуть как было». По умолчанию кнопки под карточкой
  прежние (раздел 4.25 HANDOFF). В текстах для магазинов — первый пункт.
- **Уведомление о прочитанном на другом устройстве** (12.12, владелец:
  «Если письмо прочитано на компьютере, а не в приложении, то уведомление о
  новом письме сохраняется. Можно ли его убирать…?»). Письмо прочитали или
  удалили на компьютере, в веб-почте или другой программе — уведомление о нём
  снимается само. Android и Mac — через несколько секунд, в фоне; iPhone —
  когда приложение обновит почту (при открытии или фоновом обновлении).
  Обычный IMAP без NOTIFY теперь тоже сообщает приложению об изменении
  отметок (раздел 4.26 HANDOFF). В текстах для магазинов — второй пункт.
- **Автоответ адресата Exchange заранее** (13.12, вопрос владельца: «Можно
  ли заранее прочитать автоответ пользователя в Exchange, как в контактах
  Outlook?»). Текст автоответа адресата («в отпуске до …») был виден в
  редакторе письма и раньше; теперь — и в карточке человека (в контактах
  тоже), и над строкой «Ответить…», когда начали отвечать, и с датой конца
  автоответа («автоответ до 20 дек.»). У ящика только с ActiveSync, где
  сервер не отдаёт чужой автоответ, — «нет на месте до … (по календарю)»
  (раздел 4.30 HANDOFF). В текстах для магазинов — третий пункт.
- **Нижняя панель «островом»** (13.12, владелец: «Можно попробовать
  сделать нижнюю панель не от края до края, а островом»; «то что за
  панелью видно по краям»). На телефоне нижняя панель — скруглённая, с
  полями по бокам и снизу; лента идёт под ней и видна по краям, а последнее
  письмо прокручивается выше панели — ничего не прячется. Вернуть панель во
  всю ширину — «Настройки → Общие → Нижняя панель → Панель островом»
  (раздел 4.32 HANDOFF). По умолчанию — островом (владелец 13.12:
  «по-умолчанию остров»). В текстах для магазинов — четвёртый пункт.
- **Режим совместимости со шлюзом на Mac** (13.12, владелец: «Перенеси код
  iPhone на Mac сразу»). На Mac анти-бот шлюз перед Exchange отвечал 403 и в
  режиме совместимости. Теперь в этом режиме запросы на Mac идут через
  сетевой стек macOS (NSURLSession) — как на iPhone, где этот шлюз пропускает
  приложение с 1.6.12; сертификаты, принятые вручную, и доверенные ЦС — как
  раньше. По умолчанию режим на Mac выключен (раздел 4.33 HANDOFF). На
  настоящем шлюзе ещё не проверен: в App Store — пятым пунктом, если проверка
  владельца пройдёт; иначе пункт убрать.
- **Цвет подписи** (12.12, жалоба пользователя: красная подпись приходила
  то красной, то чёрной — «каждый раз по разному почему так?»). Цвет,
  выбранный в редакторе подписи, теперь сохраняется и в письмах из
  редактора, и в быстром ответе; серый, чёрный и белый — как у текста
  письма, как раньше (раздел 4.27 HANDOFF). В App Store — шестым пунктом; в
  Google Play не вошло (у предела 500 знаков).
- **Цвет категорий в Outlook** (13.12, владелец: «Категории в оутлук
  переносятся без цвета»). Новая категория, поставленная письму в
  приложении, сама попадает в список категорий Outlook с тем же цветом —
  раньше только после ручного выбора цвета. У ящика ActiveSync список
  категорий Outlook теперь тоже читается и пишется — через EWS того же
  сервера, если он открыт (раздел 4.31 HANDOFF). Тексты для магазинов не
  менялись: цвет категорий в Outlook в них уже обещан с 2.7.5.
- **Выбор проведением больше 30 писем** (12.12, отзыв пользователя после
  внутреннего теста: «Выделить более 30 писем не даёт, плюс залипает на
  вечную прокрутку вниз»): проведение отмечает и письма, подгруженные по ходу
  прокрутки, а лента перестаёт катиться, как только палец отпущен (раздел
  4.24 HANDOFF). Исправление пункта 2.7.19 «снова работает» — в тексты не
  вошло.
- **Меньше подтормаживаний после запуска и после долгого простоя** (12.12,
  отзыв владельца с журналом). Невидимые окна браузера для быстрого
  открытия писем готовятся, когда экран не трогают и ничего не движется, а
  не сразу при открытии приложения; на Android больше не готовится окно
  редактора, которое там не используется (письмо открывается отдельным
  окном); лента не перестраивается, когда синхронизация не изменила её
  письма. В журнале — итог первых 10 с после запуска и возврата (раздел
  4.29 HANDOFF). Тексты для магазинов не менялись.
- Проверка шлюза из консоли тем же движком (`connect_test.dart`,
  `docs/guides/GATEWAY_CHECK.md`, раздел 4.28 HANDOFF) — для разработки, в
  приложение не входит.

## Кратко (RU / EN), после 2.7.19

**RU.** Кнопки карточки письма можно выбрать и переставить, а в «Ещё» они
больше не повторяются. Уведомление о письме, прочитанном на компьютере или в
другой программе, снимается само. В карточке человека и при ответе видно,
что адресат Exchange в отпуске, — и до какого числа. Нижняя панель на
телефоне — «островом», со скруглением и полями (вернуть во всю ширину — в
настройках). Цвет подписи сохраняется в письме. На Mac режим совместимости
со шлюзом идёт через сетевой стек macOS.

**EN.** Choose and reorder the message card buttons; More no longer repeats
them. A notification goes away by itself once the message is read on a
computer or in another app. The person card and quick reply show when an
Exchange recipient is away, and until when. On phones the bottom bar floats
as a rounded island (switch back to full width in Settings). The signature
keeps its color. On Mac, gateway compatibility mode uses the macOS network
stack.

## Google Play — короткий текст (27 языков), после 2.7.19

Четыре пункта: кнопки карточки письма, уведомление, автоответ,
панель-остров. Переводы первого пункта — из `STORE_NOTES_2.7.19.md` (их
добавили туда 12.12, уже после тега `v2.7.19`). Все 27 текстов — до 500
знаков (самый длинный — 430, итальянский).

```
<ru-RU>
• Кнопки карточки письма (удержание письма в списке) можно выбрать и переставить, а в «Ещё» они больше не повторяются
• Уведомление о письме снимается само, когда письмо прочитано на компьютере или в другой программе
• В карточке человека и при ответе видно, что адресат Exchange в отпуске, — и до какого числа
• Нижняя панель — «островом», со скруглением и полями; вернуть во всю ширину можно в настройках
</ru-RU>
<en-US>
• Choose and reorder the message card buttons (hold a message in the list); More no longer repeats them
• A new-mail notification goes away by itself once the message is read on a computer or in another app
• The person card and quick reply show when an Exchange recipient is away, and until when
• The bottom bar floats as a rounded island; switch back to full width in Settings
</en-US>
<de-DE>
• Schaltflächen der Nachrichtenkarte (E-Mail gedrückt halten) lassen sich wählen und ordnen; „Mehr“ wiederholt sie nicht
• Die Mitteilung zu einer E-Mail verschwindet von selbst, sobald sie am Computer oder in einer anderen App gelesen wurde
• Personenkarte und Schnellantwort zeigen, wenn ein Exchange-Empfänger abwesend ist – und bis wann
• Die untere Leiste schwebt als abgerundete Insel; volle Breite in den Einstellungen
</de-DE>
<fr-FR>
• Choisissez et réordonnez les boutons de la fiche du message (appui long dans la liste) ; « Plus » ne les répète plus
• La notification d’un message disparaît d’elle-même dès qu’il est lu sur un ordinateur ou dans une autre app
• La fiche de la personne et la réponse rapide indiquent qu’un destinataire Exchange est absent, et jusqu’à quand
• La barre du bas flotte en îlot arrondi ; pleine largeur dans les réglages
</fr-FR>
<ar>
• يمكن اختيار أزرار بطاقة الرسالة (الضغط المطوّل على رسالة في القائمة) وترتيبها، ولم تعد تتكرر في «المزيد»
• يختفي إشعار الرسالة تلقائيًا بعد قراءتها على الكمبيوتر أو في تطبيق آخر
• تُظهر بطاقة الشخص والرد السريع أن مستلم Exchange خارج المكتب، وحتى متى
• يطفو الشريط السفلي كجزيرة مستديرة الحواف؛ ويمكن إعادته بعرض كامل من الإعدادات
</ar>
<hu-HU>
• Az üzenetkártya gombjai (levél nyomva tartása a listában) kiválaszthatók és átrendezhetők; a „Továbbiak” már nem ismétli őket
• Az új levél értesítése magától eltűnik, ha a levelet számítógépen vagy másik alkalmazásban elolvasták
• A személy kártyája és a gyors válasz mutatja, ha egy Exchange-címzett távol van, és meddig
• Az alsó sáv lekerekített szigetként lebeg; a teljes szélesség a beállításokban állítható vissza
</hu-HU>
<vi>
• Có thể chọn và sắp xếp nút trên thẻ thư (nhấn giữ thư trong danh sách); mục Thêm không còn lặp lại chúng
• Thông báo thư mới tự biến mất khi thư đã được đọc trên máy tính hoặc ứng dụng khác
• Thẻ người liên hệ và trả lời nhanh cho biết người nhận Exchange đang vắng mặt, và đến khi nào
• Thanh dưới cùng nổi dạng đảo bo tròn; có thể đổi lại toàn chiều rộng trong Cài đặt
</vi>
<da-DK>
• Knapperne på beskedkortet (hold på en mail i listen) kan vælges og flyttes rundt; Mere gentager dem ikke længere
• Notifikationen om en mail forsvinder af sig selv, når mailen er læst på en computer eller i en anden app
• Personkortet og hurtigt svar viser, når en Exchange-modtager er fraværende – og til hvornår
• Bundbjælken svæver som en afrundet ø; fuld bredde kan vælges i indstillingerne
</da-DK>
<iw-IL>
• אפשר לבחור ולסדר את כפתורי כרטיס ההודעה (לחיצה ארוכה על הודעה ברשימה); „עוד“ כבר לא חוזר עליהם
• ההתראה על הודעה נעלמת מעצמה לאחר שההודעה נקראה במחשב או באפליקציה אחרת
• כרטיס איש הקשר והתשובה המהירה מראים שנמען Exchange נמצא מחוץ למשרד, ועד מתי
• הסרגל התחתון צף כאי מעוגל; אפשר להחזיר אותו לרוחב מלא בהגדרות
</iw-IL>
<id>
• Tombol kartu pesan (tekan lama email di daftar) bisa dipilih dan diatur ulang; Lainnya tak lagi mengulanginya
• Notifikasi email hilang sendiri setelah email dibaca di komputer atau aplikasi lain
• Kartu orang dan balasan cepat menunjukkan saat penerima Exchange sedang tidak di tempat, dan sampai kapan
• Bilah bawah melayang sebagai pulau membulat; kembali ke lebar penuh lewat Setelan
</id>
<es-ES>
• Elige y ordena los botones de la tarjeta del mensaje (mantén pulsado un mensaje de la lista); «Más» ya no los repite
• La notificación de un mensaje desaparece sola cuando se lee en un ordenador o en otra app
• La ficha de la persona y la respuesta rápida muestran cuándo un destinatario de Exchange está ausente y hasta cuándo
• La barra inferior flota como una isla redondeada; vuelve al ancho completo en Ajustes
</es-ES>
<it-IT>
• Scegli e riordina i pulsanti della scheda del messaggio (tieni premuto un messaggio nell’elenco); «Altro» non li ripete più
• La notifica di un messaggio scompare da sola quando viene letto su un computer o in un’altra app
• La scheda della persona e la risposta rapida mostrano quando un destinatario Exchange è assente, e fino a quando
• La barra inferiore fluttua come un’isola arrotondata; larghezza piena nelle Impostazioni
</it-IT>
<zh-CN>
• 可选择并排列邮件卡片按钮（在列表中长按邮件）；“更多”中不再重复这些按钮
• 邮件在电脑或其他应用中被阅读后，其通知会自动消失
• 联系人卡片和快速回复会显示 Exchange 收件人不在办公室，以及持续到何时
• 底部栏以圆角悬浮岛样式显示；可在设置中恢复为全宽
</zh-CN>
<ko-KR>
• 메일 카드 버튼(목록에서 메일 길게 누르기)을 고르고 순서를 바꿀 수 있으며, ‘더보기’에 더 이상 중복되지 않습니다
• 컴퓨터나 다른 앱에서 메일을 읽으면 해당 알림이 자동으로 사라집니다
• 인물 카드와 빠른 답장에서 Exchange 수신자의 부재 여부와 기간을 확인할 수 있습니다
• 하단 바가 둥근 섬 모양으로 떠 있으며, 설정에서 전체 너비로 되돌릴 수 있습니다
</ko-KR>
<nl-NL>
• Kies en orden de knoppen van de berichtkaart (bericht in de lijst vasthouden); ‘Meer’ herhaalt ze niet meer
• De melding van een bericht verdwijnt vanzelf zodra het op een computer of in een andere app is gelezen
• Personenkaart en snel antwoord tonen wanneer een Exchange-ontvanger afwezig is, en tot wanneer
• De onderste balk zweeft als afgerond eiland; volle breedte kan terug via Instellingen
</nl-NL>
<no-NO>
• Knappene på meldingskortet (hold på en e-post i listen) kan velges og flyttes; Mer gjentar dem ikke lenger
• Varselet om en e-post forsvinner av seg selv når e-posten er lest på en datamaskin eller i en annen app
• Personkortet og hurtigsvar viser når en Exchange-mottaker er borte – og til når
• Bunnlinjen svever som en avrundet øy; full bredde kan velges i innstillingene
</no-NO>
<pl-PL>
• Przyciski karty wiadomości (przytrzymanie wiadomości na liście) można wybrać i ułożyć; „Więcej” już ich nie powtarza
• Powiadomienie o wiadomości znika samo, gdy wiadomość zostanie przeczytana na komputerze lub w innej aplikacji
• Karta osoby i szybka odpowiedź pokazują, że adresat Exchange jest nieobecny – i do kiedy
• Dolny pasek unosi się jako zaokrąglona wyspa; pełną szerokość przywrócisz w ustawieniach
</pl-PL>
<pt-BR>
• Escolha e reordene os botões do cartão da mensagem (toque e segure uma mensagem na lista); Mais não os repete mais
• A notificação de uma mensagem some sozinha quando ela é lida no computador ou em outro app
• O cartão da pessoa e a resposta rápida mostram quando um destinatário do Exchange está ausente, e até quando
• A barra inferior flutua como uma ilha arredondada; volte à largura total nas Configurações
</pt-BR>
<ro>
• Butoanele cardului mesajului (țineți apăsat pe un mesaj din listă) pot fi alese și reordonate; „Mai multe” nu le mai repetă
• Notificarea unui mesaj dispare singură după ce mesajul este citit pe computer sau în altă aplicație
• Cardul persoanei și răspunsul rapid arată când un destinatar Exchange este absent și până când
• Bara de jos plutește ca o insulă rotunjită; lățimea completă se poate alege din setări
</ro>
<sk>
• Tlačidlá karty správy (podržanie správy v zozname) si môžete vybrať a zoradiť; Viac ich už neopakuje
• Upozornenie na správu samo zmizne, keď si správu prečítate na počítači alebo v inej aplikácii
• Karta osoby a rýchla odpoveď ukážu, že príjemca Exchange je mimo kancelárie, a dokedy
• Spodný panel pláva ako zaoblený ostrov; plnú šírku vrátite v nastaveniach
</sk>
<th>
• เลือกและจัดลำดับปุ่มของการ์ดอีเมลได้ (กดค้างที่อีเมลในรายการ) และ “เพิ่มเติม” ไม่แสดงปุ่มซ้ำอีก
• การแจ้งเตือนอีเมลจะหายไปเองเมื่ออ่านอีเมลนั้นบนคอมพิวเตอร์หรือในแอปอื่นแล้ว
• การ์ดบุคคลและการตอบกลับด่วนแสดงว่าผู้รับ Exchange ไม่อยู่ และไม่อยู่ถึงเมื่อใด
• แถบด้านล่างลอยเป็นเกาะขอบมน เปลี่ยนกลับเป็นเต็มความกว้างได้ในการตั้งค่า
</th>
<tr-TR>
• İleti kartı düğmeleri (listede bir iletiye basılı tutun) seçilip yeniden sıralanabilir; Diğer artık onları tekrarlamıyor
• Bir iletinin bildirimi, ileti bilgisayarda veya başka bir uygulamada okununca kendiliğinden kaybolur
• Kişi kartı ve hızlı yanıt, bir Exchange alıcısının izinde olduğunu ve ne zamana kadar olduğunu gösterir
• Alt çubuk yuvarlak köşeli bir ada gibi yüzer; tam genişliğe Ayarlar’dan dönebilirsiniz
</tr-TR>
<fi-FI>
• Viestikortin painikkeet (pidä viestiä painettuna luettelossa) voi valita ja järjestää; Lisää ei enää toista niitä
• Viestin ilmoitus katoaa itsestään, kun viesti on luettu tietokoneella tai toisessa sovelluksessa
• Henkilökortti ja pikavastaus näyttävät, milloin Exchange-vastaanottaja on poissa ja mihin asti
• Alapalkki leijuu pyöristettynä saarekkeena; täyden leveyden saa takaisin asetuksista
</fi-FI>
<hi-IN>
• संदेश कार्ड के बटन (सूची में मेल को देर तक दबाएँ) चुने और क्रम बदले जा सकते हैं; “और” में अब वे दोहराए नहीं जाते
• कंप्यूटर या किसी दूसरे ऐप में मेल पढ़ लेने पर उसकी सूचना अपने आप हट जाती है
• व्यक्ति कार्ड और त्वरित जवाब दिखाते हैं कि Exchange प्राप्तकर्ता कार्यालय से बाहर है, और कब तक
• नीचे की पट्टी गोल किनारों वाले द्वीप की तरह तैरती है; सेटिंग्स में पूरी चौड़ाई पर लौट सकते हैं
</hi-IN>
<cs-CZ>
• Tlačítka karty zprávy (podržení zprávy v seznamu) si můžete vybrat a seřadit; Více je už neopakuje
• Oznámení o zprávě samo zmizí, jakmile si zprávu přečtete na počítači nebo v jiné aplikaci
• Karta osoby a rychlá odpověď ukážou, že příjemce Exchange je mimo kancelář, a do kdy
• Spodní panel se vznáší jako zaoblený ostrov; plnou šířku vrátíte v nastavení
</cs-CZ>
<sv-SE>
• Knapparna på meddelandekortet (håll på ett mejl i listan) kan väljas och ordnas om; Mer upprepar dem inte längre
• Aviseringen om ett mejl försvinner av sig själv när mejlet har lästs på en dator eller i en annan app
• Personkortet och snabbsvar visar när en Exchange-mottagare är borta – och till när
• Bottenfältet svävar som en rundad ö; full bredd går att välja i inställningarna
</sv-SE>
<ja-JP>
• メールカードのボタン（一覧でメールを長押し）を選んで並べ替えられます。「その他」にボタンが重複しなくなりました
• パソコンや他のアプリでメールを読むと、その通知は自動で消えます
• 人物カードとクイック返信で、Exchange の宛先が不在かどうかと、いつまで不在かが分かります
• 下部バーは角の丸い島のように浮かびます。設定で全幅に戻せます
</ja-JP>
```

## App Store — iPhone, iPad и Mac (ru, en, de, fr), после 2.7.19

Пятый пункт (Mac) — только если проверка на шлюзе пройдёт
(`OWNER_STEPS_2.7.20.md`, проверка 8).

```
<ru-RU>
• Кнопки карточки письма (удержание письма в списке) можно выбрать и переставить, а в «Ещё» они больше не повторяются
• Уведомление о письме снимается само, когда письмо прочитано на компьютере или в другой программе
• В карточке человека и при ответе видно, что адресат Exchange в отпуске, — и до какого числа
• Нижняя панель на iPhone — «островом», со скруглением и полями; вернуть во всю ширину можно в настройках
• Mac: в режиме «Совместимость со шлюзом» запросы к Exchange идут через сетевой стек macOS — для шлюзов, которые отвечали ошибкой 403
• Цвет, выбранный в редакторе подписи, сохраняется в письме
</ru-RU>
<en-US>
• Choose and reorder the message card buttons (hold a message in the list); More no longer repeats them
• A new-mail notification goes away by itself once the message is read on a computer or in another app
• The person card and quick reply show when an Exchange recipient is away, and until when
• On iPhone the bottom bar floats as a rounded island; switch back to full width in Settings
• Mac: in Gateway compatibility mode, Exchange requests go through the macOS network stack — for gateways that answered with error 403
• The signature keeps the color chosen in its editor
</en-US>
<de-DE>
• Schaltflächen der Nachrichtenkarte (E-Mail in der Liste gedrückt halten) lassen sich auswählen und ordnen; „Mehr“ wiederholt sie nicht
• Die Mitteilung zu einer E-Mail verschwindet von selbst, sobald sie am Computer oder in einer anderen App gelesen wurde
• Personenkarte und Schnellantwort zeigen, wenn ein Exchange-Empfänger abwesend ist – und bis wann
• Auf dem iPhone schwebt die untere Leiste als abgerundete Insel; volle Breite lässt sich in den Einstellungen wiederherstellen
• Mac: Im Modus „Gateway-Kompatibilität“ laufen Exchange-Anfragen über den Netzwerk-Stack von macOS – für Gateways, die mit Fehler 403 antworteten
• Die Signatur behält die in ihrem Editor gewählte Farbe
</de-DE>
<fr-FR>
• Choisissez et réordonnez les boutons de la fiche du message (appui long dans la liste) ; « Plus » ne les répète plus
• La notification d’un message disparaît d’elle-même dès qu’il est lu sur un ordinateur ou dans une autre app
• La fiche de la personne et la réponse rapide indiquent qu’un destinataire Exchange est absent, et jusqu’à quand
• Sur iPhone, la barre du bas flotte en îlot arrondi ; la pleine largeur se rétablit dans les réglages
• Mac : en mode « Compatibilité passerelle », les requêtes Exchange passent par la pile réseau de macOS — pour les passerelles qui répondaient par l’erreur 403
• La signature conserve la couleur choisie dans son éditeur
</fr-FR>
```
