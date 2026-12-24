# «Что нового» — 2.8.0 (196), после 2.7.22 (194)

Версию 2.8.0 владелец попросил 22.12.2026 («Подними, пожалуйста, версию
до 2.8.0 и пришли архив и файл что нового с 2.7.22»). Тег `v2.7.22` стоит на
`89a23bd1` (PR #227, 15.12). 2.7.23 (195) в магазины не выходила (тег
`v2.7.23` стоит на `ea362c8a`, PR #247, 21.12), поэтому 2.8.0 — это вся
2.7.23 (PR #228–#247, разделы 4.38–4.53 HANDOFF; подробно —
`STORE_NOTES_2.7.23.md`, «Сделано с 2.7.22») и слитое 21–22.12 после тега
`v2.7.23`: удаление свайпом без рывков (PR #248, 4.54), экран «Хранилище»
(PR #249, 4.55), лента дальше 2000 писем и догрузка пропущенной истории
IMAP (PR #250, 4.56), поиск без пределов (PR #251, 4.57). Шаги владельца —
`OWNER_STEPS_2.8.0.md`.

С `v2.7.22` изменены код Dart, Kotlin, Swift виджетов и расширения
уведомлений, новый `CodeClipboard.java` в пакете `ogneliss_native_http`,
ночной цвет заставки Android и строки интерфейса (подробно —
`STORE_NOTES_2.7.23.md` и `OWNER_STEPS_2.8.0.md`); обновлены библиотеки, и
нужен Flutter 3.50+. Схема базы (31), серверы, `Info.plist`,
`AndroidManifest.xml` и файлы Xcode не менялись, новых файлов Swift нет.

**Какие тексты брать.** Ниже — «после 2.7.22»: Google Play — семь пунктов
на 27 языках (предел 500 знаков; самый длинный — 498, sk),
App Store — одиннадцать пунктов на русском, английском, немецком и
французском (предел 4000; самый длинный — 1264). Если 2.7.23 всё же ушла в
магазин — короткие тексты «после 2.7.23» в конце файла.

**24.12.2026.** После тега `v2.8.0` исправлено зависание при поиске
(HANDOFF 4.58). Если 2.8.0 из тега уже вышла в магазин, к следующей сборке —
одна строка: RU «Исправлено зависание при поиске», EN “Fixed a freeze when
searching”. Если не вышла — тексты ниже без изменений: пользователи этой
ошибки не видели.

## Сделано с 2.7.22

Главное для пользователя (подробно, с отзывами и причинами, — в
`STORE_NOTES_2.7.23.md`):

- **Вся почта и вся история.** «Весь период» загружает всю почту, а не
  последний год (отзыв пользователя на форуме); лента листается дальше
  2000 писем — до 20 000, дальше поиском; ящики IMAP, где «Весь период»
  поставили ещё в 2.7.22, один раз догружают пропущенные письма.
- **Поиск без пределов** (просьба владельца 22.12): все найденные письма —
  с телефона (порции по 200) и с сервера (по 50), при прокрутке, по дате.
- **Свои папки Exchange — сразу при открытии** (отзыв пользователя на
  форуме), повтор порции после 502/504 шлюза, полоса и счётчик долгой
  загрузки папки (просьба владельца).
- **«Копировать код»** в уведомлении о письме с кодом и над текстом письма.
- **Кнопка «Сегодня»** в календаре и в виджетах календаря (Android и
  iPhone).
- **Кнопки под письмом — на выбор**, над письмом остров плотнее, новое
  письмо — тоже островом.
- **Виджеты iPhone — как на Android**; подписи виджетов при PIN-коде по
  виду и переключатель «Названия в виджетах»; вкладка «День» — с сегодня.
- **Экран «Хранилище»**: место на телефоне как на плитке, квота любого
  ящика с пояснением, размеры без «,0».
- **Exchange: пересылка и ответ силами сервера** — вложения не скачиваются;
  удаление письма, найденного поиском по серверу.
- **Надёжнее и плавнее:** запуск без рывков на Android и без белой вспышки в
  тёмной теме; фон и уведомления без лишней работы; отправка из окна
  письма без падения; черновики не копятся в «Удалённых»; шторка «Размер
  фото» над клавиатурой; удаление свайпом подряд без рывков списка; фото
  контакта со звёздочкой; понятная ошибка входа в Яндекс; «Входящие» на
  «Мои аккаунты» и список папок по названию папки.
- **Библиотеки:** Flutter 3.50+, уведомления 23, вход (`flutter_appauth`
  13, `flutter_web_auth_2` 6), `material_ui`, `go_router` 18, хранилище
  паролей `flutter_secure_storage` 11, почта `enough_mail` 3, push без
  сервисов Google (UnifiedPush 3.3.6). В тексты не входит.

## Кратко (RU / EN), после 2.7.22

**RU.** «Весь период» синхронизации теперь загружает всю почту, а лента и
поиск листаются до самых старых писем: найденное подгружается при
прокрутке, с телефона и с сервера. Письма в своих папках Exchange
появляются сразу при открытии папки, а долгую загрузку видно по полосе и
счётчику писем. Код подтверждения из письма копируется кнопкой прямо в
уведомлении. В календаре и его виджетах — кнопка «Сегодня». Кнопки под
письмом можно выбрать, новое письмо — тоже «островом», виджеты iPhone — как
на Android. Экран «Хранилище» показывает место на телефоне и квоту каждого
ящика. Запуск плавнее и без белой вспышки в тёмной теме.

**EN.** The “All time” sync period now loads the whole mailbox, and the list
and search go back to your oldest emails: results keep loading as you
scroll, from the device and from the server. Emails in your own Exchange
folders show up as soon as you open the folder, and a long load shows a
progress bar and an email count. A verification code from an email can be
copied with one button right in the notification. The calendar and its
widgets have a “Today” button. You can choose the buttons below an open
email, new emails get the island bar too, and iPhone widgets now match
Android. The Storage screen shows the space used on your device and each
mailbox’s quota. Smoother start, with no white flash in dark mode.

## Google Play — короткий текст (27 языков), после 2.7.22

Семь пунктов; все 27 текстов — до 500 знаков. Названия — как в приложении
(строки `syncPeriodAll`, `actionCopyCode`, `today`). Поиск без пределов —
в первом пункте («лента и поиск — до самых старых писем»), экран
«Хранилище», пересылка Exchange и виджеты iPhone в Google Play не входят
(предел 500 знаков).

```
<ru-RU>
• «Весь период» загружает всю почту, а лента и поиск — до самых старых писем
• Exchange: письма в своих папках видны сразу при открытии папки
• Долгую загрузку папки видно по полосе и счётчику писем
• Код из письма — кнопкой «Копировать код» в уведомлении
• Кнопки под письмом можно выбрать, новое письмо — тоже «островом»
• Кнопка «Сегодня» в календаре и виджетах
• Запуск плавнее и без белой вспышки в тёмной теме
</ru-RU>
<en-US>
• “All time” loads the whole mailbox, and the list and search now reach your oldest emails
• Exchange: emails in your own folders show up as soon as you open the folder
• A long folder load shows a progress bar and an email count
• Codes from emails: a “Copy code” button right in the notification
• Choose the buttons below an open email; new emails get the island bar too
• “Today” button in the calendar and its widgets
• Smoother start, with no white flash in dark mode
</en-US>
<de-DE>
• „Gesamter Zeitraum“ lädt das ganze Postfach, Liste und Suche reichen bis zur ältesten Nachricht
• Exchange: Nachrichten in eigenen Ordnern erscheinen sofort beim Öffnen des Ordners
• Langes Laden eines Ordners zeigt Balken und Nachrichtenzahl
• Taste „Code kopieren“ direkt in der Benachrichtigung
• Schaltflächen unter der Nachricht frei wählbar, neue Nachrichten mit Insel-Leiste
• Taste „Heute“ im Kalender und in seinen Widgets
• Flüssiger Start ohne weißen Blitz im Dunkelmodus
</de-DE>
<fr-FR>
• « Toute la période » charge toute la boîte, et la liste et la recherche remontent aux plus anciens e-mails
• Exchange : les e-mails de vos dossiers apparaissent dès l’ouverture du dossier
• Un long chargement de dossier affiche une barre et le nombre d’e-mails
• Bouton « Copier le code » dans la notification
• Boutons sous le message au choix, nouveaux messages en îlot flottant
• Bouton « Aujourd’hui » dans l’agenda et ses widgets
• Démarrage fluide, sans flash blanc en mode sombre
</fr-FR>
<ar>
• «كل الفترات» تحمّل البريد كله، والقائمة والبحث يصلان إلى أقدم الرسائل
• Exchange: تظهر الرسائل في مجلداتك الخاصة فور فتح المجلد
• يُظهر التحميل الطويل للمجلد شريطًا وعدد الرسائل
• رمز التحقق في الرسالة: زر «نسخ الرمز» في الإشعار مباشرة
• اختر الأزرار أسفل الرسالة المفتوحة، والرسالة الجديدة أيضًا بشريط عائم على شكل جزيرة
• زر «اليوم» في التقويم وفي أدوات الشاشة الرئيسية
• بدء تشغيل أكثر سلاسة دون وميض أبيض في الوضع الداكن
</ar>
<hu-HU>
• A „Teljes időszak” a teljes postafiókot betölti, a lista és a keresés a legrégebbi levelekig ér
• Exchange: a saját mappák levelei a mappa megnyitásakor azonnal megjelennek
• A mappa hosszú betöltését sáv és a levelek száma jelzi
• Kód a levélből: „Kód másolása” gomb közvetlenül az értesítésben
• A megnyitott üzenet alatti gombok választhatók, az új üzenet is sziget sávot kapott
• „Ma” gomb a naptárban és a widgetjeiben
• Simább indulás, sötét módban fehér villanás nélkül
</hu-HU>
<vi>
• «Toàn bộ thời gian» tải toàn bộ hộp thư, danh sách và tìm kiếm cuộn tới thư cũ nhất
• Exchange: thư trong thư mục riêng hiện ngay khi mở thư mục
• Khi thư mục tải lâu sẽ có thanh tiến trình và số thư
• Mã trong thư: nút «Sao chép mã» ngay trong thông báo
• Tự chọn các nút bên dưới thư đang mở; thư mới cũng có thanh dạng đảo nổi
• Nút «Hôm nay» trong lịch và tiện ích lịch
• Khởi động mượt hơn, không còn chớp trắng ở chế độ tối
</vi>
<da-DK>
• “Hele perioden” indlæser hele postkassen, og listen og søgningen når tilbage til de ældste e-mails
• Exchange: e-mails i dine egne mapper vises straks, når du åbner mappen
• Lang indlæsning af en mappe viser en bjælke og antallet af e-mails
• Koder fra e-mails: knappen “Kopiér kode” direkte i notifikationen
• Vælg selv knapperne under en åben besked; nye beskeder har også ø-bjælken
• Knappen “I dag” i kalenderen og dens widgets
• Glattere opstart uden hvidt blink i mørk tilstand
</da-DK>
<iw-IL>
• „כל התקופה” טוענת את כל תיבת הדואר, והרשימה והחיפוש מגיעים עד ההודעות הישנות ביותר
• Exchange: הודעות בתיקיות שלכם מופיעות מיד עם פתיחת התיקייה
• טעינה ארוכה של תיקייה מציגה פס ומספר הודעות
• קוד מהודעה: כפתור „העתק קוד” ישירות בהתראה
• אפשר לבחור את הכפתורים מתחת להודעה פתוחה, וגם בהודעה חדשה יש סרגל אי צף
• כפתור „היום” ביומן ובווידג'טים שלו
• פתיחה חלקה יותר, בלי הבזק לבן במצב כהה
</iw-IL>
<id>
• «Semua waktu» memuat seluruh kotak surat, dan daftar serta pencarian sampai ke email terlama
• Exchange: email di folder Anda sendiri langsung muncul saat folder dibuka
• Pemuatan folder yang lama menampilkan bilah dan jumlah email
• Kode dari email: tombol «Salin kode» langsung di notifikasi
• Pilih sendiri tombol di bawah pesan yang dibuka; pesan baru juga memakai bilah pulau
• Tombol «Hari ini» di kalender dan widgetnya
• Pembukaan lebih mulus, tanpa kilatan putih di mode gelap
</id>
<es-ES>
• «Todo el periodo» carga todo el buzón, y la lista y la búsqueda llegan hasta los correos más antiguos
• Exchange: los correos de sus carpetas propias aparecen al abrir la carpeta
• La carga larga de una carpeta muestra una barra y el número de correos
• Botón «Copiar código» en la notificación
• Elija los botones bajo un mensaje abierto; los nuevos también tienen la barra en isla
• Botón «Hoy» en el calendario y sus widgets
• Inicio más fluido y sin destello blanco en modo oscuro
</es-ES>
<it-IT>
• «Tutto il periodo» carica l’intera casella; lista e ricerca arrivano alle email più vecchie
• Exchange: le email nelle tue cartelle compaiono appena apri la cartella
• Un caricamento lungo mostra una barra e il numero di email
• Pulsante «Copia codice» direttamente nella notifica
• Scegli i pulsanti sotto un messaggio aperto; anche i nuovi messaggi hanno la barra a isola
• Pulsante «Oggi» nel calendario e nei suoi widget
• Avvio più fluido, senza lampo bianco in modalità scura
</it-IT>
<zh-CN>
• 同步期限“全部时间”会加载整个邮箱，邮件列表和搜索都能翻到最早的邮件
• Exchange：自建文件夹中的邮件在打开文件夹时立即显示
• 文件夹加载较久时会显示进度条和邮件数量
• 邮件中的验证码：在通知里直接点“复制验证码”
• 可自选已打开邮件下方的按钮，新邮件的栏也改为悬浮岛样式
• 日历及其小组件新增“今天”按钮
• 启动更流畅，深色模式下不再白屏闪烁
</zh-CN>
<ko-KR>
• '전체 기간'은 메일함 전체를 불러오며, 목록과 검색에서 가장 오래된 메일까지 볼 수 있습니다
• Exchange: 내 폴더의 메일이 폴더를 열면 바로 표시됩니다
• 폴더를 오래 불러올 때 진행 막대와 메일 수가 표시됩니다
• 메일 속 인증 코드: 알림에서 바로 '코드 복사'
• 열린 메일 아래 버튼을 직접 고를 수 있고, 새 메일에도 섬 모양 막대가 적용됩니다
• 캘린더와 위젯에 '오늘' 버튼 추가
• 앱 시작이 더 부드러워지고 다크 모드에서 흰 화면이 번쩍이지 않습니다
</ko-KR>
<nl-NL>
• ‘Alles’ laadt de hele mailbox, en de lijst en het zoeken gaan terug tot de oudste e-mails
• Exchange: e-mails in eigen mappen verschijnen direct bij het openen van de map
• Lang laden van een map toont een balk en het aantal e-mails
• Codes uit e-mails: knop ‘Code kopiëren’ direct in de melding
• Kies zelf de knoppen onder een geopend bericht; nieuwe berichten hebben ook de eilandbalk
• Knop ‘Vandaag’ in de agenda en de widgets
• Soepelere start, zonder witte flits in donkere modus
</nl-NL>
<no-NO>
• «Hele perioden» laster inn hele postkassen, og listen og søket når tilbake til de eldste e-postene
• Exchange: e-post i egne mapper vises straks når du åpner mappen
• Lang innlasting av en mappe viser en linje og antall e-poster
• Koder fra e-post: knappen «Kopier kode» rett i varselet
• Velg selv knappene under en åpen melding; nye meldinger har også øy-linjen
• Knappen «I dag» i kalenderen og widgetene
• Jevnere oppstart uten hvitt blink i mørk modus
</no-NO>
<pl-PL>
• „Cały okres” wczytuje całą skrzynkę, a lista i wyszukiwanie sięgają najstarszych wiadomości
• Exchange: wiadomości we własnych folderach widać od razu po otwarciu folderu
• Długie wczytywanie folderu pokazuje pasek i liczbę wiadomości
• Kody z wiadomości: przycisk „Kopiuj kod” prosto w powiadomieniu
• Przyciski pod otwartą wiadomością do wyboru, nowa wiadomość też z paskiem-wyspą
• Przycisk „Dziś” w kalendarzu i jego widżetach
• Płynniejsze uruchamianie, bez białego błysku w trybie ciemnym
</pl-PL>
<pt-BR>
• “Todo o período” carrega a caixa inteira, e a lista e a busca chegam aos e-mails mais antigos
• Exchange: e-mails das suas pastas aparecem assim que você abre a pasta
• O carregamento longo de uma pasta mostra uma barra e o número de e-mails
• Botão “Copiar código” direto na notificação
• Escolha os botões abaixo da mensagem aberta; a nova mensagem também tem a barra em ilha
• Botão “Hoje” no calendário e nos widgets
• Abertura mais fluida, sem clarão branco no modo escuro
</pt-BR>
<ro>
• „Toată perioada” încarcă toată căsuța, iar lista și căutarea ajung la cele mai vechi e-mailuri
• Exchange: e-mailurile din dosarele proprii apar imediat la deschidere
• Încărcarea lungă a unui dosar arată o bară și numărul de e-mailuri
• Coduri din e-mailuri: butonul „Copiază codul” direct în notificare
• Alegeți butoanele de sub mesajul deschis; mesajul nou are și el bara-insulă
• Butonul „Astăzi” în calendar și în widgeturile lui
• Pornire mai fluidă, fără flash alb în modul întunecat
</ro>
<sk>
• „Celé obdobie“ načíta celú schránku a zoznam aj vyhľadávanie siahajú až k najstarším e-mailom
• Exchange: e-maily vo vlastných priečinkoch sa zobrazia hneď po otvorení priečinka
• Dlhé načítavanie priečinka ukazuje pruh a počet e-mailov
• Kódy z e-mailov: tlačidlo „Kopírovať kód“ priamo v upozornení
• Tlačidlá pod otvorenou správou si môžete vybrať, aj nová správa má lištu-ostrov
• Tlačidlo „Dnes“ v kalendári a jeho miniaplikáciách
• Plynulejšie spustenie bez bieleho záblesku v tmavom režime
</sk>
<th>
• «ทั้งหมด» โหลดอีเมลทั้งกล่อง และรายการกับการค้นหาเลื่อนไปถึงอีเมลเก่าที่สุดได้
• Exchange: อีเมลในโฟลเดอร์ของคุณเองแสดงทันทีเมื่อเปิดโฟลเดอร์
• เมื่อโหลดโฟลเดอร์นาน จะแสดงแถบความคืบหน้าและจำนวนอีเมล
• รหัสจากอีเมล: กดปุ่ม «คัดลอกรหัส» ได้ในการแจ้งเตือนเลย
• เลือกปุ่มใต้อีเมลที่เปิดอยู่ได้เอง และอีเมลใหม่ก็มีแถบแบบเกาะลอย
• ปุ่ม «วันนี้» ในปฏิทินและวิดเจ็ต
• เปิดแอปลื่นขึ้น ไม่มีแสงขาวแวบในโหมดมืด
</th>
<tr-TR>
• “Tüm zamanlar” tüm posta kutusunu yükler; liste ve arama en eski iletilere kadar iner
• Exchange: kendi klasörlerinizdeki iletiler klasörü açınca hemen görünür
• Uzun süren klasör yüklemesi bir çubuk ve ileti sayısı gösterir
• İletilerdeki kodlar: bildirimde doğrudan “Kodu kopyala” düğmesi
• Açık iletinin altındaki düğmeleri siz seçin; yeni iletide de yüzen ada çubuğu var
• Takvimde ve widget'larında “Bugün” düğmesi
• Daha akıcı açılış, koyu modda beyaz parlama yok
</tr-TR>
<fi-FI>
• ”Koko ajanjakso” lataa koko postilaatikon, ja lista ja haku ulottuvat vanhimpiin viesteihin
• Exchange: omien kansioiden viestit näkyvät heti, kun avaat kansion
• Kansion pitkä lataus näyttää palkin ja viestien määrän
• Koodit viesteistä: ”Kopioi koodi” -painike suoraan ilmoituksessa
• Valitse avatun viestin alla olevat painikkeet; myös uudessa viestissä on saarekepalkki
• ”Tänään”-painike kalenterissa ja sen widgeteissä
• Sujuvampi käynnistys ilman valkoista välähdystä tummassa tilassa
</fi-FI>
<hi-IN>
• «पूरी अवधि» पूरा मेलबॉक्स लोड करती है, और सूची व खोज सबसे पुराने ईमेल तक जाती हैं
• Exchange: आपके अपने फ़ोल्डरों के ईमेल फ़ोल्डर खोलते ही दिखते हैं
• फ़ोल्डर देर तक लोड होने पर पट्टी और ईमेल की संख्या दिखती है
• ईमेल में आया कोड: सूचना में ही «कोड कॉपी करें» बटन
• खुले संदेश के नीचे के बटन खुद चुनें; नए संदेश में भी तैरती द्वीप पट्टी है
• कैलेंडर और उसके विजेट में «आज» बटन
• ऐप आसानी से खुलता है, डार्क मोड में सफ़ेद चमक नहीं
</hi-IN>
<cs-CZ>
• „Celé období“ načte celou schránku a seznam i hledání sahají až k nejstarším e-mailům
• Exchange: e-maily ve vlastních složkách se zobrazí hned po otevření složky
• Dlouhé načítání složky ukazuje pruh a počet e-mailů
• Kódy z e-mailů: tlačítko „Kopírovat kód“ přímo v oznámení
• Tlačítka pod otevřenou zprávou si můžete vybrat, i nová zpráva má lištu-ostrov
• Tlačítko „Dnes“ v kalendáři a jeho widgetech
• Plynulejší spuštění bez bílého záblesku v tmavém režimu
</cs-CZ>
<sv-SE>
• ”Hela perioden” läser in hela brevlådan, och listan och sökningen når ända till de äldsta meddelandena
• Exchange: e-post i egna mappar visas direkt när du öppnar mappen
• Lång inläsning av en mapp visar ett fält och antalet meddelanden
• Koder från e-post: knappen ”Kopiera kod” direkt i aviseringen
• Välj knapparna under ett öppet meddelande; nya meddelanden har också ö-fältet
• Knappen ”Idag” i kalendern och dess widgetar
• Smidigare start utan vit blixt i mörkt läge
</sv-SE>
<ja-JP>
• 「すべての期間」でメールボックス全体を読み込み、一覧と検索で最も古いメールまでたどれます
• Exchange：自分のフォルダーのメールが、フォルダーを開くとすぐに表示されます
• フォルダーの読み込みが長いときはバーとメール数が表示されます
• メールの認証コード：通知の「コードをコピー」ですぐにコピー
• 開いたメールの下のボタンを選べるようになり、新規メールのバーも浮かぶ島の形になりました
• カレンダーとウィジェットに「今日」ボタン
• 起動がなめらかになり、ダークモードで白く光らなくなりました
</ja-JP>
```

## App Store — iPhone, iPad и Mac (ru, en, de, fr), после 2.7.22

Тексты App Store общие для iPhone, iPad и Mac, поэтому кнопки под письмом и
остров нового письма (только телефон) — с «На iPhone». Виджеты — iPhone и
iPad (вкладки и кнопки — с iOS 17; названия — как в приложении: `qcMeeting`,
`qcTask`, `ioswidget_count_label`). «Копировать код»: на iPhone кнопка
уведомления открывает приложение и копирует код.

```
<ru-RU>
• «Весь период» синхронизации загружает всю почту, а лента и поиск листаются до самых старых писем
• Поиск показывает все найденные письма — с устройства и с сервера, порциями при прокрутке
• Exchange: письма в своих папках (по правилам Outlook) появляются сразу при открытии папки
• Долгая загрузка папки видна по полосе и счётчику писем, а после кратких сбоев сервера продолжается
• Письмо с кодом подтверждения — кнопка «Копировать код» в уведомлении и над текстом письма
• Кнопка «Сегодня» в календаре и виджетах календаря, если перелистнули на другой день, неделю или месяц
• На iPhone кнопки под открытым письмом можно выбрать, их подписи лучше читаются, а у нового письма — тоже панель-«остров»
• Виджеты — как на Android: «Мой день» разделами, вкладки и кнопки «+ Встреча» и «+ Задача» в «Календаре», новый виджет «Непрочитанные»
• Экран «Хранилище»: сколько приложение занимает на устройстве и квота каждого ящика с пояснением
• Exchange: пересылка и ответ с вложениями — без скачивания вложений на устройство
• Запуск без белой вспышки в тёмной теме
</ru-RU>
<en-US>
• The “All time” sync period loads the whole mailbox, and the list and search now go back to your oldest emails
• Search shows every match — on the device and on the server, loading more as you scroll
• Exchange: emails in your own folders (filled by Outlook rules) show up as soon as you open the folder
• A long folder load shows a progress bar and an email count, and continues after brief server errors
• Emails with a verification code get a “Copy code” button in the notification and above the message
• A “Today” button in the calendar and calendar widgets when you have moved to another day, week or month
• On iPhone you can choose the buttons below an open email, their labels are easier to read, and new emails get the floating island bar too
• Widgets now match Android: My day in sections, Calendar tabs with “+ Meeting” and “+ Task” buttons, and a new Unread widget
• Storage screen: how much space the app takes on your device and each mailbox’s quota, explained
• Exchange: forward and reply with attachments without downloading them to your device
• No more white flash at launch in dark mode
</en-US>
<de-DE>
• „Gesamter Zeitraum“ lädt das ganze Postfach, und Liste und Suche reichen jetzt bis zu den ältesten Nachrichten
• Die Suche zeigt alle Treffer – auf dem Gerät und auf dem Server, weitere beim Scrollen
• Exchange: Nachrichten in eigenen Ordnern (per Outlook-Regel) erscheinen jetzt sofort beim Öffnen des Ordners
• Langes Laden eines Ordners zeigt einen Balken und die Zahl der Nachrichten und läuft nach kurzen Serverfehlern weiter
• Nachrichten mit Bestätigungscode: Taste „Code kopieren“ in der Benachrichtigung und über dem Text
• Taste „Heute“ im Kalender und in den Kalender-Widgets, wenn Sie zu einem anderen Tag, einer anderen Woche oder einem anderen Monat geblättert haben
• Auf dem iPhone sind die Schaltflächen unter einer geöffneten Nachricht frei wählbar und besser lesbar, und auch neue Nachrichten haben die schwebende Insel-Leiste
• Widgets wie unter Android: „Mein Tag“ in Abschnitten, Tabs und die Tasten „+ Termin“ und „+ Aufgabe“ im Kalender, neues Widget „Ungelesen“
• Bildschirm „Speicher“: wie viel Platz die App auf dem Gerät belegt und das Kontingent jedes Postfachs, mit Erklärung
• Exchange: Weiterleiten und Antworten mit Anhängen, ohne sie auf das Gerät zu laden
• Kein weißer Blitz mehr beim Start im Dunkelmodus
</de-DE>
<fr-FR>
• « Toute la période » charge désormais toute la boîte, et la liste et la recherche remontent jusqu’aux plus anciens e-mails
• La recherche affiche tous les résultats — sur l’appareil et sur le serveur, la suite se charge au défilement
• Exchange : les e-mails de vos propres dossiers (règles Outlook) apparaissent dès l’ouverture du dossier
• Un long chargement de dossier affiche une barre et le nombre d’e-mails, et reprend après une brève erreur du serveur
• E-mails avec code de vérification : bouton « Copier le code » dans la notification et au-dessus du message
• Bouton « Aujourd’hui » dans l’agenda et ses widgets quand vous êtes passé à un autre jour, une autre semaine ou un autre mois
• Sur iPhone, les boutons sous un message ouvert se choisissent, leurs libellés sont plus lisibles, et les nouveaux messages ont aussi la barre en îlot flottant
• Widgets comme sur Android : « Ma journée » par sections, onglets et boutons « + Réunion » et « + Tâche » dans l’agenda, nouveau widget « Non lus »
• Écran « Stockage » : la place occupée par l’app sur l’appareil et le quota de chaque boîte, avec explication
• Exchange : transférer et répondre avec des pièces jointes sans les télécharger sur l’appareil
• Plus de flash blanc au démarrage en mode sombre
</fr-FR>
```

## Если в магазин ушла 2.7.23

Тогда у пользователей уже всё, кроме слитого после тега `v2.7.23` (PR
#248–#251).

**RU.** Поиск показывает все найденные письма — листайте вниз, остальное
подгрузится с телефона и с сервера. Лента «Входящих» листается дальше 2000
писем, до самых старых. Экран «Хранилище» показывает место на телефоне и
квоту каждого ящика. Удаление свайпом подряд — без рывков списка.

**EN.** Search now shows every match — keep scrolling and the rest loads
from the device and the server. The Inbox list now scrolls past 2,000
emails, back to the oldest. The Storage screen shows the space used on your
device and each mailbox’s quota. Swiping to delete several emails in a row
no longer makes the list jump.
