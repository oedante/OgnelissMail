# «Что нового» — 2.7.7 (178), после 2.7.6 (177)

Просьба владельца 29.11.2026: «Присылай архив, что нового и шаги». Шаги
владельца — `OWNER_STEPS_2.7.7.md`. Ключи, схема базы, манифест Android и
серверы не менялись; библиотеки обновлены (ниже); в виджете Android
«Календарь» — новая разметка (кнопки внизу); рисунки погоды
`assets/weather/` заменены, добавлен `cloud_small.webp`.

## Сделано в 2.7.7

- **Умные папки — для каких ящиков** (просьба владельца 29.11.2026: «дать
  выбирать, для какого или каких ящиков действуют умные папки — для рабочего
  и личного предпочтения разные»). В окне папки — «Ящики»:
  - «Открытый ящик» — письма ящика, открытого в меню (в «Хабе аккаунтов» и
    группе — всех их ящиков);
  - «Все ящики»;
  - выбранные ящики — такая папка видна в меню, только когда открыт один
    из них: у рабочего и личного ящика — свои умные папки.
  Новые и готовые папки — «Открытый ящик»; готовые 2.7.6, которые не
  переименовывали, переходят на него сами. В «Умных папках» у каждой
  папки — для каких ящиков (их названия).
- **Рисунки погоды в «Моём дне» — чёткие** (замечание владельца 29.11.2026:
  «изображения погоды выглядят не совсем чёткими»). Прежние картинки были
  200–500 точек и растягивались на карточке в 2,5–3 раза. Все 13 нарисованы
  заново кодом в крупном размере (облака, осадки, туман — 1800×760, солнце
  и луна — 768×768), в той же холодной пастели: снежинки, капли, струи
  дождя, молния, края солнца и луны — резкие, облака объёмные со светом
  сверху слева. Снег, дождь и туман получили сине-серый край — теперь их
  видно и на светлой теме (раньше белое терялось на светлой карточке).
  «Ясно с облаками» — отдельное облачко у солнца, а не уменьшенная
  облачность. Картинки весят около 1,1 МБ вместо 0,4 МБ.
- **Календарь: день соседнего месяца** (замечание владельца 29.11.2026: «в
  раскладке по месяцам нельзя нажать на предыдущий месяц или следующий»).
  Бледные дни прошлого и следующего месяца по краям сетки теперь нажимаются:
  календарь листает к их месяцу, и нажатый день выбран (его встречи внизу).
  В виджете «Календарь» нажатие на такой день сбрасывалось, в приложении
  выбор был почти незаметен — исправлено и там, и там.
- **Виджет «Календарь»: «+ Встреча» и «+ Задача» внизу** (просьба владельца
  29.11.2026: «кнопку добавить перенесём вниз или сделаем кнопки для задачи
  и встречи»). В виджете повыше — две кнопки у нижнего края, под большим
  пальцем; каждая сразу открывает «Создать» в своём режиме на день, открытый
  в виджете. В низком виджете места для них нет — там «+» в шапке, как
  раньше.
- **Задачи можно снова показать** (жалоба пользователя 29.11.2026: «при
  первичной настройке не стал синхронизировать задачи и не может включить
  обратно»). Задачи синхронизируются всегда, скрытым оказывается раздел
  «Задачи», а его выключатель был только в «Расширенные → Разделы
  приложения». Теперь в «Настройки → Задачи» первым пунктом — «Показывать
  задачи», а в списке настроек у скрытых задач подсказка «Задачи скрыты —
  включить». 27 языков.
