# «Что нового» — 2.7.23 (195), после 2.7.22 (194)

Версию 2.7.23 владелец попросил 17.12.2026 («Предложение принимается.
Делай, подними версию и пришли архив и что нового») по отзыву пользователя
на форуме «Не синхронизируются письма в папках в почте на iOS», там же —
«Может ещё можно сделать полосу загрузки при длительной синхронизации, чтобы
пользователь понимал, что загрузка ещё идёт. Или иной индикатор загрузки».
Тег `v2.7.22` владелец поставил на `89a23bd1` (PR #227, 15.12: остров под
письмом и в карточке контакта). Поэтому 2.7.23 = слитое 16.12 после тега
(PR #230 — плотный остров над письмом, свои кнопки под письмом, новое письмо
островом, раздел 4.38 HANDOFF; PR #231 — «Весь период», 4.39; подробно —
`STORE_NOTES_2.7.22.md`, «Сделано с 2.7.20», «Из 2.7.22», пункты с 16.12)
и проверка папок Exchange при открытии, повтор после 502 шлюза и индикатор
загрузки (раздел 4.40), а 19.12 — рывки в первые секунды после запуска на
Android (раздел 4.41; диагностика владельца 17.12: «При открытии приложения
после долгого сна тормозит интерфейс»), белая вспышка при запуске и
понятная ошибка входа в Яндекс (раздел 4.42), а вторым PR 19.12 — цепочка
фона и уведомлений по той же диагностике (4.43; владелец: «Давай пройдемся
по всей цепочке в фоне и работе с уведомлениями и исправим и
оптимизирует»), «Входящие» на «Мои аккаунты» и список папок по нажатию на
название папки по отзыву с форума (4.44) и виджеты iPhone как на Android
(4.45; владелец: «давай поправим в версии для ios виджеты. Они сильно
отличаются от android по виду и функционалу»). Шаги владельца —
`OWNER_STEPS_2.7.23.md`.

С `v2.7.22` изменены код Dart (синхронизация, движок ActiveSync, адресная
книга, лента, «Мои аккаунты», открытое и новое письмо, настройки кнопок,
уведомления) и строки интерфейса (4 новых на 27 языках: 3 — шторка «Кнопки
под письмом», 1 — «Загрузка писем: …»; 2 дополненных; ещё 2 новых — виджет
«Непрочитанные» iPhone), Kotlin (новый `ScheduledAlive.kt`, методы
`scheduledLost` и `cancelShown` в `ForegroundSyncPlugin.kt`, метод
`nightMode` в `GraphicsMode.kt`, `HomeWidgets.kt`), Swift виджетов
(`OgnelissWidgets.swift`) и ночной цвет заставки Android
(`values-night/colors.xml`); 20.12 — Swift расширения уведомлений
(`MailCheck.swift`, `ExtConfig.swift`) и новый `CodeClipboard.java` в
пакете `ogneliss_native_http` («Копировать код»). Схема базы (31),
библиотеки, серверы, `Info.plist`, `AndroidManifest.xml` и файлы Xcode с
2.7.22 не менялись, новых файлов Swift нет; строки интерфейса для
«Копировать код» уже были переведены.

**Какие тексты брать.** Основные тексты ниже — «после 2.7.22» (сборка из
тега `v2.7.22`), по шесть пунктов в Google Play и App Store. Если в магазин ушла сборка 2.7.22 из архива
16.12 (с «Весь период» и своими кнопками) — в конце файла.

## Сделано с 2.7.22

Из 16.12 (после тега, подробно — `STORE_NOTES_2.7.22.md`):

- **Над письмом остров почти непрозрачный** (владелец: «Прозрачность нижней
  панели иногда не позволяет разглядеть обозначение кнопок на ней»). В
  текстах — в четвёртом пункте («подписи лучше читаются»).
- **Свои кнопки под письмом** (владелец: «эти кнопки нельзя изменить, а
  только изменить порядок»). В текстах — четвёртый пункт.
- **Новое письмо — островом** (владелец: «В новом письме старая нижняя
  панель»). В текстах — пятый пункт.
- **«Весь период» — вся почта, а не последний год** (отзыв пользователя на
  форуме). В текстах — третий пункт.

Из 2.7.23 (17.12):

- **Свои папки Exchange проверяются при открытии** (отзыв пользователя на
  форуме: «Не синхронизируются письма в папках в почте на iOS»). Папки, в
  которые правила Outlook складывают почту, сами не проверялись — только
  если потянуть ленту вниз, и в них лежали письма недельной давности. Теперь
  при открытии такой папки ящика Exchange (ActiveSync или EWS) — проверка в фоне, не
  чаще раза в 2 минуты; без сети, при «только Wi-Fi» без Wi-Fi и в ящике
  «Только вручную» — нет. IMAP — без изменений. В текстах — первый пункт.
- **«Потянуть вниз» не пропускается после сбоя сервера.** Ответ 502 от шлюза
  перед Exchange на 20 секунд выключал обновление открытой папки; теперь
  жест и проверка при открытии идут сразу. В тексты не входит (часть
  первого пункта).
