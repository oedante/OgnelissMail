# «Что нового» — 2.7.13 (184), после 2.7.12 (183)

Версию поднял владелец 05.12.2026 («Поднимай»): 2.7.12 (183) уже выпущена
(тег `v2.7.12`). Шаги владельца — `OWNER_STEPS_2.7.13.md`. Схема базы — 31,
ключи, `Info.plist`, `AndroidManifest.xml`, файлы Xcode, серверы и
библиотеки с 2.7.12 не менялись. Новые строки интерфейса — на 27 языках.

**Какие тексты брать.** 2.7.12 вышла к пользователям — тексты ниже, «после
2.7.12». 2.7.12 была только во внутреннем тесте — к текстам ниже добавить
пункты из `STORE_NOTES_2.7.12.md` (в Google Play — не длиннее 500 знаков:
лишнее — пункт о диагностике).

## Сделано в 2.7.13

По диагностикам 02–05.12.2026 (HANDOFF, раздел 4) и просьбам пользователя:

- **Поиск по отправителю и получателю** (просьба пользователя 05.12: «как в
  Outlook и почте Samsung»). В поиске — кнопки «Везде / От кого / Кому»;
  ключи `from:` / `to:` (и `от:` / `кому:`); свайп «От» (все письма
  отправителя) — сразу «От кого». Ищет и в телефоне, и на сервере
  (Exchange, IMAP, Gmail; в ActiveSync «От кого» отбирает приложение среди
  найденного сервером, «Кому» на сервере не ищется).
- **Поиск по контакту** (владелец 05.12): в карточке письма по долгому
  нажатию — кнопка «От кого», в её «Ещё» и в «⋮» открытого письма —
  «Письма отправителя» (у своего письма — «Кому» / «Письма получателю»);
  «Все письма» в контактах — только письма от контакта (раньше — все, где
  встречался адрес). Подписи из одного длинного слова в карточке
  («Переместить») — мельче, без переноса посреди слова.
- **HCPP на Android 14+ снова включён по умолчанию** (владелец 05.12:
  работает нормально; в 2.7.11–2.7.12 был выключен из-за бета-версии WebView
  160). Падение в встраивании окна письма выключает его само; где он уже
  падал — остаётся выключенным (`docs/guides/GRAPHICS.md`).
- **Телефон в альбомной ориентации** (просьба пользователя 05.12; владелец:
  «переходит в режим десктопа»). Телефон шире 600 точек считался планшетом —
  лента и письмо вставали рядом. Теперь окно телефона ниже 480 точек — вид
  телефона; в письме тема и адресаты уходят вверх с текстом, верхняя и
  нижняя панели прячутся прокруткой вниз и возвращаются прокруткой вверх.
  Планшет и компьютер — как были.
- **Exchange (EWS)**: отметки «прочитано», флажок, важность и категории — с
  `AlwaysOverwrite`, при требовании ChangeKey — один повтор с ним (сервер
  отвечал `ErrorChangeKeyRequiredForWriteOperations`). После обрыва потока
  push весь ящик — не чаще раза в 10 минут, между ними — «Входящие» (раньше
  очередь из ~70 папок держала ящик, синхронизация ждала минутами).
- **Уведомление «Изменение не применено на сервере»** (решение владельца
  05.12) — для отметок, переноса и удаления только в журнале: правка
  откатывается к состоянию сервера, данные не теряются. Для правки задачи
  или контакта уведомление осталось — может пропасть введённое.
- **Яндекс (IMAP), «Отправленные»**: сбой поиска на сервере — «неизвестно»,
  а не «копии нет»; проверка по последним 20 письмам папки, результат
  сохранения копии — в журнале.
- **Вход через Яндекс на Android** (решение владельца 05.12): сначала
  Chrome, Firefox, Samsung Internet, Edge — они сами возвращают в
  приложение; Яндекс Браузер — последним.
- **Понятные сообщения**: Gmail по обычному паролю — «нужен пароль
  приложения» вместо текста сервера; «Ожидают отправки» — «Нет связи с
  сервером — письмо уйдёт само…» вместо `Exception: … HTTP 0`.
- **Виджеты** после удаления последнего ящика пустеют (обновление падало, и
  на рабочем столе оставались письма удалённого ящика).