- **Библиотеки обновлены** (решение владельца 29.11.2026 после выпуска
  2.7.6) — без видимых изменений:
  - уведомления (flutter_local_notifications 22), вход OAuth
    (flutter_appauth 12), отпечаток и лицо (local_auth 3), разрешения
    (permission_handler 13), сеть (connectivity_plus 7), открытие файлов
    (open_filex 5), часовые пояса (timezone 0.11), переходы (go_router 17),
    свайпы (flutter_slidable 4), окно компьютера (window_manager 0.5) и
    другие — всего 30 пакетов (с вспомогательными); лицензии прежние (BSD, MIT, Apache 2.0), новые
    вспомогательные пакеты — BSD и MIT;
  - самые новые версии части пакетов требуют Flutter 3.44–3.47, а Flutter
    для ОС «Аврора» — 3.41: взяты последние версии, которые работают и
    там (go_router 17, а не 18; уведомления 22, а не 23; flutter_appauth
    12, а не 13);
  - **flutter_secure_storage оставлен на 10**: версия 11 удалила старые
    шифры, и у тех, кто обновится сразу с версии до 2.6.1, пароли ящиков
    стали бы нечитаемыми. Перейти — через несколько выпусков;
  - flutter_slidable — 4.0.2, а не 4.0.3: в 4.0.3 действие свайпа
    срабатывает, даже если строку повели назад (человек передумал);
  - dynamic_color — на 1.x: версия 2 перешла на отдельный пакет Material со
    своими типами;
  - отмена входа OAuth и отпечатка — как раньше (новые версии сообщают о
    ней исключением, а не пустым ответом).
  Сборка Android уже на актуальных Gradle 9.3, AGP 9.1, Kotlin 2.4,
  compileSdk 37 — требования новых плагинов выполнены.

## Кратко (RU / EN)

**RU.** Умные папки — для выбранных ящиков (у рабочего и личного свои);
чёткие рисунки погоды в «Моём дне», видны и на светлой теме; в календаре
нажимаются дни соседнего месяца; в виджете календаря — кнопки «+ Встреча» и
«+ Задача» внизу; скрытые задачи включаются в «Настройки → Задачи»;
обновлены компоненты приложения.

**EN.** Smart folders for chosen mailboxes (separate ones for work and
personal); sharp weather pictures in My day, clear in the light theme too;
days of the previous and next month are tappable in the calendar; “+ Meeting”
and “+ Task” buttons at the bottom of the calendar widget; hidden tasks come
back in Settings → Tasks; updated app components.

## Google Play — короткий текст (27 языков)

Самый длинный — 386 знаков (ro; предел — 500).