- **Повтор порции после 502/504 шлюза** — один, через 3 секунды: загрузка
  большой папки идёт дальше, а не обрывается. В текстах — во втором пункте
  («продолжается после кратких сбоев сервера»: повтор один, при долгом сбое
  загрузка всё же останавливается).
- **Индикатор долгой загрузки папки** (владелец: «Может ещё можно сделать
  полосу загрузки при длительной синхронизации»). Если открытая папка
  загружается дольше 2 секунд — вверху ленты тонкая бегущая полоса (без
  процента: Exchange не сообщает, сколько осталось), под заголовком —
  «Обновление…», затем «Загрузка писем: 1 250». В текстах — второй пункт.

Из 2.7.23 (19.12):

- **Android: без рывков в первые секунды после запуска** (диагностика
  владельца 17.12: «При открытии приложения после долгого сна тормозит
  интерфейс»). При каждом запуске приложение заново ставило в систему все
  напоминания о встречах (у владельца — 44), и каждое занимало главный поток
  на ~0,3 с: лента дёргалась на 9–10-й секунде, «интерфейс стоял» до 1,6 с.
  Теперь — только новые и изменённые, если прошлый процесс закрыт
  смахиванием из недавних (будильники системы на месте); после «Остановить»,
  перезагрузки и на iPhone — все, как раньше. Значок ящика в напоминании —
  файлом, а не байтами. В текстах Google Play — шестой пункт.
- **Без белой вспышки при запуске в тёмной теме** (отзыв пользователя на
  форуме: «при входе в программу на долю секунды как бы появляется
  заставка, вспышка белым цветом, в результате бьёт по глазам, в 2.7.12 не
  было такого»). С 2.7.14 после системной заставки идёт не тёмная
  заставка приложения, а белый экран со знаком — и фон системной заставки
  на Android тоже был белым всегда. Теперь оба — по теме телефона (тёмный
  `#161A1E`, как у заставки iPhone); на Android 12+ системная заставка
  берёт тему, выбранную в приложении. В текстах — шестой пункт.
- **Вход в Яндекс: настоящая причина отказа IMAP** (тот же отзыв: «не
  работал вход в яндекс … нет не заходит», ошибка «Вход отозван — нужен
  повторный вход … invalid_client: Wrong client secret»). Если IMAP Яндекса
  не принял только что выданный токен, приложение пыталось его обновить, а
  Яндекс обновление без секрета клиента не принимает — и показывался этот
  отказ вместо ответа IMAP. Теперь при входе — ответ IMAP и подсказка
  включить доступ почтовым программам. В тексты не входит.

Из 2.7.23 (19.12, второй PR):

- **Фон и уведомления без лишней работы** (владелец: «Давай пройдемся по
  всей цепочке в фоне и работе с уведомлениями и исправим и
  оптимизирует»). ФИО участников встреч — из адресной книги Exchange без
  фото и помнятся неделю (раньше — при каждом запуске и с фото, один
  коллега — до 15 запросов за день); точный адрес — один запрос на 30
  минут; сверка коллег — один запрос на адрес; при сворачивании показанные
  картинки не забываются (после возврата не декодируются заново);
  уведомления о письмах на Android снимаются одним вызовом, а не по
  одному. В текстах — часть шестого пункта Google Play («Запуск плавнее»).
- **«Входящие» на «Мои аккаунты»** (отзыв пользователя на форуме): в
  выборе папок по долгому нажатию на ящик — «Входящие», первыми. В тексты
  не входит (Google Play — предел 500 знаков).
- **Название папки — список папок** (тот же отзыв): нажатие на название
  папки слева вверху на телефоне открывает папки ящика, а не «Проверку
  почты» («Проверка почты» — в «⋮»). В тексты не входит.
- **Виджеты iPhone — как на Android** (владелец: «Они сильно отличаются от
  android по виду и функционалу»): карточки, шапка с числом и круглой
  кнопкой, «Мой день» разделами «Предстоит / В работе / Готово», цветная
  метка ящика у писем, новый мини-виджет «Непрочитанные»; «Календарь» на
  iOS 17+ — вкладки «День / Неделя / Месяц / Мой день», стрелки и «+
  Встреча» / «+ Задача». В текстах App Store — седьмой пункт. На Android
  галочка «Выполнено» сразу убирает задачу и из разделов «Моего дня» — в
  тексты не входит.

Из 2.7.23 (19.12, третий PR):

- **Виджеты с PIN-кодом — подпись по виду** (владелец: «день рождение
  отображается как встреча»). С PIN-кодом названия в виджетах по-прежнему
  скрыты, но день рождения теперь «День рождения», задача — «✓ Задача»,
  поручение — «⚑ Поручение», письмо с напоминанием — «✉ Письмо»
  (раньше всё — «Встреча»). В тексты не входит.
