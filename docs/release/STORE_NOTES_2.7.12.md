# «Что нового» — 2.7.12 (183), после 2.7.11 (182)

2.7.11 (182) уже в магазинах (владелец 03.12.2026), поэтому исправления после
неё — новой версией 2.7.12 (183). Шаги владельца — `OWNER_STEPS_2.7.12.md`.
Схема базы — 31, ключи, `Info.plist`, файлы Xcode, серверы и библиотеки с
2.7.11 не менялись.

**Какие тексты брать.** 2.7.11 вышла к пользователям (рабочий выпуск) — тексты
ниже, «после 2.7.11». 2.7.11 была только во внутреннем тесте, а у
пользователей ещё 2.7.7 — тексты «после 2.7.7» из `STORE_NOTES_2.7.11.md`: всё
важное для них там есть (белого экрана после восстановления push в 2.7.7 не
было — его принесла 2.7.10).

## Сделано в 2.7.12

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

## Кратко (RU / EN), после 2.7.11

**RU.** Android: после того как система закрывала приложение в фоне, оно
открывается сразу, без белого экрана. Exchange: встречу из письма с большими
файлами, которые не пропускает сервер организации, можно создать без них. В
отчёте диагностики — версия системного WebView.

**EN.** Android: the app opens right away, without a white screen, after the
system closed it in the background. Exchange: a meeting from an email with
large files your organization's server won't accept can be created without
them. The diagnostics report now includes the system WebView version.

## Google Play — короткий текст (27 языков), после 2.7.11

Самый длинный — 321 знаков (nl-NL; предел — 500).

