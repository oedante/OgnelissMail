# «Что нового» — 2.7.17 (189), после 2.7.16 (188)

Версию 2.7.17 владелец попросил 07.12.2026 («И подними потом версию,
пожалуйста»). Шаги владельца — `OWNER_STEPS_2.7.17.md`. Что и почему —
`docs/HANDOFF.md`, раздел 4.19. Схема базы — 31; библиотеки, серверы, код
Kotlin и Swift, `AndroidManifest.xml`, `Info.plist` и файлы Xcode с 2.7.16 не
менялись. Новые строки интерфейса — четыре (разделы бокового меню), на 27
языках.

**Какие тексты брать.** 2.7.16 вышла к пользователям 07.12 — тексты ниже,
«после 2.7.16» (самый длинный язык — около 320 знаков из 500).

## Сделано в 2.7.17

- **Мгновенная доставка не выключается на часы.** Сервер или VPN закрывают
  соединение каждые 2–3 минуты (журнал пользователя: два ящика Яндекса через
  VPN) — 2.7.16 считала, что push в этой сети не держится, и выключала его на
  1, 3, затем 6 часов: письма — только при плановой проверке. Теперь
  закрытие, замеченное сразу, push не выключает: новое соединение сразу,
  цикл короче (до 1,5 минуты). Пауза — только если соединение глохнет молча.
  Паузы, записанные 2.7.16, после обновления не продолжаются.
- **Без лишних проверок при частых переподключениях:** «Входящие»
  синхронизируются, только если в папке что-то изменилось. Письмо, пришедшее
  между циклами без сообщения сервера, — на следующем цикле.
- **Обрыв после долгой работы — повтор через 15 с,** а не растущая пауза (в
  2.7.14 она застывала на 10 минутах).
- **Разделы бокового меню убираются:** «Папки», «Умные папки», «Избранное» —
  долгим нажатием (правой кнопкой мыши) на заголовок → «Убрать из меню» или в
  «Настройки → Текст и экран → Разделы бокового меню»; вернуть — там же.
  Вход в настройки в меню — всегда (без плитки «Настройки» и ряда ящиков —
  строка «Настройки» внизу).

## Кратко (RU / EN), после 2.7.16

**RU.** Мгновенная доставка больше не отключается на часы, если сервер или
VPN часто обрывают соединение. Разделы «Папки», «Умные папки» и «Избранное»
можно убрать из бокового меню.

**EN.** Instant delivery no longer switches off for hours when the server or
a VPN keeps dropping the connection. The Folders, Smart folders and Favorites
sections can be removed from the side menu.

## Google Play — короткий текст (27 языков), после 2.7.16

