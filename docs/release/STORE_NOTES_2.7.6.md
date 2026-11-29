# «Что нового» — 2.7.6 (177), после 2.7.4 (175)

Просьба владельца 29.11.2026: «Подними версию и сделай файл что нового для
2.7.5 и 2.7.6 совместно». 2.7.5 (176) в магазины не выходила, поэтому здесь —
всё, что сделано после сборки 2.7.4: сначала новое в 2.7.6, затем 2.7.5.
Тексты магазинов — сразу обо всём. Шаги владельца — `OWNER_STEPS_2.7.6.md`.
Зависимости, схема базы, ключи, манифест Android и серверы не менялись; в
`ios/Runner/Info.plist` — схема ссылки и группа приложений для расширения
«Поделиться» (с 2.7.5; файлы Xcode не менялись — расширение подключает
владелец); новые файлы — рисунки погоды `assets/weather/`.

## Сделано в 2.7.6

- **Умные папки** (просьба владельца 29.11.2026: «умная папка поиска, которая
  не уходит на сервер, с фильтрами — подход популярен в Gmail и Outlook»).
  Раздел «Умные папки» в боковом меню — между «Папками» и «Избранным». Папка
  — это отбор писем по условиям, только на этом устройстве: письма остаются
  в своих папках, не копируются, не считаются дважды и не дают лишних
  уведомлений; работает для всех ящиков (Exchange, IMAP, Gmail и др.).
  Условия — те же, что у фильтров ленты (непрочитанные, с флажком, мне
  лично, упоминания, с вложениями, VIP, на контроле, позже), а также
  категория, отправитель (имя, адрес или домен; несколько — через
  запятую), слова (в теме, тексте и вложениях — без учёта регистра), период
  и ящики; все условия — вместе. Готовые папки: «Непрочитанные», «С
  флажком», «Мне лично» (включены), «С вложениями», «Непрочитанные за
  неделю», «Упоминания» (выключены). Любую папку — и свою — можно выключить:
  она пропадает из меню, как папка в «Синхронизации папок». «Настроить» у
  раздела — список с выключателями, порядок перетаскиванием, создание и
  правка; удержание папки в меню — изменить или скрыть. В «⋮» ленты —
  «Сохранить как умную папку»: текущий фильтр, категория или поиск
  становятся папкой. У папки — число непрочитанных; «Назад» — из папки в
  ленту по умолчанию.
- **«Папки» и «Умные папки» в меню сворачиваются** касанием подписи (просьба
  владельца: свернуть папки и пользоваться только умными).
- **«Избранное» без отборов, по группам** (просьба владельца 29.11.2026: «у
  нас теперь умные папки — убрать лишнее из Избранного, поделить на
  категории»). Непрочитанные, с флагом, на контроле, позже, VIP и с
  вложениями ушли из «Избранного» в умные папки: включённые там раньше —
  включёнными умными папками (новые готовые: «На контроле», «Позже», «VIP»).
  «Настроить избранное» — группы «Почта» и «Разделы», ссылка на «Умные папки».
- **«Мой день», карточка «Сейчас»** (замечания владельца 29.11.2026): города
  листаются жестом по всей карточке, а не только по строке часов («зона
  пролистывания очень узкая»); температура крупнее, под ней — мягкая подложка
  цвета карточки, рисунок погоды тусклее («температура теряется на фоне»).
- Отбор ленты по категории Exchange (не тегу на телефоне) показывал не все
  письма: в SQL категория находилась, а при точной проверке отсекалась.
- **Погода в «Моём дне» — рисунки владельца** (просьба владельца 29.11.2026:
  «мне не нравится погода»). Вместо рисунка кодом — картинки, нарисованные
  владельцем, нарезанные с прозрачным фоном (`assets/weather/`, около 390 КБ):
  солнце (в ясный мороз от −5° — голубое зимнее), луна, облака, месяц с
  тучами, туман, капли, дождь, ливень, снег, мелкий снег, гроза. «Ясно с
  облаками» — солнце или луна с облаком, мокрый снег — капли и мелкий снег.
  Рисунок справа во всю высоту карточки и бледнеет к левому краю — часы и
  текст остаются чистыми; в тёмной теме — чуть бледнее.