```
<ru-RU>
• Android: после того как система закрывала приложение в фоне, оно открывается сразу, без белого экрана
• Exchange: встречу из письма с большими файлами, которые не пропускает сервер организации, можно создать без них
• В отчёте диагностики — версия системного WebView
</ru-RU>
<en-US>
• Android: the app opens right away, without a white screen, after the system closed it in the background
• Exchange: a meeting from an email with large files your organization's server won't accept can be created without them
• The diagnostics report now includes the system WebView version
</en-US>
<de-DE>
• Android: Die App öffnet sich sofort ohne weißen Bildschirm, nachdem das System sie im Hintergrund beendet hat
• Exchange: Einen Termin aus einer E-Mail mit großen Dateien, die der Server der Organisation nicht annimmt, können Sie ohne sie erstellen
• Der Diagnosebericht enthält die Version des System-WebView
</de-DE>
<fr-FR>
• Android : l’app s’ouvre aussitôt, sans écran blanc, après sa fermeture par le système en arrière-plan
• Exchange : une réunion depuis un e-mail avec de gros fichiers refusés par le serveur de l’organisation peut être créée sans eux
• Le rapport de diagnostic indique la version de WebView du système
</fr-FR>
<ar>
• Android: يفتح التطبيق فورًا دون شاشة بيضاء بعد أن أغلقه النظام في الخلفية
• Exchange: يمكن إنشاء اجتماع من رسالة بملفات كبيرة لا يقبلها خادم المؤسسة دون هذه الملفات
• يتضمن تقرير التشخيص إصدار WebView في النظام
</ar>
<hu-HU>
• Android: az alkalmazás azonnal, fehér képernyő nélkül nyílik meg, miután a rendszer a háttérben bezárta
• Exchange: a levélből készülő értekezlet a szervezet kiszolgálója által nem fogadott nagy fájlok nélkül is létrehozható
• A diagnosztikai jelentés tartalmazza a rendszer WebView verzióját
</hu-HU>
<vi>
• Android: ứng dụng mở ngay, không còn màn hình trắng, sau khi hệ thống đóng nó ở chế độ nền
• Exchange: có thể tạo cuộc họp từ email có tệp lớn mà máy chủ của tổ chức không nhận, không kèm các tệp đó
• Báo cáo chẩn đoán có phiên bản WebView của hệ thống
</vi>
<da-DK>
• Android: Appen åbner med det samme uden hvid skærm, efter at systemet har lukket den i baggrunden
• Exchange: Et møde fra en mail med store filer, som organisationens server ikke tager imod, kan oprettes uden dem
• Diagnoserapporten viser systemets WebView-version
</da-DK>
<iw-IL>
• Android: האפליקציה נפתחת מיד, בלי מסך לבן, אחרי שהמערכת סגרה אותה ברקע
• Exchange: אפשר ליצור פגישה מהודעה עם קבצים גדולים ששרת הארגון לא מקבל – בלי הקבצים
• דוח האבחון כולל את גרסת ה-WebView של המערכת
</iw-IL>
<id>
• Android: aplikasi langsung terbuka tanpa layar putih setelah sistem menutupnya di latar belakang
• Exchange: rapat dari email dengan file besar yang tidak diterima server organisasi dapat dibuat tanpa file tersebut
• Laporan diagnostik mencantumkan versi WebView sistem
</id>
<es-ES>
• Android: la app se abre al momento, sin pantalla blanca, después de que el sistema la cerrara en segundo plano
• Exchange: una reunión desde un correo con archivos grandes que el servidor de la organización no acepta se puede crear sin ellos
• El informe de diagnóstico incluye la versión de WebView del sistema
</es-ES>
<it-IT>
• Android: l’app si apre subito, senza schermata bianca, dopo che il sistema l’ha chiusa in background
• Exchange: una riunione da un’email con file grandi che il server dell’organizzazione non accetta si può creare senza di essi
• Il rapporto di diagnostica include la versione di WebView di sistema
</it-IT>
<zh-CN>
• Android：系统在后台关闭应用后，再次打开时立即显示，不再白屏
• Exchange：从邮件创建会议时，如果组织的服务器不接受大文件，可以不带文件创建会议
• 诊断报告包含系统 WebView 版本
</zh-CN>
<ko-KR>
• Android: 시스템이 백그라운드에서 앱을 종료한 뒤에도 흰 화면 없이 바로 열립니다
• Exchange: 조직 서버가 받지 않는 큰 파일이 있는 메일에서 회의를 만들 때 파일 없이 만들 수 있습니다
• 진단 보고서에 시스템 WebView 버전이 포함됩니다
</ko-KR>
<nl-NL>
• Android: de app opent meteen, zonder wit scherm, nadat het systeem hem op de achtergrond had gesloten
• Exchange: een vergadering uit een e-mail met grote bestanden die de server van de organisatie niet accepteert, kan zonder die bestanden worden gemaakt
• Het diagnoserapport vermeldt de WebView-versie van het systeem
</nl-NL>
<no-NO>
• Android: Appen åpnes med en gang, uten hvit skjerm, etter at systemet har lukket den i bakgrunnen
• Exchange: Et møte fra en e-post med store filer som organisasjonens server ikke tar imot, kan opprettes uten dem
• Diagnoserapporten viser systemets WebView-versjon
</no-NO>
<pl-PL>
• Android: aplikacja otwiera się od razu, bez białego ekranu, po zamknięciu jej przez system w tle
• Exchange: spotkanie z wiadomości z dużymi plikami, których serwer organizacji nie przyjmuje, można utworzyć bez nich
• Raport diagnostyczny zawiera wersję systemowego WebView
</pl-PL>
<pt-BR>
• Android: o app abre na hora, sem tela branca, depois que o sistema o fechou em segundo plano
• Exchange: uma reunião a partir de um e-mail com arquivos grandes que o servidor da organização não aceita pode ser criada sem eles
• O relatório de diagnóstico inclui a versão do WebView do sistema
</pt-BR>
<ro>
• Android: aplicația se deschide imediat, fără ecran alb, după ce sistemul a închis-o în fundal
• Exchange: o întâlnire dintr-un e-mail cu fișiere mari pe care serverul organizației nu le acceptă poate fi creată fără ele
• Raportul de diagnosticare include versiunea WebView a sistemului
</ro>
<sk>
• Android: aplikácia sa otvorí hneď, bez bielej obrazovky, aj keď ju systém zatvoril na pozadí
• Exchange: stretnutie z e-mailu s veľkými súbormi, ktoré server organizácie neprijme, môžete vytvoriť bez nich
• Diagnostická správa obsahuje verziu systémového WebView
</sk>
<th>
• Android: แอปเปิดได้ทันทีโดยไม่มีหน้าจอขาว หลังจากระบบปิดแอปไว้ในเบื้องหลัง
• Exchange: สร้างการประชุมจากอีเมลที่มีไฟล์ใหญ่ซึ่งเซิร์ฟเวอร์ขององค์กรไม่รับได้โดยไม่มีไฟล์เหล่านั้น
• รายงานการวินิจฉัยมีเวอร์ชัน WebView ของระบบ
</th>
<tr-TR>
• Android: Sistem uygulamayı arka planda kapattıktan sonra uygulama beyaz ekran olmadan hemen açılır
• Exchange: Kuruluşun sunucusunun kabul etmediği büyük dosyalar içeren bir e-postadan toplantı, bu dosyalar olmadan oluşturulabilir
• Tanılama raporu sistemin WebView sürümünü içerir
</tr-TR>
<fi-FI>
• Android: sovellus avautuu heti ilman valkoista näyttöä, kun järjestelmä on sulkenut sen taustalla
• Exchange: sähköpostista luotavan kokouksen voi luoda ilman suuria tiedostoja, joita organisaation palvelin ei hyväksy
• Vianmääritysraportissa on järjestelmän WebView-versio
</fi-FI>
<hi-IN>
• Android: सिस्टम के बैकग्राउंड में ऐप बंद करने के बाद भी ऐप बिना सफ़ेद स्क्रीन के तुरंत खुलता है
• Exchange: बड़ी फ़ाइलों वाले ईमेल से मीटिंग, जिन्हें संगठन का सर्वर स्वीकार नहीं करता, उन फ़ाइलों के बिना बनाई जा सकती है
• डायग्नोस्टिक रिपोर्ट में सिस्टम WebView का संस्करण शामिल है
</hi-IN>
<cs-CZ>
• Android: aplikace se otevře hned, bez bílé obrazovky, i když ji systém zavřel na pozadí
• Exchange: schůzku z e-mailu s velkými soubory, které server organizace nepřijme, můžete vytvořit bez nich
• Diagnostická zpráva obsahuje verzi systémového WebView
</cs-CZ>
<sv-SE>
• Android: appen öppnas direkt, utan vit skärm, efter att systemet har stängt den i bakgrunden
• Exchange: ett möte från ett mejl med stora filer som organisationens server inte tar emot kan skapas utan dem
• Diagnostikrapporten visar systemets WebView-version
</sv-SE>
<ja-JP>
• Android：システムがバックグラウンドでアプリを終了した後も、白い画面にならずすぐに開きます
• Exchange：組織のサーバーが受け付けない大きなファイル付きのメールから、ファイルなしで会議を作成できます
• 診断レポートにシステムの WebView バージョンを記載
</ja-JP>
```

## App Store — iPhone, iPad и Mac (ru, en, de, fr), после 2.7.11

Без пунктов о белом экране и WebView: они касаются только Android.

```
<ru-RU>
• Exchange: встречу из письма с большими файлами, которые не пропускает сервер организации, можно создать без них
• Если сервер не ответил при сохранении встречи — понятное сообщение вместо технической ошибки
</ru-RU>
<en-US>
• Exchange: a meeting from an email with large files your organization's server won't accept can be created without them
• If the server doesn't respond while saving a meeting, you see a clear message instead of a technical error
</en-US>
<de-DE>
• Exchange: Einen Termin aus einer E-Mail mit großen Dateien, die der Server der Organisation nicht annimmt, können Sie ohne sie erstellen
• Antwortet der Server beim Speichern eines Termins nicht, erscheint eine verständliche Meldung statt eines technischen Fehlers
</de-DE>
<fr-FR>
• Exchange : une réunion depuis un e-mail avec de gros fichiers refusés par le serveur de l’organisation peut être créée sans eux
• Si le serveur ne répond pas lors de l’enregistrement d’une réunion, un message clair remplace l’erreur technique
</fr-FR>
```
