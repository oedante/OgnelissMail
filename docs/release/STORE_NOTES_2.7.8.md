# «Что нового» — 2.7.8 (179), после 2.7.7 (178)

Просьба владельца 01.12.2026: «Подними, пожалуйста, версию до 2.7.8»; тексты
обновлены 01.12.2026 вместе с изменениями этого дня («в магазинах уже
выпущена 2.7.7, нам нужна информация для магазинов для 2.7.8»). Шаги
владельца — `OWNER_STEPS_2.7.8.md`. Схема базы — 31: у встреч две новые
колонки (файлы и описание с оформлением), обновляется сама при запуске.
Ключи, `Info.plist`, файлы Xcode и серверы не менялись, библиотеки — те же,
что в 2.7.7 (новые значки — из того же пакета Material Symbols). В манифесте
Android — один новый приёмник (перерисовка виджетов после полуночи, не
экспортируется, новых разрешений нет); у виджета «Календарь» — новая
разметка (вторая колонка).

## Сделано в 2.7.8

- **Виджеты Android: «Создать» больше не подвешивает приложение** (жалоба
  пользователя 30.11.2026: «при добавлении задачи или встречи с виджета
  прога виснет начисто, только через пару минут можно зайти»). Когда
  система выгружала приложение, окно «Создать» виджета запускало его
  целиком, невидимо, в главном потоке. С Flutter 3.29 код приложения и
  фоновых проверок работает в этом же потоке — окно и приложение висли.
  Теперь окно сразу закрывается, а встречу или задачу создаёт приложение,
  если оно работает, или короткая фоновая задача (как плановые проверки
  почты: только очередь виджета, без проверки почты). Так же — «Прочитано»
  и «В архив» в виджете «Почта» и «Выполнено» у задач в «Моём дне» и
  «Задачах». В журнале фоновой работы такая задача — «виджет».
- **Виджеты: свой вид для портрета и альбома** (жалоба того же
  пользователя: «после поворота в альбомный режим пропали плашки с „+“ и
  задачами на сегодня; при смене даты пропали задачи — пришлось ставить
  виджет заново»). Виджет получал один вид, рассчитанный по ориентации в
  момент обновления: обновился, пока телефон лежал боком, — и в портрете
  оставался низкий «альбомный» вид. Теперь у всех виджетов два вида сразу,
  телефон сам показывает нужный. После полуночи виджеты перерисовываются
  сами — «сегодня» сменяется сразу (будильник без пробуждения телефона:
  сработает, когда включат экран).
- **Виджет «Календарь» в альбоме — в две колонки** (замечание владельца
  30.11.2026: «виджеты не оптимизированы» — видно две встречи и «ещё 20»,
  половина ширины пустует). Когда виджет заметно шире своей высоты:
  - «Месяц» — сетка слева на всю высоту, встречи выбранного дня справа;
  - «День» и «Неделя» — встречи двумя колонками, день продолжается в
    правой с заголовком; полоса недели — во всю ширину;
  - «Мой день» — разделы, не вошедшие слева, справа;
  - «+ Встреча» и «+ Задача» — внизу правой колонки.
- **«Мои аккаунты»** (просьба владельца 30.11.2026) — так теперь называется
  «Сводка ящиков» (27 языков): в меню, на нижней панели и в выборе
  начального экрана.
- **Умные папки на карточках ящиков.** Удержание строки ящика (или значок
  настроек наверху) → «Папки на карточке»: вверху — умные папки этого
  ящика, ниже — папки. Выбранная умная папка — кнопкой под строкой ящика, с
  числом непрочитанных этого ящика; нажатие открывает её для этого ящика.
- **Выбор первого экрана** (предложение владельца 01.12.2026: «при первом
  открытии показать, что первым экраном можно выбрать „Мои аккаунты“, „Мой
  день“ или оставить почту»). В первой настройке — раздел «Что открывать
  при запуске?» с тремя карточками; «Готово» ведёт на выбранный экран. Тем,
  кто настроил приложение раньше и начальный экран не выбирал, — один раз
  окно с тем же выбором. Поменять — «Настройки → Оформление → Начальный
  экран». 27 языков.