- **Категории Outlook у писем по ActiveSync** (замечание владельца
  29.11.2026: «категории можно присвоить только объектам календаря, а
  письмам нет, и в ленте они не видны»). ActiveSync не читал категории писем
  вовсе. Теперь категории, поставленные в Outlook, видны в ленте и в письме;
  снятые в Outlook — снимаются и здесь. В окне «Категории» у писем Exchange —
  и категории, что уже стоят у писем ящика (у ящика без EWS главного списка
  категорий Outlook нет).
- **Окно «Категории» — два раздела** (просьба владельца 29.11.2026: «можно
  только разделить на стандартные (цвета) и категории Ogneliss»): сверху
  «Стандартные (цвета)» — у писем Exchange главный список категорий Outlook,
  если он получен, иначе шесть цветных («Красная категория»…) названиями на
  языке ящика; ниже — «Категории Ogneliss»: свои категории приложения и
  прочие, что стоят у писем. Вместо списка — плашки одного размера, по две
  в ряд (на широком экране — по три; просьба владельца: «чтобы использовать
  меньше места»): отмеченная — цветом категории и галочкой, у части писем —
  чертой; цвет — касанием значка или удержанием плашки. Кнопка та же —
  «Категории» (в меню письма, в «Ещё» карточки по удержанию, для выделенных
  писем); строка письма в ленте не окрашивается — категории видны цветными
  метками, как раньше.
- **Категории встреч в календаре** (просьба владельца 29.11.2026: «посмотри,
  как категории в календаре сделаны — скорее всего тоже от локализации
  зависят»). Цвет встречи уходит в Exchange стандартной категорией, и её
  название бралось по языку приложения: ящику с английскими названиями
  уходила «Красная категория» — в Outlook новая, без цвета. Теперь язык
  названий — как у самого ящика (по категориям его писем, главному списку
  категорий и встречам). Своя категория встречи из Outlook («Праздники»),
  которой нет среди цветов приложения, раньше снималась при любом изменении
  встречи (время, тема) — теперь категории трогаются, только когда меняют
  цвет. Цвета категорий у встреч и писем — одни и те же (у календаря были
  свои оттенки): «Красная категория» в почте и в календаре одного цвета;
  встречи, сохранённые раньше, перекрашиваются при следующей синхронизации
  календаря (у ActiveSync — полная раз в неделю).
- **Категории при написании письма** (просьба владельца 29.11.2026): «⋮» в
  окне письма → «Категории». Выбранные — метками под темой; письмо уходит, и
  его копия в «Отправленных» получает эти категории (Exchange — на сервере,
  видны в Outlook; остальные ящики — на телефоне). Так же — у отправки по
  расписанию.

## Сделано в 2.7.5 (не выходила отдельно)

- **Вложения: своего лимита 25 МБ больше нет** (просьба пользователей 4PDA
  27.11.2026: «снять лимит и ориентироваться на лимиты сервера»). Пока
  сервер лимит не назвал (политика Exchange или ответ «письмо слишком
  большое»), файлы добавляются без проверки, строка размера — «Письмо:
  N МБ» с пояснением «?». Сервер не примет — причина видна, лимит
  запоминается для ящика, дальше проверка по нему.
- **@-упоминания при написании** (просьбы владельца «доделать @ФИО» и
  28.11.2026: «@ганиев» — пусто): «@» и начало имени в тексте письма —
  строка подходящих людей прямо над клавиатурой (раньше она пряталась за
  клавиатурой): адресаты письма, контакты (избранные и частые), отправители
  писем, а у ящиков Exchange — и адресная книга организации (коллеги, с
  которыми ещё не переписывались). Выбор вставляет упоминание, как в Outlook
  (Outlook и веб-почта его узнают), и добавляет человека в «Кому». Входящие
  упоминания — как раньше (фильтр «Упоминания»).
- **Флаг и срок — одна кнопка везде** (замечания владельца 27 и 28.11.2026):
  «Флаг» в меню письма, в «Ещё» карточки по удержанию в ленте и в панели
  команд широкого экрана открывает выбор: сегодня, завтра, на этой неделе,
  на следующей неделе, без даты, «Снять флажок». Отдельной кнопки «Срок
  флажка» больше нет.