```
<ru-RU>
• Мгновенная доставка больше не отключается на часы, если сервер или VPN часто обрывают соединение, — письма приходят сразу
• Разделы «Папки», «Умные папки» и «Избранное» можно убрать из бокового меню: долгим нажатием на заголовок или в настройках
</ru-RU>
<en-US>
• Instant delivery no longer switches off for hours when the server or a VPN keeps dropping the connection — new mail arrives right away
• The Folders, Smart folders and Favorites sections can be removed from the side menu: long-press a heading or use Settings
</en-US>
<de-DE>
• Die Sofortzustellung schaltet sich nicht mehr stundenlang ab, wenn der Server oder ein VPN die Verbindung oft trennt – neue E-Mails kommen sofort an
• Die Bereiche „Ordner“, „Intelligente Ordner“ und „Favoriten“ lassen sich aus dem Seitenmenü entfernen: lange auf die Überschrift drücken oder in den Einstellungen
</de-DE>
<fr-FR>
• La réception instantanée ne se coupe plus pendant des heures quand le serveur ou un VPN interrompt souvent la connexion : les messages arrivent aussitôt
• Les sections « Dossiers », « Dossiers intelligents » et « Favoris » peuvent être retirées du menu latéral : appui long sur le titre ou dans les Paramètres
</fr-FR>
<ar>
• لم يعد التسليم الفوري يتوقف لساعات عندما يقطع الخادم أو VPN الاتصال كثيرًا، وتصل الرسائل فورًا
• يمكن إزالة أقسام «المجلدات» و«المجلدات الذكية» و«المفضلة» من القائمة الجانبية: بالضغط المطوّل على العنوان أو من الإعدادات
</ar>
<hu-HU>
• Az azonnali kézbesítés már nem kapcsol ki órákra, ha a kiszolgáló vagy egy VPN gyakran megszakítja a kapcsolatot – a levelek azonnal megérkeznek
• A Mappák, az Intelligens mappák és a Kedvencek rész eltávolítható az oldalsó menüből: a cím hosszú megnyomásával vagy a Beállításokban
</hu-HU>
<vi>
• Nhận thư tức thì không còn bị tắt hàng giờ khi máy chủ hoặc VPN thường xuyên ngắt kết nối — thư mới đến ngay
• Có thể bỏ các mục Thư mục, Thư mục thông minh và Yêu thích khỏi menu bên: nhấn giữ tiêu đề hoặc trong Cài đặt
</vi>
<da-DK>
• Øjeblikkelig levering slår ikke længere fra i timevis, når serveren eller et VPN ofte afbryder forbindelsen – ny post kommer med det samme
• Sektionerne Mapper, Smarte mapper og Favoritter kan fjernes fra sidemenuen: hold fingeren på overskriften eller brug Indstillinger
</da-DK>
<iw-IL>
• המסירה המיידית כבר לא נכבית לשעות כשהשרת או VPN מנתקים את החיבור לעיתים קרובות – הודעות חדשות מגיעות מיד
• אפשר להסיר מהתפריט הצדדי את החלקים „תיקיות“, „תיקיות חכמות“ ו„מועדפים“: בלחיצה ארוכה על הכותרת או בהגדרות
</iw-IL>
<id>
• Pengiriman instan tak lagi mati berjam-jam saat server atau VPN sering memutus koneksi — email baru langsung tiba
• Bagian Folder, Folder pintar, dan Favorit dapat dihapus dari menu samping: tekan lama judulnya atau lewat Pengaturan
</id>
<es-ES>
• La entrega inmediata ya no se desactiva durante horas cuando el servidor o una VPN cortan la conexión a menudo: el correo llega al instante
• Las secciones Carpetas, Carpetas inteligentes y Favoritos se pueden quitar del menú lateral: manteniendo pulsado el título o en Ajustes
</es-ES>
<it-IT>
• La consegna istantanea non si disattiva più per ore quando il server o una VPN interrompono spesso la connessione: la posta arriva subito
• Le sezioni Cartelle, Cartelle smart e Preferiti si possono rimuovere dal menu laterale: tenendo premuto il titolo o dalle Impostazioni
</it-IT>
<zh-CN>
• 服务器或 VPN 频繁断开连接时，即时送达不再被关闭数小时，新邮件立即到达
• 可从侧边菜单中移除“文件夹”“智能文件夹”和“收藏夹”分区：长按标题或在设置中操作
</zh-CN>
<ko-KR>
• 서버나 VPN이 연결을 자주 끊어도 즉시 전달이 몇 시간씩 꺼지지 않으며, 새 메일이 바로 도착합니다
• 사이드 메뉴에서 폴더, 스마트 폴더, 즐겨찾기 섹션을 뺄 수 있습니다: 제목을 길게 누르거나 설정에서
</ko-KR>
<nl-NL>
• Directe bezorging valt niet meer urenlang uit als de server of een VPN de verbinding vaak verbreekt – nieuwe mail komt meteen binnen
• De onderdelen Mappen, Slimme mappen en Favorieten kunnen uit het zijmenu worden gehaald: lang op de kop drukken of via Instellingen
</nl-NL>
<no-NO>
• Umiddelbar levering slås ikke lenger av i timevis når serveren eller et VPN ofte bryter forbindelsen – ny e-post kommer med en gang
• Delene Mapper, Smarte mapper og Favoritter kan fjernes fra sidemenyen: hold inne overskriften eller bruk Innstillinger
</no-NO>
<pl-PL>
• Natychmiastowe dostarczanie nie wyłącza się już na godziny, gdy serwer lub VPN często zrywa połączenie — wiadomości przychodzą od razu
• Sekcje Foldery, Inteligentne foldery i Ulubione można usunąć z menu bocznego: przytrzymując nagłówek lub w Ustawieniach
</pl-PL>
<pt-BR>
• A entrega instantânea não é mais desligada por horas quando o servidor ou uma VPN derruba a conexão com frequência — o e-mail chega na hora
• As seções Pastas, Pastas inteligentes e Favoritos podem ser removidas do menu lateral: toque e segure o título ou use as Configurações
</pt-BR>
<ro>
• Livrarea instantanee nu se mai oprește ore întregi când serverul sau un VPN întrerupe des conexiunea — e-mailurile sosesc imediat
• Secțiunile Dosare, Dosare inteligente și Favorite pot fi eliminate din meniul lateral: ținând apăsat pe titlu sau din Setări
</ro>
<sk>
• Okamžité doručovanie sa už nevypína na hodiny, keď server alebo VPN často preruší spojenie – nová pošta príde hneď
• Časti Priečinky, Inteligentné priečinky a Obľúbené sa dajú odstrániť z bočného menu: dlhým stlačením nadpisu alebo v Nastaveniach
</sk>
<th>
• การส่งทันทีจะไม่ถูกปิดเป็นชั่วโมงอีกต่อไปเมื่อเซิร์ฟเวอร์หรือ VPN ตัดการเชื่อมต่อบ่อย อีเมลใหม่มาถึงทันที
• นำส่วนโฟลเดอร์ โฟลเดอร์อัจฉริยะ และรายการโปรดออกจากเมนูด้านข้างได้ โดยกดค้างที่หัวข้อหรือในการตั้งค่า
</th>
<tr-TR>
• Sunucu veya bir VPN bağlantıyı sık sık kesse de anında teslim artık saatlerce kapanmaz; yeni postalar hemen gelir
• Klasörler, Akıllı klasörler ve Sık kullanılanlar bölümleri yan menüden kaldırılabilir: başlığa uzun basarak veya Ayarlar’dan
</tr-TR>
<fi-FI>
• Välitön toimitus ei enää kytkeydy tunneiksi pois, kun palvelin tai VPN katkaisee yhteyden usein – uudet viestit tulevat heti
• Kansiot-, Älykansiot- ja Suosikit-osiot voi poistaa sivuvalikosta: painamalla otsikkoa pitkään tai Asetuksista
</fi-FI>
<hi-IN>
• सर्वर या VPN के बार-बार कनेक्शन तोड़ने पर भी तुरंत डिलीवरी अब घंटों के लिए बंद नहीं होती — नए मेल तुरंत आते हैं
• साइड मेनू से फ़ोल्डर, स्मार्ट फ़ोल्डर और पसंदीदा अनुभाग हटाए जा सकते हैं: शीर्षक को देर तक दबाकर या सेटिंग में
</hi-IN>
<cs-CZ>
• Okamžité doručování se už nevypíná na hodiny, když server nebo VPN často přeruší spojení – nová pošta dorazí hned
• Části Složky, Chytré složky a Oblíbené lze odebrat z bočního menu: dlouhým stisknutím nadpisu nebo v Nastavení
</cs-CZ>
<sv-SE>
• Direktleveransen stängs inte längre av i timmar när servern eller ett VPN ofta bryter anslutningen – ny e-post kommer direkt
• Delarna Mappar, Smarta mappar och Favoriter kan tas bort från sidomenyn: håll ned rubriken eller använd Inställningar
</sv-SE>
<ja-JP>
• サーバーやVPNが接続を頻繁に切っても、即時配信が何時間も止まることはなくなり、新着メールがすぐに届きます
• サイドメニューの「フォルダー」「スマートフォルダ」「お気に入り」は、見出しの長押しまたは設定から非表示にできます
</ja-JP>
```

