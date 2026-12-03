# «Что нового» — 2.7.11 (182), после 2.7.7 (178)

Срочный выпуск (владелец 03.12.2026: «у меня и другого пользователя
приложение зависает после сна и вылетает в процессе работы — надо срочно
исправлять»). У пользователей Google Play и App Store — 2.7.7, поэтому
тексты магазинов — изменения 2.7.8–2.7.11 вместе, **те же, что для 2.7.10**. Шаги владельца —
`OWNER_STEPS_2.7.11.md`. Схема базы — 31, ключи, `Info.plist`, файлы Xcode,
серверы и библиотеки с 2.7.10 не менялись.

## Сделано в 2.7.11

- **Белый экран после сна и падение при открытии письма** (Android 14+;
  журналы и видео 02–03.12.2026). Окно письма и редактор — встроенные окна
  WebView; с новым встраиванием (HCPP) телефон владельца падал в отрисовке
  сразу после открытия письма и ответа, а белый экран с логотипом бывал и
  после восстановления push (3 случая из 3 — с HCPP), и при обычном
  запуске. HCPP выключен у всех (однократно при первом запуске 2.7.11) и по
  умолчанию — прежнее встраивание работает везде. Включить снова — «Настройки
  → Расширенные настройки → Графика»; если с ним упадёт — выключится сам.
  Восстановление push после закрытия системой (2.7.10) остаётся. Падение
  с HCPP вызывает бета-версия Android System WebView 160 (с заводской 137
  и с 158.0.8127.46 работает; проверка владельца 03.12.2026), а не Flutter
  и не библиотеки.
- **Белый экран после восстановления push — и без HCPP** (диагностика
  владельца 03.12.2026, 09:28). Восстановление поднимает приложение без
  окна, а запуск ждал ответа системы на режим окна (поворот, «под
  системными панелями»); без окна Flutter такие вызовы молча пропускает —
  запуск висел, в журнале ни строки, почту проверяла только фоновая
  задача, открытое окно было белым. Теперь запуск не ждёт ответа, а когда
  окно появится — режим окна ставится ещё раз
  (`lib/core/platform/startup_system_ui.dart`).
- **Версия WebView в диагностике и отметка у HCPP** (решение владельца
  03.12.2026). В строке «Графика:» журнала и диагностики — версия Android
  System WebView. При сбое HCPP приложение запоминает версию WebView, с
  которой он упал (при первом чтении после сбоя, если сбою меньше суток), и
  пишет под выключателем HCPP: та же версия — «несовместим с текущей версией
  WebView», WebView обновился — «можно попробовать снова». Версию даёт
  flutter_inappwebview (`getCurrentWebViewPackage`) — новых библиотек и
  кода Android нет. HCPP по-прежнему выключен по умолчанию.
- **Календарь Exchange: встреча с большими файлами** (ActiveSync 16, встреча
  из письма). Шлюз перед Exchange отвечал 403 на большой запрос, и на
  экране было «Ошибка: Bad state: EAS Sync/Add (Calendar): нет ответа
  (HTTP 403)». Теперь — вопрос «Создать без файлов?» (файлы остаются в
  письме); прочие «нет ответа» — понятным текстом «Сервер не ответил —
  встреча не сохранена», подробности в журнале.
- **Сборка Android — на Flutter 3.50.1** (решение владельца 03.12.2026), как
  iPhone, Mac и проверочная сборка на GitHub; `pubspec.lock` подобран под
  3.50, на Windows сборка 2.7.10 шла на 3.47.7.

## Сделано в 2.7.10

- **Gmail: письмо, о котором сообщил push, загружается сразу.** Журнал
  01.12.2026: в 14:22 Gmail мгновенно сообщил о новом письме, проверка
  сразу после — «новых 0», уведомление пришло в 14:42. Счётчик следующего
  номера письма (UIDNEXT) у сервера ещё не обновился, а быстрая проверка
  смотрела только на него. Теперь, если писем стало больше, новые номера
  называет сам сервер. Касается всех ящиков IMAP с быстрой синхронизацией
  (Gmail, iCloud и др.).
- **Exchange: проверка не засыпает вместе с телефоном.** Шлюз перед
  Exchange обрывает push (HTTP 502) по 6–17 раз в час; после частых обрывов
  приложение переходило на короткие запросы, а паузы между ними с погасшим
  экраном стояли — 12 и 16 минут без проверок. Теперь паузы считаются по
  часам, а свёрнутое приложение остаётся на push (повтор через 3 с после
  обрыва).
