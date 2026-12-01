# «Что нового» — 2.7.8 (179), после 2.7.7 (178)

Просьба владельца 01.12.2026: «Подними, пожалуйста, версию до 2.7.8». Шаги
владельца — `OWNER_STEPS_2.7.8.md`. Ключи, схема базы, `Info.plist`, файлы
Xcode и серверы не менялись, библиотеки — те же, что в 2.7.7 (11 новых значков —
из того же пакета Material Symbols). В манифесте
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
- **Умные папки на карточках ящиков.** «⋮» у карточки → «Папки на
  карточке»: вверху — умные папки этого ящика, ниже — папки. Выбранная
  умная папка — на карточке рядом с «Входящими» и «Вся почта», с числом
  непрочитанных этого ящика; нажатие открывает её для этого ящика.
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
- Сборка iPhone (`scripts/build_ios.sh`): до выгрузки сверяет версию и
  номер сборки расширений «Поделиться» и виджетов с приложением —
  ошибки 90056/90057 при выгрузке больше не будет неожиданностью.

## Кратко (RU / EN)

**RU.** Виджеты Android больше не подвешивают приложение при «+ Встреча» и
«+ Задача», не теряют кнопки и задачи после поворота экрана и в полночь;
календарь-виджет в альбоме — в две колонки. «Сводка ящиков» теперь «Мои
аккаунты», на карточке ящика — умные папки; первым экраном можно выбрать
почту, «Мой день» или «Мои аккаунты». Умные папки в меню — плитками,
размер, порядок и значок настраиваются. «В спам» запоминает отправителя,
спам, отмеченный сервером, сразу уходит в «Спам».

**EN.** Android widgets no longer freeze the app on “+ Meeting” and
“+ Task” and keep their buttons and tasks after rotating the screen and at
midnight; the calendar widget uses two columns in landscape. “Mailboxes
overview” is now “My accounts”, with smart folders on mailbox cards; the
first screen can be mail, My day or My accounts. Smart folders appear as
tiles in the menu, with adjustable size, order and icon. “Move to Junk”
remembers the sender, and mail the server marked as spam goes straight to
Spam.

## Google Play — короткий текст (27 языков)

Самый длинный — 498 знаков (hu-HU; предел — 500).