- **«Названия в виджетах»** (владелец — «да» на вопрос о названиях в
  виджетах при PIN-коде): «Настройки → Безопасность → Названия в
  виджетах» — с PIN-кодом виджеты показывают темы писем и названия
  встреч, как без него. По умолчанию выключено. В тексты не входит.
- **Вкладка «День» в календаре на рабочем столе — сегодня** (владелец:
  «плашка "День" я так понимаю должна быть на текущий день??»): после
  выбора другого дня в неделе или месяце вкладка «День» открывалась на
  нём. Теперь вкладки — с сегодняшнего дня, текущей недели и месяца;
  Android и iPhone. В тексты не входит.
- **Фото контакта со звёздочкой** (владелец: «Баг с аватарками»): у
  контакта в разделе VIP вместо фото был пустой цветной круг. Теперь, если
  фото не открылось, — другое фото этого человека или буквы; то же в
  карточке по удержанию. В тексты не входит.

Из 2.7.23 (19.12, четвёртый PR):

- **Отправка из окна письма без падения** (владелец: «Приложение
  закрылось при отправке сообщения»): после «Отправить» в отдельном окне
  письма приложение на некоторых телефонах Android закрывалось через
  секунду. Причина — порядок закрытия окна и его графики (HCPP); теперь
  графика окна закрывается позже. Новое встраивание окон, выключившееся
  после этого сбоя, включается снова. В тексты не входит (окно письма на
  Android — с 2.7.18, отдельной строкой не объявлялось).
- **Запуск без лишнего переподключения** (та же диагностика): при каждом
  запуске приложение сначала считало, что сети нет, а через полсекунды —
  что сеть сменилась, и рвало только что открытые соединения с почтой.
  Теперь сеть известна сразу. В тексты не входит (входит в «на Android —
  без рывков»).

Из 2.7.23 (19.12, пятый PR):

- **Черновики не попадают в «Удалённые»** (владелец: «При написании письма
  в корзине мог появляться черновик или несколько черновиков»). Пока
  письмо пишется, черновик раз в 30 секунд обновляется на сервере, и
  прежняя версия удаляется. У ящиков Exchange (ActiveSync) и Gmail она
  уходила в «Удалённые» / «Корзину» — за полчаса набора там могли
  набраться десятки копий. Теперь прежние версии удаляются безвозвратно;
  черновик, удалённый вами, по-прежнему уходит в «Удалённые». В тексты не
  входит (можно добавить строкой «Черновики больше не копятся в корзине»).

Из 2.7.23 (20.12, шестой PR):

- **«Копировать код»** (владелец: «Предложения принимаются» — на
  предложение кнопки для кодов из писем). Письмо с одноразовым кодом
  («Ваш код: 482913») получает в уведомлении кнопку «Копировать код»
  вместо «Ответить»: на Android код копируется, не открывая приложение,
  на iPhone — с открытием. В открытом письме — «Копировать код · 482913»
  над текстом. Номера заказов, телефоны, суммы, даты и промокоды кодом не
  считаются. В тексты не входит (можно добавить строкой «Код из письма —
  одной кнопкой в уведомлении»).

Из 2.7.23 (20.12, четырнадцатый PR):

- **Пересылка и ответ без скачивания вложений** (диагностика владельца
  20.12: «Мне кажется или механизм загрузки вложений сервером не
  работает»). У ящиков Exchange пересылку и ответ снова собирает сервер:
  вложения исходного письма не скачиваются на телефон и не загружаются
  обратно — письмо с большим файлом уходит за секунды. С 2.7.4 (отправка
  через «Исходящие») этот путь не работал, а из окна письма на Android —
  и раньше. Если сервер откажет, письмо уходит обычной отправкой; без
  связи — ждёт в «Исходящих» и уходит само. В тексты не входит (можно
  добавить строкой «Пересылка с вложениями в Exchange — без их
  скачивания»).
- **Удаление письма из поиска по серверу** (та же диагностика): у ящика
  ActiveSync такое письмо не удалялось на сервере, и удаление повторялось
  в фоне. Теперь письмо находится в своей папке и удаляется. В тексты не
  входит.

Из 2.7.23 (21.12, пятнадцатый PR):

- **«Размер фото» больше не под клавиатурой** (замечание владельца
  21.12). При отправке письма с фото шторка выбора размера появлялась за
  открытой клавиатурой — казалось, что письмо не уходит. Теперь клавиатура
  прячется, шторка видна целиком. В тексты не входит.
- **Кнопка «Сегодня» в календаре и виджетах** (замечание владельца 21.12:
  «пользователи не всегда понимают, куда перелистнули»). Перелистнули
  день, неделю или месяц — в календаре над нижней панелью всплывает
  «Сегодня» со стрелкой в его сторону, в виджете календаря (Android и
  iPhone) — кнопка рядом со стрелками. Можно добавить строкой «Кнопка
  „Сегодня“ в календаре и виджете — когда перелистнули».

Из 2.7.23 (21.12, шестнадцатый PR):