- **Умные папки в меню — плитками, как «Избранное»**: значок с подписью
  или только значок — кнопкой рядом с выключателем в «Умных папках»,
  порядок — перетаскиванием там же.
- **Значок умной папки на выбор** (просьба владельца 01.12.2026). В окне
  папки — раздел «Значок»: «Авто» (по главному условию, как раньше) или
  один из 36 — счета, оплата, банк, покупки, доставка, поездки, работа,
  дом, люди, новости, документы, поддержка и другие. Значок — в меню, на
  плитках и на карточках «Моих аккаунтов».
- **Спам: «В спам» запоминает отправителя** (решение владельца 01.12.2026).
  После «В спам» адрес отправителя блокируется в этом ящике: следующие
  письма с него сразу уходят в «Спам», без уведомления; в подсказке
  «Вернуть» — с каким адресом, «Вернуть» отменяет и блокировку. Только
  адрес, не домен. Никогда не блокируются контакты, VIP, свои адреса,
  коллеги по корпоративному домену и те, кому вы писали. «Не спам» снимает
  блокировку адреса и запоминает отправителя надёжным. Список — в
  «Заблокированных отправителях» (VIP и правила).
- **Спам: отметки спама от сервера.** Письмо, которое сервер пометил как
  спам, но оставил во «Входящих» (`X-Spam-Flag`, `X-Spam-Status`, `X-Spam`,
  `X-Yandex-Spam`, отчёт фильтра Microsoft), переносится в «Спам» до
  уведомления — кроме надёжных отправителей. Для ящиков IMAP; Exchange
  переносит спам сам. Заголовки читаются тем же запросом, что и
  остальные.
- **«Защита писем»**: появились разделы «Картинки в письмах» (та же
  настройка, что в «Ленте и письмах», — просьба владельца) и «Спам» (оба
  выключателя и список заблокированных). 27 языков.
- **Перевод своего письма — и подпись** (замечание владельца 01.12.2026).
  «Заменить текст» — подпись переведена; «Оставить оба» — подпись на обоих
  языках, в том же порядке, что текст. Подпись уже на языке перевода не
  трогается.
- **Письмо «Исходящих» в ленте — «Отменить» и волна** (предложение
  владельца). Пока идёт отсчёт перед отправкой, по строке бежит волна,
  внизу — полоса отсчёта; под строкой — «Отправка через N с» и «Отменить»
  (письмо — в «Черновики»). Без сети — «Ждёт отправки».
- **Цвета категорий — как в Outlook**: 25 цветов Outlook 2019+/2024 вместо
  своей палитры (свои категории цвета «Пурпурный» выглядели лавандовыми);
  выбор цвета — сеткой пять на пять; светлые цвета в тексте меток темнее,
  чтобы читались.
- **Папки в ленте — значками** (просьба владельца): стандартные и
  служебные папки (Входящие, Отправленные, Журнал бесед…) — значком, как в
  меню. «Настройки → Лента и письма → Названия папок в ленте»: все
  названия, только свои (по умолчанию) или без названий (своя папка —
  значок папки, вложенная — со стрелкой).
- **Приглашения: файлы не теряются после ответа** (журнал владельца
  01.12.2026). Exchange после «Принять» убирает приглашение в «Удалённые» —
  файл по прежней ссылке не находился. Теперь приложение сохраняет файлы
  приглашения до ответа, а если файла на сервере уже нет, берёт его у
  встречи.
- **Встреча в календаре**: «Вы приняли приглашение» (свой ответ — из
  поля встречи и из ответа в письме), кнопки ответа в ряд, раздел
  «Вложения», участники свёрнуты («Показать всех (N)»), описание с
  оформлением — ссылки, жирный, цвета, картинки по настройке «Картинки в
  письмах». Файлы и оформление — у ящиков Exchange (ActiveSync).
- **«Мои аккаунты» — новая компоновка** (образец владельца): сводка (новых
  писем и событий сегодня), ящики одним списком (портрет в кольце цвета
  ящика, «N новых», события, «Обновлено в …» с галочкой), плитки
  «Сегодня», «Задачи» и «Хранилище» (кэш вложений и база писем на
  телефоне). Выбранные папки и умные папки — кнопками под строкой ящика.
