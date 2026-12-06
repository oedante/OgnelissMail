# «Что нового» — 2.7.14 (186), после 2.7.13 (184)

Версию поднял владелец 05.12.2026 («Подними версию и сливай»). Шаги
владельца — `OWNER_STEPS_2.7.14.md`. Схема базы — 31; ключи настроек те же
(новые — только `perm_setup_at_ms` и `perm_setup_reoffer_n`); библиотеки,
серверы, `AndroidManifest.xml` и файлы Xcode с 2.7.13 не менялись. В
`Info.plist` — тексты системных вопросов о контактах и календаре, на iPhone
— `PhoneMirrorPlugin.swift`. Новые строки интерфейса — на 27 языках.
После 05.12 в ту же версию вошли сборка Android на AGP 9.3.1 / Gradle 9.5.1 /
Kotlin 2.4.20 (PR #195) и исправление поручений (PR #196, 06.12) — архив
06.12 их содержит. Номер сборки 186 — 06.12.2026 (владелец: «Давай поднимем
версию»); в ней же — смена разделов тем же сдвигом, что и письмо. Тексты
для магазинов от этого не меняются: с выключенными «Анимациями
интерфейса» разделы и в 2.7.13 сменялись так же. Ещё в 186 — телефон лёжа
(лента слева, письмо справа во всю высоту, узкая шапка письма); в тексты
магазинов не добавлено (предел Google Play — 500 знаков, самый длинный
текст — 472), по решению владельца — заменить им один из пунктов.

**Какие тексты брать.** 2.7.13 вышла к пользователям — тексты ниже, «после
2.7.13». 2.7.13 к пользователям не выходила (тега `v2.7.13` на 05.12 нет) —
тексты из последних двух разделов, «после 2.7.12»: четыре пункта 2.7.14 и
два главных пункта 2.7.13 (поиск «От кого / Кому», альбомная ориентация).

## Сделано в 2.7.14

По внешнему аудиту UI/UX и разбору настроек (решения владельца 05.12.2026;
HANDOFF, разделы 4.10 и 4.11):

- **Новое дерево настроек** ([plan/SETTINGS_REVIEW_2026-12.md](../plan/SETTINGS_REVIEW_2026-12.md)).
  Главный экран — 5 групп («Почтовые ящики», «Основное», «Почта»,
  «Приложение», «Справка»), около 20 строк вместо 29 в 8 группах; поиск —
  полем сверху. Ничего не удалено: «Лента и письма» — двумя экранами
  («Список писем», «Открытое письмо»); новые экраны «Текст и экран»,
  «Виджеты», «Синхронизация и фон», «Безопасность», «Данные и место»;
  «Расширенные настройки» → «Для опытных» (туда же — четыре технических
  выключателя скорости открытия писем). Поиск, справка по долгому нажатию
  и пути «Настройки → …» в текстах (27 языков) — по новым местам; прежние
  адреса экранов работают. На компьютере справа по умолчанию —
  «Оформление».
- **Разрешения — сами при первой настройке** (правило владельца:
  «приложение должно запрашивать и получать все разрешения для полноценной
  работы»). Android и iPhone/iPad: после входа в первый ящик экран
  «Разрешения» сам, по очереди, запрашивает всё, чего не хватает, —
  уведомления, контакты и календарь (если ящик пишет их в телефон), точные
  напоминания, работу в фоне, автозапуск оболочки. Отложенное предлагается
  снова — ещё два раза, не чаще раза в два дня; повторный экран сам не
  запрашивает. Работа в фоне — через системный список (прямой запрос
  Google Play почтовым клиентам не разрешает).
- **iPhone: контакты при «Ограниченном доступе»** (iOS 18) — запись в
  адресную книгу работает (раньше молча не работала). Тексты системных
  вопросов о контактах и календаре — без «если включите».
- **Экран запуска без заставки-ожидания**: вместо второй, тёмной заставки
  (не короче 1,8 с) — белый экран со знаком и переход сразу, как всё готово;
  дольше секунды — индикатор; сбой запуска — «Не удалось запустить
  приложение» и «Повторить» (раньше молча открывался вход).
- **Серый текст на светлых темах — AA**: приглушённый текст — 0,70 вместо
  0,65 (было 4,1–4,8 : 1 на фоне экрана и карточек).
- **«Анимации интерфейса» — в «Экспериментальном функционале»**, по
  умолчанию выключены: новые письма плавно появляются в ленте; портрет в
  письмо не перелетает. Разделы и с выключателем, и без него сменяются тем
  же сдвигом вбок, что и открытие письма (06.12: свой слой оболочки —
  проявление со сдвигом снизу — давал движение по диагонали, убран).
  «Уменьшить движение» и системное «Убрать анимацию» важнее.
- **«Строк текста в ленте»** — выбор 1–4 под названием (справа он сжимал
  название в столбик).
- **Поручения: статусы и чек-лист доходят** (06.12.2026, PR #196; HANDOFF,
  раздел 4.12). У ящиков Exchange (EWS) очистка HTML вырезала скрытые
  отметки поручений — поручение доходило без чек-листа, пояснения и срока;
  ответ, разобранный до загрузки его текста (IMAP и EWS), привязывался
  пустым, и статус из него терялся; разбор чаще раза в 20 с пропускался. В
  «Передать для исполнения» — пояснение и чек-лист.
- **Сборка Android** — AGP 9.3.1, Gradle 9.5.1, Kotlin 2.4.20 (PR #195):
  Android Studio не старше Quail 2 (2026.1.2).
- **Телефон лёжа** (06.12.2026; HANDOFF, раздел 4.14): узнаётся по
  соотношению сторон, а не по высоте — вид не зависит от масштаба экрана;
  шире 720 точек — лента слева со своей панелью, письмо справа во всю
  высоту; тема и отправитель — одной узкой строкой, адресаты — строкой
  текста, кнопки — без подписей, панели прячутся при прокрутке; в ответе
  панель форматирования по умолчанию скрыта.

## Кратко (RU / EN), после 2.7.13

**RU.** Настройки проще: пять групп и поиск сверху. При первой настройке
приложение само запрашивает нужные разрешения. Запуск быстрее, смена
статуса и чек-лист поручений доходят надёжнее, серый текст на светлых темах
читается легче.

**EN.** Simpler settings: five groups and search at the top. On first setup,
the app asks for the permissions it needs by itself. Faster launch,
assignment status changes and checklists arrive reliably, and gray text on
light themes is easier to read.

## Google Play — короткий текст (27 языков), после 2.7.13

Самый длинный — 472 знака (fr-FR; предел — 500).

```
<ru-RU>
• Настройки проще: пять групп и поле поиска сверху
• При первой настройке приложение само запрашивает нужные разрешения: уведомления, контакты, календарь, работа в фоне
• Запуск быстрее — без второй заставки
• Поручения: смена статуса и чек-лист доходят надёжнее
• Светлые темы: серый текст контрастнее и легче читается
• Экспериментальный функционал: плавные анимации интерфейса
</ru-RU>
<en-US>
• Simpler settings: five groups and a search field at the top
• On first setup, the app asks for the permissions it needs by itself: notifications, contacts, calendar, background work
• Faster launch, without a second splash screen
• Assignments: status changes and checklists arrive reliably
• Light themes: gray text has more contrast and is easier to read
• Experimental features: smooth interface animations
</en-US>
<de-DE>
• Einfachere Einstellungen: fünf Gruppen und ein Suchfeld oben
• Bei der Ersteinrichtung fragt die App selbst nach den nötigen Berechtigungen: Mitteilungen, Kontakte, Kalender, Hintergrundbetrieb
• Schnellerer Start ohne zweiten Startbildschirm
• Aufträge: Statusänderungen und Checklisten kommen zuverlässig an
• Helle Designs: Grauer Text ist kontrastreicher und besser lesbar
• Experimentelle Funktionen: flüssige Animationen der Oberfläche
</de-DE>
<fr-FR>
• Réglages simplifiés : cinq groupes et un champ de recherche en haut
• À la première configuration, l’app demande elle-même les autorisations nécessaires : notifications, contacts, calendrier, activité en arrière-plan
• Démarrage plus rapide, sans second écran de lancement
• Missions : statuts et listes de contrôle transmis de façon fiable
• Thèmes clairs : le texte gris est plus contrasté et plus lisible
• Fonctions expérimentales : animations fluides de l’interface
</fr-FR>
<ar>
• إعدادات أبسط: خمس مجموعات وحقل بحث في الأعلى
• عند الإعداد الأول يطلب التطبيق بنفسه الأذونات اللازمة: الإشعارات وجهات الاتصال والتقويم والعمل في الخلفية
• تشغيل أسرع دون شاشة بدء ثانية
• التكليفات: تصل تغييرات الحالة وقوائم التحقق بشكل موثوق
• السمات الفاتحة: النص الرمادي أوضح وأسهل في القراءة
• ميزات تجريبية: رسوم متحركة سلسة للواجهة
</ar>
<hu-HU>
• Egyszerűbb beállítások: öt csoport és keresőmező felül
• Az első beállításkor az alkalmazás magától kéri a szükséges engedélyeket: értesítések, névjegyek, naptár, háttérben futás
• Gyorsabb indulás, második kezdőképernyő nélkül
• Megbízások: az állapotváltozások és az ellenőrzőlisták megbízhatóan megérkeznek
• Világos témák: a szürke szöveg kontrasztosabb és jobban olvasható
• Kísérleti funkciók: gördülékeny animációk a felületen
</hu-HU>
<vi>
• Cài đặt đơn giản hơn: năm nhóm và ô tìm kiếm ở trên cùng
• Khi thiết lập lần đầu, ứng dụng tự xin các quyền cần thiết: thông báo, danh bạ, lịch, chạy nền
• Khởi động nhanh hơn, không còn màn hình chờ thứ hai
• Việc giao: thay đổi trạng thái và danh sách kiểm được gửi đến ổn định hơn
• Giao diện sáng: chữ xám có độ tương phản cao hơn, dễ đọc hơn
• Tính năng thử nghiệm: hiệu ứng chuyển động mượt mà cho giao diện
</vi>
<da-DK>
• Enklere indstillinger: fem grupper og et søgefelt øverst
• Ved første opsætning beder appen selv om de nødvendige tilladelser: notifikationer, kontakter, kalender, baggrundsaktivitet
• Hurtigere start uden en ekstra startskærm
• Opgaver: statusændringer og tjeklister kommer pålideligt frem
• Lyse temaer: grå tekst har mere kontrast og er lettere at læse
• Eksperimentelle funktioner: glidende animationer i brugerfladen
</da-DK>
<iw-IL>
• הגדרות פשוטות יותר: חמש קבוצות ושדה חיפוש למעלה
• בהגדרה הראשונה האפליקציה מבקשת בעצמה את ההרשאות הנדרשות: התראות, אנשי קשר, יומן, פעולה ברקע
• הפעלה מהירה יותר, בלי מסך פתיחה נוסף
• משימות: שינויי סטטוס ורשימות משימות מגיעים באופן אמין
• ערכות נושא בהירות: טקסט אפור בניגודיות גבוהה יותר וקל יותר לקריאה
• תכונות ניסיוניות: אנימציות חלקות בממשק
</iw-IL>
<id>
• Pengaturan lebih sederhana: lima grup dan kolom pencarian di atas
• Saat penyiapan pertama, aplikasi meminta sendiri izin yang diperlukan: notifikasi, kontak, kalender, kerja di latar belakang
• Mulai lebih cepat, tanpa layar pembuka kedua
• Penugasan: perubahan status dan daftar periksa terkirim dengan andal
• Tema terang: teks abu-abu lebih kontras dan lebih mudah dibaca
• Fitur eksperimental: animasi antarmuka yang halus
</id>
<es-ES>
• Ajustes más sencillos: cinco grupos y un campo de búsqueda arriba
• En la primera configuración, la app pide por sí sola los permisos necesarios: notificaciones, contactos, calendario, actividad en segundo plano
• Inicio más rápido, sin una segunda pantalla de bienvenida
• Encargos: estados y listas de comprobación llegan sin fallos
• Temas claros: el texto gris tiene más contraste y se lee mejor
• Funciones experimentales: animaciones fluidas de la interfaz
</es-ES>
<it-IT>
• Impostazioni più semplici: cinque gruppi e un campo di ricerca in alto
• Alla prima configurazione l’app chiede da sola i permessi necessari: notifiche, contatti, calendario, attività in background
• Avvio più rapido, senza una seconda schermata iniziale
• Incarichi: cambi di stato e checklist arrivano in modo affidabile
• Temi chiari: il testo grigio è più contrastato e più leggibile
• Funzioni sperimentali: animazioni fluide dell’interfaccia
</it-IT>
<zh-CN>
• 设置更简单：五个分组，顶部有搜索框
• 首次设置时，应用会自动申请所需权限：通知、通讯录、日历、后台运行
• 启动更快，不再显示第二个启动画面
• 任务分派：状态变更和清单可靠送达
• 浅色主题：灰色文字对比度更高，更易阅读
• 实验性功能：流畅的界面动画
</zh-CN>
<ko-KR>
• 더 간단해진 설정: 다섯 개 그룹과 상단 검색 필드
• 처음 설정할 때 앱이 필요한 권한을 직접 요청합니다: 알림, 연락처, 캘린더, 백그라운드 실행
• 두 번째 시작 화면 없이 더 빠른 실행
• 업무 지시: 상태 변경과 체크리스트가 안정적으로 전달됨
• 밝은 테마: 회색 텍스트의 대비가 높아져 더 읽기 쉬워짐
• 실험적 기능: 부드러운 인터페이스 애니메이션
</ko-KR>
<nl-NL>
• Eenvoudigere instellingen: vijf groepen en een zoekveld bovenaan
• Bij de eerste installatie vraagt de app zelf de nodige toestemmingen: meldingen, contacten, agenda, werken op de achtergrond
• Sneller opstarten, zonder tweede opstartscherm
• Opdrachten: statuswijzigingen en checklists komen betrouwbaar aan
• Lichte thema’s: grijze tekst heeft meer contrast en leest makkelijker
• Experimentele functies: vloeiende animaties in de interface
</nl-NL>
<no-NO>
• Enklere innstillinger: fem grupper og et søkefelt øverst
• Ved første oppsett ber appen selv om tillatelsene den trenger: varsler, kontakter, kalender, bakgrunnsaktivitet
• Raskere oppstart uten en ekstra oppstartsskjerm
• Oppdrag: statusendringer og sjekklister kommer pålitelig frem
• Lyse temaer: grå tekst har mer kontrast og er lettere å lese
• Eksperimentelle funksjoner: myke animasjoner i grensesnittet
</no-NO>
<pl-PL>
• Prostsze ustawienia: pięć grup i pole wyszukiwania na górze
• Przy pierwszej konfiguracji aplikacja sama prosi o potrzebne uprawnienia: powiadomienia, kontakty, kalendarz, praca w tle
• Szybsze uruchamianie, bez drugiego ekranu powitalnego
• Zlecenia: zmiany statusu i listy kontrolne docierają niezawodnie
• Jasne motywy: szary tekst ma większy kontrast i łatwiej się go czyta
• Funkcje eksperymentalne: płynne animacje interfejsu
</pl-PL>
<pt-BR>
• Configurações mais simples: cinco grupos e um campo de busca no topo
• Na primeira configuração, o app pede sozinho as permissões necessárias: notificações, contatos, agenda, execução em segundo plano
• Abertura mais rápida, sem uma segunda tela de abertura
• Atribuições: mudanças de status e checklists chegam de forma confiável
• Temas claros: o texto cinza tem mais contraste e é mais fácil de ler
• Recursos experimentais: animações suaves na interface
</pt-BR>
<ro>
• Setări mai simple: cinci grupuri și un câmp de căutare sus
• La prima configurare, aplicația cere singură permisiunile necesare: notificări, contacte, calendar, funcționare în fundal
• Pornire mai rapidă, fără un al doilea ecran de pornire
• Sarcini: schimbările de stare și listele de verificare ajung sigur
• Teme deschise: textul gri are contrast mai mare și se citește mai ușor
• Funcții experimentale: animații fluide ale interfeței
</ro>
<sk>
• Jednoduchšie nastavenia: päť skupín a vyhľadávacie pole hore
• Pri prvom nastavení si aplikácia sama vyžiada potrebné povolenia: upozornenia, kontakty, kalendár, činnosť na pozadí
• Rýchlejšie spustenie bez druhej úvodnej obrazovky
• Úlohy: zmeny stavu a kontrolné zoznamy prichádzajú spoľahlivo
• Svetlé motívy: sivý text má vyšší kontrast a lepšie sa číta
• Experimentálne funkcie: plynulé animácie rozhrania
</sk>
<th>
• การตั้งค่าง่ายขึ้น: ห้ากลุ่มและช่องค้นหาด้านบน
• เมื่อตั้งค่าครั้งแรก แอปจะขอสิทธิ์ที่จำเป็นเอง: การแจ้งเตือน รายชื่อติดต่อ ปฏิทิน การทำงานเบื้องหลัง
• เปิดแอปเร็วขึ้น ไม่มีหน้าจอเริ่มต้นซ้ำอีกหน้า
• งานมอบหมาย: การเปลี่ยนสถานะและรายการตรวจสอบส่งถึงอย่างเสถียร
• ธีมสว่าง: ข้อความสีเทาคมชัดขึ้น อ่านง่ายขึ้น
• ฟีเจอร์ทดลอง: แอนิเมชันอินเทอร์เฟซที่ลื่นไหล
</th>
<tr-TR>
• Daha sade ayarlar: beş grup ve üstte arama alanı
• İlk kurulumda uygulama gerekli izinleri kendisi ister: bildirimler, kişiler, takvim, arka planda çalışma
• İkinci açılış ekranı olmadan daha hızlı açılış
• Görevlendirmeler: durum değişiklikleri ve kontrol listeleri güvenilir şekilde iletilir
• Açık temalar: gri metin daha kontrastlı ve daha kolay okunuyor
• Deneysel özellikler: akıcı arayüz animasyonları
</tr-TR>
<fi-FI>
• Yksinkertaisemmat asetukset: viisi ryhmää ja hakukenttä ylhäällä
• Ensimmäisessä käyttöönotossa sovellus pyytää itse tarvittavat luvat: ilmoitukset, yhteystiedot, kalenteri, taustatoiminta
• Nopeampi käynnistys ilman toista aloitusnäyttöä
• Toimeksiannot: tilamuutokset ja tarkistuslistat välittyvät luotettavasti
• Vaaleat teemat: harmaa teksti on kontrastisempaa ja helpompi lukea
• Kokeelliset ominaisuudet: sujuvat käyttöliittymän animaatiot
</fi-FI>
<hi-IN>
• आसान सेटिंग्स: पाँच समूह और ऊपर खोज फ़ील्ड
• पहली बार सेटअप करते समय ऐप ज़रूरी अनुमतियाँ खुद माँगता है: सूचनाएँ, संपर्क, कैलेंडर, बैकग्राउंड में काम
• तेज़ शुरुआत, दूसरी स्प्लैश स्क्रीन के बिना
• सौंपे गए कार्य: स्थिति में बदलाव और जाँच सूची भरोसेमंद तरीके से पहुँचती हैं
• हल्की थीम: धूसर टेक्स्ट का कंट्रास्ट बेहतर, पढ़ना आसान
• प्रायोगिक सुविधाएँ: इंटरफ़ेस में स्मूद एनिमेशन
</hi-IN>
<cs-CZ>
• Jednodušší nastavení: pět skupin a vyhledávací pole nahoře
• Při prvním nastavení si aplikace sama vyžádá potřebná oprávnění: oznámení, kontakty, kalendář, běh na pozadí
• Rychlejší spuštění bez druhé úvodní obrazovky
• Úkoly: změny stavu a kontrolní seznamy dorazí spolehlivě
• Světlé motivy: šedý text má vyšší kontrast a lépe se čte
• Experimentální funkce: plynulé animace rozhraní
</cs-CZ>
<sv-SE>
• Enklare inställningar: fem grupper och ett sökfält överst
• Vid första konfigurationen ber appen själv om de behörigheter som behövs: aviseringar, kontakter, kalender, bakgrundsaktivitet
• Snabbare start utan en extra startskärm
• Uppdrag: statusändringar och checklistor kommer fram pålitligt
• Ljusa teman: grå text har högre kontrast och är lättare att läsa
• Experimentella funktioner: mjuka animationer i gränssnittet
</sv-SE>
<ja-JP>
• 設定がシンプルに：5つのグループと上部の検索欄
• 初回設定時に、必要な権限（通知、連絡先、カレンダー、バックグラウンド動作）をアプリが自動でリクエスト
• 2つ目の起動画面がなくなり、起動が高速に
• 依頼：ステータスの変更とチェックリストが確実に届くように
• ライトテーマ：グレーの文字のコントラストが上がり読みやすく
• 試験的な機能：なめらかなインターフェースアニメーション
</ja-JP>
```

## App Store — iPhone, iPad и Mac (ru, en, de, fr), после 2.7.13

Разрешения при первой настройке — только iPhone и iPad (на Mac системных
вопросов при настройке нет).

```
<ru-RU>
• Настройки проще: пять групп и поле поиска сверху
• iPhone и iPad: при первой настройке приложение само запрашивает нужные разрешения — уведомления, контакты, календарь
• Контакты из ящика сохраняются в iPhone и при ограниченном доступе
• Запуск быстрее — без второй заставки
• Поручения: смена статуса и чек-лист доходят надёжнее
• Светлые темы: серый текст контрастнее и легче читается
• Экспериментальный функционал: плавные анимации интерфейса
</ru-RU>
<en-US>
• Simpler settings: five groups and a search field at the top
• iPhone and iPad: on first setup, the app asks for the permissions it needs by itself — notifications, contacts, calendar
• Contacts from your mailbox are saved to the iPhone even with limited access
• Faster launch, without a second splash screen
• Assignments: status changes and checklists arrive reliably
• Light themes: gray text has more contrast and is easier to read
• Experimental features: smooth interface animations
</en-US>
<de-DE>
• Einfachere Einstellungen: fünf Gruppen und ein Suchfeld oben
• iPhone und iPad: Bei der Ersteinrichtung fragt die App selbst nach den nötigen Berechtigungen – Mitteilungen, Kontakte, Kalender
• Kontakte aus dem Postfach werden auch bei eingeschränktem Zugriff auf dem iPhone gespeichert
• Schnellerer Start ohne zweiten Startbildschirm
• Aufträge: Statusänderungen und Checklisten kommen zuverlässig an
• Helle Designs: Grauer Text ist kontrastreicher und besser lesbar
• Experimentelle Funktionen: flüssige Animationen der Oberfläche
</de-DE>
<fr-FR>
• Réglages simplifiés : cinq groupes et un champ de recherche en haut
• iPhone et iPad : à la première configuration, l’app demande elle-même les autorisations nécessaires — notifications, contacts, calendrier
• Les contacts de la boîte mail sont enregistrés sur l’iPhone même avec un accès limité
• Démarrage plus rapide, sans second écran de lancement
• Missions : statuts et listes de contrôle transmis de façon fiable
• Thèmes clairs : le texte gris est plus contrasté et plus lisible
• Fonctions expérimentales : animations fluides de l’interface
</fr-FR>
```

## Если 2.7.13 не выходила: Google Play (27 языков), после 2.7.12

Четыре пункта 2.7.14 и два пункта 2.7.13. Самый длинный — 498 знаков
(fi-FI; предел — 500); во французском и испанском пункт об альбомной
ориентации короче.

```
<ru-RU>
• Настройки проще: пять групп и поле поиска сверху
• При первой настройке приложение само запрашивает нужные разрешения: уведомления, контакты, календарь, работа в фоне
• Запуск быстрее — без второй заставки
• Поручения: смена статуса и чек-лист доходят надёжнее
• Поиск по отправителю и получателю: кнопки «От кого» и «Кому»
• Телефон в альбомной ориентации: письмо на весь экран, шапка и кнопки прячутся при прокрутке
</ru-RU>
<en-US>
• Simpler settings: five groups and a search field at the top
• On first setup, the app asks for the permissions it needs by itself: notifications, contacts, calendar, background work
• Faster launch, without a second splash screen
• Assignments: status changes and checklists arrive reliably
• Search by sender or recipient: “From” and “To” buttons
• Phone in landscape: the email fills the screen, the header and buttons hide as you scroll
</en-US>
<de-DE>
• Einfachere Einstellungen: fünf Gruppen und ein Suchfeld oben
• Bei der Ersteinrichtung fragt die App selbst nach den nötigen Berechtigungen: Mitteilungen, Kontakte, Kalender, Hintergrundbetrieb
• Schnellerer Start ohne zweiten Startbildschirm
• Aufträge: Statusänderungen und Checklisten kommen zuverlässig an
• Suche nach Absender oder Empfänger: Schaltflächen „Von“ und „An“
• Telefon im Querformat: Die E-Mail füllt den Bildschirm, Kopfzeile und Schaltflächen blenden sich beim Scrollen aus
</de-DE>
<fr-FR>
• Réglages simplifiés : cinq groupes et un champ de recherche en haut
• À la première configuration, l’app demande elle-même les autorisations nécessaires : notifications, contacts, calendrier, activité en arrière-plan
• Démarrage plus rapide, sans second écran de lancement
• Missions : statuts et listes de contrôle transmis de façon fiable
• Recherche par expéditeur ou destinataire : boutons « De » et « À »
• Téléphone en paysage : l’e-mail occupe tout l’écran
</fr-FR>
<ar>
• إعدادات أبسط: خمس مجموعات وحقل بحث في الأعلى
• عند الإعداد الأول يطلب التطبيق بنفسه الأذونات اللازمة: الإشعارات وجهات الاتصال والتقويم والعمل في الخلفية
• تشغيل أسرع دون شاشة بدء ثانية
• التكليفات: تصل تغييرات الحالة وقوائم التحقق بشكل موثوق
• البحث حسب المرسل أو المستلم: زرّا «من» و«إلى»
• الهاتف في الوضع الأفقي: تملأ الرسالة الشاشة ويختفي الرأس والأزرار عند التمرير
</ar>
<hu-HU>
• Egyszerűbb beállítások: öt csoport és keresőmező felül
• Az első beállításkor az alkalmazás magától kéri a szükséges engedélyeket: értesítések, névjegyek, naptár, háttérben futás
• Gyorsabb indulás, második kezdőképernyő nélkül
• Megbízások: az állapotváltozások és az ellenőrzőlisták megbízhatóan megérkeznek
• Keresés feladó vagy címzett szerint: „Feladó” és „Címzett” gombok
• Telefon fekvő helyzetben: a levél kitölti a képernyőt, a fejléc és a gombok görgetéskor elrejtőznek
</hu-HU>
<vi>
• Cài đặt đơn giản hơn: năm nhóm và ô tìm kiếm ở trên cùng
• Khi thiết lập lần đầu, ứng dụng tự xin các quyền cần thiết: thông báo, danh bạ, lịch, chạy nền
• Khởi động nhanh hơn, không còn màn hình chờ thứ hai
• Việc giao: thay đổi trạng thái và danh sách kiểm được gửi đến ổn định hơn
• Tìm theo người gửi hoặc người nhận: nút “Từ” và “Đến”
• Điện thoại xoay ngang: email chiếm toàn màn hình, phần đầu và các nút ẩn khi cuộn
</vi>
<da-DK>
• Enklere indstillinger: fem grupper og et søgefelt øverst
• Ved første opsætning beder appen selv om de nødvendige tilladelser: notifikationer, kontakter, kalender, baggrundsaktivitet
• Hurtigere start uden en ekstra startskærm
• Opgaver: statusændringer og tjeklister kommer pålideligt frem
• Søg efter afsender eller modtager: knapperne “Fra” og “Til”
• Telefon i liggende format: mailen fylder skærmen, og overskrift og knapper skjules, når du ruller
</da-DK>
<iw-IL>
• הגדרות פשוטות יותר: חמש קבוצות ושדה חיפוש למעלה
• בהגדרה הראשונה האפליקציה מבקשת בעצמה את ההרשאות הנדרשות: התראות, אנשי קשר, יומן, פעולה ברקע
• הפעלה מהירה יותר, בלי מסך פתיחה נוסף
• משימות: שינויי סטטוס ורשימות משימות מגיעים באופן אמין
• חיפוש לפי שולח או נמען: הכפתורים „מאת” ו„אל”
• טלפון במצב לרוחב: ההודעה ממלאת את המסך, והכותרת והכפתורים מוסתרים בגלילה
</iw-IL>
<id>
• Pengaturan lebih sederhana: lima grup dan kolom pencarian di atas
• Saat penyiapan pertama, aplikasi meminta sendiri izin yang diperlukan: notifikasi, kontak, kalender, kerja di latar belakang
• Mulai lebih cepat, tanpa layar pembuka kedua
• Penugasan: perubahan status dan daftar periksa terkirim dengan andal
• Cari berdasarkan pengirim atau penerima: tombol “Dari” dan “Kepada”
• Ponsel dalam mode lanskap: email memenuhi layar, header dan tombol tersembunyi saat menggulir
</id>
<es-ES>
• Ajustes más sencillos: cinco grupos y un campo de búsqueda arriba
• En la primera configuración, la app pide por sí sola los permisos necesarios: notificaciones, contactos, calendario, actividad en segundo plano
• Inicio más rápido, sin una segunda pantalla de bienvenida
• Encargos: estados y listas de comprobación llegan sin fallos
• Búsqueda por remitente o destinatario: botones «De» y «Para»
• Teléfono en horizontal: el correo ocupa toda la pantalla
</es-ES>
<it-IT>
• Impostazioni più semplici: cinque gruppi e un campo di ricerca in alto
• Alla prima configurazione l’app chiede da sola i permessi necessari: notifiche, contatti, calendario, attività in background
• Avvio più rapido, senza una seconda schermata iniziale
• Incarichi: cambi di stato e checklist arrivano in modo affidabile
• Ricerca per mittente o destinatario: pulsanti «Da» e «A»
• Telefono in orizzontale: l’email riempie lo schermo, intestazione e pulsanti si nascondono scorrendo
</it-IT>
<zh-CN>
• 设置更简单：五个分组，顶部有搜索框
• 首次设置时，应用会自动申请所需权限：通知、通讯录、日历、后台运行
• 启动更快，不再显示第二个启动画面
• 任务分派：状态变更和清单可靠送达
• 按发件人或收件人搜索：“发件人”和“收件人”按钮
• 手机横屏：邮件占满屏幕，滚动时标题栏和按钮自动隐藏
</zh-CN>
<ko-KR>
• 더 간단해진 설정: 다섯 개 그룹과 상단 검색 필드
• 처음 설정할 때 앱이 필요한 권한을 직접 요청합니다: 알림, 연락처, 캘린더, 백그라운드 실행
• 두 번째 시작 화면 없이 더 빠른 실행
• 업무 지시: 상태 변경과 체크리스트가 안정적으로 전달됨
• 보낸 사람 또는 받는 사람으로 검색: ‘보낸 사람’, ‘받는 사람’ 버튼
• 휴대폰 가로 모드: 메일이 화면을 가득 채우고, 스크롤하면 머리글과 버튼이 숨겨집니다
</ko-KR>
<nl-NL>
• Eenvoudigere instellingen: vijf groepen en een zoekveld bovenaan
• Bij de eerste installatie vraagt de app zelf de nodige toestemmingen: meldingen, contacten, agenda, werken op de achtergrond
• Sneller opstarten, zonder tweede opstartscherm
• Opdrachten: statuswijzigingen en checklists komen betrouwbaar aan
• Zoeken op afzender of ontvanger: knoppen ‘Van’ en ‘Aan’
• Telefoon in liggende stand: de e-mail vult het scherm, koptekst en knoppen verdwijnen tijdens het scrollen
</nl-NL>
<no-NO>
• Enklere innstillinger: fem grupper og et søkefelt øverst
• Ved første oppsett ber appen selv om tillatelsene den trenger: varsler, kontakter, kalender, bakgrunnsaktivitet
• Raskere oppstart uten en ekstra oppstartsskjerm
• Oppdrag: statusendringer og sjekklister kommer pålitelig frem
• Søk etter avsender eller mottaker: knappene «Fra» og «Til»
• Telefon i liggende modus: e-posten fyller skjermen, og overskrift og knapper skjules når du blar
</no-NO>
<pl-PL>
• Prostsze ustawienia: pięć grup i pole wyszukiwania na górze
• Przy pierwszej konfiguracji aplikacja sama prosi o potrzebne uprawnienia: powiadomienia, kontakty, kalendarz, praca w tle
• Szybsze uruchamianie, bez drugiego ekranu powitalnego
• Zlecenia: zmiany statusu i listy kontrolne docierają niezawodnie
• Wyszukiwanie według nadawcy lub odbiorcy: przyciski „Od” i „Do”
• Telefon w poziomie: wiadomość wypełnia ekran, nagłówek i przyciski chowają się podczas przewijania
</pl-PL>
<pt-BR>
• Configurações mais simples: cinco grupos e um campo de busca no topo
• Na primeira configuração, o app pede sozinho as permissões necessárias: notificações, contatos, agenda, execução em segundo plano
• Abertura mais rápida, sem uma segunda tela de abertura
• Atribuições: mudanças de status e checklists chegam de forma confiável
• Busca por remetente ou destinatário: botões “De” e “Para”
• Celular na horizontal: o e-mail ocupa a tela, e o cabeçalho e os botões se escondem ao rolar
</pt-BR>
<ro>
• Setări mai simple: cinci grupuri și un câmp de căutare sus
• La prima configurare, aplicația cere singură permisiunile necesare: notificări, contacte, calendar, funcționare în fundal
• Pornire mai rapidă, fără un al doilea ecran de pornire
• Sarcini: schimbările de stare și listele de verificare ajung sigur
• Căutare după expeditor sau destinatar: butoanele „De la” și „Către”
• Telefon în modul peisaj: e-mailul umple ecranul, antetul și butoanele se ascund la derulare
</ro>
<sk>
• Jednoduchšie nastavenia: päť skupín a vyhľadávacie pole hore
• Pri prvom nastavení si aplikácia sama vyžiada potrebné povolenia: upozornenia, kontakty, kalendár, činnosť na pozadí
• Rýchlejšie spustenie bez druhej úvodnej obrazovky
• Úlohy: zmeny stavu a kontrolné zoznamy prichádzajú spoľahlivo
• Hľadanie podľa odosielateľa alebo príjemcu: tlačidlá „Od“ a „Komu“
• Telefón na šírku: e-mail vyplní obrazovku, hlavička a tlačidlá sa pri posúvaní skryjú
</sk>
<th>
• การตั้งค่าง่ายขึ้น: ห้ากลุ่มและช่องค้นหาด้านบน
• เมื่อตั้งค่าครั้งแรก แอปจะขอสิทธิ์ที่จำเป็นเอง: การแจ้งเตือน รายชื่อติดต่อ ปฏิทิน การทำงานเบื้องหลัง
• เปิดแอปเร็วขึ้น ไม่มีหน้าจอเริ่มต้นซ้ำอีกหน้า
• งานมอบหมาย: การเปลี่ยนสถานะและรายการตรวจสอบส่งถึงอย่างเสถียร
• ค้นหาตามผู้ส่งหรือผู้รับ: ปุ่ม “จาก” และ “ถึง”
• โทรศัพท์แนวนอน: อีเมลเต็มหน้าจอ ส่วนหัวและปุ่มซ่อนเมื่อเลื่อน
</th>
<tr-TR>
• Daha sade ayarlar: beş grup ve üstte arama alanı
• İlk kurulumda uygulama gerekli izinleri kendisi ister: bildirimler, kişiler, takvim, arka planda çalışma
• İkinci açılış ekranı olmadan daha hızlı açılış
• Görevlendirmeler: durum değişiklikleri ve kontrol listeleri güvenilir şekilde iletilir
• Gönderene veya alıcıya göre arama: “Kimden” ve “Kime” düğmeleri
• Yatay telefon: e-posta ekranı doldurur, kaydırırken başlık ve düğmeler gizlenir
</tr-TR>
<fi-FI>
• Yksinkertaisemmat asetukset: viisi ryhmää ja hakukenttä ylhäällä
• Ensimmäisessä käyttöönotossa sovellus pyytää itse tarvittavat luvat: ilmoitukset, yhteystiedot, kalenteri, taustatoiminta
• Nopeampi käynnistys ilman toista aloitusnäyttöä
• Toimeksiannot: tilamuutokset ja tarkistuslistat välittyvät luotettavasti
• Haku lähettäjän tai vastaanottajan mukaan: painikkeet ”Lähettäjä” ja ”Vastaanottaja”
• Puhelin vaakatasossa: viesti täyttää näytön, otsikko ja painikkeet piiloutuvat vieritettäessä
</fi-FI>
<hi-IN>
• आसान सेटिंग्स: पाँच समूह और ऊपर खोज फ़ील्ड
• पहली बार सेटअप करते समय ऐप ज़रूरी अनुमतियाँ खुद माँगता है: सूचनाएँ, संपर्क, कैलेंडर, बैकग्राउंड में काम
• तेज़ शुरुआत, दूसरी स्प्लैश स्क्रीन के बिना
• सौंपे गए कार्य: स्थिति में बदलाव और जाँच सूची भरोसेमंद तरीके से पहुँचती हैं
• प्रेषक या प्राप्तकर्ता से खोजें: “प्रेषक” और “प्राप्तकर्ता” बटन
• फ़ोन लैंडस्केप में: ईमेल पूरी स्क्रीन पर, स्क्रॉल करते समय हेडर और बटन छिप जाते हैं
</hi-IN>
<cs-CZ>
• Jednodušší nastavení: pět skupin a vyhledávací pole nahoře
• Při prvním nastavení si aplikace sama vyžádá potřebná oprávnění: oznámení, kontakty, kalendář, běh na pozadí
• Rychlejší spuštění bez druhé úvodní obrazovky
• Úkoly: změny stavu a kontrolní seznamy dorazí spolehlivě
• Hledání podle odesílatele nebo příjemce: tlačítka „Od“ a „Komu“
• Telefon na šířku: e-mail vyplní obrazovku, záhlaví a tlačítka se při posouvání skryjí
</cs-CZ>
<sv-SE>
• Enklare inställningar: fem grupper och ett sökfält överst
• Vid första konfigurationen ber appen själv om de behörigheter som behövs: aviseringar, kontakter, kalender, bakgrundsaktivitet
• Snabbare start utan en extra startskärm
• Uppdrag: statusändringar och checklistor kommer fram pålitligt
• Sök efter avsändare eller mottagare: knapparna ”Från” och ”Till”
• Telefon i liggande läge: mejlet fyller skärmen, rubrik och knappar döljs när du skrollar
</sv-SE>
<ja-JP>
• 設定がシンプルに：5つのグループと上部の検索欄
• 初回設定時に、必要な権限（通知、連絡先、カレンダー、バックグラウンド動作）をアプリが自動でリクエスト
• 2つ目の起動画面がなくなり、起動が高速に
• 依頼：ステータスの変更とチェックリストが確実に届くように
• 差出人・宛先で検索：「差出人」「宛先」ボタン
• スマートフォンの横向き表示：メールが画面いっぱいに表示され、スクロールするとヘッダーとボタンが隠れます
</ja-JP>
```

## Если 2.7.13 не выходила: App Store (ru, en, de, fr), после 2.7.12

```
<ru-RU>
• Настройки проще: пять групп и поле поиска сверху
• iPhone и iPad: при первой настройке приложение само запрашивает нужные разрешения — уведомления, контакты, календарь
• Контакты из ящика сохраняются в iPhone и при ограниченном доступе
• Запуск быстрее — без второй заставки
• Поручения: смена статуса и чек-лист доходят надёжнее
• Поиск по отправителю и получателю: кнопки «От кого» и «Кому»
• iPhone в альбомной ориентации: письмо на весь экран, шапка и кнопки прячутся при прокрутке
</ru-RU>
<en-US>
• Simpler settings: five groups and a search field at the top
• iPhone and iPad: on first setup, the app asks for the permissions it needs by itself — notifications, contacts, calendar
• Contacts from your mailbox are saved to the iPhone even with limited access
• Faster launch, without a second splash screen
• Assignments: status changes and checklists arrive reliably
• Search by sender or recipient: “From” and “To” buttons
• iPhone in landscape: the email fills the screen, the header and buttons hide as you scroll
</en-US>
<de-DE>
• Einfachere Einstellungen: fünf Gruppen und ein Suchfeld oben
• iPhone und iPad: Bei der Ersteinrichtung fragt die App selbst nach den nötigen Berechtigungen – Mitteilungen, Kontakte, Kalender
• Kontakte aus dem Postfach werden auch bei eingeschränktem Zugriff auf dem iPhone gespeichert
• Schnellerer Start ohne zweiten Startbildschirm
• Aufträge: Statusänderungen und Checklisten kommen zuverlässig an
• Suche nach Absender oder Empfänger: Schaltflächen „Von“ und „An“
• iPhone im Querformat: Die E-Mail füllt den Bildschirm, Kopfzeile und Schaltflächen blenden sich beim Scrollen aus
</de-DE>
<fr-FR>
• Réglages simplifiés : cinq groupes et un champ de recherche en haut
• iPhone et iPad : à la première configuration, l’app demande elle-même les autorisations nécessaires — notifications, contacts, calendrier
• Les contacts de la boîte mail sont enregistrés sur l’iPhone même avec un accès limité
• Démarrage plus rapide, sans second écran de lancement
• Missions : statuts et listes de contrôle transmis de façon fiable
• Recherche par expéditeur ou destinataire : boutons « De » et « À »
• iPhone en paysage : l’e-mail occupe l’écran, l’en-tête et les boutons se masquent au défilement
</fr-FR>
```