- **Удаление свайпом без рывков** (отзыв пользователя 21.12: «после
  второго письма список передёргивается и появляется значок
  непрочитанного»). Удалённое письмо на мгновение возвращалось в список,
  когда сервер отвечал быстро. Теперь не возвращается; заодно список не
  перестаёт обновляться после прокрутки во время синхронизации. Можно
  добавить строкой «Удаление свайпом подряд — без рывков списка».

Из 2.7.23 (22.12, семнадцатый PR):

- **Понятный экран «Хранилище»** (снимки владельца и отзыв пользователя
  22.12: «отображается только кэш», «5.0 или 50.0?», «чем занято?»).
  Сверху — сколько приложение занимает на телефоне, как на плитке: база
  писем и вложения. У кэша — одно число без порога. Квоту и очистку можно
  смотреть для любого ящика, а под квотой Gmail — что место общее с
  Google Диском и Фото. Размеры — без лишнего «,0». Можно добавить строкой
  «Хранилище: место на телефоне и квота каждого ящика с пояснением».

Из 2.7.23 (22.12, восемнадцатый PR):

- **Вся история в ленте** (отзыв пользователя на форуме 22.12: «не
  получается загрузить письма старше одного года во „Входящих“»). Лента
  останавливалась на 2000 письмах — во «Входящих» это около года. Теперь
  листается дальше, до 20 000 писем, а ещё более старые — поиском. Ящики
  IMAP, где «Весь период» поставили ещё в 2.7.22, один раз сверяются с
  сервером и догружают пропущенные письма. Это и делает правдой пункт
  «„Весь период“ загружает всю почту» — отдельной строки не нужно.

Из 2.7.23 (22.12, девятнадцатый PR):

- **Поиск без пределов** (просьба владельца 22.12: «старые письма вообще
  никогда не покажутся пользователю»). Раньше поиск показывал до 100
  писем с телефона и 50 с сервера. Теперь найденное подгружается при
  прокрутке — все письма, по дате. Для магазинов: «Поиск показывает все
  найденные письма — листайте вниз» / “Search now shows every match —
  just keep scrolling”; в краткий текст можно не включать.

## Кратко (RU / EN), после 2.7.22

**RU.** Письма в своих папках Exchange, куда их складывают правила Outlook,
теперь появляются сразу при открытии папки. Долгую загрузку видно по
полосе вверху ленты и счётчику писем, а краткий сбой сервера её больше не
обрывает. «Весь период» синхронизации загружает всю почту ящика. Кнопки под
открытым письмом можно выбрать, их подписи лучше читаются, а у нового
письма — тоже панель-«остров». В тёмной теме запуск без белой вспышки, а на
Android — без рывков. Виджеты iPhone — как на Android: «Мой день»
разделами, вкладки календаря и новый виджет «Непрочитанные».

**EN.** Emails in your own Exchange folders, where Outlook rules put them,
now show up as soon as you open the folder. A long load shows a bar at the
top of the list and an email count, and a brief server error no longer
stops it. The “All time” sync period loads the whole mailbox. You can choose
the buttons below an open email, their labels are easier to read, and new
emails get the island bar too. No more white flash at launch in dark mode,
and on Android the app starts more smoothly. iPhone widgets now match
Android: My day in sections, calendar tabs and a new Unread widget.

## Google Play — короткий текст (27 языков), после 2.7.22

Шесть пунктов; все 27 текстов — до 500 знаков (самый длинный — 494,
испанский). Шестой — запуск: без рывков (Android) и без белой вспышки в
тёмной теме. «Весь период» и «Загрузка писем» — как в приложении (строки
`syncPeriodAll`, `folderLoadingCount`).

