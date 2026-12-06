# «Что нового» — 2.7.16 (188), после 2.7.15 (187)

Версию 2.7.16 владелец назвал сам 06.12.2026 («делаем 2.7.16 этапы А и Б
сразу») — разбор работы в фоне при сбоях сети
(`docs/plan/BACKGROUND_REVIEW_2026-12.md`). Шаги владельца —
`OWNER_STEPS_2.7.16.md`. Схема базы — 31; библиотеки, серверы,
`AndroidManifest.xml`, `Info.plist` и файлы Xcode с 2.7.15 не менялись.
Новых строк интерфейса нет: всё новое — только в журнале (правило владельца
08.11.2026).

**Какие тексты брать.** 2.7.15 вышла к пользователям — тексты ниже, «после
2.7.15» (самый длинный язык — около 300 знаков из 500). Не выходила —
тексты `STORE_NOTES_2.7.15.md` («после 2.7.14»): вместе с пунктом отсюда
французский не помещается (524 знака), а о связи там уже есть.

## Сделано в 2.7.16

Этап A (все системы):
- **«Входящие» — первыми.** В каждом ящике сначала «Входящие», служебные
  папки («Отправленные», «Корзина»…) и папки без уведомлений — последними.
  В фоновой проверке на Android, если ящиков больше трёх, — сначала
  «Входящие» всех ящиков, затем остальное (на iPhone так было и раньше).
- **До трёх ящиков разом** (решение владельца 06.12.2026). Раньше — строго
  по очереди: недоступный сервер одного ящика задерживал все остальные.
- **Пауза для недоступного сервера.** Сервер не ответил (белый список
  оператора, Wi-Fi без интернета) — плановые проверки этого ящика ждут 1, 2,
  5, 10, затем 15 минут; смена сети и возврат связи паузу снимают. Только
  журнал. Тайм-аут подключения IMAP теперь — отказ подключения: остальные
  папки не ждут по 20 секунд каждая.
- **Письмо по push — вне очереди.** Пока у ящика идёт долгая проверка
  (история, календарь, контакты), «Входящие» по сигналу проверяются между
  папками, а не после всего.
- **Возврат связи — без полной проверки.** Пауза 5 секунд на «мигание»,
  затем очередь отправки и «Входящие» ящиков с проверкой; «Только вручную»
  — только очередь.
- **Компьютер: выход из сна** — сразу новые соединения push и «Входящие».
- **Контакты CardDAV:** книга без общей метки изменений проверяется по
  меткам карточек — без повторной загрузки всех контактов.

Этап B (Android):
- **Свои события сети:** новая сеть (и одна Wi-Fi на другую), пропавший
  адрес, «интернет проверен» (после страницы входа или белого списка), сеть
  закрыта или снова открыта приложению. Раньше было видно только тип сети.
  Все события сети — одной паузой: при переключении push перезапускается
  один раз, а не дважды.
- **Ограниченная сеть** — подключено, но интернет не проверен: push держится
  к серверам, которые отвечают, остальные ждут паузы до проверки интернета
  или другой сети. В отчёте диагностики — состояние сети.
- **Цикл IDLE по ящику и сети:** соединение дважды подряд умерло раньше
  конца цикла — цикл 80% от прожитого (не меньше 3 минут); держится — длиннее
  (до 25 минут, не выше 80% «потолка» сети). Выученное хранится на
  устройстве, в отчёте диагностики — у каждого ящика IMAP.
- **Проверку по будильнику делает приложение,** а не задача WorkManager (с
  Android 16 такие задачи рядом со службой ограничены квотами и могли не
  стартовать). Приложение не запущено — на Android 16+ служба запускает его
  без окна (как восстановление push в 2.7.10), на старых — задача, как
  раньше. Сигнал сервера при работающей службе — тоже в приложении.

## Кратко (RU / EN), после 2.7.15