- Сборка iPhone (`scripts/build_ios.sh`): до выгрузки сверяет версию и
  номер сборки расширений «Поделиться» и виджетов с приложением —
  ошибки 90056/90057 при выгрузке больше не будет неожиданностью.

## Кратко (RU / EN)

**RU.** Виджеты Android больше не подвешивают приложение и не ломаются при
повороте экрана и в полночь; календарь-виджет в альбоме — в две колонки.
«Мои аккаунты» — новая компоновка: сводка, ящики со счётчиками, плитки
«Сегодня», «Задачи», «Хранилище»; первым экраном можно выбрать почту, «Мой
день» или «Мои аккаунты». Файлы приглашений не теряются после ответа, у
встречи — файлы и описание с оформлением. «Отменить» у отправляемого
письма, перевод вместе с подписью, цвета категорий как в Outlook, папки в
ленте значками. «В спам» запоминает отправителя.

**EN.** Android widgets no longer freeze the app or break after rotation and
at midnight; the calendar widget uses two columns in landscape. “My
accounts” has a new layout: overview, mailbox counters, Today, Tasks and
Storage tiles; the first screen can be mail, My day or My accounts.
Invitation files stay available after replying, and meetings show files and
formatted descriptions. “Undo” while sending, translation with the
signature, Outlook category colors, folder icons in the list. “Move to
Junk” remembers the sender.

## Google Play — короткий текст (27 языков)

Самый длинный — 494 знака (fr-FR; предел — 500).

