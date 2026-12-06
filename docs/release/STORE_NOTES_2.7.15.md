# «Что нового» — 2.7.15 (187), после 2.7.14 (186)

Версию поднял владелец 06.12.2026 («Доделай общую логику без лишних
настроек и подними версию»). Шаги владельца — `OWNER_STEPS_2.7.15.md`.
Схема базы — 31; библиотеки, серверы, `AndroidManifest.xml`, `Info.plist` и
файлы Xcode с 2.7.14 не менялись. Ключи настроек `s_sync_interval`,
`s_bg_keep_alive_v2`, `push_wake_enabled` и `push_wake_interval` больше не
читаются (выключателей нет). Строки интерфейса: убраны строки удалённых
экранов, ответ справки «Почта на iPhone в фоне» переписан — 27 языков.

**Какие тексты брать.** 2.7.14 вышла к пользователям — тексты ниже, «после
2.7.14». 2.7.14 к пользователям не выходила — тексты
`STORE_NOTES_2.7.14.md` («после 2.7.13»); пункт о почте в фоне туда по
длине не помещается (fr-FR — 445 знаков из 500), по желанию замените им
«Плавные анимации интерфейса».

## Сделано в 2.7.15

По журналу пользователя (OPPO, ColorOS, два ящика Яндекса: «Ничего не
приходит»; HANDOFF, раздел 4.16):

- **Мгновенная доставка не замолкает, когда сервер закрыл соединение.**
  Яндекс закрывает простаивающее соединение IMAP IDLE; приложение узнавало
  об этом только через 9 минут, по будильнику или при открытии — письма за
  это время приходили, только когда приложение открывали. Теперь — сразу
  новое соединение и проверка пропущенного. Касается всех ящиков IMAP.
- **Проверка почты — только режимами ящиков** (владелец: «Давай оставим
  пуш, по расписанию, по времени и вручную. Пользователи путаются» и «Все
  пользователи ожидают работу в фоне, кроме если выбрали ручное
  обновление»). Выключателя «Автоматическая синхронизация» и раздела
  «Проверка почты в фоне» нет: в «Синхронизации и фоне» — все ящики с их
  режимом («Мгновенно», «По расписанию», каждые 15/30/60 минут, «Только
  вручную»), нажатие — выбор. В фоне всё включено само: служба для
  «Мгновенно» и «По расписанию», плановая проверка, сигналы сервера (их нет,
  только если все ящики «Только вручную»). Кто выключал что-то из этого
  раньше — после обновления оно снова работает.

## Кратко (RU / EN), после 2.7.14

**RU.** Мгновенная доставка надёжнее: если сервер почты закрыл соединение,
приложение сразу открывает новое. Проверка почты проще — режим у каждого
ящика, в фоне всё работает само.

**EN.** More reliable instant delivery: if the mail server closes the
connection, the app reconnects right away. Simpler mail checking — each
mailbox has its own mode, background work runs by itself.

## Google Play — короткий текст (27 языков), после 2.7.14