- **Push возвращается сам, если система закрыла приложение** (Android).
  Журнал 01.12.2026: в 02:00 система закрыла приложение, и push молчал до
  10:49, пока приложение не открыли. Теперь, если у ящика «Мгновенно» или
  «По расписанию», будильник проверки или сигнал сервера поднимает службу и
  приложение без окна — push работает снова, без открытия приложения.
- **Сигналы сервера — высокого приоритета** (Android, решение владельца
  01.12.2026): будят телефон и в глубоком сне (обычные ночью доходили раз в
  2 часа). Вернуть обычный приоритет для всех — строка на сервере сигналов,
  без новой сборки (`OWNER_STEPS_2.7.10.md`).
- **Диагностика будильника фоновой проверки** (Android): в отчёте
  диагностики — последние события будильника (сработал, проверил или
  отложил, не смог поднять службу). Нужна, чтобы разобрать ночь, когда
  система закрыла приложение и проверок по будильнику не было. Заодно
  проверка по будильнику больше не ждёт прежнюю, застрявшую в очереди.

## Кратко (RU / EN), после 2.7.7

**RU.** Виджеты Android не подвешивают приложение и не ломаются при повороте
и в полночь. Новые письма приходят без задержек: исправлен push Gmail и
Exchange. «Мои аккаунты» — сводка и счётчики; можно поставить на панель
вместо «Почты». Выбор первого экрана; умные папки — плитками и со своим
значком. Файлы приглашений есть и после ответа, у встречи — файлы и
оформление. «Отменить» у отправляемого письма, перевод — вместе с подписью.
Цвета категорий — как в Outlook; «В спам» запоминает отправителя.

**EN.** Android widgets no longer freeze the app or break after rotation and
at midnight. New mail arrives without delays: Gmail and Exchange push fixed.
“My accounts” — overview and counters; it can replace Mail on the bottom
bar. Choose your first screen; smart folders as tiles with your own icon.
Invitation files stay available after replying; meetings show files and
formatting. “Undo” while sending; translation includes the signature.
Category colors match Outlook; “Move to Junk” remembers the sender.

## Google Play — короткий текст (27 языков), после 2.7.7

Самый длинный — 499 знаков (it-IT; предел — 500).