```
<ru-RU>
• Умные папки — для выбранных ящиков: у рабочего и личного свои
• Чёткие рисунки погоды в «Моём дне», видны и на светлой теме
• Календарь: дни соседнего месяца в сетке теперь нажимаются
• Виджет календаря: кнопки «+ Встреча» и «+ Задача» внизу
• Скрытые задачи включаются в «Настройки → Задачи → Показывать задачи»
• Обновлены компоненты приложения
</ru-RU>
<en-US>
• Smart folders for chosen mailboxes: separate ones for work and personal
• Sharp weather pictures in My day, clear in the light theme too
• Calendar: days of the previous and next month are now tappable
• Calendar widget: “+ Meeting” and “+ Task” buttons at the bottom
• Hidden tasks come back with Settings → Tasks → Show tasks
• Updated app components
</en-US>
<de-DE>
• Intelligente Ordner für ausgewählte Postfächer: eigene für Arbeit und Privat
• Scharfe Wetterbilder in „Mein Tag“, auch im hellen Design gut sichtbar
• Kalender: Tage des Vor- und Folgemonats sind jetzt antippbar
• Kalender-Widget: Tasten „+ Termin“ und „+ Aufgabe“ unten
• Ausgeblendete Aufgaben: Einstellungen → Aufgaben → Aufgaben anzeigen
• Aktualisierte App-Komponenten
</de-DE>
<fr-FR>
• Dossiers intelligents pour les boîtes choisies : travail et perso séparés
• Images météo nettes dans « Ma journée », lisibles aussi en thème clair
• Calendrier : les jours du mois précédent et suivant sont cliquables
• Widget calendrier : boutons « + Réunion » et « + Tâche » en bas
• Tâches masquées : Paramètres → Tâches → Afficher les tâches
• Composants de l’app mis à jour
</fr-FR>
<ar>
• مجلدات ذكية لصناديق بريد مختارة: منفصلة للعمل والشخصي
• صور طقس واضحة في «يومي»، ظاهرة في المظهر الفاتح أيضًا
• التقويم: أيام الشهر السابق والتالي قابلة للنقر الآن
• أداة التقويم: زرّا «+ اجتماع» و«+ مهمة» في الأسفل
• المهام المخفية: الإعدادات ← المهام ← إظهار المهام
• تحديث مكونات التطبيق
</ar>
<hu-HU>
• Intelligens mappák a kiválasztott postafiókokhoz: külön munkához és magánhoz
• Éles időjárásképek a Saját napomban, világos témában is jól láthatók
• Naptár: az előző és a következő hónap napjai is koppinthatók
• Naptár-widget: „+ Értekezlet” és „+ Feladat” gomb alul
• Rejtett feladatok: Beállítások → Feladatok → Feladatok megjelenítése
• Frissített alkalmazás-összetevők
</hu-HU>
<vi>
• Thư mục thông minh cho hộp thư đã chọn: riêng cho công việc và cá nhân
• Hình thời tiết sắc nét trong “Ngày của tôi”, rõ cả ở giao diện sáng
• Lịch: có thể chạm vào ngày của tháng trước và tháng sau
• Tiện ích lịch: nút “+ Cuộc họp” và “+ Tác vụ” ở dưới cùng
• Tác vụ bị ẩn: Cài đặt → Tác vụ → Hiển thị tác vụ
• Cập nhật các thành phần ứng dụng
</vi>
<da-DK>
• Smarte mapper for valgte postkasser: separate til arbejde og privat
• Skarpe vejrbilleder i Min dag, også tydelige i lyst tema
• Kalender: dage i forrige og næste måned kan nu trykkes
• Kalenderwidget: knapperne “+ Møde” og “+ Opgave” nederst
• Skjulte opgaver: Indstillinger → Opgaver → Vis opgaver
• Opdaterede appkomponenter
</da-DK>
<iw-IL>
• תיקיות חכמות לתיבות דואר נבחרות: נפרדות לעבודה ולאישי
• תמונות מזג אוויר חדות ב«היום שלי», ברורות גם בערכת נושא בהירה
• לוח שנה: אפשר להקיש על ימי החודש הקודם והבא
• וידג׳ט לוח השנה: כפתורי «+ פגישה» ו«+ משימה» למטה
• משימות מוסתרות: הגדרות ← משימות ← הצגת משימות
• רכיבי האפליקציה עודכנו
</iw-IL>
<id>
• Folder pintar untuk kotak surat pilihan: terpisah untuk kerja dan pribadi
• Gambar cuaca tajam di Hari saya, jelas juga di tema terang
• Kalender: hari bulan sebelumnya dan berikutnya kini bisa diketuk
• Widget kalender: tombol “+ Rapat” dan “+ Tugas” di bawah
• Tugas tersembunyi: Pengaturan → Tugas → Tampilkan tugas
• Komponen aplikasi diperbarui
</id>
<es-ES>
• Carpetas inteligentes para buzones elegidos: separadas para trabajo y personal
• Imágenes del tiempo nítidas en Mi día, visibles también en tema claro
• Calendario: los días del mes anterior y siguiente ya se pueden tocar
• Widget de calendario: botones «+ Reunión» y «+ Tarea» abajo
• Tareas ocultas: Ajustes → Tareas → Mostrar tareas
• Componentes de la app actualizados
</es-ES>
<it-IT>
• Cartelle smart per le caselle scelte: separate per lavoro e personale
• Immagini meteo nitide in Il mio giorno, visibili anche nel tema chiaro
• Calendario: i giorni del mese precedente e successivo ora si toccano
• Widget calendario: pulsanti «+ Riunione» e «+ Attività» in basso
• Attività nascoste: Impostazioni → Attività → Mostra attività
• Componenti dell’app aggiornati
</it-IT>
<zh-CN>
• 智能文件夹可指定邮箱：工作和个人各用各的
• “我的一天”中的天气图片更清晰，浅色主题下也清楚
• 日历：上月和下月的日期现在可以点按
• 日历小组件：底部新增“+ 会议”和“+ 任务”按钮
• 隐藏的任务：设置 → 任务 → 显示任务
• 更新了应用组件
</zh-CN>
<ko-KR>
• 선택한 사서함용 스마트 폴더: 업무용과 개인용을 따로
• ‘오늘 일정’의 선명한 날씨 그림, 밝은 테마에서도 잘 보임
• 캘린더: 이전 달과 다음 달 날짜도 탭 가능
• 캘린더 위젯: 아래쪽에 ‘+ 회의’와 ‘+ 작업’ 버튼
• 숨긴 작업: 설정 → 작업 → 작업 표시
• 앱 구성 요소 업데이트
</ko-KR>
<nl-NL>
• Slimme mappen voor gekozen mailboxen: apart voor werk en privé
• Scherpe weerafbeeldingen in Mijn dag, ook goed zichtbaar in licht thema
• Agenda: dagen van de vorige en volgende maand zijn nu aantikbaar
• Agendawidget: knoppen ‘+ Vergadering’ en ‘+ Taak’ onderaan
• Verborgen taken: Instellingen → Taken → Taken tonen
• Bijgewerkte app-onderdelen
</nl-NL>
<no-NO>
• Smarte mapper for valgte postkasser: egne for jobb og privat
• Skarpe værbilder i Min dag, tydelige også i lyst tema
• Kalender: dager i forrige og neste måned kan nå trykkes på
• Kalenderwidget: knappene «+ Møte» og «+ Oppgave» nederst
• Skjulte oppgaver: Innstillinger → Oppgaver → Vis oppgaver
• Oppdaterte appkomponenter
</no-NO>
<pl-PL>
• Inteligentne foldery dla wybranych skrzynek: osobne do pracy i prywatne
• Ostre obrazy pogody w Mój dzień, dobrze widoczne też w jasnym motywie
• Kalendarz: dni poprzedniego i następnego miesiąca można teraz stuknąć
• Widżet kalendarza: przyciski „+ Spotkanie” i „+ Zadanie” na dole
• Ukryte zadania: Ustawienia → Zadania → Pokazuj zadania
• Zaktualizowane składniki aplikacji
</pl-PL>
<pt-BR>
• Pastas inteligentes para caixas escolhidas: separadas para trabalho e pessoal
• Imagens do tempo nítidas em Meu dia, visíveis também no tema claro
• Calendário: dias do mês anterior e do próximo agora podem ser tocados
• Widget do calendário: botões “+ Reunião” e “+ Tarefa” embaixo
• Tarefas ocultas: Configurações → Tarefas → Mostrar tarefas
• Componentes do app atualizados
</pt-BR>
<ro>
• Dosare inteligente pentru căsuțele alese: separate pentru serviciu și personal
• Imagini meteo clare în Ziua mea, vizibile și în tema luminoasă
• Calendar: zilele lunii precedente și următoare se pot atinge acum
• Widgetul calendar: butoanele „+ Întâlnire” și „+ Activitate” jos
• Activități ascunse: Setări → Activități → Afișează activitățile
• Componente ale aplicației actualizate
</ro>
<sk>
• Inteligentné priečinky pre vybrané schránky: zvlášť pracovné a osobné
• Ostré obrázky počasia v Môj deň, dobre viditeľné aj vo svetlej téme
• Kalendár: dni predchádzajúceho a nasledujúceho mesiaca sa dajú ťuknúť
• Miniaplikácia kalendára: tlačidlá „+ Stretnutie“ a „+ Úloha“ dole
• Skryté úlohy: Nastavenia → Úlohy → Zobrazovať úlohy
• Aktualizované súčasti aplikácie
</sk>
<th>
• โฟลเดอร์อัจฉริยะสำหรับกล่องจดหมายที่เลือก: แยกงานกับส่วนตัว
• ภาพสภาพอากาศคมชัดใน "วันของฉัน" เห็นชัดแม้ในธีมสว่าง
• ปฏิทิน: แตะวันของเดือนก่อนและเดือนถัดไปได้แล้ว
• วิดเจ็ตปฏิทิน: ปุ่ม "+ การประชุม" และ "+ งาน" ด้านล่าง
• งานที่ซ่อน: การตั้งค่า → งาน → แสดงงาน
• อัปเดตส่วนประกอบของแอป
</th>
<tr-TR>
• Seçili posta kutuları için akıllı klasörler: iş ve kişisel için ayrı
• Günüm'de net hava durumu resimleri, açık temada da belirgin
• Takvim: önceki ve sonraki ayın günlerine artık dokunulabiliyor
• Takvim widget'ı: altta “+ Toplantı” ve “+ Görev” düğmeleri
• Gizli görevler: Ayarlar → Görevler → Görevleri göster
• Uygulama bileşenleri güncellendi
</tr-TR>
<fi-FI>
• Älykansiot valituille postilaatikoille: omat työlle ja henkilökohtaiselle
• Terävät säänkuvat Oma päivä -näkymässä, selkeät myös vaaleassa teemassa
• Kalenteri: edellisen ja seuraavan kuun päiviä voi nyt napauttaa
• Kalenteriwidget: alareunassa painikkeet ”+ Kokous” ja ”+ Tehtävä”
• Piilotetut tehtävät: Asetukset → Tehtävät → Näytä tehtävät
• Päivitetyt sovelluksen osat
</fi-FI>
<hi-IN>
• चुने हुए मेलबॉक्स के लिए स्मार्ट फ़ोल्डर: काम और निजी के लिए अलग
• "मेरा दिन" में साफ़ मौसम चित्र, हल्की थीम में भी स्पष्ट
• कैलेंडर: पिछले और अगले महीने के दिन अब टैप किए जा सकते हैं
• कैलेंडर विजेट: नीचे "+ मीटिंग" और "+ कार्य" बटन
• छिपे कार्य: सेटिंग → कार्य → कार्य दिखाएँ
• ऐप के घटक अपडेट किए गए
</hi-IN>
<cs-CZ>
• Chytré složky pro vybrané schránky: zvlášť pracovní a osobní
• Ostré obrázky počasí v Můj den, dobře viditelné i ve světlém motivu
• Kalendář: dny předchozího a následujícího měsíce lze nyní klepnout
• Widget kalendáře: tlačítka „+ Schůzka“ a „+ Úkol“ dole
• Skryté úkoly: Nastavení → Úkoly → Zobrazovat úkoly
• Aktualizované součásti aplikace
</cs-CZ>
<sv-SE>
• Smarta mappar för valda brevlådor: separata för jobb och privat
• Skarpa väderbilder i Min dag, tydliga även i ljust tema
• Kalender: dagar i föregående och nästa månad går nu att trycka på
• Kalenderwidget: knapparna ”+ Möte” och ”+ Uppgift” längst ned
• Dolda uppgifter: Inställningar → Uppgifter → Visa uppgifter
• Uppdaterade appkomponenter
</sv-SE>
<ja-JP>
• スマートフォルダを選んだメールボックスに：仕事用と個人用を別々に
• 「今日の予定」の天気の絵が鮮明に、ライトテーマでも見やすく
• カレンダー：前月と翌月の日付もタップできるように
• カレンダーウィジェット：下部に「+ 会議」と「+ タスク」ボタン
• 非表示のタスク：設定 → タスク → タスクを表示
• アプリのコンポーネントを更新
</ja-JP>
```