- **Категории с цветами вместо тегов** (замечания владельца 27 и 28.11.2026):
  - «Добавить тег» и «Категории Outlook» — одна кнопка «Категории»: у
    Exchange категории уходят на сервер (видны в Outlook), прежние теги
    переходят в категории; у остальных ящиков — на телефоне;
  - у каждой категории — цвет: категории ящика Exchange — цветом из Outlook
    (главный список категорий ящика), стандартные («Красная категория»…) —
    своим, остальные — постоянным цветом палитры; свой цвет — кружком слева
    (и «Цвет по умолчанию»). В ленте, в карточке по удержанию, в письме и в
    отборе «По категории» — категории их цветами;
  - **цвет — и в Outlook** (решение владельца 28.11.2026): выбранный цвет
    уходит в главный список категорий ящиков Exchange (Microsoft 365 —
    через Microsoft Graph, иначе EWS), категории, которой там нет, —
    добавляется; Outlook и веб-почта красят её тем же цветом. В окне выбора —
    цвета Outlook. Без связи или если сервер отказал — цвет остаётся в
    приложении. Список категорий и цвета из Outlook — раз в час (было раз в
    сутки) и при открытии «Категорий»;
  - **несколько писем сразу**: выделите письма → «Категории» (в «⋮» и в
    сводке выделения на планшете). Категория, которая есть у части писем,
    отмечена чертой: касание — поставить всем, ещё раз — снять у всех, ещё
    раз — оставить как было;
  - «Настройки → Категории»: цвет у каждой категории, ниже — категории
    Outlook ваших ящиков Exchange.
- **Контакты: звонок и SMS на полный номер** (просьба владельца
  28.11.2026). Полный номер — с кодом страны или города; короткий внутренний
  («39-397») — только звонок. Карточка контакта: кнопки «Звонок» и «SMS»
  (звонок — на полный номер, если он есть; SMS — на мобильный, иначе на
  рабочий), у полного номера в «Связи» — значок SMS; «Ещё» карточки по
  удержанию — «SMS»; карточка человека из письма — «Звонок» и «SMS».
  Удержание кнопки звонка в списке — SMS и мессенджеры номера.
- **Добавочные номера** (замечание владельца 28.11.2026: «39-397 — добавочный,
  позвонить можно, зная основной номер»). Звонок на добавочный (до 6 цифр)
  коллеге — контакту с доменом своего рабочего ящика (Exchange или
  отмеченного «рабочим»; короткий номер приходит из адресной книги
  Exchange): приложение один раз спрашивает основной номер организации
  (для этого домена, например `corp.example`) и запоминает его;
  дальше набирает основной номер, а после ответа — добавочный (пауза в
  номере, как «доб.» в телефонной книге). «Набрать как есть» — для звонка
  с рабочего телефона. Сменить основной номер — удержание номера →
  «Основной номер организации». У остальных контактов (общедоступная
  почта, другие организации, без адреса) добавочный набирается как есть.
  Номер с «доб. 123» набирается так же:
  основной, после ответа — добавочный (раньше цифры добавочного
  дописывались к номеру). На добавочные и номера с «доб.» SMS не
  предлагается.
- **Беседа под письмом — настройка** (просьба владельца 28.11.2026: «работает
  только при открытии из уведомления, из программы — нет»). Под письмом —
  цепочка беседы; при группировке бесед лента открывает беседу из
  нескольких писем экраном беседы, а письмо — с него, и там цепочка не
  показывалась (беседа на предыдущем экране). «Настройки → Почта → Беседа
  под письмом»: «Всегда» (и с экрана беседы), «При открытии из
  уведомления» (по умолчанию, как было: и из поиска, ссылки, виджета —
  когда письмо открыто не с экрана беседы), «Никогда».
- **Мобильный интернет** (журнал пользователя 27.11.2026):
  - **письмо не уходило, если сразу свернуть приложение** (Android): письмо
    начало уходить, через 3 с приложение свернули — Android 12+ его
    заморозил, и отправка встала до следующего открытия («прервана, статус
    неизвестен»). Теперь, пока идёт отправка или проверка почты, свёрнутое
    приложение ставит короткую задачу системе (до 3 минут) — его не
    замораживают, письмо уходит. На iPhone так было и раньше, но отправку
    из «Исходящих» (с 2.7.4 — все письма) защита не видела — исправлено;
  - **проверка ящика висела 90 с на входе**: ответ сервера Яндекса на вход
    потерялся, приложение ждало общий срок ответа — 3 минуты. Теперь на
    вход — 25 с, затем одно новое подключение;
  - **Gmail по паролю приложения**: на каждой проверке приложение ходило в
    календарь и контакты Google и получало отказ (161 запрос за сутки) —
    Google пускает туда только по входу через Google. Теперь не ходит;
  - в журнале — сколько этап синхронизации шёл на самом деле (было «не
    завершился за 180 с» при обрыве через 90).