```
<ru-RU>
• Виджеты не подвешивают приложение и не ломаются при повороте и в полночь
• «Мои аккаунты»: сводка, счётчики ящиков, плитки «Сегодня», «Задачи», «Хранилище»
• Выбор первого экрана; умные папки — плитками и со своим значком
• Приглашения: файлы есть и после ответа; у встречи — файлы и оформление
• «Отменить» у отправляемого письма; перевод — вместе с подписью
• Цвета категорий — как в Outlook; папки в ленте — значками
• «В спам» запоминает отправителя; учитываются отметки сервера
</ru-RU>
<en-US>
• Widgets no longer freeze the app or break after rotation and at midnight
• “My accounts”: overview, counters, Today, Tasks and Storage tiles
• Choose your first screen; smart folders as tiles with your own icon
• Invitations: files stay available after replying; meetings show files and formatting
• “Undo” while sending; translation includes the signature
• Category colors match Outlook; folders as icons in the list
• “Move to Junk” remembers the sender; server spam marks are honored
</en-US>
<de-DE>
• Widgets lassen die App nicht mehr hängen und bleiben nach Drehen und um Mitternacht intakt
• „Meine Konten“: Übersicht, Zähler, Kacheln Heute, Aufgaben, Speicher
• Startbildschirm wählbar; intelligente Ordner als Kacheln, eigenes Symbol
• Einladungen: Dateien auch nach der Antwort; Termine mit Dateien und Formatierung
• „Rückgängig“ beim Senden; Übersetzung samt Signatur
• Kategoriefarben wie in Outlook; Ordner als Symbole
• „Spam“ merkt sich den Absender; Server-Markierungen zählen
</de-DE>
<fr-FR>
• Les widgets ne bloquent plus l’app et restent intacts après rotation et à minuit
• « Mes comptes » : aperçu, compteurs, tuiles Aujourd’hui, Tâches, Stockage
• Premier écran au choix ; dossiers intelligents en tuiles, icône au choix
• Invitations : fichiers après réponse ; réunions avec fichiers et formatage
• « Annuler » pendant l’envoi ; traduction avec signature
• Couleurs des catégories comme Outlook ; dossiers en icônes
• « Spam » retient l’expéditeur ; marquages du serveur respectés
</fr-FR>
<ar>
• لم تعد الأدوات تجمّد التطبيق وتحتفظ بشكلها بعد تدوير الشاشة وعند منتصف الليل
• «حساباتي»: ملخص وعدّادات لكل صندوق وبلاطات اليوم والمهام والتخزين
• اختيار الشاشة الأولى؛ المجلدات الذكية كبلاطات بأيقونة من اختيارك
• الدعوات: الملفات متاحة بعد الرد؛ الاجتماع يعرض الملفات والتنسيق
• «تراجع» عن رسالة قيد الإرسال؛ الترجمة تشمل التوقيع
• ألوان الفئات كما في Outlook؛ المجلدات القياسية كأيقونات في القائمة
• «إلى العشوائي» يتذكر المرسل، وتُراعى علامات الخادم
</ar>
<hu-HU>
• A widgetek nem fagyasztják le az appot, forgatás és éjfél után is rendben maradnak
• „Saját fiókok”: áttekintés, számlálók, Ma, Feladatok és Tárhely csempék
• Választható első képernyő; intelligens mappák csempeként, saját ikonnal
• Meghívók: fájlok válasz után is; értekezlet fájlokkal, formázással
• „Visszavonás” küldés közben; a fordításban az aláírás is
• Kategóriaszínek, mint az Outlookban; mappák ikonként
• A „Spam” megjegyzi a feladót; a szerver jelöléseit figyeli
</hu-HU>
<vi>
• Tiện ích không còn làm treo ứng dụng, giữ bố cục sau khi xoay màn hình và lúc nửa đêm
• “Tài khoản của tôi”: tổng quan, bộ đếm hộp thư, ô Hôm nay, Tác vụ, Bộ nhớ
• Chọn màn hình đầu; thư mục thông minh dạng ô với biểu tượng riêng
• Lời mời: tệp vẫn mở được sau khi trả lời; cuộc họp có tệp và định dạng
• “Hoàn tác” thư đang gửi; bản dịch gồm cả chữ ký
• Màu danh mục giống Outlook; thư mục chuẩn hiện bằng biểu tượng
• “Vào thư rác” ghi nhớ người gửi; tôn trọng đánh dấu của máy chủ
</vi>
<da-DK>
• Widgets får ikke appen til at hænge og holder layoutet efter rotation og ved midnat
• “Mine konti”: overblik, tællere, felterne I dag, Opgaver og Lager
• Vælg første skærm; smarte mapper som felter med eget ikon
• Invitationer: filer kan åbnes efter svar; møder viser filer og formatering
• “Fortryd” under afsendelse; oversættelsen tager signaturen med
• Kategorifarver som i Outlook; mapper som ikoner i listen
• “Spam” husker afsenderen; serverens markeringer følges
</da-DK>
<iw-IL>
• הווידג׳טים כבר לא מקפיאים את האפליקציה ושומרים על המראה אחרי סיבוב המסך ובחצות
• «החשבונות שלי»: סקירה, מונים לכל תיבה, אריחי היום, משימות ואחסון
• בחירת המסך הראשון; תיקיות חכמות כאריחים עם סמל לבחירה
• הזמנות: הקבצים זמינים גם אחרי התשובה; בפגישה — קבצים ועיצוב
• «ביטול» להודעה שנשלחת; התרגום כולל את החתימה
• צבעי קטגוריות כמו ב-Outlook; תיקיות רגילות כסמלים ברשימה
• «לספאם» זוכר את השולח; סימוני השרת נלקחים בחשבון
</iw-IL>
<id>
• Widget tak lagi membuat aplikasi macet dan tetap rapi setelah diputar dan tengah malam
• “Akun saya”: ringkasan, penghitung, ubin Hari ini, Tugas, Penyimpanan
• Pilih layar pertama; folder pintar sebagai ubin dengan ikon pilihan
• Undangan: file tetap ada setelah membalas; rapat dengan file dan format
• “Urungkan” saat mengirim; terjemahan dengan tanda tangan
• Warna kategori seperti Outlook; folder sebagai ikon di daftar
• “Spam” mengingat pengirim; tanda spam server dipatuhi
</id>
<es-ES>
• Los widgets ya no bloquean la app y se mantienen al girar la pantalla y a medianoche
• «Mis cuentas»: resumen, contadores, mosaicos Hoy, Tareas y Almacenamiento
• Pantalla inicial a elegir; carpetas inteligentes en mosaico con icono propio
• Invitaciones: archivos tras responder; reuniones con archivos y formato
• «Deshacer» al enviar; traducción con firma
• Colores de categorías como Outlook; carpetas como iconos
• «A spam» recuerda al remitente; se respetan marcas del servidor
</es-ES>
<it-IT>
• I widget non bloccano più l’app e restano intatti dopo la rotazione e a mezzanotte
• «I miei account»: riepilogo, contatori, riquadri Oggi, Attività e Spazio
• Prima schermata a scelta; cartelle intelligenti a riquadri con icona propria
• Inviti: file disponibili dopo la risposta; riunioni con file e formattazione
• «Annulla» durante l’invio; traduzione con firma
• Colori delle categorie come Outlook; cartelle come icone
• «Spam» ricorda il mittente; si rispettano i segni del server
</it-IT>
<zh-CN>
• 小组件不再让应用卡住，旋转屏幕和午夜后布局保持不变
• “我的账户”：概览、各邮箱计数，以及今天、任务和存储磁贴
• 可选择首屏；智能文件夹以磁贴显示，可选图标
• 邀请：回复后仍可打开附件；会议显示附件和格式
• 正在发送的邮件可“撤销”；翻译包含签名
• 类别颜色与 Outlook 一致；列表中标准文件夹显示为图标
• “移至垃圾邮件”会记住发件人，并遵循服务器的垃圾邮件标记
</zh-CN>
<ko-KR>
• 위젯이 더 이상 앱을 멈추게 하지 않고, 화면 회전 후와 자정에도 모양을 유지합니다
• “내 계정”: 요약, 메일함별 개수, 오늘·할 일·저장 공간 타일
• 첫 화면 선택; 스마트 폴더를 타일로, 원하는 아이콘으로
• 초대: 답장 후에도 파일 열기 가능; 일정에 파일과 서식 표시
• 보내는 중인 메일 “실행 취소”; 번역에 서명 포함
• 카테고리 색상은 Outlook과 동일; 목록의 기본 폴더는 아이콘으로
• “스팸으로” 보낸 사람 기억, 서버 스팸 표시 반영
</ko-KR>
<nl-NL>
• Widgets laten de app niet meer vastlopen en blijven heel na draaien en om middernacht
• “Mijn accounts”: overzicht, tellers, tegels Vandaag, Taken en Opslag
• Kies je eerste scherm; slimme mappen als tegels met eigen pictogram
• Uitnodigingen: bestanden ook na antwoord; afspraken met bestanden en opmaak
• “Ongedaan maken” bij verzenden; vertaling met handtekening
• Categoriekleuren als in Outlook; mappen als pictogram
• “Naar spam” onthoudt de afzender; servermarkeringen tellen
</nl-NL>
<no-NO>
• Moduler får ikke appen til å henge og holder utseendet etter rotasjon og ved midnatt
• «Mine kontoer»: oversikt, tellere, flisene I dag, Oppgaver og Lagring
• Velg første skjerm; smarte mapper som fliser med eget ikon
• Invitasjoner: filer kan åpnes etter svar; møter viser filer og formatering
• «Angre» under sending; oversettelsen tar med signaturen
• Kategorifarger som i Outlook; mapper som ikoner i listen
• «Søppelpost» husker avsenderen; serverens markeringer følges
</no-NO>
<pl-PL>
• Widżety nie zawieszają aplikacji i zachowują wygląd po obróceniu ekranu i o północy
• „Moje konta”: podsumowanie, liczniki, kafelki Dziś, Zadania i Pamięć
• Wybór pierwszego ekranu; inteligentne foldery jako kafelki z własną ikoną
• Zaproszenia: pliki po odpowiedzi; spotkania z plikami i formatowaniem
• „Cofnij” przy wysyłaniu; tłumaczenie z podpisem
• Kolory kategorii jak w Outlooku; foldery jako ikony
• „Do spamu” zapamiętuje nadawcę; oznaczenia serwera są uwzględniane
</pl-PL>
<pt-BR>
• Os widgets não travam mais o app e se mantêm após girar a tela e à meia-noite
• “Minhas contas”: resumo, contadores, blocos Hoje, Tarefas e Armazenamento
• Primeira tela à escolha; pastas inteligentes em blocos com ícone próprio
• Convites: arquivos após responder; reuniões com arquivos e formatação
• “Desfazer” durante o envio; tradução com assinatura
• Cores de categorias como no Outlook; pastas como ícones
• “Para spam” lembra o remetente; marcas do servidor são respeitadas
</pt-BR>
<ro>
• Widgeturile nu mai blochează aplicația și rămân intacte după rotire și la miezul nopții
• „Conturile mele”: rezumat, contoare, plăci Azi, Sarcini și Stocare
• Primul ecran la alegere; dosare inteligente ca plăci, cu pictogramă proprie
• Invitații: fișiere și după răspuns; întâlniri cu fișiere și formatare
• „Anulează” la trimitere; traducere cu semnătură
• Culorile categoriilor ca în Outlook; dosare ca pictograme
• „Spam” reține expeditorul; marcajele serverului contează
</ro>
<sk>
• Widgety už nezasekávajú aplikáciu a po otočení aj o polnoci si zachovajú vzhľad
• „Moje účty“: prehľad, počítadlá, dlaždice Dnes, Úlohy a Úložisko
• Výber prvej obrazovky; inteligentné priečinky ako dlaždice s vlastnou ikonou
• Pozvánky: súbory aj po odpovedi; stretnutia so súbormi a formátovaním
• „Späť“ pri odosielaní; preklad s podpisom
• Farby kategórií ako v Outlooku; priečinky ako ikony
• „Do spamu“ si zapamätá odosielateľa; rešpektujú sa označenia servera
</sk>
<th>
• วิดเจ็ตไม่ทำให้แอปค้างอีกต่อไป และคงรูปแบบไว้หลังหมุนจอและตอนเที่ยงคืน
• “บัญชีของฉัน”: ภาพรวม ตัวนับแต่ละกล่องจดหมาย ไทล์วันนี้ งาน และพื้นที่จัดเก็บ
• เลือกหน้าจอแรกได้ โฟลเดอร์อัจฉริยะเป็นไทล์พร้อมไอคอนที่เลือก
• คำเชิญ: เปิดไฟล์ได้แม้ตอบแล้ว การประชุมแสดงไฟล์และการจัดรูปแบบ
• “เลิกทำ” อีเมลที่กำลังส่ง การแปลรวมลายเซ็นด้วย
• สีหมวดหมู่เหมือน Outlook โฟลเดอร์มาตรฐานแสดงเป็นไอคอน
• “ย้ายไปสแปม” จำผู้ส่ง และเคารพเครื่องหมายสแปมของเซิร์ฟเวอร์
</th>
<tr-TR>
• Widget'lar artık uygulamayı dondurmuyor; döndürmede ve gece yarısı bozulmuyor
• “Hesaplarım”: özet, sayaçlar, Bugün, Görevler ve Depolama kutucukları
• İlk ekranı seçin; akıllı klasörler kendi simgesiyle kutucuk olarak
• Davetler: yanıttan sonra da dosyalar; toplantıda dosyalar ve biçimlendirme
• Gönderirken “Geri al”; çeviri imzayla birlikte
• Kategori renkleri Outlook'taki gibi; klasörler simge olarak
• “İstenmeyene” göndereni hatırlar; sunucu işaretleri dikkate alınır
</tr-TR>
<fi-FI>
• Widgetit eivät jumita sovellusta ja pysyvät ehjinä kääntämisen jälkeen ja keskiyöllä
• ”Omat tilit”: yhteenveto, laskurit, ruudut Tänään, Tehtävät ja Tallennustila
• Valitse aloitusnäkymä; älykansiot ruutuina omalla kuvakkeella
• Kutsut: tiedostot myös vastauksen jälkeen; kokouksessa tiedostot ja muotoilu
• ”Kumoa” lähettäessä; käännös allekirjoituksineen
• Luokkien värit kuten Outlookissa; kansiot kuvakkeina
• ”Roskapostiin” muistaa lähettäjän; palvelimen merkinnät huomioidaan
</fi-FI>
<hi-IN>
• विजेट अब ऐप को नहीं अटकाते और स्क्रीन घुमाने व आधी रात के बाद भी ठीक रहते हैं
• "मेरे खाते": सारांश, गिनती, आज, कार्य और स्टोरेज टाइलें
• पहली स्क्रीन चुनें; स्मार्ट फ़ोल्डर टाइल के रूप में, अपने आइकन के साथ
• निमंत्रण: जवाब के बाद भी फ़ाइलें; मीटिंग में फ़ाइलें और फ़ॉर्मेटिंग
• भेजते समय "पूर्ववत करें"; अनुवाद में हस्ताक्षर भी
• श्रेणी के रंग Outlook जैसे; फ़ोल्डर आइकन के रूप में
• "स्पैम में" प्रेषक याद रखता है; सर्वर के निशान माने जाते हैं
</hi-IN>
<cs-CZ>
• Widgety už nezasekávají aplikaci a po otočení i o půlnoci si drží vzhled
• „Moje účty“: přehled, počítadla, dlaždice Dnes, Úkoly a Úložiště
• Volba první obrazovky; chytré složky jako dlaždice s vlastní ikonou
• Pozvánky: soubory i po odpovědi; schůzky se soubory a formátováním
• „Zpět“ při odesílání; překlad s podpisem
• Barvy kategorií jako v Outlooku; složky jako ikony
• „Do spamu“ si zapamatuje odesílatele; respektují se označení serveru
</cs-CZ>
<sv-SE>
• Widgetar får inte appen att hänga sig och behåller utseendet efter rotation och vid midnatt
• ”Mina konton”: översikt, räknare, rutorna I dag, Uppgifter och Lagring
• Välj första skärmen; smarta mappar som rutor med egen ikon
• Inbjudningar: filer kan öppnas efter svar; möten visar filer och formatering
• ”Ångra” under sändning; översättningen tar med signaturen
• Kategorifärger som i Outlook; mappar som ikoner i listan
• ”Till skräppost” minns avsändaren; serverns markeringar följs
</sv-SE>
<ja-JP>
• ウィジェットでアプリが固まらなくなり、画面の回転後や深夜0時も表示が崩れません
• 「マイアカウント」：概要、メールボックスごとの件数、今日・タスク・ストレージのタイル
• 最初の画面を選択可能。スマートフォルダはタイル表示、アイコンも選べます
• 招待：返信後もファイルを開けます。会議にファイルと書式を表示
• 送信中のメールを「取り消し」。翻訳に署名も含めます
• カテゴリの色はOutlookと同じ。一覧の標準フォルダはアイコン表示
• 「迷惑メールへ」で送信者を記憶し、サーバーの判定にも従います
</ja-JP>
```

