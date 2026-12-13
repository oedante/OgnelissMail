# «Что нового» — 2.7.19 (191), после 2.7.17 (189)

> **Тег `v2.7.19` стоит на `e650f879` (PR #209, 08.12).** В 2.7.19 (191)
> вошли пункты до раздела 4.23 HANDOFF; тексты магазинов, как они были при
> теге, — `git show v2.7.19:docs/release/STORE_NOTES_2.7.19.md`. Пункты с
> 12.12 ниже (разделы 4.24–4.32) входят в 2.7.20 (192) —
> `STORE_NOTES_2.7.20.md` («после 2.7.19»).

Версию 2.7.19 владелец попросил 08.12.2026 после внутреннего теста 2.7.18
(190) в Google Play («И подними версию до 2.7.19»; номер сборки 190 Google
Play второй раз не примет). 2.7.18 к пользователям не выходила: 2.7.19 —
всё из неё и окно письма на Android по умолчанию (владелец 08.12:
«Включаем по умолчанию для андроид, но размещаем настройку в "Открытое
письмо"», PR #208). Шаги владельца — `OWNER_STEPS_2.7.19.md`. Что и почему
— `docs/HANDOFF.md`, разделы 4.21–4.32. Схема базы — 31; библиотеки,
серверы, код Swift, `Info.plist` и файлы Xcode с 2.7.17 не менялись; Kotlin
и `AndroidManifest.xml` — новая активность окна письма (`ComposeActivity`,
не экспортируется, новых разрешений нет). Новые строки интерфейса — семь
(«Свернуть», «Свёрнутые письма», «Вернуться к письму», пояснения и
пояснение настройки окна на Android), 11 строк настройки «Кнопки карточки
письма» (12.12), три вопроса справки и три строки подсказок об отсутствии
адресата (13.12), две строки выключателя «Панель островом» (13.12), на 27
языках.

**Какие тексты брать.** Тексты ниже — «после 2.7.17» (тег `v2.7.17` стоит).
Если 2.7.17 к пользователям не выходила — сложить с
`STORE_NOTES_2.7.17.md` (у Google Play предел 500 знаков на язык: тогда
пункты 2.7.17 сократить).

## Сделано в 2.7.19 (вместе с 2.7.18 — она к пользователям не выходила)

- **Свернуть письмо** (просьба пользователя: «как в почте Samsung —
  переключиться назад на список писем и не потерять окно редактирования»).
  Стрелка вниз вверху письма или «Назад» сворачивает начатое письмо: оно
  сохраняется в «Черновиках», а на кнопке «Написать» появляется число
  свёрнутых писем. Нажатие — «вернуться к …» или новое письмо; на экране
  открытого письма — кнопка «Вернуться к письму». Ответ возвращается с
  цитатой под текстом, как был. Список свёрнутых переживает перезапуск
  приложения; отправленные или удалённые (в том числе на другом устройстве)
  из него пропадают сами. Крестик — закрыть с вопросом, как раньше (в
  вопросе теперь есть и «Свернуть»).
- **Письмо в отдельном окне на Android** (включено по умолчанию — владелец
  08.12 после внутреннего теста: «Включаем по умолчанию для андроид, но
  размещаем настройку в "Открытое письмо"»; выключить — «Настройки → Почта →
  Открытое письмо → Письма — в отдельном окне»). Новое письмо, ответ и
  пересылка открываются отдельным окном: оно видно в «Недавних», его можно
  поставить рядом со списком на разделённом экране или открыть во
  всплывающем окне. «Назад» и стрелка вниз прячут окно за список, письмо
  сохраняется в «Черновиках»; вернуться — кнопкой «Написать», «Вернуться к
  письму» или через «Недавние». Тем, кто выключил окно, — «Свернуть письмо»
  внутри приложения, как на iPhone. На Windows и Mac окно по-прежнему
  выключено по умолчанию («Написание и подписи»). В Google Play — первый
  пункт (вместо «Свернуть письмо»: на Android по умолчанию работает окно); в
  App Store — без изменений.
- **Размер шрифта подписи.** Размер, выбранный в редакторе подписи (например,
  10), сохраняется и в письме — раньше подпись вставлялась размером текста
  письма (11). Редактор подписи показывает её шрифтом и размером писем
  ящика — как она будет выглядеть в письме. Чужое оформление подписей из
  Outlook и Gmail (шрифт, цвет, размер в пикселях) по-прежнему убирается.
- **Выбор писем проведением пальца.** Удержать портрет отправителя и вести
  палец — снова отмечает письма подряд (не работало с 1.10.5: строка письма
  перестраивалась посреди жеста). В режиме выбора проведение по флажкам
  отмечает или снимает письма подряд, а не прокручивает ленту; «потянуть —
  обновить» в режиме выбора не срабатывает. Лента у края катится сама, только
  если палец повели к краю. Сняли проведением все отметки — выбор закрывается.
  Дополнение 12.12 (отзыв пользователя после внутреннего теста: «Выделить
  более 30 писем не даёт, плюс залипает на вечную прокрутку вниз»):
  проведение отмечает и письма, подгруженные по ходу прокрутки, а лента
  перестаёт катиться, как только палец отпущен — даже если строка, с которой
  начали, уже ушла с экрана (раздел 4.24 HANDOFF). Тексты для магазинов это
  уже покрывают («снова работает»), менять их не нужно.
- **Кнопки карточки письма** (12.12, отзыв пользователя: «Порядок изменить
  и/или отключить ненужные (много места занимают)»; владелец: «Оптимизирует
  значки и дадим возможность пользователям настроить значки»). В «Ещё»
  карточки, которая открывается удержанием письма, больше нет кнопок, уже
  стоящих под карточкой (было 21 кнопка, 5 из них повторялись; теперь 15),
  кнопки в «Ещё» стоят плотнее, подписи не рвутся посреди слова. «Настройки →
  Список писем → Кнопки карточки письма» (или «Настроить кнопки» внизу «Ещё»):
  до пяти кнопок под карточкой — выбрать, убрать, переставить; ненужное в
  «Ещё» — выключить; «Вернуть как было». По умолчанию кнопки под карточкой
  прежние (раздел 4.25 HANDOFF). В текстах для магазинов — четвёртый пункт.
- **Уведомление о прочитанном на другом устройстве** (12.12, владелец:
  «Если письмо прочитано на компьютере, а не в приложении, то уведомление о
  новом письме сохраняется. Можно ли его убирать…?»). Письмо прочитали или
  удалили на компьютере, в веб-почте или другой программе — уведомление о нём
  снимается само. Android и Mac — через несколько секунд, в фоне; iPhone —
  когда приложение обновит почту (при открытии или фоновом обновлении).
  Обычный IMAP без NOTIFY теперь тоже сообщает приложению об изменении
  отметок (раздел 4.26 HANDOFF). В тексты Google Play не вошло: они у
  предела 500 знаков; в «Кратко» — последней фразой, в App Store — пятым
  пунктом.
- **Цвет подписи** (12.12, жалоба пользователя: красная подпись приходила
  то красной, то чёрной — «каждый раз по разному почему так?»). Цвет,
  выбранный в редакторе подписи, теперь сохраняется и в письмах из
  редактора, и в быстром ответе; серый, чёрный и белый — как у текста
  письма, как раньше (раздел 4.27 HANDOFF). Тексты для магазинов не
  менялись: про подпись в них уже есть пункт о размере шрифта.
- **Меньше подтормаживаний после запуска и после долгого простоя** (12.12,
  отзыв владельца с журналом). Невидимые окна браузера для быстрого
  открытия писем готовятся, когда экран не трогают и ничего не движется, а
  не сразу при открытии приложения; на Android больше не готовится окно
  редактора, которое там не используется (письмо открывается отдельным
  окном); лента не перестраивается, когда синхронизация не изменила её
  письма. В журнале — итог первых 10 с после запуска и возврата (раздел
  4.29 HANDOFF). Тексты для магазинов не менялись.
- **Автоответ адресата Exchange заранее** (13.12, вопрос владельца: «Можно
  ли заранее прочитать автоответ пользователя в Exchange, как в контактах
  Outlook?»). Текст автоответа адресата («в отпуске до …») был виден в
  редакторе письма и раньше; теперь — и в карточке человека (в контактах
  тоже), и над строкой «Ответить…», когда начали отвечать, и с датой конца
  автоответа («автоответ до 20 дек.»). У ящика только с ActiveSync, где
  сервер не отдаёт чужой автоответ, — «нет на месте до … (по календарю)»
  (раздел 4.30 HANDOFF). В тексты Google Play не вошло (у предела 500
  знаков); в «Кратко» — последней фразой.
- **Цвет категорий в Outlook** (13.12, владелец: «Категории в оутлук
  переносятся без цвета»). Новая категория, поставленная письму в
  приложении, сама попадает в список категорий Outlook с тем же цветом —
  раньше только после ручного выбора цвета. У ящика ActiveSync список
  категорий Outlook теперь тоже читается и пишется — через EWS того же
  сервера, если он открыт (раздел 4.31 HANDOFF). Тексты для магазинов не
  менялись: цвет категорий в Outlook в них уже обещан с 2.7.5.
- **Нижняя панель «островом»** (13.12, владелец: «Можно попробовать
  сделать нижнюю панель не от края до края, а островом»; «то что за
  панелью видно по краям»). На телефоне нижняя панель — скруглённая, с
  полями по бокам и снизу; лента идёт под ней и видна по краям, а последнее
  письмо прокручивается выше панели — ничего не прячется. Вернуть панель во
  всю ширину — «Настройки →
  Общие → Нижняя панель → Панель островом» (раздел 4.32 HANDOFF). В тексты
  Google Play не вошло (у предела 500 знаков); в «Кратко» — последней
  фразой.

## Кратко (RU / EN), после 2.7.17

**RU.** На Android новое письмо, ответ и пересылка открываются отдельным
окном, которое можно поставить рядом со списком. На iPhone, iPad и Mac
начатое письмо можно свернуть и вернуться к нему кнопкой «Написать».
Подпись сохраняет размер шрифта, выбранный в её редакторе. Выбор
нескольких писем проведением пальца снова работает и не путается с
прокруткой и обновлением списка. Кнопки карточки письма можно выбрать и
переставить, а в «Ещё» они больше не повторяются. Уведомление о письме,
прочитанном на компьютере или в другой программе, снимается само. В
карточке человека и при ответе видно, что адресат Exchange в отпуске, — и
до какого числа. Нижняя панель на телефоне — «островом», со скруглением и
полями (вернуть во всю ширину — в настройках).

**EN.** On Android, new messages, replies and forwards open in a separate
window you can put next to the list. On iPhone, iPad and Mac, minimize a
message you’re writing and return to it from the Compose button. The signature keeps the font size chosen in its editor. Selecting
several messages by sliding a finger works again and no longer gets confused
with scrolling or pull-to-refresh. Choose and reorder the message card
buttons; More no longer repeats them. A notification goes away by itself
once the message is read on a computer or in another app. The person card
and quick reply show when an Exchange recipient is away, and until when.
On phones the bottom bar floats as a rounded island (switch back to full
width in Settings).

## Google Play — короткий текст (27 языков), после 2.7.17

Первый пункт — письмо в отдельном окне (на Android включено по умолчанию,
08.12); четвёртый — кнопки карточки письма (12.12). Чтобы он поместился,
третий пункт везде без пояснения, как выбирать, а первый там, где иначе
больше 500 знаков, — без «„Назад“ прячет окно, „Написать“ возвращает».
Все 27 текстов — до 500 знаков.

```
<ru-RU>
• Новое письмо, ответ и пересылка открываются отдельным окном — его можно поставить рядом со списком
• Подпись вставляется в письмо с размером шрифта, выбранным в её редакторе, а не размером текста письма
• Выбор нескольких писем проведением пальца снова работает и не путается с прокруткой и обновлением списка
• Кнопки карточки письма (удержание письма в списке) можно выбрать и переставить, а в «Ещё» они больше не повторяются
</ru-RU>
<en-US>
• New messages, replies and forwards open in a separate window you can put next to the list; Back or the down arrow tucks it away, and the Compose button brings it back
• The signature is inserted with the font size chosen in its editor, not the size of the message text
• Selecting several messages by sliding a finger works again and no longer gets confused with scrolling or pull-to-refresh
• Choose and reorder the message card buttons (hold a message in the list); More no longer repeats them
</en-US>
<de-DE>
• Neue Nachrichten, Antworten und Weiterleitungen öffnen sich in einem eigenen Fenster, das neben die Liste passt
• Die Signatur wird in der Schriftgröße eingefügt, die in ihrem Editor gewählt ist, nicht in der Größe des Nachrichtentexts
• Mehrere E-Mails durch Ziehen mit dem Finger auswählen funktioniert wieder und wird nicht mehr mit Scrollen oder Aktualisieren verwechselt
• Schaltflächen der Nachrichtenkarte (E-Mail gedrückt halten) lassen sich wählen und ordnen; „Mehr“ wiederholt sie nicht
</de-DE>
<fr-FR>
• Nouveaux messages, réponses et transferts s’ouvrent dans une fenêtre séparée, à placer à côté de la liste
• La signature est insérée avec la taille de police choisie dans son éditeur, et non celle du texte du message
• La sélection de plusieurs messages en glissant le doigt fonctionne de nouveau et ne se confond plus avec le défilement ou l’actualisation
• Choisissez et réordonnez les boutons de la fiche du message (appui long dans la liste) ; « Plus » ne les répète plus
</fr-FR>
<ar>
• تُفتح الرسائل الجديدة والردود وإعادة التوجيه في نافذة منفصلة يمكن وضعها بجانب القائمة؛ «رجوع» أو السهم للأسفل يخفيها، وزر «إنشاء» يعيدها
• يُدرج التوقيع بحجم الخط المحدد في محرره، وليس بحجم نص الرسالة
• عاد تحديد عدة رسائل بسحب الإصبع للعمل ولم يعد يختلط بالتمرير أو التحديث
• يمكن اختيار أزرار بطاقة الرسالة (الضغط المطوّل على رسالة في القائمة) وترتيبها، ولم تعد تتكرر في «المزيد»
</ar>
<hu-HU>
• Az új levél, a válasz és a továbbítás külön ablakban nyílik, amely a lista mellé tehető
• Az aláírás a szerkesztőjében választott betűmérettel kerül a levélbe, nem a levélszöveg méretével
• Ismét működik több levél kijelölése az ujj húzásával, és már nem keveredik a görgetéssel vagy a frissítéssel
• Az üzenetkártya gombjai (levél nyomva tartása a listában) kiválaszthatók és átrendezhetők; a „Továbbiak” már nem ismétli őket
</hu-HU>
<vi>
• Thư mới, thư trả lời và chuyển tiếp mở trong cửa sổ riêng, có thể đặt cạnh danh sách; Quay lại hoặc mũi tên xuống ẩn cửa sổ, nút Soạn thư đưa bạn trở lại
• Chữ ký được chèn với cỡ chữ đã chọn trong trình soạn chữ ký, không theo cỡ chữ của nội dung thư
• Chọn nhiều thư bằng cách vuốt ngón tay đã hoạt động trở lại và không còn bị nhầm với cuộn hay làm mới danh sách
• Có thể chọn và sắp xếp nút trên thẻ thư (nhấn giữ thư trong danh sách); mục Thêm không còn lặp lại chúng
</vi>
<da-DK>
• Nye mails, svar og videresendelser åbner i et separat vindue, der kan stå ved siden af listen
• Signaturen indsættes i den skriftstørrelse, der er valgt i dens editor, ikke i beskedtekstens størrelse
• Valg af flere beskeder ved at trække fingeren virker igen og forveksles ikke længere med rulning eller opdatering
• Knapperne på beskedkortet (hold på en mail i listen) kan vælges og flyttes rundt; Mere gentager dem ikke længere
</da-DK>
<iw-IL>
• הודעה חדשה, תשובה והעברה נפתחות בחלון נפרד שאפשר להציב ליד הרשימה; „חזרה“ או החץ למטה מסתירים אותו, והכפתור „כתיבה“ מחזיר אליו
• החתימה מוכנסת בגודל הגופן שנבחר בעורך שלה, ולא בגודל טקסט ההודעה
• בחירת כמה הודעות בהחלקת אצבע עובדת שוב ולא מתבלבלת עוד עם גלילה או רענון
• אפשר לבחור ולסדר את כפתורי כרטיס ההודעה (לחיצה ארוכה על הודעה ברשימה); „עוד“ כבר לא חוזר עליהם
</iw-IL>
<id>
• Email baru, balasan, dan penerusan terbuka di jendela terpisah yang bisa diletakkan di samping daftar
• Tanda tangan disisipkan dengan ukuran huruf yang dipilih di editornya, bukan ukuran teks email
• Memilih beberapa email dengan menggeser jari kembali berfungsi dan tak lagi tertukar dengan menggulir atau memuat ulang
• Tombol kartu pesan (tekan lama email di daftar) bisa dipilih dan diatur ulang; Lainnya tak lagi mengulanginya
</id>
<es-ES>
• Los mensajes nuevos, respuestas y reenvíos se abren en una ventana aparte que puedes poner junto a la lista
• La firma se inserta con el tamaño de letra elegido en su editor, no con el del texto del mensaje
• Seleccionar varios mensajes deslizando el dedo vuelve a funcionar y ya no se confunde con desplazar o actualizar
• Elige y ordena los botones de la tarjeta del mensaje (mantén pulsado un mensaje de la lista); «Más» ya no los repite
</es-ES>
<it-IT>
• Nuovi messaggi, risposte e inoltri si aprono in una finestra separata da affiancare all’elenco
• La firma viene inserita con la dimensione del carattere scelta nel suo editor, non con quella del testo del messaggio
• La selezione di più messaggi trascinando il dito funziona di nuovo e non si confonde più con lo scorrimento o l’aggiornamento
• Scegli e riordina i pulsanti della scheda del messaggio (tieni premuto un messaggio nell’elenco); «Altro» non li ripete più
</it-IT>
<zh-CN>
• 新邮件、回复和转发在单独窗口中打开，可放在列表旁边；按返回或向下箭头隐藏窗口，点“写邮件”按钮即可回到邮件
• 签名插入邮件时使用签名编辑器中选择的字号，而不是邮件正文的字号
• 滑动手指多选邮件恢复正常，不再与滚动或下拉刷新冲突
• 可选择并排列邮件卡片按钮（在列表中长按邮件）；“更多”中不再重复这些按钮
</zh-CN>
<ko-KR>
• 새 메일, 답장, 전달이 목록 옆에 둘 수 있는 별도 창에서 열립니다. 뒤로 또는 아래 화살표로 창을 숨기고 ‘쓰기’ 버튼으로 돌아갈 수 있습니다
• 서명이 메일 본문 크기가 아니라 서명 편집기에서 고른 글자 크기로 삽입됩니다
• 손가락으로 밀어 여러 메일을 선택하는 기능이 다시 작동하며 스크롤이나 새로 고침과 헷갈리지 않습니다
• 메일 카드 버튼(목록에서 메일 길게 누르기)을 고르고 순서를 바꿀 수 있으며, ‘더보기’에 더 이상 중복되지 않습니다
</ko-KR>
<nl-NL>
• Nieuwe berichten, antwoorden en doorgestuurde berichten openen in een apart venster dat naast de lijst kan staan
• De handtekening wordt ingevoegd in de lettergrootte die in de editor ervan is gekozen, niet in die van de berichttekst
• Meerdere berichten selecteren door met je vinger te vegen werkt weer en wordt niet meer verward met scrollen of vernieuwen
• Kies en orden de knoppen van de berichtkaart (bericht in de lijst vasthouden); ‘Meer’ herhaalt ze niet meer
</nl-NL>
<no-NO>
• Nye e-poster, svar og videresendinger åpnes i et eget vindu som kan stå ved siden av listen
• Signaturen settes inn med skriftstørrelsen som er valgt i redigeringsprogrammet for den, ikke størrelsen på meldingsteksten
• Å velge flere meldinger ved å dra fingeren virker igjen og forveksles ikke lenger med rulling eller oppdatering
• Knappene på meldingskortet (hold på en e-post i listen) kan velges og flyttes; Mer gjentar dem ikke lenger
</no-NO>
<pl-PL>
• Nowe wiadomości, odpowiedzi i przekazania otwierają się w osobnym oknie, które można ustawić obok listy
• Podpis jest wstawiany czcionką o rozmiarze wybranym w jego edytorze, a nie rozmiarem tekstu wiadomości
• Zaznaczanie kilku wiadomości przesunięciem palca znów działa i nie myli się już z przewijaniem ani odświeżaniem
• Przyciski karty wiadomości (przytrzymanie wiadomości na liście) można wybrać i ułożyć; „Więcej” już ich nie powtarza
</pl-PL>
<pt-BR>
• Novas mensagens, respostas e encaminhamentos abrem em uma janela separada, que pode ficar ao lado da lista
• A assinatura é inserida com o tamanho de fonte escolhido no editor dela, e não com o do texto da mensagem
• Selecionar várias mensagens deslizando o dedo voltou a funcionar e não se confunde mais com rolar ou atualizar
• Escolha e reordene os botões do cartão da mensagem (toque e segure uma mensagem na lista); Mais não os repete mais
</pt-BR>
<ro>
• Mesajele noi, răspunsurile și redirecționările se deschid într-o fereastră separată, care poate sta lângă listă
• Semnătura se inserează cu dimensiunea fontului aleasă în editorul ei, nu cu cea a textului mesajului
• Selectarea mai multor mesaje prin glisarea degetului funcționează din nou și nu se mai confundă cu derularea sau actualizarea
• Butoanele cardului mesajului (țineți apăsat pe un mesaj din listă) pot fi alese și reordonate; „Mai multe” nu le mai repetă
</ro>
<sk>
• Nové správy, odpovede a preposlania sa otvárajú v samostatnom okne, ktoré môže byť vedľa zoznamu; Späť alebo šípka nadol ho skryje a tlačidlo Napísať ho vráti
• Podpis sa vkladá veľkosťou písma zvolenou v jeho editore, nie veľkosťou textu správy
• Výber viacerých správ potiahnutím prsta opäť funguje a už sa nepletie s posúvaním ani obnovovaním
• Tlačidlá karty správy (podržanie správy v zozname) si môžete vybrať a zoradiť; Viac ich už neopakuje
</sk>
<th>
• อีเมลใหม่ การตอบกลับ และการส่งต่อเปิดในหน้าต่างแยกที่วางไว้ข้างรายการได้ ปุ่มกลับหรือลูกศรลงจะซ่อนหน้าต่าง และปุ่ม “เขียน” จะพากลับมา
• ลายเซ็นจะถูกแทรกด้วยขนาดตัวอักษรที่เลือกไว้ในตัวแก้ไขลายเซ็น ไม่ใช่ขนาดตัวอักษรของเนื้อความอีเมล
• การเลือกหลายอีเมลโดยลากนิ้วกลับมาใช้งานได้และไม่สับสนกับการเลื่อนหรือรีเฟรชอีก
• เลือกและจัดลำดับปุ่มของการ์ดอีเมลได้ (กดค้างที่อีเมลในรายการ) และ “เพิ่มเติม” ไม่แสดงปุ่มซ้ำอีก
</th>
<tr-TR>
• Yeni ileti, yanıt ve iletmeler listenin yanına koyabileceğiniz ayrı bir pencerede açılır; Geri veya aşağı ok pencereyi gizler, “Yeni ileti” düğmesi geri getirir
• İmza, mesaj metninin boyutuyla değil, imza düzenleyicisinde seçilen yazı tipi boyutuyla eklenir
• Parmağınızı kaydırarak birden çok e-posta seçmek yeniden çalışıyor ve artık kaydırma veya yenileme ile karışmıyor
• İleti kartı düğmeleri (listede bir iletiye basılı tutun) seçilip yeniden sıralanabilir; Diğer artık onları tekrarlamıyor
</tr-TR>
<fi-FI>
• Uudet viestit, vastaukset ja edelleenlähetykset avautuvat erilliseen ikkunaan, jonka voi sijoittaa luettelon viereen; Takaisin tai alanuoli piilottaa sen, Kirjoita-painike tuo sen takaisin
• Allekirjoitus lisätään sen editorissa valitulla fonttikoolla, ei viestitekstin koolla
• Useiden viestien valinta sormella vetämällä toimii taas eikä enää sekoitu vieritykseen tai päivitykseen
• Viestikortin painikkeet (pidä viestiä painettuna luettelossa) voi valita ja järjestää; Lisää ei enää toista niitä
</fi-FI>
<hi-IN>
• नया ईमेल, जवाब और फ़ॉरवर्ड अलग विंडो में खुलते हैं, जिसे सूची के बगल में रखा जा सकता है; वापस या नीचे वाला तीर उसे छिपा देता है, “लिखें” बटन उसे वापस लाता है
• हस्ताक्षर अब संदेश के टेक्स्ट के आकार में नहीं, बल्कि उसके एडिटर में चुने गए फ़ॉन्ट आकार में जोड़ा जाता है
• उंगली खिसकाकर कई मेल चुनना फिर से काम करता है और अब स्क्रॉल या रीफ़्रेश से नहीं उलझता
• संदेश कार्ड के बटन (सूची में मेल को देर तक दबाएँ) चुने और क्रम बदले जा सकते हैं; “और” में अब वे दोहराए नहीं जाते
</hi-IN>
<cs-CZ>
• Nové zprávy, odpovědi a přeposlání se otevírají v samostatném okně, které může být vedle seznamu; Zpět nebo šipka dolů ho schová a tlačítko Napsat ho vrátí
• Podpis se vkládá velikostí písma zvolenou v jeho editoru, ne velikostí textu zprávy
• Výběr více zpráv tažením prstu opět funguje a už se neplete s posouváním ani obnovováním
• Tlačítka karty zprávy (podržení zprávy v seznamu) si můžete vybrat a seřadit; Více je už neopakuje
</cs-CZ>
<sv-SE>
• Nya mejl, svar och vidarebefordringar öppnas i ett eget fönster som kan stå bredvid listan
• Signaturen infogas med den teckenstorlek som valts i dess redigerare, inte med meddelandetextens storlek
• Att markera flera meddelanden genom att dra med fingret fungerar igen och förväxlas inte längre med rullning eller uppdatering
• Knapparna på meddelandekortet (håll på ett mejl i listan) kan väljas och ordnas om; Mer upprepar dem inte längre
</sv-SE>
<ja-JP>
• 新規メール、返信、転送は一覧の横に並べられる別ウィンドウで開きます。戻るまたは下向き矢印で隠し、「作成」ボタンで戻れます
• 署名は、メール本文の文字サイズではなく、署名エディタで選んだ文字サイズで挿入されます
• 指でなぞって複数のメールを選択する操作が再び使えるようになり、スクロールや更新と混同されなくなりました
• メールカードのボタン（一覧でメールを長押し）を選んで並べ替えられます。「その他」にボタンが重複しなくなりました
</ja-JP>
```

## App Store — iPhone, iPad и Mac (ru, en, de, fr), после 2.7.17

```
<ru-RU>
• Начатое письмо можно свернуть стрелкой вниз и вернуться к нему кнопкой «Написать» — на ней число свёрнутых писем
• Подпись вставляется в письмо с размером шрифта, выбранным в её редакторе, а не размером текста письма
• Выбор нескольких писем проведением снова работает и не путается с прокруткой и обновлением списка: удержите портрет отправителя и ведите или ведите по флажкам
• Кнопки карточки письма (удержание письма в списке) можно выбрать и переставить, а в «Ещё» они больше не повторяются
• Уведомление о письме снимается само, когда письмо прочитано на компьютере или в другой программе
</ru-RU>
<en-US>
• Minimize a message you’re writing with the down arrow and return to it from the Compose button, which shows how many are minimized
• The signature is inserted with the font size chosen in its editor, not the size of the message text
• Selecting several messages by dragging works again and no longer gets confused with scrolling or pull-to-refresh: hold a sender picture and drag, or drag along the checkboxes
• Choose and reorder the message card buttons (hold a message in the list); More no longer repeats them
• A new-mail notification goes away by itself once the message is read on a computer or in another app
</en-US>
<de-DE>
• Angefangene Nachrichten lassen sich mit dem Pfeil nach unten minimieren – zurück geht es über „Verfassen“, dort steht ihre Anzahl
• Die Signatur wird in der Schriftgröße eingefügt, die in ihrem Editor gewählt ist, nicht in der Größe des Nachrichtentexts
• Mehrere E-Mails durch Ziehen auswählen funktioniert wieder und wird nicht mehr mit Scrollen oder Aktualisieren verwechselt: Absenderbild gedrückt halten und ziehen oder über die Kontrollkästchen ziehen
• Schaltflächen der Nachrichtenkarte (E-Mail in der Liste gedrückt halten) lassen sich auswählen und ordnen; „Mehr“ wiederholt sie nicht
• Die Mitteilung zu einer E-Mail verschwindet von selbst, sobald sie am Computer oder in einer anderen App gelesen wurde
</de-DE>
<fr-FR>
• Réduisez un message en cours avec la flèche vers le bas et reprenez-le depuis « Nouveau message », qui indique leur nombre
• La signature est insérée avec la taille de police choisie dans son éditeur, et non celle du texte du message
• La sélection de plusieurs messages en faisant glisser fonctionne de nouveau et ne se confond plus avec le défilement ou l’actualisation : maintenez la photo de l’expéditeur et faites glisser, ou glissez le long des cases
• Choisissez et réordonnez les boutons de la fiche du message (appui long dans la liste) ; « Plus » ne les répète plus
• La notification d’un message disparaît d’elle-même dès qu’il est lu sur un ordinateur ou dans une autre app
</fr-FR>
```