- **Флажок «Сегодня» из Outlook во вчерашнем дне** (4PDA, 28.11.2026):
  срок брался из UtcDueDate (местная полночь в UTC — к востоку от Гринвича
  это вчерашний день по UTC). Теперь день — из плавающей DueDate. Так же
  исправлены флажки, поставленные самим приложением.
- **Задачи: «На этой неделе» — до конца календарной недели** и группа «На
  следующей неделе» (4PDA: в субботу задачи на понедельник–четверг стояли
  в «На этой неделе»).
- **Выбор адресатов** (4PDA: «нажимаю на значок человека — выбора контактов
  нет»): окно сразу показывает контакты всех ящиков и телефона —
  избранные, частые, затем по имени. **Импорт контактов с телефона** больше
  не создаёт дублей (ни с контактами Google и Exchange, ни при повторном
  импорте).
- **Погода в «Моём дне»** (просьбы владельца 27.11.2026): рисунок погоды
  фоном карточки «Сейчас» — солнце, луна ночью, облака, туман, дождь,
  снег, гроза (бледно, справа, за значком погоды; город — пролистанный).
  Окно погоды открывается на том городе, по которому нажали; нажатие на
  город в списке — его прогноз по часам. «В виджетах» — залитой кнопкой,
  заметно и в монохромной теме.
- **iPhone** (жалобы пользователей): при прикреплении — пункт «Фото и
  видео» (галерея; «Файл с устройства» на iPhone открывает «Файлы», где
  галереи нет). «Поделиться»: приложение появится в списке после
  подключения расширения в Xcode (шаги владельца, раздел 2) — код
  расширения готов.

## Кратко (RU / EN)

**RU.** Умные папки — свои отборы писем в меню, только на устройстве;
@-упоминания с подсказками из контактов и адресной книги; категории
с цветами, как в Outlook: в ленте, при написании письма, сразу для
нескольких писем, цвет уходит в Outlook, у встреч — на языке ящика; флажок и срок
одной кнопкой; новые рисунки погоды в «Моём дне»; вложения — по лимиту
сервера; звонок и SMS контактам, добавочные — через основной номер; письмо
уходит, даже если сразу свернуть приложение; беседа под письмом — по
настройке; на iPhone — фото из галереи; исправления дат флажков и
группировки задач.

**EN.** Smart folders — your own email filters in the menu, kept on the
device; @mentions with suggestions from contacts and the company directory;
colour categories like in Outlook: in the list, while writing, for several
emails at once, colours synced to Outlook, meeting categories in the mailbox
language;
flag and due date in one button; new weather pictures in My day; attachments
limited only by your server; call and SMS for contacts, extensions via the
main number; email is sent even if you minimize the app right away;
conversation below the email as you choose; iPhone: photos from the gallery;
fixes for flag dates and task grouping.

## Google Play — короткий текст (27 языков)

Самый длинный — 492 знаков (fr-FR; предел — 500).

