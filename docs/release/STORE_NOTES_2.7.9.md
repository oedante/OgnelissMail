# «Что нового» — 2.7.9 (180), после 2.7.7 (178)

Просьба владельца 01.12.2026: «на нижней панели почту … можно поменять на
„Мои аккаунты“», «режимы отображения папок — показывать название папок, не
показывать название папок, показ значков убираем», «подними версию».
Уточнение владельца того же дня: «2.7.8 выпустил только во внутренний тест
на Андроид, для iPhone не выпускал» — поэтому тексты обоих магазинов ниже —
изменения **2.7.8 и 2.7.9 вместе**, после 2.7.7 (последней версии у
пользователей Google Play и App Store). Подробно о 2.7.8 —
`STORE_NOTES_2.7.8.md`; шаги владельца — `OWNER_STEPS_2.7.9.md`.

Версия 2.7.9 (180) — одна для всех платформ: iPhone и Mac берут её из
`pubspec.yaml` (`$(FLUTTER_BUILD_NAME)` и `$(FLUTTER_BUILD_NUMBER)` в
`Info.plist`), в Xcode ничего менять не нужно. Выпускать 2.7.8 в App Store
не нужно: следующая версия может идти через одну.

Схема базы — 31 (как в 2.7.8; с 2.7.7 обновляется сама при запуске).
Ключи, `Info.plist`, файлы Xcode, серверы и библиотеки с 2.7.8 не менялись.

## Сделано в 2.7.9

- **«Почта» и «Мои аккаунты» на нижней панели взаимозаменяемы.** Раньше
  «Почту» можно было только переставить. Теперь на её место можно поставить
  «Мои аккаунты» (и обратно): на панели всегда остаётся хотя бы один из этих
  двух разделов. Если «Почты» на панели нет, число непрочитанных писем —
  на значке «Аккаунты». «Настройки → Оформление → Нижняя панель».
- **Подпись раздела на панели — «Аккаунты»** (27 языков): с переименования
  «Сводки ящиков» в «Мои аккаунты» (2.7.8) на нижней панели оставалось
  прежнее «Сводка».
- **Названия папок в ленте — «Показывать» или «Не показывать»** («Настройки
  → Лента и письма → Названия папок в ленте»). Значки папок вместо названий
  (2.7.8) убраны; кто выбрал «Без названий — значки», тому названия не
  показываются, остальным — показываются, как до 2.7.8. 27 языков.
- **Главный экран настроек — без отдельного пункта «Добавить аккаунт»**:
  кнопка «Добавить аккаунт» — на экране «Аккаунты» (и в поиске по
  настройкам).

## Кратко (RU / EN), после 2.7.7

**RU.** Виджеты Android не подвешивают приложение и не ломаются при повороте
и в полночь. «Мои аккаунты» — сводка и счётчики ящиков; можно поставить на
нижнюю панель вместо «Почты». Выбор первого экрана; умные папки — плитками и
со своим значком. Файлы приглашений есть и после ответа, у встречи — файлы и
оформление. «Отменить» у отправляемого письма, перевод — вместе с подписью.
Цвета категорий — как в Outlook, названия папок в ленте можно скрыть. «В
спам» запоминает отправителя, учитываются отметки спама сервера.

**EN.** Android widgets no longer freeze the app or break after rotation and
at midnight. “My accounts” — overview and per-mailbox counters; it can
replace Mail on the bottom bar. Choose your first screen; smart folders as
tiles with your own icon. Invitation files stay available after replying;
meetings show files and formatting. “Undo” while sending; translation
includes the signature. Category colors match Outlook; folder names in the
list can be hidden. “Move to Junk” remembers the sender; server spam marks
are honored.

## Google Play — короткий текст (27 языков), после 2.7.7

Самый длинный — 496 знаков (ro; предел — 500).

