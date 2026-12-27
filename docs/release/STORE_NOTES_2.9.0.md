# «Что нового» — 2.9.0 (198)

Номер версии — «Да, поднимай версию» владельца 27.12.2026. В 2.9.0 — всё,
что слито после тега `v2.8.1`: PR #255–#260, HANDOFF 4.59–4.66. Шаги
владельца — `OWNER_STEPS_2.9.0.md`.

Тексты — «после 2.8.1». Если в магазине версия старше, добавьте первые
строки из `STORE_NOTES_2.8.1.md` (раздел Б — после 2.7.22), следя за
пределом Google Play в 500 знаков.

## Google Play — 27 языков, после 2.8.1

Девять пунктов; все тексты — до 500 знаков. Названия — как в приложении
(`checkMessageTitle`, `accSectionSync`, `accSending`, `actionsMore`). Поиск
по настройкам обычными словами обещан только в русском и английском: других
языков в `settings_keywords.dart` нет.

```
<ru-RU>
• Exchange: ответ на приглашение на встречу — прямо в письме
• Новые папки Exchange обновляются сразу
• Письма попадают в «Корзину» и «Спам» прочитанными
• «Ещё» в письме: сначала частые действия
• Настройки ящика: «Получение» и «Отправка» отдельно, поиск обычными словами
• Перед отправкой — одно окно «Проверьте письмо»
• Флажок со своей датой и временем
• Шрифт телефона или свой файл TTF / OTF
• Единый вид экранов: меню, выбор времени, поля и значки
</ru-RU>
<en-US>
• Exchange: reply to meeting invitations right in the message
• New Exchange folders sync at once
• Messages go to Trash and Junk marked as read
• “More” in a message: common actions first
• Mailbox settings split into Receiving and Sending; search in plain words
• One “Check your message” window before sending
• Flag with your own date and time
• Your phone’s font or your own TTF / OTF file
• One consistent look: menus, time pickers, fields and icons
</en-US>
<de-DE>
• Exchange: Besprechungseinladungen direkt in der Nachricht beantworten
• Neue Exchange-Ordner werden sofort aktualisiert
• Nachrichten landen als gelesen im Papierkorb und im Junk-Ordner
• „Mehr“ in der Nachricht: häufige Aktionen zuerst
• Postfach-Einstellungen: „Empfang“ und „Senden“ getrennt
• Vor dem Senden ein Fenster: „Nachricht prüfen“
• Kennzeichnung mit eigenem Datum und eigener Uhrzeit
• Schrift des Telefons oder eigene TTF-/OTF-Datei
• Einheitliches Aussehen aller Bildschirme
</de-DE>
<fr-FR>
• Exchange : répondez aux invitations à une réunion dans le message
• Nouveaux dossiers Exchange synchronisés aussitôt
• Messages marqués comme lus dans la corbeille et les indésirables
• « Plus » dans un message : actions courantes d’abord
• Réglages de la boîte : « Réception » et « Envoi » séparés
• Une seule fenêtre « Vérifiez le message » avant l’envoi
• Indicateur avec date et heure au choix
• Police du téléphone ou votre fichier TTF / OTF
• Présentation uniforme de tous les écrans
</fr-FR>
<ar>
• Exchange: الرد على دعوات الاجتماعات من داخل الرسالة مباشرة
• تتم مزامنة مجلدات Exchange الجديدة فورًا
• تنتقل الرسائل إلى سلة المهملات والبريد غير الهام كمقروءة
• «المزيد» في الرسالة: الإجراءات الشائعة أولًا
• إعدادات صندوق البريد: «الاستلام» و«الإرسال» منفصلان
• نافذة واحدة «تحقق من الرسالة» قبل الإرسال
• علامة بتاريخ ووقت من اختيارك
• خط الهاتف أو ملف TTF / OTF خاص بك
• مظهر موحّد لجميع الشاشات
</ar>
<hu-HU>
• Exchange: válasz az értekezlet-meghívókra közvetlenül az üzenetben
• Az új Exchange-mappák azonnal szinkronizálódnak
• A levelek olvasottként kerülnek a Kukába és a Levélszemétbe
• „Továbbiak” az üzenetben: elöl a gyakori műveletek
• Postafiók beállításai: külön „Fogadás” és „Küldés”
• Küldés előtt egyetlen ablak: „Ellenőrizze az üzenetet”
• Zászló saját dátummal és időponttal
• A telefon betűtípusa vagy saját TTF / OTF fájl
• Egységes megjelenés minden képernyőn
</hu-HU>
<vi>
• Exchange: trả lời lời mời họp ngay trong thư
• Thư mục Exchange mới được đồng bộ ngay
• Thư chuyển vào Thùng rác và Thư rác được đánh dấu đã đọc
• «Thêm» trong thư: thao tác thường dùng ở đầu
• Cài đặt hộp thư: tách riêng «Nhận thư» và «Gửi thư»
• Một cửa sổ «Kiểm tra thư» trước khi gửi
• Gắn cờ với ngày giờ tự chọn
• Phông chữ của điện thoại hoặc tệp TTF / OTF của bạn
• Giao diện thống nhất trên mọi màn hình
</vi>
<da-DK>
• Exchange: Svar på mødeindkaldelser direkte i beskeden
• Nye Exchange-mapper synkroniseres med det samme
• E-mails lander som læst i Papirkurv og Uønsket mail
• “Mere” i en besked: de mest brugte handlinger først
• Postkassens indstillinger: “Modtagelse” og “Afsendelse” hver for sig
• Ét vindue “Tjek beskeden” før afsendelse
• Flag med din egen dato og tid
• Telefonens skrifttype eller din egen TTF-/OTF-fil
• Ens udseende på alle skærme
</da-DK>
<iw-IL>
• Exchange: מענה להזמנות לפגישה ישירות בהודעה
• תיקיות Exchange חדשות מסתנכרנות מיד
• הודעות עוברות לאשפה ולדואר זבל כשהן מסומנות כנקראו
• „עוד” בהודעה: הפעולות הנפוצות תחילה
• הגדרות התיבה: „קבלה” ו„שליחה” בנפרד
• חלון אחד „בדקו את ההודעה” לפני השליחה
• דגל עם תאריך ושעה לבחירתכם
• הגופן של הטלפון או קובץ TTF / OTF משלכם
• מראה אחיד בכל המסכים
</iw-IL>
<id>
• Exchange: balas undangan rapat langsung di dalam pesan
• Folder Exchange baru langsung disinkronkan
• Email masuk ke Sampah dan Email sampah dalam keadaan sudah dibaca
• «Lainnya» di pesan: tindakan yang sering dipakai lebih dulu
• Pengaturan kotak surat: «Penerimaan» dan «Pengiriman» terpisah
• Satu jendela «Periksa pesan» sebelum mengirim
• Bendera dengan tanggal dan waktu pilihan Anda
• Font ponsel atau file TTF / OTF Anda sendiri
• Tampilan seragam di semua layar
</id>
<es-ES>
• Exchange: responda a las invitaciones a reuniones en el propio mensaje
• Las carpetas nuevas de Exchange se sincronizan al momento
• Los correos pasan a la papelera y a no deseado como leídos
• «Más» en un mensaje: primero las acciones habituales
• Ajustes del buzón: «Recepción» y «Envío» por separado
• Una sola ventana «Revise el mensaje» antes de enviar
• Marca con fecha y hora propias
• La fuente del teléfono o su archivo TTF / OTF
• Aspecto uniforme en todas las pantallas
</es-ES>
<it-IT>
• Exchange: rispondi agli inviti alle riunioni direttamente nel messaggio
• Le nuove cartelle Exchange si sincronizzano subito
• Email nel cestino e nella posta indesiderata segnate come lette
• «Altro» nel messaggio: prima le azioni più usate
• Impostazioni della casella: «Ricezione» e «Invio» separati
• Una sola finestra «Controlla il messaggio» prima dell’invio
• Contrassegno con data e ora a scelta
• Il carattere del telefono o un tuo file TTF / OTF
• Aspetto uniforme in tutte le schermate
</it-IT>
<zh-CN>
• Exchange：直接在邮件中答复会议邀请
• 新建的 Exchange 文件夹立即同步
• 移到“已删除邮件”和“垃圾邮件”的邮件会标为已读
• 邮件中的“更多”：常用操作排在前面
• 邮箱设置分为“接收”和“发送”
• 发送前只有一个“请检查邮件”窗口
• 标记可自选日期和时间
• 可使用手机字体或自己的 TTF / OTF 文件
• 所有界面风格统一：菜单、时间选择、输入框和图标
</zh-CN>
<ko-KR>
• Exchange: 메일에서 바로 회의 초대에 응답
• 새 Exchange 폴더를 바로 동기화
• 휴지통과 정크 메일로 옮긴 메일은 읽음으로 표시
• 메일의 ‘더보기’: 자주 쓰는 작업이 먼저 표시
• 메일함 설정을 ‘수신’과 ‘보내기’로 분리
• 보내기 전 확인은 ‘메일을 확인하세요’ 창 하나로
• 원하는 날짜와 시간으로 플래그 설정
• 휴대전화 글꼴 또는 내 TTF / OTF 파일 사용
• 모든 화면의 모양을 통일
</ko-KR>
<nl-NL>
• Exchange: beantwoord vergaderuitnodigingen direct in het bericht
• Nieuwe Exchange-mappen worden meteen gesynchroniseerd
• E-mails komen als gelezen in de prullenbak en bij ongewenste e-mail
• ‘Meer’ in een bericht: veelgebruikte acties eerst
• Mailboxinstellingen: ‘Ontvangen’ en ‘Verzenden’ apart
• Eén venster ‘Controleer het bericht’ vóór het verzenden
• Markering met eigen datum en tijd
• Het lettertype van de telefoon of een eigen TTF-/OTF-bestand
• Eén vormgeving voor alle schermen
</nl-NL>
<no-NO>
• Exchange: svar på møteinnkallinger rett i meldingen
• Nye Exchange-mapper synkroniseres med en gang
• E-post havner som lest i Papirkurv og Søppelpost
• «Mer» i en melding: vanlige handlinger først
• Innstillinger for postkassen: «Mottak» og «Sending» hver for seg
• Ett vindu «Kontroller meldingen» før sending
• Flagg med egen dato og eget klokkeslett
• Telefonens skrift eller din egen TTF-/OTF-fil
• Likt utseende på alle skjermer
</no-NO>
<pl-PL>
• Exchange: odpowiedź na zaproszenie na spotkanie wprost w wiadomości
• Nowe foldery Exchange synchronizują się od razu
• Wiadomości trafiają do kosza i spamu jako przeczytane
• „Więcej” w wiadomości: najpierw częste działania
• Ustawienia skrzynki: „Odbieranie” i „Wysyłanie” osobno
• Jedno okno „Sprawdź wiadomość” przed wysłaniem
• Flaga z własną datą i godziną
• Czcionka telefonu lub własny plik TTF / OTF
• Jednolity wygląd wszystkich ekranów
</pl-PL>
<pt-BR>
• Exchange: responda a convites de reunião direto na mensagem
• Novas pastas do Exchange são sincronizadas na hora
• Os e-mails vão para a lixeira e o lixo eletrônico como lidos
• “Mais” na mensagem: ações comuns primeiro
• Configurações da caixa: recebimento e envio separados
• Uma só janela “Verifique a mensagem” antes de enviar
• Sinalizador com data e hora à sua escolha
• A fonte do telefone ou seu próprio arquivo TTF / OTF
• Visual uniforme em todas as telas
</pt-BR>
<ro>
• Exchange: răspundeți la invitațiile la întâlniri direct în mesaj
• Dosarele Exchange noi se sincronizează imediat
• E-mailurile ajung în coș și la mesaje nedorite ca citite
• „Mai multe” în mesaj: întâi acțiunile frecvente
• Setările căsuței: „Primire” și „Trimitere” separat
• O singură fereastră „Verificați mesajul” înainte de trimitere
• Semnalizare cu data și ora dorite
• Fontul telefonului sau propriul fișier TTF / OTF
• Aspect unitar pe toate ecranele
</ro>
<sk>
• Exchange: odpoveď na pozvánku na schôdzu priamo v správe
• Nové priečinky Exchange sa synchronizujú hneď
• E-maily sa do koša a nevyžiadanej pošty presúvajú ako prečítané
• „Viac“ v správe: najprv časté akcie
• Nastavenia schránky: „Príjem“ a „Odosielanie“ zvlášť
• Jedno okno „Skontrolujte správu“ pred odoslaním
• Príznak s vlastným dátumom a časom
• Písmo telefónu alebo vlastný súbor TTF / OTF
• Jednotný vzhľad všetkých obrazoviek
</sk>
<th>
• Exchange: ตอบรับคำเชิญประชุมได้ในอีเมลเลย
• โฟลเดอร์ Exchange ใหม่ซิงค์ทันที
• อีเมลที่ย้ายไปถังขยะและอีเมลขยะจะถูกทำเครื่องหมายว่าอ่านแล้ว
• «เพิ่มเติม» ในอีเมล: แสดงคำสั่งที่ใช้บ่อยก่อน
• การตั้งค่ากล่องอีเมลแยก «การรับ» และ «การส่ง»
• หน้าต่างเดียว «ตรวจสอบข้อความ» ก่อนส่ง
• ปักธงพร้อมวันและเวลาที่เลือกเอง
• ใช้ฟอนต์ของโทรศัพท์หรือไฟล์ TTF / OTF ของคุณ
• ทุกหน้าจอมีรูปแบบเดียวกัน
</th>
<tr-TR>
• Exchange: toplantı davetlerini doğrudan iletide yanıtlayın
• Yeni Exchange klasörleri hemen eşitlenir
• İletiler çöp kutusuna ve gereksiz e-postaya okundu olarak taşınır
• İletide “Diğer”: önce sık kullanılan işlemler
• Posta kutusu ayarları: “Alma” ve “Gönderme” ayrı
• Göndermeden önce tek pencere: “İletiyi kontrol edin”
• Kendi tarih ve saatinizle bayrak
• Telefonun yazı tipi veya kendi TTF / OTF dosyanız
• Tüm ekranlarda tek bir görünüm
</tr-TR>
<fi-FI>
• Exchange: vastaa kokouskutsuihin suoraan viestissä
• Uudet Exchange-kansiot synkronoituvat heti
• Viestit siirtyvät roskakoriin ja roskapostiin luettuina
• ”Lisää” viestissä: yleisimmät toiminnot ensin
• Postilaatikon asetukset: ”Vastaanotto” ja ”Lähetys” erikseen
• Yksi ikkuna ”Tarkista viesti” ennen lähetystä
• Lippu omalla päivämäärällä ja kellonajalla
• Puhelimen fontti tai oma TTF-/OTF-tiedosto
• Yhtenäinen ulkoasu kaikissa näkymissä
</fi-FI>
<hi-IN>
• Exchange: मीटिंग के आमंत्रण का जवाब सीधे संदेश में
• नए Exchange फ़ोल्डर तुरंत सिंक होते हैं
• ट्रैश और जंक ईमेल में गए संदेश पढ़े हुए माने जाते हैं
• संदेश में «और»: आम कार्रवाइयाँ पहले
• मेलबॉक्स सेटिंग: «प्राप्त करना» और «भेजना» अलग-अलग
• भेजने से पहले एक ही विंडो «संदेश जाँचें»
• अपनी तारीख और समय के साथ फ़्लैग
• फ़ोन का फ़ॉन्ट या अपनी TTF / OTF फ़ाइल
• सभी स्क्रीन का एक जैसा रूप
</hi-IN>
<cs-CZ>
• Exchange: odpověď na pozvánku na schůzku přímo ve zprávě
• Nové složky Exchange se synchronizují hned
• E-maily se do koše a nevyžádané pošty přesouvají jako přečtené
• „Více“ ve zprávě: nejdřív časté akce
• Nastavení schránky: „Příjem“ a „Odesílání“ zvlášť
• Jedno okno „Zkontrolujte zprávu“ před odesláním
• Příznak s vlastním datem a časem
• Písmo telefonu nebo vlastní soubor TTF / OTF
• Jednotný vzhled všech obrazovek
</cs-CZ>
<sv-SE>
• Exchange: svara på mötesinbjudningar direkt i meddelandet
• Nya Exchange-mappar synkroniseras direkt
• E-post hamnar som läst i Papperskorg och Skräppost
• ”Mer” i ett meddelande: vanliga åtgärder först
• Brevlådans inställningar: ”Mottagning” och ”Skicka” var för sig
• Ett enda fönster ”Kontrollera meddelandet” före sändning
• Flagga med eget datum och egen tid
• Telefonens typsnitt eller din egen TTF-/OTF-fil
• Enhetligt utseende på alla skärmar
</sv-SE>
<ja-JP>
• Exchange：会議への招待にメールの中で直接返信
• 新しい Exchange フォルダーをすぐに同期
• ゴミ箱や迷惑メールに移したメールは既読に
• メールの「その他」：よく使う操作を先に表示
• メールボックスの設定を「受信」と「送信」に分割
• 送信前の確認は「メールを確認してください」の画面ひとつに
• 好きな日時を指定してフラグを設定
• 端末のフォントや自分の TTF / OTF ファイルを使用可能
• すべての画面のデザインを統一
</ja-JP>
```