## App Store — iPhone, iPad и Mac (ru, en, de, fr)

Без пункта о виджетах: исправления — у виджетов Android.

```
<ru-RU>
• «Мои аккаунты»: сводка, счётчики ящиков, плитки «Сегодня», «Задачи», «Хранилище»
• Выбор первого экрана; умные папки — плитками и со своим значком
• Приглашения: файлы есть и после ответа; у встречи — файлы и оформление
• «Отменить» у отправляемого письма; перевод — вместе с подписью
• Цвета категорий — как в Outlook; папки в ленте — значками
• «В спам» запоминает отправителя; учитываются отметки сервера
</ru-RU>
<en-US>
• “My accounts”: overview, counters, Today, Tasks and Storage tiles
• Choose your first screen; smart folders as tiles with your own icon
• Invitations: files stay available after replying; meetings show files and formatting
• “Undo” while sending; translation includes the signature
• Category colors match Outlook; folders as icons in the list
• “Move to Junk” remembers the sender; server spam marks are honored
</en-US>
<de-DE>
• „Meine Konten“: Übersicht, Zähler, Kacheln Heute, Aufgaben, Speicher
• Startbildschirm wählbar; intelligente Ordner als Kacheln, eigenes Symbol
• Einladungen: Dateien auch nach der Antwort; Termine mit Dateien und Formatierung
• „Rückgängig“ beim Senden; Übersetzung samt Signatur
• Kategoriefarben wie in Outlook; Ordner als Symbole
• „Spam“ merkt sich den Absender; Server-Markierungen zählen
</de-DE>
<fr-FR>
• « Mes comptes » : aperçu, compteurs, tuiles Aujourd’hui, Tâches, Stockage
• Premier écran au choix ; dossiers intelligents en tuiles, icône au choix
• Invitations : fichiers après réponse ; réunions avec fichiers et formatage
• « Annuler » pendant l’envoi ; traduction avec signature
• Couleurs des catégories comme Outlook ; dossiers en icônes
• « Spam » retient l’expéditeur ; marquages du serveur respectés
</fr-FR>
```