```
<ru-RU>
• Умные папки: свои отборы писем прямо в меню
• @-упоминания: подсказки из контактов и адресной книги организации
• Категории с цветами, как в Outlook: в ленте, при написании, сразу для нескольких писем
• Флажок и срок — одной кнопкой
• Новые рисунки погоды в «Моём дне»
• Контакты: звонок и SMS, добавочные — через основной номер
• Надёжнее на мобильном интернете: письмо уходит, даже если свернуть приложение
• Вложения — по лимиту вашего сервера
</ru-RU>
<en-US>
• Smart folders: your own email filters right in the menu
• @mentions with suggestions from contacts and the company directory
• Colour categories like in Outlook: in the list, while writing, for several emails at once
• Flag and due date in one button
• New weather pictures in My day
• Contacts: call and SMS; extensions via the main number
• More reliable on mobile data: email is sent even if you minimize the app
• Attachments limited only by your server
</en-US>
<de-DE>
• Intelligente Ordner: eigene E-Mail-Filter direkt im Menü
• @-Erwähnungen mit Vorschlägen aus Kontakten und dem Firmenverzeichnis
• Farbkategorien wie in Outlook: in der Liste, beim Schreiben, für mehrere E-Mails
• Flagge und Fälligkeit mit einer Taste
• Neue Wetterbilder in „Mein Tag“
• Kontakte: Anruf und SMS; Durchwahl über die Hauptnummer
• Zuverlässiger im Mobilfunk: E-Mails gehen raus, auch wenn die App minimiert wird
• Anhänge nur durch Ihren Server begrenzt
</de-DE>
<fr-FR>
• Dossiers intelligents : vos propres filtres dans le menu
• Mentions @ : suggestions des contacts et de l’annuaire de l’entreprise
• Catégories de couleur comme dans Outlook : dans la liste, à la rédaction, en lot
• Indicateur et échéance en un seul bouton
• Nouvelles images météo dans « Ma journée »
• Contacts : appel et SMS ; postes via le numéro principal
• Plus fiable en données mobiles : le message part même si l’app est réduite
• Pièces jointes limitées seulement par votre serveur
</fr-FR>
<ar>
• المجلدات الذكية: عوامل تصفية خاصة بك في القائمة
• الإشارات @: اقتراحات من جهات الاتصال ودليل المؤسسة
• فئات ملونة كما في Outlook: في القائمة وعند الكتابة ولعدة رسائل معًا
• العلم وتاريخ الاستحقاق بزر واحد
• صور طقس جديدة في «يومي»
• جهات الاتصال: اتصال وSMS؛ الأرقام الداخلية عبر الرقم الرئيسي
• موثوقية أعلى على بيانات الجوال: تُرسل الرسالة حتى عند تصغير التطبيق
• المرفقات محدودة بخادمك فقط
</ar>
<hu-HU>
• Intelligens mappák: saját levélszűrők a menüben
• @-említések: javaslatok a névjegyekből és a céges címjegyzékből
• Színes kategóriák, mint az Outlookban: a listában, íráskor, több levélre is
• Zászló és határidő egy gombbal
• Új időjárásképek a „Napom” nézetben
• Névjegyek: hívás és SMS; mellékek a fő számon át
• Megbízhatóbb mobilneten: a levél akkor is elmegy, ha az alkalmazást háttérbe teszi
• A mellékletek korlátja csak a szerveré
</hu-HU>
<vi>
• Thư mục thông minh: bộ lọc email của riêng bạn ngay trong menu
• Nhắc tên @: gợi ý từ danh bạ và danh bạ công ty
• Danh mục màu như Outlook: trong danh sách, khi soạn, cho nhiều thư cùng lúc
• Cờ và hạn chót trong một nút
• Hình thời tiết mới trong Ngày của tôi
• Danh bạ: gọi và SMS; số máy lẻ qua số chính
• Ổn định hơn với dữ liệu di động: thư vẫn được gửi khi thu nhỏ ứng dụng
• Tệp đính kèm chỉ giới hạn theo máy chủ của bạn
</vi>
<da-DK>
• Smarte mapper: dine egne mailfiltre direkte i menuen
• @-omtaler: forslag fra kontakter og firmaets adressebog
• Farvekategorier som i Outlook: i listen, når du skriver, for flere mails på én gang
• Flag og forfaldsdato med én knap
• Nye vejrbilleder i Min dag
• Kontakter: opkald og sms; lokalnumre via hovednummeret
• Mere stabil på mobildata: mailen sendes, selv om appen minimeres
• Vedhæftninger begrænses kun af din server
</da-DK>
<iw-IL>
• תיקיות חכמות: מסננים משלך ישירות בתפריט
• אזכורים עם @: הצעות מאנשי הקשר ומספר הכתובות של הארגון
• קטגוריות צבעוניות כמו ב-Outlook: ברשימה, בכתיבה, לכמה הודעות בבת אחת
• דגל ותאריך יעד בכפתור אחד
• תמונות מזג אוויר חדשות ב„היום שלי”
• אנשי קשר: שיחה ו-SMS; שלוחות דרך המספר הראשי
• אמין יותר בגלישה סלולרית: ההודעה נשלחת גם כשממזערים את האפליקציה
• קבצים מצורפים מוגבלים רק לפי השרת שלכם
</iw-IL>
<id>
• Folder pintar: filter email Anda sendiri langsung di menu
• Sebutan @: saran dari kontak dan direktori perusahaan
• Kategori berwarna seperti Outlook: di daftar, saat menulis, untuk beberapa email sekaligus
• Bendera dan tenggat dalam satu tombol
• Gambar cuaca baru di Hari Saya
• Kontak: telepon dan SMS; ekstensi lewat nomor utama
• Lebih andal di data seluler: email tetap terkirim meski aplikasi diminimalkan
• Lampiran hanya dibatasi oleh server Anda
</id>
<es-ES>
• Carpetas inteligentes: tus propios filtros en el menú
• Menciones con @: sugerencias de contactos y del directorio de la empresa
• Categorías de color como en Outlook: en la lista, al escribir, en varios correos a la vez
• Marca y vencimiento en un solo botón
• Nuevas imágenes del tiempo en Mi día
• Contactos: llamada y SMS; extensiones por el número principal
• Más fiable con datos móviles: el correo se envía aunque minimices la app
• Adjuntos limitados solo por tu servidor
</es-ES>
<it-IT>
• Cartelle smart: i tuoi filtri email direttamente nel menu
• Menzioni @: suggerimenti da contatti e rubrica aziendale
• Categorie a colori come in Outlook: nell’elenco, mentre scrivi, su più email insieme
• Contrassegno e scadenza in un solo pulsante
• Nuove immagini meteo in La mia giornata
• Contatti: chiamata e SMS; interni tramite il numero principale
• Più affidabile con i dati mobili: l’email parte anche se riduci l’app
• Allegati limitati solo dal tuo server
</it-IT>
<zh-CN>
• 智能文件夹：在菜单中使用自定义邮件筛选
• @提及：从联系人和公司通讯录中给出建议
• 与 Outlook 一致的彩色类别：在列表中、写邮件时，也可一次用于多封邮件
• 旗标与截止日期合为一个按钮
• “我的一天”中全新的天气图
• 联系人：拨打电话和发短信；分机通过总机拨打
• 移动网络下更可靠：即使把应用最小化，邮件也会发出
• 附件大小仅受您的服务器限制
</zh-CN>
<ko-KR>
• 스마트 폴더: 메뉴에서 바로 쓰는 나만의 메일 필터
• @멘션: 연락처와 회사 주소록에서 추천
• Outlook과 같은 색상 범주: 목록, 작성 중, 여러 메일에 한 번에
• 플래그와 기한을 버튼 하나로
• 내 하루에 새 날씨 그림
• 연락처: 전화와 문자, 내선은 대표 번호로
• 모바일 데이터에서 더 안정적: 앱을 내려도 메일이 전송됩니다
• 첨부 파일은 서버 한도만 적용
</ko-KR>
<nl-NL>
• Slimme mappen: je eigen e-mailfilters direct in het menu
• @-vermeldingen: suggesties uit contacten en het bedrijfsadresboek
• Kleurcategorieën zoals in Outlook: in de lijst, tijdens het schrijven, voor meerdere mails
• Vlag en vervaldatum in één knop
• Nieuwe weerafbeeldingen in Mijn dag
• Contacten: bellen en sms; toestellen via het hoofdnummer
• Betrouwbaarder op mobiele data: de mail gaat ook als je de app minimaliseert
• Bijlagen alleen beperkt door je server
</nl-NL>
<no-NO>
• Smarte mapper: egne e-postfiltre rett i menyen
• @-omtaler: forslag fra kontakter og firmaets adressebok
• Fargekategorier som i Outlook: i listen, når du skriver, for flere e-poster samtidig
• Flagg og forfallsdato med én knapp
• Nye værbilder i Min dag
• Kontakter: ring og send SMS; internnumre via hovednummeret
• Mer stabil på mobildata: e-posten sendes selv om appen minimeres
• Vedlegg begrenses bare av serveren din
</no-NO>
<pl-PL>
• Inteligentne foldery: własne filtry poczty w menu
• Wzmianki @: podpowiedzi z kontaktów i książki adresowej firmy
• Kolorowe kategorie jak w Outlooku: na liście, przy pisaniu, dla wielu wiadomości naraz
• Flaga i termin jednym przyciskiem
• Nowe obrazy pogody w Moim dniu
• Kontakty: połączenie i SMS; numery wewnętrzne przez numer główny
• Pewniej na danych komórkowych: wiadomość wychodzi nawet po zminimalizowaniu aplikacji
• Załączniki ogranicza tylko Twój serwer
</pl-PL>
<pt-BR>
• Pastas inteligentes: seus próprios filtros direto no menu
• Menções com @: sugestões dos contatos e do diretório da empresa
• Categorias coloridas como no Outlook: na lista, ao escrever, em vários e-mails
• Sinalizador e prazo em um só botão
• Novas imagens do clima em Meu dia
• Contatos: ligação e SMS; ramais pelo número principal
• Mais confiável nos dados móveis: o e-mail é enviado mesmo com o app minimizado
• Anexos limitados apenas pelo seu servidor
</pt-BR>
<ro>
• Dosare inteligente: propriile filtre de e-mail în meniu
• Mențiuni @: sugestii din contacte și agenda companiei
• Categorii colorate ca în Outlook: în listă, la scriere, pentru mai multe mesaje
• Steag și termen într-un singur buton
• Imagini meteo noi în Ziua mea
• Contacte: apel și SMS; interioare prin numărul principal
• Mai fiabil pe date mobile: mesajul pleacă și dacă minimizați aplicația
• Atașamente limitate doar de serverul dvs.
</ro>
<sk>
• Inteligentné priečinky: vlastné filtre pošty priamo v ponuke
• Zmienky @: návrhy z kontaktov a firemného adresára
• Farebné kategórie ako v Outlooku: v zozname, pri písaní, pre viac správ naraz
• Príznak a termín jedným tlačidlom
• Nové obrázky počasia v Mojom dni
• Kontakty: hovor a SMS; klapky cez hlavné číslo
• Spoľahlivejšie na mobilných dátach: správa odíde, aj keď aplikáciu minimalizujete
• Prílohy obmedzuje len váš server
</sk>
<th>
• โฟลเดอร์อัจฉริยะ: ตัวกรองอีเมลของคุณเองในเมนู
• กล่าวถึงด้วย @: คำแนะนำจากรายชื่อติดต่อและสมุดที่อยู่ขององค์กร
• หมวดหมู่สีแบบ Outlook: ในรายการ ขณะเขียน และกับหลายอีเมลพร้อมกัน
• ธงและวันครบกำหนดในปุ่มเดียว
• ภาพสภาพอากาศใหม่ใน วันของฉัน
• รายชื่อติดต่อ: โทรและ SMS; หมายเลขต่อผ่านหมายเลขหลัก
• เสถียรขึ้นบนเน็ตมือถือ: อีเมลยังส่งได้แม้ย่อแอป
• ไฟล์แนบจำกัดตามเซิร์ฟเวอร์ของคุณเท่านั้น
</th>
<tr-TR>
• Akıllı klasörler: menüde kendi e-posta filtreleriniz
• @ bahsetme: kişilerden ve şirket rehberinden öneriler
• Outlook'taki gibi renkli kategoriler: listede, yazarken, birden çok e-postada
• Bayrak ve son tarih tek düğmede
• Günüm'de yeni hava durumu resimleri
• Kişiler: arama ve SMS; dahililer ana numara üzerinden
• Mobil veride daha güvenilir: uygulama küçültülse de e-posta gider
• Ekler yalnızca sunucunuzun sınırına bağlı
</tr-TR>
<fi-FI>
• Älykansiot: omat sähköpostisuodattimet suoraan valikossa
• @-maininnat: ehdotukset yhteystiedoista ja yrityksen osoitteistosta
• Väriluokat kuten Outlookissa: listassa, kirjoittaessa, useaan viestiin kerralla
• Lippu ja määräpäivä yhdellä painikkeella
• Uudet sääkuvat Minun päiväni -näkymässä
• Yhteystiedot: puhelu ja tekstiviesti; alanumerot päänumeron kautta
• Luotettavampi mobiilidatalla: viesti lähtee, vaikka sovellus pienennetään
• Liitteitä rajoittaa vain palvelimesi
</fi-FI>
<hi-IN>
• स्मार्ट फ़ोल्डर: मेनू में ही अपने ईमेल फ़िल्टर
• @ उल्लेख: संपर्कों और कंपनी निर्देशिका से सुझाव
• Outlook जैसी रंगीन श्रेणियाँ: सूची में, लिखते समय, कई ईमेल पर एक साथ
• फ़्लैग और नियत तारीख एक ही बटन में
• मेरा दिन में मौसम के नए चित्र
• संपर्क: कॉल और SMS; एक्सटेंशन मुख्य नंबर से
• मोबाइल डेटा पर अधिक भरोसेमंद: ऐप छोटा करने पर भी ईमेल भेजा जाता है
• अटैचमेंट की सीमा अब सिर्फ़ आपके सर्वर की
</hi-IN>
<cs-CZ>
• Chytré složky: vlastní filtry pošty přímo v nabídce
• Zmínky @: návrhy z kontaktů a firemního adresáře
• Barevné kategorie jako v Outlooku: v seznamu, při psaní, pro více zpráv najednou
• Příznak a termín jedním tlačítkem
• Nové obrázky počasí v Mém dni
• Kontakty: hovor a SMS; linky přes hlavní číslo
• Spolehlivější na mobilních datech: zpráva odejde, i když aplikaci minimalizujete
• Přílohy omezuje jen váš server
</cs-CZ>
<sv-SE>
• Smarta mappar: egna mejlfilter direkt i menyn
• @-omnämnanden: förslag från kontakter och företagets adressbok
• Färgkategorier som i Outlook: i listan, när du skriver, för flera mejl på en gång
• Flagga och förfallodatum med en knapp
• Nya väderbilder i Min dag
• Kontakter: samtal och sms; anknytningar via huvudnumret
• Stabilare på mobildata: mejlet skickas även om appen minimeras
• Bilagor begränsas bara av din server
</sv-SE>
<ja-JP>
• スマートフォルダ：メニューから使える自分だけのメール絞り込み
• @メンション：連絡先と社内アドレス帳から候補を表示
• Outlook と同じ色分類：一覧、作成中、複数のメールにまとめて
• フラグと期限を 1 つのボタンで
• 「マイデイ」に新しい天気のイラスト
• 連絡先：電話と SMS、内線は代表番号経由
• モバイル通信で安定：アプリを最小化してもメールが送信されます
• 添付ファイルの上限はサーバーの制限のみ
</ja-JP>
```