## App Store — iPhone, iPad и Mac (ru, en, de, fr), после 2.8.1

Шрифт, выбранный в самом телефоне, — только на Android, поэтому здесь —
только свой файл шрифта.

```
<ru-RU>
• Exchange: на приглашение на встречу можно ответить прямо в письме
• Новые папки Exchange обновляются сразу, а в боковом меню видно больше папок
• Письма попадают в «Корзину» и «Спам» прочитанными
• «Ещё» в письме: сначала частые действия, остальные — за «Все действия»
• Настройки ящика: «Получение» и «Отправка» отдельно; поиск по настройкам понимает обычные слова
• Перед отправкой — одно окно «Проверьте письмо» вместо нескольких вопросов
• Флажок со своей датой и временем и напоминанием
• Свой шрифт: файл TTF или OTF
• Пароль приложения Gmail — по шагам, с кнопками на нужные страницы
• PIN-код вводится дважды, а выход без сохранения и удаление — с вопросом
• Автоответ одного ящика больше не показывается в другом
• Единый вид экранов: меню, выбор даты и времени, поля и значки
</ru-RU>
<en-US>
• Exchange: reply to meeting invitations right in the message
• New Exchange folders sync at once, and the side menu shows more folders
• Messages go to Trash and Junk marked as read
• “More” in a message: common actions first, the rest under “All actions”
• Mailbox settings split into Receiving and Sending; settings search understands plain words
• One “Check your message” window before sending instead of several questions
• Flag with your own date and time, and a reminder
• Your own font: a TTF or OTF file
• Gmail app password explained step by step, with buttons to the right pages
• The PIN is entered twice; leaving without saving and deleting now ask first
• One mailbox’s automatic reply is no longer shown in another
• One consistent look: menus, date and time pickers, fields and icons
</en-US>
<de-DE>
• Exchange: Besprechungseinladungen direkt in der Nachricht beantworten
• Neue Exchange-Ordner werden sofort aktualisiert, und das Seitenmenü zeigt mehr Ordner
• Nachrichten landen als gelesen im Papierkorb und im Junk-Ordner
• „Mehr“ in der Nachricht: häufige Aktionen zuerst
• Postfach-Einstellungen: „Empfang“ und „Senden“ getrennt
• Vor dem Senden ein Fenster „Nachricht prüfen“ statt mehrerer Fragen
• Kennzeichnung mit eigenem Datum, eigener Uhrzeit und Erinnerung
• Eigene Schrift: TTF- oder OTF-Datei
• Gmail-App-Passwort Schritt für Schritt, mit Tasten zu den richtigen Seiten
• Die PIN wird zweimal eingegeben; Verlassen ohne Speichern und Löschen fragen jetzt nach
• Die automatische Antwort eines Postfachs erscheint nicht mehr in einem anderen
• Einheitliches Aussehen: Menüs, Datums- und Zeitauswahl, Felder und Symbole
</de-DE>
<fr-FR>
• Exchange : répondez aux invitations à une réunion directement dans le message
• Les nouveaux dossiers Exchange se synchronisent aussitôt, et le menu latéral montre plus de dossiers
• Les messages arrivent dans la corbeille et les indésirables marqués comme lus
• « Plus » dans un message : les actions courantes d’abord
• Réglages de la boîte : « Réception » et « Envoi » séparés
• Une seule fenêtre « Vérifiez le message » avant l’envoi au lieu de plusieurs questions
• Indicateur avec date, heure et rappel au choix
• Votre propre police : fichier TTF ou OTF
• Mot de passe d’application Gmail expliqué pas à pas, avec des boutons vers les bonnes pages
• Le code PIN est saisi deux fois ; quitter sans enregistrer et supprimer demandent confirmation
• La réponse automatique d’une boîte ne s’affiche plus dans une autre
• Présentation uniforme : menus, choix de la date et de l’heure, champs et icônes
</fr-FR>
```