- **Календарь и контакты по DAV при плохой связи** (журнал владельца
  05.12.2026, 2.7.12: www.googleapis.com временами молчал по 25 с, и
  синхронизация Gmail шла 50–120 с — второй таймаут или выгрузка всех 454
  карточек без изменений). Сервер не ответил на запрос метки, а контакты
  (события) в телефоне есть — выгрузка до следующей проверки.

## Кратко (RU / EN), после 2.7.12

**RU.** Поиск по отправителю и получателю. На телефоне в альбомной
ориентации письмо занимает весь экран. Exchange: исправлены отметки
«прочитано», флажки и категории на некоторых серверах. Яндекс: копии
отправленных писем надёжнее попадают в «Отправленные». Понятнее сообщения
об ошибках входа и отправки.

**EN.** Search by sender or recipient. On a phone in landscape, the email
fills the screen. Exchange: fixed read status, flags and categories on some
servers. Yandex: copies of sent emails reliably reach Sent. Clearer messages
for sign-in and sending errors.

## Google Play — короткий текст (27 языков), после 2.7.12

Самый длинный — 452 знаков (es-ES; предел — 500).

```
<ru-RU>
• Поиск по отправителю и получателю: кнопки «От кого» и «Кому»
• Телефон в альбомной ориентации: письмо на весь экран, шапка и кнопки прячутся при прокрутке
• Exchange: исправлены отметки «прочитано», флажки и категории на некоторых серверах
• Яндекс: копии отправленных писем надёжнее попадают в «Отправленные», вход сам возвращает в приложение
• Понятные сообщения об ошибках входа и отправки
</ru-RU>
<en-US>
• Search by sender or recipient: “From” and “To” buttons
• Phone in landscape: the email fills the screen, the header and buttons hide as you scroll
• Exchange: fixed read status, flags and categories on some servers
• Yandex: copies of sent emails reliably reach Sent, and sign-in returns to the app by itself
• Clearer messages for sign-in and sending errors
</en-US>
<de-DE>
• Suche nach Absender oder Empfänger: Schaltflächen „Von“ und „An“
• Telefon im Querformat: Die E-Mail füllt den Bildschirm, Kopfzeile und Schaltflächen blenden sich beim Scrollen aus
• Exchange: Gelesen-Status, Markierungen und Kategorien auf manchen Servern korrigiert
• Yandex: Kopien gesendeter E-Mails landen zuverlässig in „Gesendet“, die Anmeldung kehrt von selbst zur App zurück
• Verständlichere Meldungen bei Anmelde- und Sendefehlern
</de-DE>
<fr-FR>
• Recherche par expéditeur ou destinataire : boutons « De » et « À »
• Téléphone en paysage : l’e-mail occupe l’écran, l’en-tête et les boutons se masquent au défilement
• Exchange : statut lu, indicateurs et catégories corrigés sur certains serveurs
• Yandex : les copies des messages envoyés arrivent bien dans « Envoyés », et la connexion revient seule à l’app
• Messages plus clairs pour les erreurs de connexion et d’envoi
</fr-FR>
<ar>
• البحث حسب المرسل أو المستلم: زرّا «من» و«إلى»
• الهاتف في الوضع الأفقي: تملأ الرسالة الشاشة ويختفي الرأس والأزرار عند التمرير
• Exchange: إصلاح حالة القراءة والعلامات والفئات على بعض الخوادم
• Yandex: تُحفظ نسخ الرسائل المرسلة في «المرسلة» بشكل موثوق، ويعود تسجيل الدخول إلى التطبيق تلقائيًا
• رسائل أوضح لأخطاء تسجيل الدخول والإرسال
</ar>
<hu-HU>
• Keresés feladó vagy címzett szerint: „Feladó” és „Címzett” gombok
• Telefon fekvő helyzetben: a levél kitölti a képernyőt, a fejléc és a gombok görgetéskor elrejtőznek
• Exchange: javítva az olvasott állapot, a jelzők és a kategóriák egyes szervereken
• Yandex: az elküldött levelek másolata megbízhatóan bekerül az „Elküldött” mappába, a bejelentkezés magától visszatér az alkalmazásba
• Érthetőbb üzenetek bejelentkezési és küldési hibáknál
</hu-HU>
<vi>
• Tìm theo người gửi hoặc người nhận: nút “Từ” và “Đến”
• Điện thoại xoay ngang: email chiếm toàn màn hình, phần đầu và các nút ẩn khi cuộn
• Exchange: sửa trạng thái đã đọc, cờ và danh mục trên một số máy chủ
• Yandex: bản sao thư đã gửi được lưu chắc chắn vào “Đã gửi”, đăng nhập tự quay lại ứng dụng
• Thông báo rõ ràng hơn khi đăng nhập hoặc gửi thư bị lỗi
</vi>
<da-DK>
• Søg efter afsender eller modtager: knapperne “Fra” og “Til”
• Telefon i liggende format: mailen fylder skærmen, og overskrift og knapper skjules, når du ruller
• Exchange: rettet læst-status, flag og kategorier på nogle servere
• Yandex: kopier af sendte mails havner pålideligt i “Sendt”, og login vender selv tilbage til appen
• Tydeligere beskeder ved fejl i login og afsendelse
</da-DK>
<iw-IL>
• חיפוש לפי שולח או נמען: הכפתורים „מאת” ו„אל”
• טלפון במצב לרוחב: ההודעה ממלאת את המסך, והכותרת והכפתורים מוסתרים בגלילה
• Exchange: תוקנו סטטוס נקרא, דגלים וקטגוריות בחלק מהשרתים
• Yandex: עותקי הודעות שנשלחו נשמרים באופן אמין ב„נשלחו”, וההתחברות חוזרת לאפליקציה מעצמה
• הודעות ברורות יותר על שגיאות התחברות ושליחה
</iw-IL>
<id>
• Cari berdasarkan pengirim atau penerima: tombol “Dari” dan “Kepada”
• Ponsel dalam mode lanskap: email memenuhi layar, header dan tombol tersembunyi saat menggulir
• Exchange: status dibaca, bendera, dan kategori diperbaiki di beberapa server
• Yandex: salinan email terkirim tersimpan andal di “Terkirim”, dan login kembali ke aplikasi dengan sendirinya
• Pesan yang lebih jelas untuk kesalahan login dan pengiriman
</id>
<es-ES>
• Búsqueda por remitente o destinatario: botones «De» y «Para»
• Teléfono en horizontal: el correo ocupa la pantalla y el encabezado y los botones se ocultan al desplazarse
• Exchange: corregidos el estado de leído, las marcas y las categorías en algunos servidores
• Yandex: las copias de los correos enviados llegan de forma fiable a «Enviados» y el inicio de sesión vuelve solo a la app
• Mensajes más claros para errores de inicio de sesión y envío
</es-ES>
<it-IT>
• Ricerca per mittente o destinatario: pulsanti «Da» e «A»
• Telefono in orizzontale: l’email riempie lo schermo, intestazione e pulsanti si nascondono scorrendo
• Exchange: corretti stato letto, contrassegni e categorie su alcuni server
• Yandex: le copie dei messaggi inviati arrivano in modo affidabile in «Inviati» e l’accesso torna da solo all’app
• Messaggi più chiari per gli errori di accesso e di invio
</it-IT>
<zh-CN>
• 按发件人或收件人搜索：“发件人”和“收件人”按钮
• 手机横屏：邮件占满屏幕，滚动时标题栏和按钮自动隐藏
• Exchange：修复部分服务器上的已读状态、标记和类别
• Yandex：已发送邮件的副本可靠保存到“已发送”，登录后自动返回应用
• 登录和发送错误的提示更清楚
</zh-CN>
<ko-KR>
• 보낸 사람 또는 받는 사람으로 검색: ‘보낸 사람’, ‘받는 사람’ 버튼
• 휴대폰 가로 모드: 메일이 화면을 가득 채우고, 스크롤하면 머리글과 버튼이 숨겨집니다
• Exchange: 일부 서버에서 읽음 상태, 플래그, 범주 문제 수정
• Yandex: 보낸 메일 사본이 ‘보낸편지함’에 안정적으로 저장되고, 로그인 후 앱으로 자동 복귀
• 로그인 및 전송 오류 메시지 개선
</ko-KR>
<nl-NL>
• Zoeken op afzender of ontvanger: knoppen ‘Van’ en ‘Aan’
• Telefoon in liggende stand: de e-mail vult het scherm, koptekst en knoppen verdwijnen tijdens het scrollen
• Exchange: gelezen-status, vlaggen en categorieën hersteld op sommige servers
• Yandex: kopieën van verzonden e-mails komen betrouwbaar in ‘Verzonden’ en inloggen keert vanzelf terug naar de app
• Duidelijkere meldingen bij fouten met inloggen en verzenden
</nl-NL>
<no-NO>
• Søk etter avsender eller mottaker: knappene «Fra» og «Til»
• Telefon i liggende modus: e-posten fyller skjermen, og overskrift og knapper skjules når du blar
• Exchange: rettet lest-status, flagg og kategorier på enkelte servere
• Yandex: kopier av sendte e-poster havner pålitelig i «Sendt», og innloggingen går selv tilbake til appen
• Tydeligere meldinger ved feil i innlogging og sending
</no-NO>
<pl-PL>
• Wyszukiwanie według nadawcy lub odbiorcy: przyciski „Od” i „Do”
• Telefon w poziomie: wiadomość wypełnia ekran, nagłówek i przyciski chowają się podczas przewijania
• Exchange: poprawiono stan przeczytania, flagi i kategorie na niektórych serwerach
• Yandex: kopie wysłanych wiadomości niezawodnie trafiają do „Wysłanych”, a logowanie samo wraca do aplikacji
• Czytelniejsze komunikaty o błędach logowania i wysyłania
</pl-PL>
<pt-BR>
• Busca por remetente ou destinatário: botões “De” e “Para”
• Celular na horizontal: o e-mail ocupa a tela, e o cabeçalho e os botões se escondem ao rolar
• Exchange: corrigidos status de lido, sinalizadores e categorias em alguns servidores
• Yandex: cópias de e-mails enviados chegam com segurança em “Enviados”, e o login volta sozinho ao app
• Mensagens mais claras para erros de login e envio
</pt-BR>
<ro>
• Căutare după expeditor sau destinatar: butoanele „De la” și „Către”
• Telefon în modul peisaj: e-mailul umple ecranul, antetul și butoanele se ascund la derulare
• Exchange: corectate starea citit, marcajele și categoriile pe unele servere
• Yandex: copiile e-mailurilor trimise ajung sigur în „Trimise”, iar autentificarea revine singură în aplicație
• Mesaje mai clare pentru erorile de autentificare și trimitere
</ro>
<sk>
• Hľadanie podľa odosielateľa alebo príjemcu: tlačidlá „Od“ a „Komu“
• Telefón na šírku: e-mail vyplní obrazovku, hlavička a tlačidlá sa pri posúvaní skryjú
• Exchange: opravený stav prečítania, príznaky a kategórie na niektorých serveroch
• Yandex: kópie odoslaných e-mailov sa spoľahlivo ukladajú do „Odoslané“ a prihlásenie sa samo vráti do aplikácie
• Zrozumiteľnejšie hlásenia pri chybách prihlásenia a odosielania
</sk>
<th>
• ค้นหาตามผู้ส่งหรือผู้รับ: ปุ่ม “จาก” และ “ถึง”
• โทรศัพท์แนวนอน: อีเมลเต็มหน้าจอ ส่วนหัวและปุ่มซ่อนเมื่อเลื่อน
• Exchange: แก้ไขสถานะอ่านแล้ว แฟล็ก และหมวดหมู่ในบางเซิร์ฟเวอร์
• Yandex: สำเนาอีเมลที่ส่งถูกบันทึกใน “ส่งแล้ว” อย่างเชื่อถือได้ และการลงชื่อเข้าใช้กลับสู่แอปเอง
• ข้อความแจ้งข้อผิดพลาดการลงชื่อเข้าใช้และการส่งที่ชัดเจนขึ้น
</th>
<tr-TR>
• Gönderene veya alıcıya göre arama: “Kimden” ve “Kime” düğmeleri
• Yatay telefon: e-posta ekranı doldurur, kaydırırken başlık ve düğmeler gizlenir
• Exchange: bazı sunucularda okundu durumu, bayraklar ve kategoriler düzeltildi
• Yandex: gönderilen e-postaların kopyaları güvenilir şekilde “Gönderilenler”e kaydedilir, oturum açma uygulamaya kendiliğinden döner
• Oturum açma ve gönderme hataları için daha anlaşılır mesajlar
</tr-TR>
<fi-FI>
• Haku lähettäjän tai vastaanottajan mukaan: painikkeet ”Lähettäjä” ja ”Vastaanottaja”
• Puhelin vaakatasossa: viesti täyttää näytön, otsikko ja painikkeet piiloutuvat vieritettäessä
• Exchange: luettu-tila, liput ja luokat korjattu joillakin palvelimilla
• Yandex: lähetettyjen viestien kopiot tallentuvat luotettavasti kansioon ”Lähetetyt”, ja kirjautuminen palaa sovellukseen itsestään
• Selkeämmät viestit kirjautumis- ja lähetysvirheistä
</fi-FI>
<hi-IN>
• प्रेषक या प्राप्तकर्ता से खोजें: “प्रेषक” और “प्राप्तकर्ता” बटन
• फ़ोन लैंडस्केप में: ईमेल पूरी स्क्रीन पर, स्क्रॉल करते समय हेडर और बटन छिप जाते हैं
• Exchange: कुछ सर्वरों पर पढ़ा गया स्थिति, फ़्लैग और श्रेणियाँ ठीक की गईं
• Yandex: भेजे गए ईमेल की प्रतियाँ भरोसेमंद ढंग से “भेजे गए” में सहेजी जाती हैं, साइन-इन अपने आप ऐप में लौटता है
• साइन-इन और भेजने की त्रुटियों के लिए स्पष्ट संदेश
</hi-IN>
<cs-CZ>
• Hledání podle odesílatele nebo příjemce: tlačítka „Od“ a „Komu“
• Telefon na šířku: e-mail vyplní obrazovku, záhlaví a tlačítka se při posouvání skryjí
• Exchange: opraven stav přečtení, příznaky a kategorie na některých serverech
• Yandex: kopie odeslaných e-mailů se spolehlivě ukládají do „Odeslané“ a přihlášení se samo vrátí do aplikace
• Srozumitelnější hlášení při chybách přihlášení a odesílání
</cs-CZ>
<sv-SE>
• Sök efter avsändare eller mottagare: knapparna ”Från” och ”Till”
• Telefon i liggande läge: mejlet fyller skärmen, rubrik och knappar döljs när du skrollar
• Exchange: läst-status, flaggor och kategorier fixade på vissa servrar
• Yandex: kopior av skickade mejl hamnar säkert i ”Skickat” och inloggningen går själv tillbaka till appen
• Tydligare meddelanden vid fel vid inloggning och sändning
</sv-SE>
<ja-JP>
• 差出人・宛先で検索：「差出人」「宛先」ボタン
• スマートフォンの横向き表示：メールが画面いっぱいに表示され、スクロールするとヘッダーとボタンが隠れます
• Exchange：一部のサーバーで既読、フラグ、分類を修正
• Yandex：送信済みメールのコピーを「送信済み」に確実に保存、ログイン後は自動でアプリに戻ります
• ログインと送信のエラーメッセージをわかりやすく
</ja-JP>
```