```
<ru-RU>
• Мгновенная доставка надёжнее: если сервер почты (например, Яндекс) закрыл соединение, приложение сразу открывает новое — письма приходят и в свёрнутом приложении
• Проверка почты проще: у каждого ящика — мгновенно, по расписанию, раз в 15–60 минут или только вручную; в фоне всё работает само
</ru-RU>
<en-US>
• More reliable instant delivery: if the mail server (Yandex, for example) closes the connection, the app reconnects right away, so mail arrives even in the background
• Simpler mail checking: each mailbox checks instantly, on a schedule, every 15–60 minutes or only manually; background checking works by itself
</en-US>
<de-DE>
• Zuverlässigere Sofortzustellung: Schließt der Mailserver (z. B. Yandex) die Verbindung, baut die App sofort eine neue auf – E-Mails kommen auch im Hintergrund an
• Einfacherer Mailabruf: Jedes Postfach prüft sofort, nach Zeitplan, alle 15–60 Minuten oder nur manuell; im Hintergrund läuft alles von selbst
</de-DE>
<fr-FR>
• Réception instantanée plus fiable : si le serveur de messagerie (Yandex, par exemple) coupe la connexion, l’app se reconnecte aussitôt — le courrier arrive même en arrière-plan
• Relève du courrier simplifiée : chaque boîte relève instantanément, selon un horaire, toutes les 15 à 60 minutes ou seulement manuellement ; en arrière-plan, tout fonctionne seul
</fr-FR>
<ar>
• تسليم فوري أكثر موثوقية: إذا أغلق خادم البريد (مثل Yandex) الاتصال، يعيد التطبيق الاتصال فورًا، فيصل البريد حتى والتطبيق في الخلفية
• فحص أبسط للبريد: كل صندوق بريد يُفحص فورًا أو وفق جدول أو كل 15–60 دقيقة أو يدويًا فقط؛ والعمل في الخلفية يتم تلقائيًا
</ar>
<hu-HU>
• Megbízhatóbb azonnali kézbesítés: ha a levelezőkiszolgáló (például a Yandex) bontja a kapcsolatot, az alkalmazás azonnal újracsatlakozik – a levelek a háttérben is megérkeznek
• Egyszerűbb levélellenőrzés: minden postafiók azonnal, ütemezve, 15–60 percenként vagy csak kézzel ellenőriz; a háttérben minden magától működik
</hu-HU>
<vi>
• Nhận thư tức thì ổn định hơn: nếu máy chủ thư (ví dụ Yandex) đóng kết nối, ứng dụng kết nối lại ngay — thư vẫn đến khi ứng dụng chạy nền
• Kiểm tra thư đơn giản hơn: mỗi hộp thư kiểm tra tức thì, theo lịch, mỗi 15–60 phút hoặc chỉ thủ công; chạy nền tự hoạt động
</vi>
<da-DK>
• Mere pålidelig øjeblikkelig levering: Lukker mailserveren (f.eks. Yandex) forbindelsen, genopretter appen den straks – mails kommer også i baggrunden
• Enklere mailtjek: Hver postkasse tjekker øjeblikkeligt, efter tidsplan, hvert 15.–60. minut eller kun manuelt; baggrundsarbejdet klarer sig selv
</da-DK>
<iw-IL>
• מסירה מיידית אמינה יותר: אם שרת הדואר (למשל Yandex) סוגר את החיבור, האפליקציה מתחברת מחדש מיד — הדואר מגיע גם כשהיא ברקע
• בדיקת דואר פשוטה יותר: כל תיבה נבדקת מיד, לפי לוח זמנים, כל 15–60 דקות או ידנית בלבד; העבודה ברקע מתבצעת מעצמה
</iw-IL>
<id>
• Pengiriman instan lebih andal: jika server email (misalnya Yandex) menutup koneksi, aplikasi langsung tersambung lagi — email tetap masuk saat aplikasi di latar belakang
• Pemeriksaan email lebih sederhana: tiap kotak surat diperiksa instan, terjadwal, tiap 15–60 menit, atau hanya manual; latar belakang berjalan sendiri
</id>
<es-ES>
• Entrega instantánea más fiable: si el servidor de correo (Yandex, por ejemplo) cierra la conexión, la app se reconecta al momento y el correo llega también en segundo plano
• Comprobación más sencilla: cada buzón se revisa al instante, según horario, cada 15–60 minutos o solo manualmente; en segundo plano todo funciona solo
</es-ES>
<it-IT>
• Consegna istantanea più affidabile: se il server di posta (ad esempio Yandex) chiude la connessione, l’app si riconnette subito e la posta arriva anche in background
• Controllo posta più semplice: ogni casella si controlla subito, a orari, ogni 15–60 minuti o solo manualmente; in background funziona tutto da sé
</it-IT>
<zh-CN>
• 即时送达更可靠：邮件服务器（如 Yandex）断开连接时，应用会立即重新连接，后台也能收到邮件
• 收信设置更简单：每个邮箱可选即时、按计划、每 15–60 分钟或仅手动；后台检查自动进行
</zh-CN>
<ko-KR>
• 더 안정적인 즉시 전달: 메일 서버(예: Yandex)가 연결을 끊으면 앱이 바로 다시 연결해 백그라운드에서도 메일이 도착합니다
• 더 간단한 메일 확인: 메일함마다 즉시, 일정에 따라, 15–60분마다 또는 수동으로만 확인; 백그라운드 작업은 자동으로 이루어집니다
</ko-KR>
<nl-NL>
• Betrouwbaardere directe bezorging: sluit de mailserver (bijv. Yandex) de verbinding, dan maakt de app meteen een nieuwe – mail komt ook op de achtergrond binnen
• Eenvoudiger mail controleren: elke mailbox controleert direct, volgens schema, elke 15–60 minuten of alleen handmatig; op de achtergrond gaat alles vanzelf
</nl-NL>
<no-NO>
• Mer pålitelig umiddelbar levering: Lukker e-postserveren (f.eks. Yandex) forbindelsen, kobler appen til på nytt med en gang – e-post kommer også i bakgrunnen
• Enklere e-postsjekk: Hver postboks sjekkes umiddelbart, etter tidsplan, hvert 15.–60. minutt eller bare manuelt; bakgrunnsarbeidet går av seg selv
</no-NO>
<pl-PL>
• Niezawodniejsze natychmiastowe dostarczanie: gdy serwer poczty (np. Yandex) zamknie połączenie, aplikacja od razu łączy się ponownie — poczta przychodzi także w tle
• Prostsze sprawdzanie poczty: każda skrzynka sprawdzana natychmiast, według harmonogramu, co 15–60 minut lub tylko ręcznie; praca w tle działa sama
</pl-PL>
<pt-BR>
• Entrega instantânea mais confiável: se o servidor de e-mail (como o Yandex) fechar a conexão, o app se reconecta na hora — os e-mails chegam mesmo em segundo plano
• Verificação de e-mail mais simples: cada caixa verifica na hora, por agenda, a cada 15–60 minutos ou só manualmente; o segundo plano funciona sozinho
</pt-BR>
<ro>
• Livrare instantanee mai sigură: dacă serverul de e-mail (de exemplu Yandex) închide conexiunea, aplicația se reconectează imediat — mesajele sosesc și în fundal
• Verificare mai simplă: fiecare cutie poștală se verifică instantaneu, după program, la 15–60 de minute sau doar manual; în fundal totul merge singur
</ro>
<sk>
• Spoľahlivejšie okamžité doručovanie: keď poštový server (napr. Yandex) zavrie spojenie, aplikácia sa hneď pripojí znova — pošta prichádza aj na pozadí
• Jednoduchšia kontrola pošty: každá schránka sa kontroluje okamžite, podľa plánu, každých 15–60 minút alebo iba ručne; na pozadí všetko funguje samo
</sk>
<th>
• การส่งทันทีเสถียรขึ้น: หากเซิร์ฟเวอร์อีเมล (เช่น Yandex) ปิดการเชื่อมต่อ แอปจะเชื่อมต่อใหม่ทันที อีเมลจึงมาถึงแม้แอปอยู่เบื้องหลัง
• ตรวจอีเมลง่ายขึ้น: แต่ละกล่องจดหมายตรวจทันที ตามกำหนดเวลา ทุก 15–60 นาที หรือด้วยตนเองเท่านั้น งานเบื้องหลังทำงานเอง
</th>
<tr-TR>
• Daha güvenilir anında teslim: posta sunucusu (ör. Yandex) bağlantıyı kapatırsa uygulama hemen yeniden bağlanır; posta arka planda da gelir
• Daha basit posta denetimi: her posta kutusu anında, zamanlamayla, 15–60 dakikada bir ya da yalnızca elle denetlenir; arka plan kendiliğinden çalışır
</tr-TR>
<fi-FI>
• Luotettavampi välitön toimitus: jos postipalvelin (esim. Yandex) sulkee yhteyden, sovellus yhdistää heti uudelleen – posti saapuu myös taustalla
• Helpompi postin tarkistus: jokainen postilaatikko tarkistetaan heti, aikataulun mukaan, 15–60 minuutin välein tai vain käsin; taustatyö hoituu itsestään
</fi-FI>
<hi-IN>
• तुरंत डिलीवरी अब और भरोसेमंद: मेल सर्वर (जैसे Yandex) कनेक्शन बंद करे तो ऐप तुरंत दोबारा जुड़ता है — ऐप बैकग्राउंड में हो तब भी मेल आता है
• मेल जाँच आसान: हर मेलबॉक्स तुरंत, शेड्यूल से, हर 15–60 मिनट में या केवल मैन्युअल जाँचा जाता है; बैकग्राउंड काम अपने आप होता है
</hi-IN>
<cs-CZ>
• Spolehlivější okamžité doručování: když poštovní server (např. Yandex) zavře spojení, aplikace se hned připojí znovu — pošta chodí i na pozadí
• Jednodušší kontrola pošty: každá schránka se kontroluje okamžitě, podle plánu, každých 15–60 minut nebo jen ručně; na pozadí vše funguje samo
</cs-CZ>
<sv-SE>
• Pålitligare direktleverans: Om e-postservern (t.ex. Yandex) stänger anslutningen återansluter appen direkt – e-post kommer även i bakgrunden
• Enklare e-postkontroll: Varje postlåda kontrolleras direkt, enligt schema, var 15:e–60:e minut eller bara manuellt; bakgrunden sköter sig själv
</sv-SE>
<ja-JP>
• 即時配信がより確実に：メールサーバー（Yandexなど）が接続を切っても、アプリがすぐに再接続し、バックグラウンドでもメールが届きます
• メール確認がシンプルに：メールボックスごとに即時、スケジュール、15～60分ごと、手動のみから選択。バックグラウンドは自動で動作します
</ja-JP>
```