```
<ru-RU>
• Виджеты не подвешивают приложение и не ломаются при повороте и в полночь
• «Мои аккаунты»: сводка и счётчики; можно поставить на панель вместо «Почты»
• Выбор первого экрана; умные папки — плитками и со своим значком
• Приглашения: файлы есть и после ответа; у встречи — файлы и оформление
• «Отменить» у отправляемого письма; перевод — вместе с подписью
• Цвета категорий — как в Outlook; названия папок в ленте можно скрыть
• «В спам» запоминает отправителя; учитываются отметки сервера
</ru-RU>
<en-US>
• Widgets no longer freeze the app or break after rotation and at midnight
• “My accounts”: overview and counters; can replace Mail on the bar
• Choose your first screen; smart folders as tiles with your own icon
• Invitations: files stay available after replying; meetings show files and formatting
• “Undo” while sending; translation includes the signature
• Category colors match Outlook; folder names can be hidden
• “Move to Junk” remembers the sender; server spam marks are honored
</en-US>
<de-DE>
• Widgets frieren die App nicht mehr ein, auch nach Drehen und um Mitternacht
• „Meine Konten“: Übersicht und Zähler; auf Wunsch statt „E-Mail“ in der Leiste
• Startbildschirm wählbar; intelligente Ordner als Kacheln, eigenes Symbol
• Einladungen: Dateien auch nach der Antwort; Termine mit Dateien und Formatierung
• „Rückgängig“ beim Senden; Übersetzung samt Signatur
• Kategoriefarben wie in Outlook; Ordnernamen ausblendbar
• „Spam“ merkt sich den Absender; Server-Markierungen zählen
</de-DE>
<fr-FR>
• Les widgets ne bloquent plus l’app, même après rotation et à minuit
• « Mes comptes » : aperçu et compteurs ; peut remplacer « Courrier » dans la barre
• Premier écran au choix ; dossiers intelligents en tuiles, icône au choix
• Invitations : fichiers après réponse ; réunions avec fichiers et formatage
• « Annuler » pendant l’envoi ; traduction avec signature
• Couleurs des catégories d’Outlook ; noms de dossiers masquables
• « Spam » retient l’expéditeur ; marquages du serveur respectés
</fr-FR>
<ar>
• لم تعد الأدوات تجمّد التطبيق وتحتفظ بشكلها بعد تدوير الشاشة وعند منتصف الليل
• «حساباتي»: ملخص وعدّادات وبلاطات؛ ويمكن وضعه بدل «البريد» في الشريط السفلي
• اختيار الشاشة الأولى؛ المجلدات الذكية كبلاطات بأيقونة من اختيارك
• الدعوات: الملفات متاحة بعد الرد؛ الاجتماع يعرض الملفات والتنسيق
• «تراجع» عن رسالة قيد الإرسال؛ الترجمة تشمل التوقيع
• ألوان الفئات كما في Outlook؛ ويمكن إخفاء أسماء المجلدات في القائمة
• «إلى العشوائي» يتذكر المرسل، وتُراعى علامات الخادم
</ar>
<hu-HU>
• A widgetek nem fagyasztják le az appot, forgatás és éjfél után is rendben maradnak
• „Saját fiókok”: áttekintés, számlálók; a sávon a „Levelezés” helyére tehető
• Választható első képernyő; intelligens mappák csempeként, saját ikonnal
• Meghívók: fájlok válasz után is; értekezlet fájlokkal, formázással
• „Visszavonás” küldés közben; a fordításban az aláírás is
• Kategóriaszínek, mint az Outlookban; a mappanevek elrejthetők
• A „Spam” megjegyzi a feladót; a szerver jelöléseit figyeli
</hu-HU>
<vi>
• Tiện ích không còn làm treo ứng dụng, giữ bố cục sau khi xoay màn hình và lúc nửa đêm
• “Tài khoản của tôi”: tổng quan, bộ đếm, ô; có thể thay “Thư” trên thanh dưới
• Chọn màn hình đầu; thư mục thông minh dạng ô với biểu tượng riêng
• Lời mời: tệp vẫn mở được sau khi trả lời; cuộc họp có tệp và định dạng
• “Hoàn tác” thư đang gửi; bản dịch gồm cả chữ ký
• Màu danh mục giống Outlook; có thể ẩn tên thư mục trong danh sách
• “Vào thư rác” ghi nhớ người gửi; tôn trọng đánh dấu của máy chủ
</vi>
<da-DK>
• Widgets får ikke appen til at hænge og holder layoutet efter rotation og ved midnat
• “Mine konti”: overblik, tællere og felter; kan erstatte “Mail” på bundbjælken
• Vælg første skærm; smarte mapper som felter med eget ikon
• Invitationer: filer kan åbnes efter svar; møder viser filer og formatering
• “Fortryd” under afsendelse; oversættelsen tager signaturen med
• Kategorifarver som i Outlook; mappenavne kan skjules
• “Spam” husker afsenderen; serverens markeringer følges
</da-DK>
<iw-IL>
• הווידג׳טים כבר לא מקפיאים את האפליקציה ושומרים על המראה אחרי סיבוב המסך ובחצות
• «החשבונות שלי»: סקירה, מונים ואריחים; אפשר במקום «דואר» בסרגל התחתון
• בחירת המסך הראשון; תיקיות חכמות כאריחים עם סמל לבחירה
• הזמנות: הקבצים זמינים גם אחרי התשובה; בפגישה — קבצים ועיצוב
• «ביטול» להודעה שנשלחת; התרגום כולל את החתימה
• צבעי קטגוריות כמו ב-Outlook; אפשר להסתיר שמות תיקיות ברשימה
• «לספאם» זוכר את השולח; סימוני השרת נלקחים בחשבון
</iw-IL>
<id>
• Widget tak lagi membuat aplikasi macet dan tetap rapi setelah diputar dan tengah malam
• “Akun saya”: ringkasan dan penghitung; bisa menggantikan “Email” di bilah bawah
• Pilih layar pertama; folder pintar sebagai ubin dengan ikon pilihan
• Undangan: file tetap ada setelah membalas; rapat dengan file dan format
• “Urungkan” saat mengirim; terjemahan dengan tanda tangan
• Warna kategori seperti Outlook; nama folder bisa disembunyikan
• “Spam” mengingat pengirim; tanda spam server dipatuhi
</id>
<es-ES>
• Los widgets ya no bloquean la app, ni al girar la pantalla ni a medianoche
• «Mis cuentas»: resumen y contadores; puede sustituir a «Correo» en la barra
• Pantalla inicial a elegir; carpetas inteligentes en mosaico con icono propio
• Invitaciones: archivos tras responder; reuniones con archivos y formato
• «Deshacer» al enviar; traducción con firma
• Colores de categorías como Outlook; nombres de carpetas ocultables
• «A spam» recuerda al remitente; se respetan marcas del servidor
</es-ES>
<it-IT>
• I widget non bloccano più l’app, anche dopo la rotazione e a mezzanotte
• «I miei account»: riepilogo e contatori; può sostituire «Posta» nella barra
• Prima schermata a scelta; cartelle intelligenti a riquadri con icona propria
• Inviti: file disponibili dopo la risposta; riunioni con file e formattazione
• «Annulla» durante l’invio; traduzione con firma
• Colori delle categorie come Outlook; nomi cartelle nascondibili
• «Spam» ricorda il mittente; si rispettano i segni del server
</it-IT>
<zh-CN>
• 小组件不再让应用卡住，旋转屏幕和午夜后布局保持不变
• “我的账户”：概览、计数和磁贴；可在底栏替换“邮件”
• 可选择首屏；智能文件夹以磁贴显示，可选图标
• 邀请：回复后仍可打开附件；会议显示附件和格式
• 正在发送的邮件可“撤销”；翻译包含签名
• 类别颜色与 Outlook 一致；可隐藏列表中的文件夹名称
• “移至垃圾邮件”会记住发件人，并遵循服务器的垃圾邮件标记
</zh-CN>
<ko-KR>
• 위젯이 더 이상 앱을 멈추게 하지 않고, 화면 회전 후와 자정에도 모양을 유지합니다
• “내 계정”: 요약, 개수, 타일; 하단 바에서 “메일” 대신 둘 수 있음
• 첫 화면 선택; 스마트 폴더를 타일로, 원하는 아이콘으로
• 초대: 답장 후에도 파일 열기 가능; 일정에 파일과 서식 표시
• 보내는 중인 메일 “실행 취소”; 번역에 서명 포함
• 카테고리 색상은 Outlook과 동일; 목록의 폴더 이름 숨기기 가능
• “스팸으로” 보낸 사람 기억, 서버 스팸 표시 반영
</ko-KR>
<nl-NL>
• Widgets laten de app niet meer vastlopen, ook na draaien en om middernacht
• ‘Mijn accounts’: overzicht en tellers; kan ‘E-mail’ in de onderbalk vervangen
• Kies je eerste scherm; slimme mappen als tegels met eigen pictogram
• Uitnodigingen: bestanden ook na antwoord; afspraken met bestanden en opmaak
• “Ongedaan maken” bij verzenden; vertaling met handtekening
• Categoriekleuren als in Outlook; mapnamen verbergbaar
• “Naar spam” onthoudt de afzender; servermarkeringen tellen
</nl-NL>
<no-NO>
• Moduler får ikke appen til å henge og holder utseendet etter rotasjon og ved midnatt
• «Mine kontoer»: oversikt, tellere og fliser; kan erstatte «E-post» på bunnlinjen
• Velg første skjerm; smarte mapper som fliser med eget ikon
• Invitasjoner: filer kan åpnes etter svar; møter viser filer og formatering
• «Angre» under sending; oversettelsen tar med signaturen
• Kategorifarger som i Outlook; mappenavn kan skjules
• «Søppelpost» husker avsenderen; serverens markeringer følges
</no-NO>
<pl-PL>
• Widżety nie zawieszają aplikacji i zachowują wygląd po obróceniu ekranu i o północy
• „Moje konta”: podsumowanie, liczniki, kafelki; mogą zastąpić „Pocztę” na pasku
• Wybór pierwszego ekranu; inteligentne foldery jako kafelki z własną ikoną
• Zaproszenia: pliki po odpowiedzi; spotkania z plikami i formatowaniem
• „Cofnij” przy wysyłaniu; tłumaczenie z podpisem
• Kolory kategorii jak w Outlooku; nazwy folderów można ukryć
• „Do spamu” zapamiętuje nadawcę; oznaczenia serwera są uwzględniane
</pl-PL>
<pt-BR>
• Os widgets não travam mais o app e se mantêm após girar a tela e à meia-noite
• “Minhas contas”: resumo e contadores; pode substituir “E-mail” na barra
• Primeira tela à escolha; pastas inteligentes em blocos com ícone próprio
• Convites: arquivos após responder; reuniões com arquivos e formatação
• “Desfazer” durante o envio; tradução com assinatura
• Cores de categorias como no Outlook; nomes das pastas ocultáveis
• “Para spam” lembra o remetente; marcas do servidor são respeitadas
</pt-BR>
<ro>
• Widgeturile nu mai blochează aplicația și rămân intacte după rotire și la miezul nopții
• „Conturile mele”: rezumat și contoare; pot înlocui „E-mail” în bara de jos
• Primul ecran la alegere; dosare inteligente ca plăci, cu pictogramă proprie
• Invitații: fișiere și după răspuns; întâlniri cu fișiere și formatare
• „Anulează” la trimitere; traducere cu semnătură
• Culorile categoriilor ca în Outlook; numele dosarelor pot fi ascunse
• „Spam” reține expeditorul; marcajele serverului contează
</ro>
<sk>
• Widgety už nezasekávajú aplikáciu a po otočení aj o polnoci si zachovajú vzhľad
• „Moje účty“: prehľad, počítadlá, dlaždice; môžu nahradiť „Poštu“ na lište
• Výber prvej obrazovky; inteligentné priečinky ako dlaždice s vlastnou ikonou
• Pozvánky: súbory aj po odpovedi; stretnutia so súbormi a formátovaním
• „Späť“ pri odosielaní; preklad s podpisom
• Farby kategórií ako v Outlooku; názvy priečinkov možno skryť
• „Do spamu“ si zapamätá odosielateľa; rešpektujú sa označenia servera
</sk>
<th>
• วิดเจ็ตไม่ทำให้แอปค้างอีกต่อไป และคงรูปแบบไว้หลังหมุนจอและตอนเที่ยงคืน
• “บัญชีของฉัน”: ภาพรวม ตัวนับ ไทล์ ใช้แทน “อีเมล” บนแถบล่างได้
• เลือกหน้าจอแรกได้ โฟลเดอร์อัจฉริยะเป็นไทล์พร้อมไอคอนที่เลือก
• คำเชิญ: เปิดไฟล์ได้แม้ตอบแล้ว การประชุมแสดงไฟล์และการจัดรูปแบบ
• “เลิกทำ” อีเมลที่กำลังส่ง การแปลรวมลายเซ็นด้วย
• สีหมวดหมู่เหมือน Outlook ซ่อนชื่อโฟลเดอร์ในรายการได้
• “ย้ายไปสแปม” จำผู้ส่ง และเคารพเครื่องหมายสแปมของเซิร์ฟเวอร์
</th>
<tr-TR>
• Widget'lar artık uygulamayı dondurmuyor; döndürmede ve gece yarısı bozulmuyor
• “Hesaplarım”: özet, sayaçlar, kutucuklar; alt çubukta “Posta” yerine konabilir
• İlk ekranı seçin; akıllı klasörler kendi simgesiyle kutucuk olarak
• Davetler: yanıttan sonra da dosyalar; toplantıda dosyalar ve biçimlendirme
• Gönderirken “Geri al”; çeviri imzayla birlikte
• Kategori renkleri Outlook'taki gibi; klasör adları gizlenebilir
• “İstenmeyene” göndereni hatırlar; sunucu işaretleri dikkate alınır
</tr-TR>
<fi-FI>
• Widgetit eivät jumita sovellusta ja pysyvät ehjinä kääntämisen jälkeen ja keskiyöllä
• ”Omat tilit”: yhteenveto ja laskurit; voi korvata Sähköpostin alapalkissa
• Valitse aloitusnäkymä; älykansiot ruutuina omalla kuvakkeella
• Kutsut: tiedostot myös vastauksen jälkeen; kokouksessa tiedostot ja muotoilu
• ”Kumoa” lähettäessä; käännös allekirjoituksineen
• Luokkien värit kuten Outlookissa; kansioiden nimet voi piilottaa
• ”Roskapostiin” muistaa lähettäjän; palvelimen merkinnät huomioidaan
</fi-FI>
<hi-IN>
• विजेट अब ऐप को नहीं अटकाते और स्क्रीन घुमाने व आधी रात के बाद भी ठीक रहते हैं
• "मेरे खाते": सारांश, गिनती, टाइलें; निचली पट्टी पर "मेल" की जगह रख सकते हैं
• पहली स्क्रीन चुनें; स्मार्ट फ़ोल्डर टाइल के रूप में, अपने आइकन के साथ
• निमंत्रण: जवाब के बाद भी फ़ाइलें; मीटिंग में फ़ाइलें और फ़ॉर्मेटिंग
• भेजते समय "पूर्ववत करें"; अनुवाद में हस्ताक्षर भी
• श्रेणी के रंग Outlook जैसे; सूची में फ़ोल्डर नाम छिपा सकते हैं
• "स्पैम में" प्रेषक याद रखता है; सर्वर के निशान माने जाते हैं
</hi-IN>
<cs-CZ>
• Widgety už nezasekávají aplikaci a po otočení i o půlnoci si drží vzhled
• „Moje účty“: přehled, počítadla, dlaždice; mohou nahradit „Poštu“ na liště
• Volba první obrazovky; chytré složky jako dlaždice s vlastní ikonou
• Pozvánky: soubory i po odpovědi; schůzky se soubory a formátováním
• „Zpět“ při odesílání; překlad s podpisem
• Barvy kategorií jako v Outlooku; názvy složek lze skrýt
• „Do spamu“ si zapamatuje odesílatele; respektují se označení serveru
</cs-CZ>
<sv-SE>
• Widgetar får inte appen att hänga sig och behåller utseendet efter rotation och vid midnatt
• ”Mina konton”: översikt, räknare, rutor; kan ersätta ”E-post” i nedre fältet
• Välj första skärmen; smarta mappar som rutor med egen ikon
• Inbjudningar: filer kan öppnas efter svar; möten visar filer och formatering
• ”Ångra” under sändning; översättningen tar med signaturen
• Kategorifärger som i Outlook; mappnamn kan döljas
• ”Till skräppost” minns avsändaren; serverns markeringar följs
</sv-SE>
<ja-JP>
• ウィジェットでアプリが固まらなくなり、画面の回転後や深夜0時も表示が崩れません
• 「マイアカウント」：概要・件数・タイル。下部バーで「メール」と入れ替え可能
• 最初の画面を選択可能。スマートフォルダはタイル表示、アイコンも選べます
• 招待：返信後もファイルを開けます。会議にファイルと書式を表示
• 送信中のメールを「取り消し」。翻訳に署名も含めます
• カテゴリの色はOutlookと同じ。一覧のフォルダ名は非表示にも可能
• 「迷惑メールへ」で送信者を記憶し、サーバーの判定にも従います
</ja-JP>
```