## App Store — iPhone, iPad и Mac (ru, en, de, fr)

```
<ru-RU>
• Умные папки: свои отборы писем прямо в меню
• @-упоминания: подсказки из контактов и адресной книги организации
• Категории с цветами, как в Outlook: в ленте, при написании, сразу для нескольких писем
• Флажок и срок — одной кнопкой
• Новые рисунки погоды в «Моём дне»
• Контакты: звонок и SMS, добавочные — через основной номер
• Надёжнее на мобильном интернете: письмо уходит, даже если свернуть приложение
• Вложения — по лимиту вашего сервера
</ru-RU>
<en-US>
• Smart folders: your own email filters right in the menu
• @mentions with suggestions from contacts and the company directory
• Colour categories like in Outlook: in the list, while writing, for several emails at once
• Flag and due date in one button
• New weather pictures in My day
• Contacts: call and SMS; extensions via the main number
• More reliable on mobile data: email is sent even if you minimize the app
• Attachments limited only by your server
</en-US>
<de-DE>
• Intelligente Ordner: eigene E-Mail-Filter direkt im Menü
• @-Erwähnungen mit Vorschlägen aus Kontakten und dem Firmenverzeichnis
• Farbkategorien wie in Outlook: in der Liste, beim Schreiben, für mehrere E-Mails
• Flagge und Fälligkeit mit einer Taste
• Neue Wetterbilder in „Mein Tag“
• Kontakte: Anruf und SMS; Durchwahl über die Hauptnummer
• Zuverlässiger im Mobilfunk: E-Mails gehen raus, auch wenn die App minimiert wird
• Anhänge nur durch Ihren Server begrenzt
</de-DE>
<fr-FR>
• Dossiers intelligents : vos propres filtres dans le menu
• Mentions @ : suggestions des contacts et de l’annuaire de l’entreprise
• Catégories de couleur comme dans Outlook : dans la liste, à la rédaction, en lot
• Indicateur et échéance en un seul bouton
• Nouvelles images météo dans « Ma journée »
• Contacts : appel et SMS ; postes via le numéro principal
• Plus fiable en données mobiles : le message part même si l’app est réduite
• Pièces jointes limitées seulement par votre serveur
</fr-FR>
```