## App Store — iPhone, iPad и Mac (ru, en, de, fr), после 2.7.12

Без возврата из браузера после входа в Яндекс: порядок браузеров — только
Android. Альбомная ориентация — iPhone (iPad и Mac не менялись).

```
<ru-RU>
• Поиск по отправителю и получателю: кнопки «От кого» и «Кому»
• iPhone в альбомной ориентации: письмо на весь экран, шапка и кнопки прячутся при прокрутке
• Exchange: исправлены отметки «прочитано», флажки и категории на некоторых серверах
• Яндекс: копии отправленных писем надёжнее попадают в «Отправленные»
• Понятные сообщения об ошибках входа и отправки
</ru-RU>
<en-US>
• Search by sender or recipient: “From” and “To” buttons
• iPhone in landscape: the email fills the screen, the header and buttons hide as you scroll
• Exchange: fixed read status, flags and categories on some servers
• Yandex: copies of sent emails reliably reach Sent
• Clearer messages for sign-in and sending errors
</en-US>
<de-DE>
• Suche nach Absender oder Empfänger: Schaltflächen „Von“ und „An“
• iPhone im Querformat: Die E-Mail füllt den Bildschirm, Kopfzeile und Schaltflächen blenden sich beim Scrollen aus
• Exchange: Gelesen-Status, Markierungen und Kategorien auf manchen Servern korrigiert
• Yandex: Kopien gesendeter E-Mails landen zuverlässig in „Gesendet“
• Verständlichere Meldungen bei Anmelde- und Sendefehlern
</de-DE>
<fr-FR>
• Recherche par expéditeur ou destinataire : boutons « De » et « À »
• iPhone en paysage : l’e-mail occupe l’écran, l’en-tête et les boutons se masquent au défilement
• Exchange : statut lu, indicateurs et catégories corrigés sur certains serveurs
• Yandex : les copies des messages envoyés arrivent bien dans « Envoyés »
• Messages plus clairs pour les erreurs de connexion et d’envoi
</fr-FR>
```