## App Store — iPhone, iPad и Mac (ru, en, de, fr), после 2.7.7

Без пункта о виджетах: исправления — у виджетов Android.

```
<ru-RU>
• «Мои аккаунты»: сводка и счётчики; можно поставить на панель вместо «Почты»
• Выбор первого экрана; умные папки — плитками и со своим значком
• Приглашения: файлы есть и после ответа; у встречи — файлы и оформление
• «Отменить» у отправляемого письма; перевод — вместе с подписью
• Цвета категорий — как в Outlook; названия папок в ленте можно скрыть
• «В спам» запоминает отправителя; учитываются отметки сервера
</ru-RU>
<en-US>
• “My accounts”: overview and counters; can replace Mail on the bar
• Choose your first screen; smart folders as tiles with your own icon
• Invitations: files stay available after replying; meetings show files and formatting
• “Undo” while sending; translation includes the signature
• Category colors match Outlook; folder names can be hidden
• “Move to Junk” remembers the sender; server spam marks are honored
</en-US>
<de-DE>
• „Meine Konten“: Übersicht und Zähler; auf Wunsch statt „E-Mail“ in der Leiste
• Startbildschirm wählbar; intelligente Ordner als Kacheln, eigenes Symbol
• Einladungen: Dateien auch nach der Antwort; Termine mit Dateien und Formatierung
• „Rückgängig“ beim Senden; Übersetzung samt Signatur
• Kategoriefarben wie in Outlook; Ordnernamen ausblendbar
• „Spam“ merkt sich den Absender; Server-Markierungen zählen
</de-DE>
<fr-FR>
• « Mes comptes » : aperçu et compteurs ; peut remplacer « Courrier » dans la barre
• Premier écran au choix ; dossiers intelligents en tuiles, icône au choix
• Invitations : fichiers après réponse ; réunions avec fichiers et formatage
• « Annuler » pendant l’envoi ; traduction avec signature
• Couleurs des catégories d’Outlook ; noms de dossiers masquables
• « Spam » retient l’expéditeur ; marquages du serveur respectés
</fr-FR>
```