## App Store — iPhone, iPad и Mac (ru, en, de, fr), после 2.7.14

На iPhone свёрнутое приложение по-прежнему будит iOS (и сигналы сервера) —
о свёрнутом приложении в тексте не говорится.

```
<ru-RU>
• Мгновенная доставка надёжнее: если сервер почты (например, Яндекс) закрыл соединение, приложение сразу открывает новое
• Проверка почты проще: у каждого ящика — мгновенно, по расписанию, раз в 15–60 минут или только вручную; без лишних выключателей
</ru-RU>
<en-US>
• More reliable instant delivery: if the mail server (Yandex, for example) closes the connection, the app reconnects right away
• Simpler mail checking: each mailbox checks instantly, on a schedule, every 15–60 minutes or only manually; no extra switches
</en-US>
<de-DE>
• Zuverlässigere Sofortzustellung: Schließt der Mailserver (z. B. Yandex) die Verbindung, baut die App sofort eine neue auf
• Einfacherer Mailabruf: Jedes Postfach prüft sofort, nach Zeitplan, alle 15–60 Minuten oder nur manuell – ohne zusätzliche Schalter
</de-DE>
<fr-FR>
• Réception instantanée plus fiable : si le serveur de messagerie (Yandex, par exemple) coupe la connexion, l’app se reconnecte aussitôt
• Relève du courrier simplifiée : chaque boîte relève instantanément, selon un horaire, toutes les 15 à 60 minutes ou seulement manuellement, sans interrupteurs superflus
</fr-FR>
```