## App Store — iPhone, iPad и Mac (ru, en, de, fr)

Без пункта о виджете: кнопки внизу — у виджета Android.

```
<ru-RU>
• Умные папки — для выбранных ящиков: у рабочего и личного свои
• Чёткие рисунки погоды в «Моём дне», видны и на светлой теме
• Календарь: дни соседнего месяца в сетке теперь нажимаются
• Скрытые задачи включаются в «Настройки → Задачи → Показывать задачи»
• Обновлены компоненты приложения
</ru-RU>
<en-US>
• Smart folders for chosen mailboxes: separate ones for work and personal
• Sharp weather pictures in My day, clear in the light theme too
• Calendar: days of the previous and next month are now tappable
• Hidden tasks come back with Settings → Tasks → Show tasks
• Updated app components
</en-US>
<de-DE>
• Intelligente Ordner für ausgewählte Postfächer: eigene für Arbeit und Privat
• Scharfe Wetterbilder in „Mein Tag“, auch im hellen Design gut sichtbar
• Kalender: Tage des Vor- und Folgemonats sind jetzt antippbar
• Ausgeblendete Aufgaben: Einstellungen → Aufgaben → Aufgaben anzeigen
• Aktualisierte App-Komponenten
</de-DE>
<fr-FR>
• Dossiers intelligents pour les boîtes choisies : travail et perso séparés
• Images météo nettes dans « Ma journée », lisibles aussi en thème clair
• Calendrier : les jours du mois précédent et suivant sont cliquables
• Tâches masquées : Paramètres → Tâches → Afficher les tâches
• Composants de l’app mis à jour
</fr-FR>
```

Если в этой сборке подключено расширение «Поделиться» (шаги владельца,
раздел 3), добавьте в начало каждого языка строку:

```
<ru-RU>
• iPhone и iPad: Ogneliss в меню «Поделиться» — файл или фото сразу в новое письмо
</ru-RU>
<en-US>
• iPhone and iPad: Ogneliss in the Share menu — a file or photo straight into a new email
</en-US>
<de-DE>
• iPhone und iPad: Ogneliss im Teilen-Menü – Datei oder Foto direkt in eine neue E-Mail
</de-DE>
<fr-FR>
• iPhone et iPad : Ogneliss dans le menu Partager — fichier ou photo directement dans un nouveau message
</fr-FR>
```