```
<ru-RU>
• Виджеты не подвешивают приложение и не ломаются при повороте и в полночь
• Новые письма приходят без задержек: исправлен push Gmail и Exchange
• «Мои аккаунты»: сводка и счётчики; можно поставить на панель вместо «Почты»
• Выбор первого экрана; умные папки — плитками и со своим значком
• Приглашения: файлы есть и после ответа; у встречи — файлы и оформление
• «Отменить» у отправляемого письма; перевод — вместе с подписью
• Цвета категорий — как в Outlook; «В спам» запоминает отправителя
</ru-RU>
<en-US>
• Widgets no longer freeze the app or break after rotation and at midnight
• New mail arrives without delays: Gmail and Exchange push fixed
• “My accounts”: overview and counters; can replace Mail on the bar
• Choose your first screen; smart folders as tiles with your own icon
• Invitations: files stay available after replying; meetings show files and formatting
• “Undo” while sending; translation includes the signature
• Category colors match Outlook; “Move to Junk” remembers the sender
</en-US>
<de-DE>
• Widgets frieren die App nicht mehr ein, auch nach Drehen und um Mitternacht
• Neue E-Mails ohne Verzögerung: Gmail- und Exchange-Push repariert
• „Meine Konten“: Übersicht und Zähler; auch statt „E-Mail“ in der Leiste
• Startbildschirm wählbar; intelligente Ordner als Kacheln, eigenes Symbol
• Einladungen: Dateien auch nach der Antwort; Termine mit Dateien, Formatierung
• „Rückgängig“ beim Senden; Übersetzung samt Signatur
• Kategoriefarben wie in Outlook; „Spam“ merkt sich den Absender
</de-DE>
<fr-FR>
• Les widgets ne bloquent plus l’app, même après rotation et à minuit
• Nouveaux e-mails sans retard : push Gmail et Exchange corrigé
• « Mes comptes » : aperçu et compteurs ; peut remplacer « Courrier » dans la barre
• Premier écran au choix ; dossiers intelligents en tuiles, icône au choix
• Invitations : fichiers après réponse ; réunions avec fichiers et formatage
• « Annuler » pendant l’envoi ; traduction avec signature
• Couleurs des catégories d’Outlook ; « Spam » retient l’expéditeur
</fr-FR>
<ar>
• لم تعد الأدوات تجمّد التطبيق وتحتفظ بشكلها بعد تدوير الشاشة وعند منتصف الليل
• تصل الرسائل الجديدة دون تأخير: إصلاح الدفع في Gmail وExchange
• «حساباتي»: ملخص وعدّادات وبلاطات؛ ويمكن وضعه بدل «البريد» في الشريط السفلي
• اختيار الشاشة الأولى؛ المجلدات الذكية كبلاطات بأيقونة من اختيارك
• الدعوات: الملفات متاحة بعد الرد؛ الاجتماع يعرض الملفات والتنسيق
• «تراجع» عن رسالة قيد الإرسال؛ الترجمة تشمل التوقيع
• ألوان الفئات كما في Outlook؛ و«إلى العشوائي» يتذكر المرسل
</ar>
<hu-HU>
• A widgetek nem fagyasztják le az appot, forgatás és éjfél után is rendben vannak
• Új levelek késés nélkül: javítva a Gmail és Exchange push
• „Saját fiókok”: áttekintés, számlálók; a sávon a „Levelezés” helyére tehető
• Választható első képernyő; intelligens mappák csempeként, saját ikonnal
• Meghívók: fájlok válasz után is; értekezlet fájlokkal, formázással
• „Visszavonás” küldés közben; a fordításban az aláírás is
• Kategóriaszínek, mint az Outlookban; a „Spam” megjegyzi a feladót
</hu-HU>
<vi>
• Tiện ích không còn làm treo ứng dụng, giữ bố cục sau khi xoay màn hình và lúc nửa đêm
• Thư mới đến không chậm trễ: đã sửa push Gmail và Exchange
• “Tài khoản của tôi”: tổng quan, bộ đếm, ô; có thể thay “Thư” trên thanh dưới
• Chọn màn hình đầu; thư mục thông minh dạng ô với biểu tượng riêng
• Lời mời: tệp vẫn mở được sau khi trả lời; cuộc họp có tệp và định dạng
• “Hoàn tác” thư đang gửi; bản dịch gồm cả chữ ký
• Màu danh mục giống Outlook; “Vào thư rác” ghi nhớ người gửi
</vi>
<da-DK>
• Widgets får ikke appen til at hænge og holder layoutet efter rotation og ved midnat
• Ny post kommer uden forsinkelse: push for Gmail og Exchange rettet
• “Mine konti”: overblik, tællere og felter; kan erstatte “Mail” på bundbjælken
• Vælg første skærm; smarte mapper som felter med eget ikon
• Invitationer: filer kan åbnes efter svar; møder viser filer og formatering
• “Fortryd” under afsendelse; oversættelsen tager signaturen med
• Kategorifarver som i Outlook; “Spam” husker afsenderen
</da-DK>
<iw-IL>
• הווידג׳טים כבר לא מקפיאים את האפליקציה ושומרים על המראה אחרי סיבוב המסך ובחצות
• דואר חדש מגיע בלי עיכוב: תוקן push של Gmail ו-Exchange
• «החשבונות שלי»: סקירה, מונים ואריחים; אפשר במקום «דואר» בסרגל התחתון
• בחירת המסך הראשון; תיקיות חכמות כאריחים עם סמל לבחירה
• הזמנות: הקבצים זמינים גם אחרי התשובה; בפגישה — קבצים ועיצוב
• «ביטול» להודעה שנשלחת; התרגום כולל את החתימה
• צבעי קטגוריות כמו ב-Outlook; «לספאם» זוכר את השולח
</iw-IL>
<id>
• Widget tak lagi membuat aplikasi macet dan tetap rapi setelah diputar dan tengah malam
• Email baru tiba tanpa tertunda: push Gmail dan Exchange diperbaiki
• “Akun saya”: ringkasan dan penghitung; bisa menggantikan “Email” di bilah
• Pilih layar pertama; folder pintar sebagai ubin dengan ikon pilihan
• Undangan: file tetap ada setelah membalas; rapat dengan file dan format
• “Urungkan” saat mengirim; terjemahan dengan tanda tangan
• Warna kategori seperti Outlook; “Spam” mengingat pengirim
</id>
<es-ES>
• Los widgets ya no bloquean la app, ni al girar la pantalla ni a medianoche
• El correo nuevo llega sin retrasos: push de Gmail y Exchange corregido
• «Mis cuentas»: resumen y contadores; puede sustituir a «Correo» en la barra
• Pantalla inicial a elegir; carpetas inteligentes en mosaico con icono propio
• Invitaciones: archivos tras responder; reuniones con archivos y formato
• «Deshacer» al enviar; traducción con firma
• Colores de categorías como Outlook; «A spam» recuerda al remitente
</es-ES>
<it-IT>
• I widget non bloccano più l’app, anche dopo la rotazione e a mezzanotte
• La nuova posta arriva senza ritardi: push di Gmail ed Exchange corretto
• «I miei account»: riepilogo e contatori; può sostituire «Posta» nella barra
• Prima schermata a scelta; cartelle intelligenti a riquadri con icona propria
• Inviti: file disponibili dopo la risposta; riunioni con file e formattazione
• «Annulla» durante l’invio; traduzione con firma
• Colori delle categorie come Outlook; «Spam» ricorda il mittente
</it-IT>
<zh-CN>
• 小组件不再让应用卡住，旋转屏幕和午夜后布局保持不变
• 新邮件不再延迟：修复了 Gmail 和 Exchange 推送
• “我的账户”：概览、计数和磁贴；可在底栏替换“邮件”
• 可选择首屏；智能文件夹以磁贴显示，可选图标
• 邀请：回复后仍可打开附件；会议显示附件和格式
• 正在发送的邮件可“撤销”；翻译包含签名
• 类别颜色与 Outlook 一致；“移至垃圾邮件”会记住发件人
</zh-CN>
<ko-KR>
• 위젯이 더 이상 앱을 멈추게 하지 않고, 화면 회전 후와 자정에도 모양을 유지합니다
• 새 메일이 지연 없이 도착: Gmail·Exchange 푸시 수정
• “내 계정”: 요약, 개수, 타일; 하단 바에서 “메일” 대신 둘 수 있음
• 첫 화면 선택; 스마트 폴더를 타일로, 원하는 아이콘으로
• 초대: 답장 후에도 파일 열기 가능; 일정에 파일과 서식 표시
• 보내는 중인 메일 “실행 취소”; 번역에 서명 포함
• 카테고리 색상은 Outlook과 동일; “스팸으로” 보낸 사람 기억
</ko-KR>
<nl-NL>
• Widgets laten de app niet meer vastlopen, ook na draaien en om middernacht
• Nieuwe mail zonder vertraging: push voor Gmail en Exchange hersteld
• ‘Mijn accounts’: overzicht en tellers; kan ‘E-mail’ in de balk vervangen
• Kies je eerste scherm; slimme mappen als tegels met eigen pictogram
• Uitnodigingen: bestanden ook na antwoord; afspraken met bestanden en opmaak
• “Ongedaan maken” bij verzenden; vertaling met handtekening
• Categoriekleuren als in Outlook; “Naar spam” onthoudt de afzender
</nl-NL>
<no-NO>
• Moduler får ikke appen til å henge og holder utseendet etter rotasjon og ved midnatt
• Ny e-post kommer uten forsinkelse: push for Gmail og Exchange fikset
• «Mine kontoer»: oversikt, tellere og fliser; kan erstatte «E-post» på bunnlinjen
• Velg første skjerm; smarte mapper som fliser med eget ikon
• Invitasjoner: filer kan åpnes etter svar; møter viser filer og formatering
• «Angre» under sending; oversettelsen tar med signaturen
• Kategorifarger som i Outlook; «Søppelpost» husker avsenderen
</no-NO>
<pl-PL>
• Widżety nie zawieszają aplikacji i zachowują wygląd po obróceniu ekranu i o północy
• Nowa poczta bez opóźnień: poprawiony push Gmail i Exchange
• „Moje konta”: podsumowanie, liczniki, kafelki; mogą zastąpić „Pocztę” na pasku
• Wybór pierwszego ekranu; inteligentne foldery jako kafelki z własną ikoną
• Zaproszenia: pliki po odpowiedzi; spotkania z plikami i formatowaniem
• „Cofnij” przy wysyłaniu; tłumaczenie z podpisem
• Kolory kategorii jak w Outlooku; „Do spamu” zapamiętuje nadawcę
</pl-PL>
<pt-BR>
• Os widgets não travam mais o app e se mantêm após girar a tela e à meia-noite
• Novos e-mails chegam sem atraso: push do Gmail e Exchange corrigido
• “Minhas contas”: resumo e contadores; pode substituir “E-mail” na barra
• Primeira tela à escolha; pastas inteligentes em blocos com ícone próprio
• Convites: arquivos após responder; reuniões com arquivos e formatação
• “Desfazer” durante o envio; tradução com assinatura
• Cores de categorias como no Outlook; “Para spam” lembra o remetente
</pt-BR>
<ro>
• Widgeturile nu mai blochează aplicația, nici după rotire sau la miezul nopții
• E-mailurile noi sosesc fără întârziere: push Gmail și Exchange reparat
• „Conturile mele”: rezumat și contoare; pot înlocui „E-mail” în bara de jos
• Primul ecran la alegere; dosare inteligente ca plăci, cu pictogramă proprie
• Invitații: fișiere și după răspuns; întâlniri cu fișiere și formatare
• „Anulează” la trimitere; traducere cu semnătură
• Culorile categoriilor ca în Outlook; „Spam” reține expeditorul
</ro>
<sk>
• Widgety už nezasekávajú aplikáciu a po otočení aj o polnoci si zachovajú vzhľad
• Nová pošta prichádza bez oneskorenia: opravený push Gmail a Exchange
• „Moje účty“: prehľad, počítadlá, dlaždice; môžu nahradiť „Poštu“ na lište
• Výber prvej obrazovky; inteligentné priečinky ako dlaždice s vlastnou ikonou
• Pozvánky: súbory aj po odpovedi; stretnutia so súbormi a formátovaním
• „Späť“ pri odosielaní; preklad s podpisom
• Farby kategórií ako v Outlooku; „Do spamu“ si zapamätá odosielateľa
</sk>
<th>
• วิดเจ็ตไม่ทำให้แอปค้างอีกต่อไป และคงรูปแบบไว้หลังหมุนจอและตอนเที่ยงคืน
• อีเมลใหม่มาถึงไม่ล่าช้า: แก้ไขพุชของ Gmail และ Exchange
• “บัญชีของฉัน”: ภาพรวม ตัวนับ ไทล์ ใช้แทน “อีเมล” บนแถบล่างได้
• เลือกหน้าจอแรกได้ โฟลเดอร์อัจฉริยะเป็นไทล์พร้อมไอคอนที่เลือก
• คำเชิญ: เปิดไฟล์ได้แม้ตอบแล้ว การประชุมแสดงไฟล์และการจัดรูปแบบ
• “เลิกทำ” อีเมลที่กำลังส่ง การแปลรวมลายเซ็นด้วย
• สีหมวดหมู่เหมือน Outlook “ย้ายไปสแปม” จำผู้ส่ง
</th>
<tr-TR>
• Widget'lar artık uygulamayı dondurmuyor; döndürmede ve gece yarısı bozulmuyor
• Yeni postalar gecikmeden gelir: Gmail ve Exchange push düzeltildi
• “Hesaplarım”: özet, sayaçlar, kutucuklar; alt çubukta “Posta” yerine konabilir
• İlk ekranı seçin; akıllı klasörler kendi simgesiyle kutucuk olarak
• Davetler: yanıttan sonra da dosyalar; toplantıda dosyalar ve biçimlendirme
• Gönderirken “Geri al”; çeviri imzayla birlikte
• Kategori renkleri Outlook'taki gibi; “İstenmeyene” göndereni hatırlar
</tr-TR>
<fi-FI>
• Widgetit eivät jumita sovellusta ja pysyvät ehjinä kääntämisen jälkeen ja keskiyöllä
• Uudet viestit saapuvat viiveettä: Gmailin ja Exchangen push korjattu
• ”Omat tilit”: yhteenveto ja laskurit; voi korvata Sähköpostin alapalkissa
• Valitse aloitusnäkymä; älykansiot ruutuina omalla kuvakkeella
• Kutsut: tiedostot myös vastauksen jälkeen; kokouksessa tiedostot ja muotoilu
• ”Kumoa” lähettäessä; käännös allekirjoituksineen
• Luokkien värit kuten Outlookissa; ”Roskapostiin” muistaa lähettäjän
</fi-FI>
<hi-IN>
• विजेट अब ऐप को नहीं अटकाते और स्क्रीन घुमाने व आधी रात के बाद भी ठीक रहते हैं
• नए मेल बिना देरी के आते हैं: Gmail और Exchange पुश ठीक किया गया
• "मेरे खाते": सारांश, गिनती, टाइलें; निचली पट्टी पर "मेल" की जगह रख सकते हैं
• पहली स्क्रीन चुनें; स्मार्ट फ़ोल्डर टाइल के रूप में, अपने आइकन के साथ
• निमंत्रण: जवाब के बाद भी फ़ाइलें; मीटिंग में फ़ाइलें और फ़ॉर्मेटिंग
• भेजते समय "पूर्ववत करें"; अनुवाद में हस्ताक्षर भी
• श्रेणी के रंग Outlook जैसे; "स्पैम में" प्रेषक याद रखता है
</hi-IN>
<cs-CZ>
• Widgety už nezasekávají aplikaci a po otočení i o půlnoci si drží vzhled
• Nová pošta přichází bez zpoždění: opraven push Gmail a Exchange
• „Moje účty“: přehled, počítadla, dlaždice; mohou nahradit „Poštu“ na liště
• Volba první obrazovky; chytré složky jako dlaždice s vlastní ikonou
• Pozvánky: soubory i po odpovědi; schůzky se soubory a formátováním
• „Zpět“ při odesílání; překlad s podpisem
• Barvy kategorií jako v Outlooku; „Do spamu“ si zapamatuje odesílatele
</cs-CZ>
<sv-SE>
• Widgetar får inte appen att hänga sig och håller sig hela efter rotation och midnatt
• Ny e-post utan fördröjning: push för Gmail och Exchange åtgärdad
• ”Mina konton”: översikt, räknare, rutor; kan ersätta ”E-post” i nedre fältet
• Välj första skärmen; smarta mappar som rutor med egen ikon
• Inbjudningar: filer kan öppnas efter svar; möten visar filer och formatering
• ”Ångra” under sändning; översättningen tar med signaturen
• Kategorifärger som i Outlook; ”Till skräppost” minns avsändaren
</sv-SE>
<ja-JP>
• ウィジェットでアプリが固まらなくなり、画面の回転後や深夜0時も表示が崩れません
• 新着メールが遅れずに届きます：Gmail と Exchange のプッシュを修正
• 「マイアカウント」：概要・件数・タイル。下部バーで「メール」と入れ替え可能
• 最初の画面を選択可能。スマートフォルダはタイル表示、アイコンも選べます
• 招待：返信後もファイルを開けます。会議にファイルと書式を表示
• 送信中のメールを「取り消し」。翻訳に署名も含めます
• カテゴリの色はOutlookと同じ。「迷惑メールへ」で送信者を記憶
</ja-JP>
```