```
<ru-RU>
• Виджеты: «+ Встреча» и «+ Задача» больше не подвешивают приложение
• Виджеты не теряют кнопки и задачи после поворота экрана и в полночь
• Виджет календаря в альбомной ориентации — в две колонки
• «Сводка ящиков» теперь «Мои аккаунты»; на карточке ящика — умные папки
• Выбор первого экрана: почта, «Мой день» или «Мои аккаунты»
• Умные папки: плитки в меню (размер, порядок) и свой значок
• Спам: «В спам» запоминает отправителя, отметки спама сервера учитываются
</ru-RU>
<en-US>
• Widgets: “+ Meeting” and “+ Task” no longer freeze the app
• Widgets keep their buttons and tasks after rotating the screen and at midnight
• Calendar widget in landscape: two columns
• “Mailboxes overview” is now “My accounts”, with smart folders on mailbox cards
• Choose your first screen: mail, My day or My accounts
• Smart folders: tiles in the menu (size, order) and your own icon
• Spam: senders are remembered after “Move to Junk”; server spam marks are honored
</en-US>
<de-DE>
• Widgets: „+ Termin“ und „+ Aufgabe“ lassen die App nicht mehr hängen
• Widgets behalten Tasten und Aufgaben nach dem Drehen und um Mitternacht
• Kalender-Widget im Querformat: zwei Spalten
• „Postfach-Übersicht“ heißt jetzt „Meine Konten“, mit intelligenten Ordnern auf den Karten
• Startbildschirm wählen: E-Mail, „Mein Tag“ oder „Meine Konten“
• Intelligente Ordner: Kacheln im Menü (Größe, Reihenfolge) und eigenes Symbol
• Spam: Absender werden gemerkt, Spam-Markierungen des Servers zählen
</de-DE>
<fr-FR>
• Widgets : « + Réunion » et « + Tâche » ne bloquent plus l’app
• Widgets : boutons et tâches conservés après rotation et à minuit
• Widget calendrier en paysage : deux colonnes
• « Aperçu des boîtes » devient « Mes comptes », avec dossiers intelligents sur les cartes
• Choix du premier écran : courrier, « Ma journée » ou « Mes comptes »
• Dossiers intelligents : tuiles dans le menu (taille, ordre) et icône au choix
• Spam : expéditeur mémorisé, marquages du serveur pris en compte
</fr-FR>
<ar>
• الأدوات: زرّا «+ اجتماع» و«+ مهمة» لم يعودا يجمّدان التطبيق
• تحتفظ الأدوات بالأزرار والمهام بعد تدوير الشاشة وعند منتصف الليل
• أداة التقويم في الوضع الأفقي: عمودان
• «ملخص صناديق البريد» أصبح «حساباتي» مع المجلدات الذكية على البطاقات
• اختيار الشاشة الأولى: البريد أو «يومي» أو «حساباتي»
• المجلدات الذكية: بلاطات في القائمة (الحجم والترتيب) وأيقونة من اختيارك
• البريد العشوائي: يُتذكّر المرسل وتُراعى علامات الخادم
</ar>
<hu-HU>
• Widgetek: a „+ Értekezlet” és a „+ Feladat” már nem fagyasztja le az alkalmazást
• Widgetek: gombok és feladatok megmaradnak elforgatás után és éjfélkor
• Naptár-widget fekvő helyzetben: két oszlop
• A „Postafiókok áttekintése” mostantól „Saját fiókok”, intelligens mappákkal a kártyákon
• Választható első képernyő: levelezés, Saját napom vagy Saját fiókok
• Intelligens mappák: csempék a menüben (méret, sorrend) és saját ikon
• Spam: feladó megjegyzése, a szerver jelöléseinek figyelembevétele
</hu-HU>
<vi>
• Tiện ích: nút “+ Cuộc họp” và “+ Tác vụ” không còn làm treo ứng dụng
• Tiện ích giữ nút và tác vụ sau khi xoay màn hình và lúc nửa đêm
• Tiện ích lịch ở chế độ ngang: hai cột
• “Tổng quan hộp thư” nay là “Tài khoản của tôi”, có thư mục thông minh trên thẻ
• Chọn màn hình đầu: thư, “Ngày của tôi” hoặc “Tài khoản của tôi”
• Thư mục thông minh: ô trong menu (kích thước, thứ tự) và biểu tượng riêng
• Thư rác: ghi nhớ người gửi, tôn trọng đánh dấu của máy chủ
</vi>
<da-DK>
• Widgets: “+ Møde” og “+ Opgave” får ikke længere appen til at hænge
• Widgets beholder knapper og opgaver efter skærmrotation og ved midnat
• Kalenderwidget i liggende format: to kolonner
• “Oversigt over postkasser” hedder nu “Mine konti”, med smarte mapper på kortene
• Vælg første skærm: mail, Min dag eller Mine konti
• Smarte mapper: felter i menuen (størrelse, rækkefølge) og eget ikon
• Spam: afsenderen huskes, serverens spammarkeringer følges
</da-DK>
<iw-IL>
• וידג׳טים: «+ פגישה» ו«+ משימה» כבר לא מקפיאים את האפליקציה
• הווידג׳טים שומרים על הכפתורים והמשימות אחרי סיבוב המסך ובחצות
• וידג׳ט לוח השנה במצב רוחב: שתי עמודות
• «סקירת תיבות דואר» נקראת עכשיו «החשבונות שלי», עם תיקיות חכמות בכרטיסים
• בחירת המסך הראשון: דואר, «היום שלי» או «החשבונות שלי»
• תיקיות חכמות: אריחים בתפריט (גודל, סדר) וסמל לבחירה
• ספאם: השולח נזכר, סימוני הספאם של השרת נלקחים בחשבון
</iw-IL>
<id>
• Widget: “+ Rapat” dan “+ Tugas” tidak lagi membuat aplikasi macet
• Widget tetap menampilkan tombol dan tugas setelah layar diputar dan pada tengah malam
• Widget kalender dalam mode lanskap: dua kolom
• “Ringkasan kotak surat” kini “Akun saya”, dengan folder pintar di kartu
• Pilih layar pertama: email, Hari saya, atau Akun saya
• Folder pintar: ubin di menu (ukuran, urutan) dan ikon pilihan
• Spam: pengirim diingat, tanda spam dari server dipatuhi
</id>
<es-ES>
• Widgets: «+ Reunión» y «+ Tarea» ya no bloquean la app
• Los widgets conservan botones y tareas al girar la pantalla y a medianoche
• Widget de calendario en horizontal: dos columnas
• «Resumen de buzones» ahora es «Mis cuentas», con carpetas inteligentes en las tarjetas
• Elige la primera pantalla: correo, «Mi día» o «Mis cuentas»
• Carpetas inteligentes: mosaicos en el menú (tamaño, orden) e icono propio
• Spam: se recuerda al remitente y se respetan las marcas del servidor
</es-ES>
<it-IT>
• Widget: «+ Riunione» e «+ Attività» non bloccano più l’app
• I widget mantengono pulsanti e attività dopo la rotazione dello schermo e a mezzanotte
• Widget calendario in orizzontale: due colonne
• «Riepilogo caselle» ora è «I miei account», con cartelle smart nelle schede
• Scegli la prima schermata: posta, «Il mio giorno» o «I miei account»
• Cartelle smart: riquadri nel menu (dimensione, ordine) e icona a scelta
• Spam: il mittente viene ricordato, si rispettano i segni del server
</it-IT>
<zh-CN>
• 小组件：“+ 会议”和“+ 任务”不再导致应用卡住
• 旋转屏幕后和午夜时，小组件不再丢失按钮和任务
• 横屏时日历小组件分两栏显示
• “邮箱概览”改名为“我的账户”，卡片上可显示智能文件夹
• 可选择首屏：邮件、“我的一天”或“我的账户”
• 智能文件夹：菜单中的磁贴（大小、顺序）和自选图标
• 垃圾邮件：记住发件人，并遵循服务器的垃圾邮件标记
</zh-CN>
<ko-KR>
• 위젯: ‘+ 회의’와 ‘+ 작업’이 더 이상 앱을 멈추게 하지 않음
• 화면 회전 후와 자정에도 위젯의 버튼과 작업이 사라지지 않음
• 가로 모드의 캘린더 위젯: 두 열
• ‘메일함 요약’이 ‘내 계정’으로 바뀌고 카드에 스마트 폴더 표시
• 첫 화면 선택: 메일, ‘오늘 일정’ 또는 ‘내 계정’
• 스마트 폴더: 메뉴 타일(크기, 순서)과 원하는 아이콘
• 스팸: 발신자를 기억하고 서버의 스팸 표시를 따름
</ko-KR>
<nl-NL>
• Widgets: ‘+ Vergadering’ en ‘+ Taak’ laten de app niet meer vastlopen
• Widgets houden knoppen en taken na het draaien van het scherm en om middernacht
• Agendawidget liggend: twee kolommen
• ‘Overzicht postvakken’ heet nu ‘Mijn accounts’, met slimme mappen op de kaarten
• Kies het eerste scherm: mail, ‘Mijn dag’ of ‘Mijn accounts’
• Slimme mappen: tegels in het menu (grootte, volgorde) en eigen pictogram
• Spam: afzender wordt onthouden, spammarkeringen van de server tellen mee
</nl-NL>
<no-NO>
• Widgeter: «+ Møte» og «+ Oppgave» får ikke lenger appen til å henge
• Widgeter beholder knapper og oppgaver etter skjermrotasjon og ved midnatt
• Kalenderwidget i liggende format: to kolonner
• «Oversikt over postbokser» heter nå «Mine kontoer», med smarte mapper på kortene
• Velg første skjerm: e-post, «Min dag» eller «Mine kontoer»
• Smarte mapper: fliser i menyen (størrelse, rekkefølge) og eget ikon
• Spam: avsenderen huskes, serverens spammarkeringer følges
</no-NO>
<pl-PL>
• Widżety: „+ Spotkanie” i „+ Zadanie” nie zawieszają już aplikacji
• Widżety zachowują przyciski i zadania po obróceniu ekranu i o północy
• Widżet kalendarza w poziomie: dwie kolumny
• „Przegląd skrzynek” to teraz „Moje konta”, z inteligentnymi folderami na kartach
• Wybór pierwszego ekranu: poczta, „Mój dzień” lub „Moje konta”
• Inteligentne foldery: kafelki w menu (rozmiar, kolejność) i własna ikona
• Spam: nadawca jest zapamiętywany, oznaczenia serwera są uwzględniane
</pl-PL>
<pt-BR>
• Widgets: “+ Reunião” e “+ Tarefa” não travam mais o app
• Os widgets mantêm botões e tarefas ao girar a tela e à meia-noite
• Widget do calendário na horizontal: duas colunas
• “Resumo das caixas” agora é “Minhas contas”, com pastas inteligentes nos cartões
• Escolha a primeira tela: e-mail, “Meu dia” ou “Minhas contas”
• Pastas inteligentes: blocos no menu (tamanho, ordem) e ícone próprio
• Spam: o remetente é lembrado e as marcações do servidor são respeitadas
</pt-BR>
<ro>
• Widgeturi: „+ Întâlnire” și „+ Activitate” nu mai blochează aplicația
• Widgeturile păstrează butoanele și activitățile la rotire și la miezul nopții
• Widgetul calendar în modul peisaj: două coloane
• „Rezumatul căsuțelor” e acum „Conturile mele”, cu dosare inteligente pe carduri
• Alegerea primului ecran: e-mail, „Ziua mea” sau „Conturile mele”
• Dosare inteligente: plăci în meniu (dimensiune, ordine) și pictogramă proprie
• Spam: expeditorul e reținut, marcajele serverului contează
</ro>
<sk>
• Miniaplikácie: „+ Stretnutie“ a „+ Úloha“ už aplikáciu nezasekávajú
• Miniaplikácie si po otočení obrazovky a o polnoci ponechajú tlačidlá a úlohy
• Miniaplikácia kalendára na šírku: dva stĺpce
• „Prehľad schránok“ je teraz „Moje účty“, s inteligentnými priečinkami na kartách
• Výber prvej obrazovky: pošta, „Môj deň“ alebo „Moje účty“
• Inteligentné priečinky: dlaždice v ponuke (veľkosť, poradie) a vlastná ikona
• Spam: odosielateľ sa zapamätá, označenia servera sa rešpektujú
</sk>
<th>
• วิดเจ็ต: ปุ่ม "+ การประชุม" และ "+ งาน" ไม่ทำให้แอปค้างอีกต่อไป
• วิดเจ็ตไม่ทำปุ่มและงานหายหลังหมุนหน้าจอและตอนเที่ยงคืน
• วิดเจ็ตปฏิทินแนวนอน: สองคอลัมน์
• "ภาพรวมกล่องจดหมาย" เปลี่ยนเป็น "บัญชีของฉัน" พร้อมโฟลเดอร์อัจฉริยะบนการ์ด
• เลือกหน้าจอแรก: อีเมล "วันของฉัน" หรือ "บัญชีของฉัน"
• โฟลเดอร์อัจฉริยะ: ไทล์ในเมนู (ขนาด ลำดับ) และไอคอนที่เลือกเอง
• สแปม: จำผู้ส่ง และทำตามเครื่องหมายสแปมของเซิร์ฟเวอร์
</th>
<tr-TR>
• Widget'lar: “+ Toplantı” ve “+ Görev” artık uygulamayı dondurmuyor
• Widget'lar ekran döndürüldükten sonra ve gece yarısı düğmeleri ve görevleri korur
• Yatay modda takvim widget'ı: iki sütun
• “Posta kutularına genel bakış” artık “Hesaplarım”, kartlarda akıllı klasörlerle
• İlk ekranı seçin: e-posta, “Günüm” veya “Hesaplarım”
• Akıllı klasörler: menüde kutucuklar (boyut, sıra) ve kendi simgeniz
• Spam: gönderen hatırlanır, sunucunun spam işaretleri dikkate alınır
</tr-TR>
<fi-FI>
• Widgetit: ”+ Kokous” ja ”+ Tehtävä” eivät enää jumita sovellusta
• Widgetit säilyttävät painikkeet ja tehtävät näytön kääntämisen jälkeen ja keskiyöllä
• Kalenteriwidget vaakasuunnassa: kaksi saraketta
• ”Postilaatikoiden yhteenveto” on nyt ”Omat tilit”, korteissa älykansiot
• Valitse ensimmäinen näkymä: posti, Oma päivä tai Omat tilit
• Älykansiot: ruudut valikossa (koko, järjestys) ja oma kuvake
• Roskaposti: lähettäjä muistetaan, palvelimen merkinnät huomioidaan
</fi-FI>
<hi-IN>
• विजेट: "+ मीटिंग" और "+ कार्य" अब ऐप को अटकाते नहीं
• स्क्रीन घुमाने के बाद और आधी रात को विजेट के बटन और कार्य नहीं खोते
• लैंडस्केप में कैलेंडर विजेट: दो कॉलम
• "मेलबॉक्स सारांश" अब "मेरे खाते" है, कार्ड पर स्मार्ट फ़ोल्डर के साथ
• पहली स्क्रीन चुनें: मेल, "मेरा दिन" या "मेरे खाते"
• स्मार्ट फ़ोल्डर: मेनू में टाइल (आकार, क्रम) और अपना आइकन
• स्पैम: प्रेषक याद रहता है, सर्वर के स्पैम निशान माने जाते हैं
</hi-IN>
<cs-CZ>
• Widgety: „+ Schůzka“ a „+ Úkol“ už aplikaci nezaseknou
• Widgety si po otočení obrazovky a o půlnoci ponechají tlačítka a úkoly
• Widget kalendáře na šířku: dva sloupce
• „Přehled schránek“ je nyní „Moje účty“, s chytrými složkami na kartách
• Volba první obrazovky: pošta, „Můj den“ nebo „Moje účty“
• Chytré složky: dlaždice v nabídce (velikost, pořadí) a vlastní ikona
• Spam: odesílatel se zapamatuje, respektují se označení serveru
</cs-CZ>
<sv-SE>
• Widgetar: ”+ Möte” och ”+ Uppgift” får inte längre appen att hänga sig
• Widgetar behåller knappar och uppgifter efter skärmrotation och vid midnatt
• Kalenderwidget i liggande läge: två kolumner
• ”Översikt över inkorgar” heter nu ”Mina konton”, med smarta mappar på korten
• Välj första skärmen: e-post, Min dag eller Mina konton
• Smarta mappar: rutor i menyn (storlek, ordning) och egen ikon
• Skräppost: avsändaren kommer ihåg, serverns markeringar följs
</sv-SE>
<ja-JP>
• ウィジェット：「+ 会議」「+ タスク」でアプリが固まらなくなりました
• 画面の回転後や深夜0時にも、ウィジェットのボタンとタスクが消えません
• 横向きのカレンダーウィジェット：2列表示
• 「メールボックス一覧」は「マイアカウント」に。カードにスマートフォルダを表示
• 最初の画面を選択：メール、「今日の予定」、「マイアカウント」
• スマートフォルダ：メニューのタイル（サイズ・順序）と好きなアイコン
• 迷惑メール：送信者を記憶し、サーバーの判定にも従います
</ja-JP>
```