```
<ru-RU>
• Exchange: письма в своих папках (по правилам Outlook) появляются сразу при открытии папки
• Долгая загрузка папки видна по полосе и счётчику писем, а после кратких сбоев сервера продолжается
• «Весь период» синхронизации загружает всю почту, а не только последний год
• Кнопки под открытым письмом теперь можно выбрать, а их подписи лучше читаются
• Новое письмо — тоже с панелью-«островом»
• Запуск плавнее и без белой вспышки в тёмной теме
</ru-RU>
<en-US>
• Exchange: emails in your own folders (filled by Outlook rules) now show up as soon as you open the folder
• A long folder load now shows a progress bar and an email count, and continues after brief server errors
• The “All time” sync period now loads the whole mailbox, not just the last year
• You can now choose the buttons below an open email, and their labels are easier to read
• New emails now have the floating island bar too
• Smoother start, with no white flash in dark mode
</en-US>
<de-DE>
• Exchange: Nachrichten in eigenen Ordnern (per Outlook-Regel) erscheinen sofort beim Öffnen des Ordners
• Langes Laden eines Ordners zeigt Balken und Nachrichtenzahl und läuft nach kurzen Serverfehlern weiter
• „Gesamter Zeitraum“ lädt das ganze Postfach, nicht nur das letzte Jahr
• Die Schaltflächen unter einer geöffneten Nachricht sind jetzt frei wählbar und besser lesbar
• Auch neue Nachrichten haben jetzt die schwebende Insel-Leiste
• Flüssiger Start ohne weißen Blitz im Dunkelmodus
</de-DE>
<fr-FR>
• Exchange : les e-mails de vos dossiers (règles Outlook) apparaissent dès l’ouverture du dossier
• Un long chargement affiche une barre et le nombre d’e-mails, et reprend après une erreur brève du serveur
• « Toute la période » charge toute la boîte, pas seulement la dernière année
• Les boutons sous un message ouvert se choisissent, et leurs libellés sont plus lisibles
• Les nouveaux messages ont aussi la barre en îlot flottant
• Démarrage fluide, sans flash blanc en mode sombre
</fr-FR>
<ar>
• Exchange: تظهر الرسائل في مجلداتك الخاصة (التي تملؤها قواعد Outlook) فور فتح المجلد
• يُظهر التحميل الطويل للمجلد شريطًا وعدد الرسائل، ويستمر بعد أعطال الخادم القصيرة
• فترة المزامنة «كل الفترات» تحمّل الآن البريد كله، لا السنة الأخيرة فقط
• يمكن الآن اختيار الأزرار أسفل الرسالة المفتوحة، وصارت تسمياتها أوضح
• الرسالة الجديدة أيضًا بشريط عائم على شكل جزيرة
• بدء تشغيل أكثر سلاسة دون وميض أبيض في الوضع الداكن
</ar>
<hu-HU>
• Exchange: a saját mappák (Outlook-szabállyal töltöttek) levelei a mappa megnyitásakor azonnal megjelennek
• A mappa hosszú betöltését sáv és a levelek száma jelzi, és rövid szerverhiba után folytatódik
• A „Teljes időszak” most a teljes postafiókot betölti, nem csak az utolsó évet
• A megnyitott üzenet alatti gombok most választhatók, és feliratuk jobban olvasható
• Az új üzenet is lebegő sziget sávot kapott
• Simább indulás, sötét módban fehér villanás nélkül
</hu-HU>
<vi>
• Exchange: thư trong thư mục riêng (do quy tắc Outlook sắp xếp) hiện ngay khi mở thư mục
• Khi thư mục tải lâu sẽ có thanh tiến trình và số thư, và tiếp tục tải sau lỗi máy chủ ngắn
• Khoảng đồng bộ «Toàn bộ thời gian» giờ tải toàn bộ hộp thư, không chỉ năm gần nhất
• Giờ có thể chọn các nút bên dưới thư đang mở, và nhãn nút dễ đọc hơn
• Thư mới cũng có thanh dạng đảo nổi
• Khởi động mượt hơn, không còn chớp trắng ở chế độ tối
</vi>
<da-DK>
• Exchange: e-mails i dine egne mapper (fra Outlook-regler) vises straks, når du åbner mappen
• Lang indlæsning af en mappe viser nu en bjælke og antallet af e-mails og fortsætter efter korte serverfejl
• “Hele perioden” indlæser nu hele postkassen, ikke kun det seneste år
• Du kan nu vælge knapperne under en åben besked, og deres tekster er lettere at læse
• Nye beskeder har nu også den svævende ø-bjælke
• Glattere opstart uden hvidt blink i mørk tilstand
</da-DK>
<iw-IL>
• Exchange: הודעות בתיקיות שלכם (לפי כללי Outlook) מופיעות מיד עם פתיחת התיקייה
• טעינה ארוכה של תיקייה מציגה פס ומספר הודעות, וממשיכה אחרי תקלות שרת קצרות
• „כל התקופה” טוענת עכשיו את כל תיבת הדואר, לא רק את השנה האחרונה
• עכשיו אפשר לבחור את הכפתורים שמתחת להודעה פתוחה, והתוויות שלהם קריאות יותר
• גם בהודעה חדשה יש עכשיו סרגל אי צף
• פתיחה חלקה יותר, בלי הבזק לבן במצב כהה
</iw-IL>
<id>
• Exchange: email di folder Anda sendiri (dari aturan Outlook) langsung muncul saat folder dibuka
• Pemuatan folder yang lama kini menampilkan bilah dan jumlah email, dan berlanjut setelah gangguan server singkat
• «Semua waktu» kini memuat seluruh kotak surat, bukan hanya setahun terakhir
• Tombol di bawah pesan yang dibuka kini bisa dipilih, dan labelnya lebih mudah dibaca
• Pesan baru kini juga memakai bilah pulau melayang
• Pembukaan lebih mulus, tanpa kilatan putih di mode gelap
</id>
<es-ES>
• Exchange: los correos de sus carpetas propias (por reglas de Outlook) aparecen al abrir la carpeta
• La carga larga de una carpeta muestra una barra y el número de correos, y continúa tras fallos breves del servidor
• «Todo el periodo» ahora carga todo el buzón, no solo el último año
• Ahora puede elegir los botones bajo un mensaje abierto, y sus etiquetas se leen mejor
• Los mensajes nuevos también tienen la barra en isla flotante
• Inicio más fluido y sin destello blanco en modo oscuro
</es-ES>
<it-IT>
• Exchange: le email nelle tue cartelle (riempite dalle regole di Outlook) compaiono appena apri la cartella
• Il caricamento lungo mostra una barra e il numero di email, e prosegue dopo brevi errori del server
• «Tutto il periodo» ora carica l’intera casella, non solo l’ultimo anno
• Ora puoi scegliere i pulsanti sotto un messaggio aperto, e le etichette si leggono meglio
• Anche i nuovi messaggi hanno la barra a isola fluttuante
• Avvio più fluido, senza lampo bianco in modalità scura
</it-IT>
<zh-CN>
• Exchange：自建文件夹（按 Outlook 规则归档）中的邮件在打开文件夹时立即显示
• 文件夹加载较久时会显示进度条和邮件数量，服务器短暂出错后也会继续
• 同步期限“全部时间”现在会加载整个邮箱，而不只是最近一年
• 现在可以自选已打开邮件下方的按钮，按钮文字也更清晰易读
• 新邮件的栏也改为悬浮岛样式
• 启动更流畅，深色模式下不再白屏闪烁
</zh-CN>
<ko-KR>
• Exchange: Outlook 규칙으로 정리된 내 폴더의 메일이 폴더를 열면 바로 표시됩니다
• 폴더를 오래 불러올 때 진행 막대와 메일 수가 표시되며, 서버 오류가 잠깐 나도 계속 진행됩니다
• '전체 기간'은 이제 최근 1년이 아니라 메일함 전체를 불러옵니다
• 이제 열린 메일 아래 버튼을 직접 고를 수 있고, 버튼 이름도 더 잘 보입니다
• 새 메일에도 떠 있는 섬 모양 막대가 적용됩니다
• 앱 시작이 더 부드러워지고 다크 모드에서 흰 화면이 번쩍이지 않습니다
</ko-KR>
<nl-NL>
• Exchange: e-mails in eigen mappen (via Outlook-regels) verschijnen direct bij het openen van de map
• Lang laden van een map toont nu een balk en het aantal e-mails, en gaat door na korte serverfouten
• Synchronisatieperiode ‘Alles’ laadt nu de hele mailbox, niet alleen het laatste jaar
• U kiest nu zelf de knoppen onder een geopend bericht, en hun labels zijn beter leesbaar
• Nieuwe berichten hebben nu ook de zwevende eilandbalk
• Soepelere start, zonder witte flits in donkere modus
</nl-NL>
<no-NO>
• Exchange: e-post i egne mapper (fra Outlook-regler) vises straks når du åpner mappen
• Lang innlasting av en mappe viser nå en linje og antall e-poster, og fortsetter etter korte serverfeil
• «Hele perioden» laster nå inn hele postkassen, ikke bare det siste året
• Du kan nå velge knappene under en åpen melding, og tekstene deres er lettere å lese
• Nye meldinger har nå også den svevende øy-linjen
• Jevnere oppstart uten hvitt blink i mørk modus
</no-NO>
<pl-PL>
• Exchange: wiadomości we własnych folderach (z reguł Outlooka) pojawiają się od razu po otwarciu folderu
• Długie wczytywanie folderu pokazuje pasek i liczbę wiadomości, a po krótkich błędach serwera trwa dalej
• „Cały okres” wczytuje teraz całą skrzynkę, a nie tylko ostatni rok
• Przyciski pod otwartą wiadomością można teraz wybrać, a ich podpisy są czytelniejsze
• Nowa wiadomość też ma pływający pasek-wyspę
• Płynniejsze uruchamianie, bez białego błysku w trybie ciemnym
</pl-PL>
<pt-BR>
• Exchange: os e-mails das suas pastas próprias (por regras do Outlook) aparecem assim que você abre a pasta
• O carregamento longo mostra uma barra e o número de e-mails, e continua após falhas breves do servidor
• “Todo o período” agora carrega a caixa inteira, não só o último ano
• Agora você escolhe os botões abaixo da mensagem aberta, e os rótulos ficaram mais legíveis
• A nova mensagem também tem a barra em ilha flutuante
• Abertura mais fluida, sem clarão branco no modo escuro
</pt-BR>
<ro>
• Exchange: e-mailurile din dosarele proprii (după regulile Outlook) apar imediat ce deschideți dosarul
• Încărcarea lungă a unui dosar afișează o bară și numărul de e-mailuri și continuă după erori scurte ale serverului
• „Toată perioada” încarcă acum toată căsuța, nu doar ultimul an
• Butoanele de sub mesajul deschis se pot alege acum, iar etichetele lor se citesc mai ușor
• Mesajul nou are și el bara în formă de insulă plutitoare
• Pornire mai fluidă, fără flash alb în modul întunecat
</ro>
<sk>
• Exchange: e-maily vo vlastných priečinkoch (podľa pravidiel Outlooku) sa zobrazia hneď po otvorení priečinka
• Dlhé načítavanie priečinka ukazuje pruh a počet e-mailov a po krátkych chybách servera pokračuje
• „Celé obdobie“ teraz načíta celú schránku, nielen posledný rok
• Tlačidlá pod otvorenou správou si teraz môžete vybrať a ich popisy sú čitateľnejšie
• Aj nová správa má teraz plávajúcu lištu-ostrov
• Plynulejšie spustenie bez bieleho záblesku v tmavom režime
</sk>
<th>
• Exchange: อีเมลในโฟลเดอร์ของคุณเอง (จากกฎของ Outlook) แสดงทันทีเมื่อเปิดโฟลเดอร์
• เมื่อโหลดโฟลเดอร์นาน จะแสดงแถบความคืบหน้าและจำนวนอีเมล และโหลดต่อได้หลังเซิร์ฟเวอร์ขัดข้องชั่วครู่
• ช่วงซิงค์ «ทั้งหมด» โหลดอีเมลทั้งกล่องแล้ว ไม่ใช่แค่ปีล่าสุด
• เลือกปุ่มใต้อีเมลที่เปิดอยู่ได้เองแล้ว และป้ายปุ่มอ่านง่ายขึ้น
• อีเมลใหม่ก็มีแถบแบบเกาะลอยแล้วเช่นกัน
• เปิดแอปลื่นขึ้น ไม่มีแสงขาวแวบในโหมดมืด
</th>
<tr-TR>
• Exchange: kendi klasörlerinizdeki (Outlook kurallarıyla gelen) iletiler klasörü açınca hemen görünür
• Uzun süren klasör yüklemesi artık bir çubuk ve ileti sayısı gösterir, kısa sunucu hatalarından sonra da devam eder
• “Tüm zamanlar” artık yalnızca son yılı değil, tüm posta kutusunu yükler
• Açık iletinin altındaki düğmeleri artık siz seçebilirsiniz, etiketleri de daha okunaklı
• Yeni iletide de yüzen ada çubuğu var
• Daha akıcı açılış, koyu modda beyaz parlama yok
</tr-TR>
<fi-FI>
• Exchange: omien kansioiden (Outlook-sääntöjen) viestit näkyvät heti, kun avaat kansion
• Kansion pitkä lataus näyttää nyt palkin ja viestien määrän, ja jatkuu lyhyiden palvelinvirheiden jälkeen
• ”Koko ajanjakso” lataa nyt koko postilaatikon, ei vain viimeistä vuotta
• Avatun viestin alla olevat painikkeet voi nyt valita, ja niiden tekstit ovat selkeämpiä
• Myös uudessa viestissä on nyt leijuva saarekepalkki
• Sujuvampi käynnistys ilman valkoista välähdystä tummassa tilassa
</fi-FI>
<hi-IN>
• Exchange: आपके अपने फ़ोल्डरों (Outlook नियमों से भरे) के ईमेल फ़ोल्डर खोलते ही दिखते हैं
• फ़ोल्डर देर तक लोड होने पर अब पट्टी और ईमेल की संख्या दिखती है, और सर्वर की छोटी गड़बड़ी के बाद भी लोडिंग जारी रहती है
• «पूरी अवधि» अब केवल पिछला साल नहीं, पूरा मेलबॉक्स लोड करती है
• खुले संदेश के नीचे के बटन अब आप खुद चुन सकते हैं, और उनके नाम पढ़ने में आसान हैं
• नए संदेश में भी अब तैरती द्वीप पट्टी है
• ऐप आसानी से खुलता है, डार्क मोड में सफ़ेद चमक नहीं
</hi-IN>
<cs-CZ>
• Exchange: e-maily ve vlastních složkách (podle pravidel Outlooku) se zobrazí hned po otevření složky
• Dlouhé načítání složky ukazuje pruh a počet e-mailů a po krátkých chybách serveru pokračuje
• „Celé období“ teď načte celou schránku, ne jen poslední rok
• Tlačítka pod otevřenou zprávou si teď můžete vybrat a jejich popisky jsou čitelnější
• I nová zpráva má teď plovoucí lištu-ostrov
• Plynulejší spuštění bez bílého záblesku v tmavém režimu
</cs-CZ>
<sv-SE>
• Exchange: e-post i egna mappar (från Outlook-regler) visas direkt när du öppnar mappen
• Lång inläsning av en mapp visar nu ett fält och antalet meddelanden och fortsätter efter korta serverfel
• ”Hela perioden” läser nu in hela brevlådan, inte bara det senaste året
• Du kan nu välja knapparna under ett öppet meddelande, och deras etiketter är lättare att läsa
• Nya meddelanden har nu också det svävande ö-fältet
• Smidigare start utan vit blixt i mörkt läge
</sv-SE>
<ja-JP>
• Exchange：Outlook のルールで振り分けた自分のフォルダーのメールが、フォルダーを開くとすぐに表示されます
• フォルダーの読み込みが長いときはバーとメール数が表示され、サーバーの一時的なエラーの後も続行されます
• 同期期間「すべての期間」で、直近 1 年だけでなくメールボックス全体を読み込むようになりました
• 開いたメールの下のボタンを自由に選べるようになり、ラベルも読みやすくなりました
• 新規メールのバーも浮かぶ島の形になりました
• 起動がなめらかになり、ダークモードで白く光らなくなりました
</ja-JP>
```