## Для форума и сайта: остальные изменения

### RU

• Автоответ: ответ другого ящика больше не показывается как свой; если сервер не ответил, настроенное на нём не теряется
• Очистка хранилища не трогает корзину, черновики и письма с флажком
• Вход: при смене способа входа серверы прежней службы не остаются
• Блокировка трекеров и загрузка картинок — две независимые настройки
• Неверный пароль почты — понятной строкой
• «Вернуть» у задач и заметок — внизу, как у писем
• Письма прошлых дней: справа время, дата — в заголовке дня
• Новое письмо из «Все ящики» уходит с основного ящика
• Планшет и компьютер: задача спрашивает о несохранённом, когда выбирают другую
• Над лентой писем — одна полоса, самая важная
• Тема письма — без лишних пробелов
• Выход без сохранения и удаление — с вопросом
• Письмо с отложенной отправкой проверяется так же, как обычное
• PIN-код вводится дважды — опечатка не закроет доступ
• Черновик: если сменить «От» во время набора, прежняя копия удаляется в своём ящике
• Заметка сохраняется, когда выходишь кнопкой «Назад»
• Поиск в заметках показывает результат при наборе; в списке видна дата
• Письма попадают в «Корзину» и «Спам» прочитанными
• При удалении подряд письмо больше не мелькает в списке
• Контакты, которые уже есть в телефоне, не записываются второй раз
• После восстановления из копии старые письма загружаются
• Кнопки под письмом помещаются и при крупном шрифте
• Стилус больше не вызывает кнопки мыши
• Первый запуск короче: без вводных страниц
• Пароль приложения Gmail — по шагам, с кнопками на нужные страницы
• «Отложить» вместо «Позже», «Файлы из писем» вместо «Файловый хаб»
• «Вся почта»: папка подписана только у писем не из «Входящих»
• Тема на телефоне выбирается в меню «⋮» над письмами