## App Store — iPhone, iPad и Mac (ru, en, de, fr)

Без пунктов о виджетах: исправления — у виджетов Android.

```
<ru-RU>
• «Сводка ящиков» теперь «Мои аккаунты»; на карточке ящика — умные папки
• Выбор первого экрана: почта, «Мой день» или «Мои аккаунты»
• Умные папки: плитки в меню (размер, порядок) и свой значок
• Спам: «В спам» запоминает отправителя, отметки спама сервера учитываются
</ru-RU>
<en-US>
• “Mailboxes overview” is now “My accounts”, with smart folders on mailbox cards
• Choose your first screen: mail, My day or My accounts
• Smart folders: tiles in the menu (size, order) and your own icon
• Spam: senders are remembered after “Move to Junk”; server spam marks are honored
</en-US>
<de-DE>
• „Postfach-Übersicht“ heißt jetzt „Meine Konten“, mit intelligenten Ordnern auf den Karten
• Startbildschirm wählen: E-Mail, „Mein Tag“ oder „Meine Konten“
• Intelligente Ordner: Kacheln im Menü (Größe, Reihenfolge) und eigenes Symbol
• Spam: Absender werden gemerkt, Spam-Markierungen des Servers zählen
</de-DE>
<fr-FR>
• « Aperçu des boîtes » devient « Mes comptes », avec dossiers intelligents sur les cartes
• Choix du premier écran : courrier, « Ma journée » ou « Mes comptes »
• Dossiers intelligents : tuiles dans le menu (taille, ordre) et icône au choix
• Spam : expéditeur mémorisé, marquages du serveur pris en compte
</fr-FR>
```