**RU.** Почта быстрее при плохой связи: сначала «Входящие», до трёх ящиков
разом, недоступный сервер не задерживает остальные. На Android приложение
замечает смену сети и возврат интернета и сразу восстанавливает доставку.

**EN.** Faster mail on a poor connection: Inbox first, up to three mailboxes
at once, and an unreachable server no longer delays the others. On Android,
the app notices network changes and the internet coming back, and restores
delivery right away.

## Google Play — короткий текст (27 языков), после 2.7.15

```
<ru-RU>
• Почта быстрее при плохой связи: сначала «Входящие», до трёх ящиков разом, недоступный сервер больше не задерживает остальные
• Приложение замечает новую сеть, страницу входа в Wi-Fi и возврат интернета — и сразу восстанавливает мгновенную доставку
</ru-RU>
<en-US>
• Faster mail on a poor connection: Inbox first, up to three mailboxes at once, and an unreachable server no longer delays the others
• The app notices a new network, a Wi-Fi sign-in page and the internet coming back, and restores instant delivery right away
</en-US>
<de-DE>
• Schneller bei schlechter Verbindung: zuerst der Posteingang, bis zu drei Postfächer gleichzeitig; ein nicht erreichbarer Server hält die anderen nicht mehr auf
• Die App erkennt ein neues Netz, eine WLAN-Anmeldeseite und die Rückkehr des Internets und stellt die Sofortzustellung sofort wieder her
</de-DE>
<fr-FR>
• Courrier plus rapide avec une connexion faible : la boîte de réception d’abord, jusqu’à trois boîtes à la fois ; un serveur injoignable ne retarde plus les autres
• L’app détecte un nouveau réseau, une page de connexion Wi-Fi et le retour d’Internet, et rétablit aussitôt la réception instantanée
</fr-FR>
<ar>
• بريد أسرع مع الاتصال الضعيف: صندوق الوارد أولًا، وحتى ثلاثة صناديق معًا، ولم يعد الخادم غير المتاح يؤخر الباقي
• يلاحظ التطبيق الشبكة الجديدة وصفحة تسجيل الدخول إلى Wi-Fi وعودة الإنترنت، ويستعيد التسليم الفوري فورًا
</ar>
<hu-HU>
• Gyorsabb levelek gyenge kapcsolaton: előbb a Beérkezett, egyszerre legfeljebb három postafiók, és egy elérhetetlen kiszolgáló már nem tartja fel a többit
• Az alkalmazás észleli az új hálózatot, a Wi-Fi bejelentkezési oldalt és az internet visszatérését, és azonnal helyreállítja az azonnali kézbesítést
</hu-HU>
<vi>
• Thư đến nhanh hơn khi mạng yếu: Hộp thư đến trước, tối đa ba hộp thư cùng lúc, máy chủ không phản hồi không còn làm chậm các hộp khác
• Ứng dụng nhận ra mạng mới, trang đăng nhập Wi-Fi và khi Internet trở lại, rồi khôi phục ngay việc nhận thư tức thì
</vi>
<da-DK>
• Hurtigere post ved dårlig forbindelse: indbakken først, op til tre postkasser ad gangen, og en utilgængelig server forsinker ikke længere de andre
• Appen opdager et nyt netværk, en Wi-Fi-loginside og når internettet vender tilbage, og genopretter straks øjeblikkelig levering
</da-DK>
<iw-IL>
• דואר מהיר יותר בחיבור חלש: תיבת הדואר הנכנס קודם, עד שלוש תיבות בבת אחת, ושרת שאינו זמין כבר לא מעכב את האחרות
• האפליקציה מזהה רשת חדשה, דף כניסה ל-Wi-Fi וחזרת האינטרנט, ומשחזרת מיד את המסירה המיידית
</iw-IL>
<id>
• Email lebih cepat saat koneksi buruk: Kotak Masuk lebih dulu, hingga tiga kotak surat sekaligus, dan server yang tak terjangkau tak lagi menunda yang lain
• Aplikasi mengenali jaringan baru, halaman masuk Wi-Fi, dan saat internet kembali, lalu langsung memulihkan pengiriman instan
</id>
<es-ES>
• Correo más rápido con mala conexión: primero la bandeja de entrada, hasta tres buzones a la vez, y un servidor inaccesible ya no retrasa a los demás
• La app detecta una red nueva, una página de acceso Wi-Fi y la vuelta de internet, y restablece al instante la entrega inmediata
</es-ES>
<it-IT>
• Posta più veloce con connessione scarsa: prima la Posta in arrivo, fino a tre caselle insieme, e un server irraggiungibile non rallenta più le altre
• L’app rileva una nuova rete, una pagina di accesso Wi-Fi e il ritorno di Internet, e ripristina subito la consegna istantanea
</it-IT>
<zh-CN>
• 网络差时收信更快：先收收件箱，最多三个邮箱同时检查，无法访问的服务器不再拖慢其他邮箱
• 应用能识别新网络、Wi-Fi 登录页面和网络恢复，并立即恢复即时送达
</zh-CN>
<ko-KR>
• 연결이 약할 때 더 빠른 메일: 받은편지함 먼저, 최대 세 개의 메일함을 동시에 확인하며, 연결할 수 없는 서버가 더 이상 다른 메일함을 지연시키지 않습니다
• 앱이 새 네트워크, Wi-Fi 로그인 페이지, 인터넷 복구를 감지하고 즉시 전달을 바로 복원합니다
</ko-KR>
<nl-NL>
• Sneller mail bij een slechte verbinding: eerst de Inbox, tot drie mailboxen tegelijk, en een onbereikbare server houdt de andere niet meer op
• De app merkt een nieuw netwerk, een wifi-inlogpagina en de terugkeer van internet op en herstelt de directe bezorging meteen
</nl-NL>
<no-NO>
• Raskere e-post ved dårlig forbindelse: innboksen først, opptil tre postbokser samtidig, og en utilgjengelig server forsinker ikke lenger de andre
• Appen oppdager et nytt nettverk, en Wi-Fi-påloggingsside og når internett kommer tilbake, og gjenoppretter umiddelbar levering med en gang
</no-NO>
<pl-PL>
• Szybsza poczta przy słabym połączeniu: najpierw Odebrane, do trzech skrzynek naraz, a niedostępny serwer nie opóźnia już pozostałych
• Aplikacja wykrywa nową sieć, stronę logowania Wi-Fi i powrót internetu, i od razu przywraca natychmiastowe dostarczanie
</pl-PL>
<pt-BR>
• E-mails mais rápidos com conexão ruim: a Caixa de entrada primeiro, até três caixas ao mesmo tempo, e um servidor inacessível não atrasa mais as outras
• O app percebe uma nova rede, uma página de login do Wi-Fi e a volta da internet, e restaura na hora a entrega instantânea
</pt-BR>
<ro>
• E-mail mai rapid pe o conexiune slabă: întâi Inbox, până la trei cutii poștale deodată, iar un server inaccesibil nu le mai întârzie pe celelalte
• Aplicația observă o rețea nouă, o pagină de autentificare Wi-Fi și revenirea internetului și restabilește imediat livrarea instantanee
</ro>
<sk>
• Rýchlejšia pošta pri slabom pripojení: najprv Doručená pošta, až tri schránky naraz a nedostupný server už nezdržiava ostatné
• Aplikácia rozpozná novú sieť, prihlasovaciu stránku Wi-Fi a návrat internetu a hneď obnoví okamžité doručovanie
</sk>
<th>
• อีเมลเร็วขึ้นเมื่อสัญญาณไม่ดี: ตรวจกล่องจดหมายเข้าก่อน สูงสุดสามกล่องพร้อมกัน และเซิร์ฟเวอร์ที่ติดต่อไม่ได้จะไม่ทำให้กล่องอื่นช้าอีกต่อไป
• แอปตรวจพบเครือข่ายใหม่ หน้าลงชื่อเข้าใช้ Wi-Fi และเมื่ออินเทอร์เน็ตกลับมา แล้วกู้คืนการส่งทันทีได้ทันที
</th>
<tr-TR>
• Zayıf bağlantıda daha hızlı posta: önce Gelen Kutusu, aynı anda en fazla üç posta kutusu; erişilemeyen bir sunucu artık diğerlerini geciktirmez
• Uygulama yeni bir ağı, Wi-Fi giriş sayfasını ve internetin geri gelişini fark eder ve anında teslimi hemen geri getirir
</tr-TR>
<fi-FI>
• Nopeampi posti heikolla yhteydellä: ensin Saapuneet, enintään kolme postilaatikkoa kerralla, eikä tavoittamaton palvelin enää hidasta muita
• Sovellus huomaa uuden verkon, Wi-Fi-kirjautumissivun ja internetin palaamisen ja palauttaa välittömän toimituksen heti
</fi-FI>
<hi-IN>
• कमज़ोर कनेक्शन पर तेज़ मेल: पहले इनबॉक्स, एक साथ तीन मेलबॉक्स तक, और पहुँच से बाहर सर्वर अब बाकियों को धीमा नहीं करता
• ऐप नया नेटवर्क, Wi-Fi साइन-इन पेज और इंटरनेट की वापसी पहचानता है, और तुरंत डिलीवरी फ़ौरन बहाल करता है
</hi-IN>
<cs-CZ>
• Rychlejší pošta při slabém připojení: nejdřív Doručená pošta, až tři schránky najednou a nedostupný server už nezdržuje ostatní
• Aplikace pozná novou síť, přihlašovací stránku Wi-Fi i návrat internetu a hned obnoví okamžité doručování
</cs-CZ>
<sv-SE>
• Snabbare e-post vid dålig uppkoppling: inkorgen först, upp till tre postlådor samtidigt, och en server som inte svarar fördröjer inte längre de andra
• Appen märker ett nytt nätverk, en inloggningssida för Wi-Fi och när internet kommer tillbaka, och återställer direktleveransen genast
</sv-SE>
<ja-JP>
• 回線が弱くてもメールが速く届きます：受信トレイを優先し、最大3つのメールボックスを同時に確認。応答しないサーバーが他を遅らせることはなくなりました
• アプリが新しいネットワーク、Wi-Fiのログインページ、インターネットの復旧を検知し、即時配信をすぐに回復します
</ja-JP>
```