## App Store — iPhone и iPad (ru, en, de, fr), после 2.7.22

Острова и кнопки под письмом — только на телефоне, а тексты App Store общие
для iPhone, iPad и Mac — четвёртый и пятый пункты начинаются с «На iPhone».
Шестой (без белой вспышки) — для всех: заставка приложения на iPhone, iPad
и Mac была белой и в тёмной теме. Седьмой — виджеты (iPhone и iPad;
вкладки и кнопки в виджете — с iOS 17; названия — как в приложении:
`qcMeeting`, `qcTask`, `ioswidget_count_label`).
Предел App Store — 4000 знаков.

```
<ru-RU>
• Exchange: письма в своих папках (по правилам Outlook) появляются сразу при открытии папки
• Долгая загрузка папки видна по полосе и счётчику писем, а после кратких сбоев сервера продолжается
• «Весь период» синхронизации загружает всю почту, а не только последний год
• На iPhone кнопки под открытым письмом теперь можно выбрать, а их подписи лучше читаются
• На iPhone новое письмо — тоже с панелью-«островом»
• Запуск без белой вспышки в тёмной теме
• Виджеты — как на Android: «Мой день» разделами, вкладки и кнопки «+ Встреча» и «+ Задача» в «Календаре», новый виджет «Непрочитанные»
</ru-RU>
<en-US>
• Exchange: emails in your own folders (filled by Outlook rules) now show up as soon as you open the folder
• A long folder load now shows a progress bar and an email count, and continues after brief server errors
• The “All time” sync period now loads the whole mailbox, not just the last year
• On iPhone you can now choose the buttons below an open email, and their labels are easier to read
• On iPhone new emails now have the floating island bar too
• No more white flash at launch in dark mode
• Widgets now match Android: My day in sections, Calendar tabs with “+ Meeting” and “+ Task” buttons, and a new Unread widget
</en-US>
<de-DE>
• Exchange: Nachrichten in eigenen Ordnern (per Outlook-Regel) erscheinen jetzt sofort beim Öffnen des Ordners
• Langes Laden eines Ordners zeigt einen Balken und die Zahl der Nachrichten und läuft nach kurzen Serverfehlern weiter
• „Gesamter Zeitraum“ lädt jetzt das ganze Postfach, nicht nur das letzte Jahr
• Auf dem iPhone sind die Schaltflächen unter einer geöffneten Nachricht jetzt frei wählbar und besser lesbar
• Auf dem iPhone haben auch neue Nachrichten jetzt die schwebende Insel-Leiste
• Kein weißer Blitz mehr beim Start im Dunkelmodus
• Widgets wie unter Android: „Mein Tag“ in Abschnitten, Tabs und die Tasten „+ Termin“ und „+ Aufgabe“ im Kalender, neues Widget „Ungelesen“
</de-DE>
<fr-FR>
• Exchange : les e-mails de vos propres dossiers (règles Outlook) apparaissent dès l’ouverture du dossier
• Un long chargement de dossier affiche une barre et le nombre d’e-mails, et reprend après une brève erreur du serveur
• « Toute la période » charge désormais toute la boîte, pas seulement la dernière année
• Sur iPhone, les boutons sous un message ouvert se choisissent désormais, et leurs libellés sont plus lisibles
• Sur iPhone, les nouveaux messages ont aussi la barre en îlot flottant
• Plus de flash blanc au démarrage en mode sombre
• Widgets comme sur Android : « Ma journée » par sections, onglets et boutons « + Réunion » et « + Tâche » dans l’agenda, nouveau widget « Non lus »
</fr-FR>
```

## Если в магазин ушла 2.7.22 из архива 16.12

Тогда «Весь период», свои кнопки и остров нового письма уже у
пользователей, и новое — первые два пункта и шестой. Google
Play — первый, второй и шестой пункты текстов выше (самый длинный — 276
знаков, румынский); App Store — первый, второй, шестой и седьмой.

**RU.** Письма в своих папках Exchange, куда их складывают правила Outlook,
теперь появляются сразу при открытии папки. Долгую загрузку видно по
полосе вверху ленты и счётчику писем, а краткий сбой сервера её больше не
обрывает. В тёмной теме запуск без белой вспышки, а на Android — без
рывков. Виджеты iPhone — как на Android: «Мой день» разделами, вкладки
календаря и новый виджет «Непрочитанные».

**EN.** Emails in your own Exchange folders, where Outlook rules put them,
now show up as soon as you open the folder. A long load shows a bar at the
top of the list and an email count, and a brief server error no longer
stops it. No more white flash at launch in dark mode, and on Android the app
starts more smoothly. iPhone widgets now match Android: My day in sections,
calendar tabs and a new Unread widget.