## App Store — iPhone, iPad и Mac (ru, en, de, fr), после 2.7.7

Без пункта о виджетах: исправления — у виджетов Android.

```
<ru-RU>
• Новые письма приходят без задержек: исправлен push Gmail и Exchange
• «Мои аккаунты»: сводка и счётчики; можно поставить на панель вместо «Почты»
• Выбор первого экрана; умные папки — плитками и со своим значком
• Приглашения: файлы есть и после ответа; у встречи — файлы и оформление
• «Отменить» у отправляемого письма; перевод — вместе с подписью
• Цвета категорий — как в Outlook; «В спам» запоминает отправителя
</ru-RU>
<en-US>
• New mail arrives without delays: Gmail and Exchange push fixed
• “My accounts”: overview and counters; can replace Mail on the bar
• Choose your first screen; smart folders as tiles with your own icon
• Invitations: files stay available after replying; meetings show files and formatting
• “Undo” while sending; translation includes the signature
• Category colors match Outlook; “Move to Junk” remembers the sender
</en-US>
<de-DE>
• Neue E-Mails ohne Verzögerung: Gmail- und Exchange-Push repariert
• „Meine Konten“: Übersicht und Zähler; auch statt „E-Mail“ in der Leiste
• Startbildschirm wählbar; intelligente Ordner als Kacheln, eigenes Symbol
• Einladungen: Dateien auch nach der Antwort; Termine mit Dateien, Formatierung
• „Rückgängig“ beim Senden; Übersetzung samt Signatur
• Kategoriefarben wie in Outlook; „Spam“ merkt sich den Absender
</de-DE>
<fr-FR>
• Nouveaux e-mails sans retard : push Gmail et Exchange corrigé
• « Mes comptes » : aperçu et compteurs ; peut remplacer « Courrier » dans la barre
• Premier écran au choix ; dossiers intelligents en tuiles, icône au choix
• Invitations : fichiers après réponse ; réunions avec fichiers et formatage
• « Annuler » pendant l’envoi ; traduction avec signature
• Couleurs des catégories d’Outlook ; « Spam » retient l’expéditeur
</fr-FR>
```