### EN

• Automatic replies: another mailbox’s reply is no longer shown as your own; if the server doesn’t answer, its settings are kept
• Storage cleanup leaves Trash, drafts and flagged messages alone
• Sign-in: switching the method no longer keeps the previous service’s servers
• Tracker blocking and image loading are two separate settings
• A wrong mail password is explained in plain words
• “Undo” for tasks and notes is at the bottom, as for messages
• Messages from past days show the time; the date is in the day heading
• A new message from “All mailboxes” is sent from your primary mailbox
• Tablet and computer: a task asks about unsaved changes when you pick another one
• One notice above the message list, the most important one
• No extra spaces in subjects
• Leaving without saving and deleting now ask first
• Scheduled messages get the same checks as regular ones
• The PIN is entered twice, so a typo won’t lock you out
• Drafts: if you change “From” while writing, the old copy is removed from its own mailbox
• A note is saved when you leave with Back
• Search in notes shows results as you type; the list shows dates
• Messages go to Trash and Spam marked as read
• Deleting messages in a row no longer makes one flash back into the list
• Contacts already on your phone are not saved twice
• Older messages load after restoring from a backup
• Buttons below a message fit with large text
• A stylus no longer brings up mouse buttons
• Shorter first start: no intro pages
• Gmail app password explained step by step, with buttons to the right pages
• “Snooze” instead of “Later”, “Files from mail” instead of “File Hub”
• All mail: the folder is shown only for messages outside the Inbox
• On phones, the theme is now in the “⋮” menu above the messages