## App Store — iPhone, iPad и Mac (ru, en, de, fr), после 2.7.16

```
<ru-RU>
• Мгновенная доставка больше не отключается на часы, если сервер или VPN часто обрывают соединение, — письма приходят сразу
• Разделы «Папки», «Умные папки» и «Избранное» можно убрать из бокового меню: долгим нажатием на заголовок или в настройках
</ru-RU>
<en-US>
• Instant delivery no longer switches off for hours when the server or a VPN keeps dropping the connection — new mail arrives right away
• The Folders, Smart folders and Favorites sections can be removed from the side menu: long-press (or right-click) a heading or use Settings
</en-US>
<de-DE>
• Die Sofortzustellung schaltet sich nicht mehr stundenlang ab, wenn der Server oder ein VPN die Verbindung oft trennt – neue E-Mails kommen sofort an
• Die Bereiche „Ordner“, „Intelligente Ordner“ und „Favoriten“ lassen sich aus dem Seitenmenü entfernen: lange auf die Überschrift drücken (oder Rechtsklick) oder in den Einstellungen
</de-DE>
<fr-FR>
• La réception instantanée ne se coupe plus pendant des heures quand le serveur ou un VPN interrompt souvent la connexion : les messages arrivent aussitôt
• Les sections « Dossiers », « Dossiers intelligents » et « Favoris » peuvent être retirées du menu latéral : appui long (ou clic droit) sur le titre ou dans les Paramètres
</fr-FR>
```