## App Store — iPhone, iPad и Mac (ru, en, de, fr), после 2.7.15

Свои события сети и цикл по будильнику — только Android; для iPhone и Mac —
очередность, параллельные ящики, возврат связи и выход Mac из сна.

```
<ru-RU>
• Почта быстрее при плохой связи: сначала «Входящие», до трёх ящиков разом, недоступный сервер больше не задерживает остальные
• После возврата связи и выхода Mac из сна — сразу отправка из очереди и «Входящие», без полной проверки всех ящиков
</ru-RU>
<en-US>
• Faster mail on a poor connection: Inbox first, up to three mailboxes at once, and an unreachable server no longer delays the others
• When the connection returns or your Mac wakes from sleep, queued mail is sent and the Inbox is checked right away
</en-US>
<de-DE>
• Schneller bei schlechter Verbindung: zuerst der Posteingang, bis zu drei Postfächer gleichzeitig; ein nicht erreichbarer Server hält die anderen nicht mehr auf
• Kehrt die Verbindung zurück oder wacht der Mac auf, werden wartende E-Mails sofort gesendet und der Posteingang geprüft
</de-DE>
<fr-FR>
• Courrier plus rapide avec une connexion faible : la boîte de réception d’abord, jusqu’à trois boîtes à la fois ; un serveur injoignable ne retarde plus les autres
• Au retour de la connexion ou à la sortie de veille du Mac, les messages en attente partent et la boîte de réception est relevée aussitôt
</fr-FR>
```
