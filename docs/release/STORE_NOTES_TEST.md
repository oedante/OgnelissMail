# «Что нового» для внутреннего тестирования

Эти тексты видят тестировщики в Google Play. Их отправляет задание «Google Play:
внутреннее тестирование» (`tool/dev/play_internal.py`), все 27 языков сразу —
просьба владельца 01.01.2027. Языка не хватает или текст длиннее 500 знаков —
задание остановится до сборки.

Здесь — главное после публичной **2.11.1 (202)**. Перед отправкой новой сборки
тексты обновляются; при публичном выпуске переносятся в
`STORE_NOTES_<версия>.md`, а здесь начинаются заново.

Проверка: `python3 tool/dev/play_internal.py check-notes`.

## Google Play — 27 языков

```
<ru-RU>
• Новый вид «Малахит» и значок; тема меняется в «Оформлении»
• «Мой день»: ближайшая встреча, задачи, расписание и погода
• Текст всех писем — одного размера, по настройкам интерфейса
• «Завтра» в письме — предложение создать задачу или встречу с получателями
• Диктовка: слова появляются в письме, пока вы говорите
• Исправлено падение после закрытия окна письма
• Поиск и фильтр ленты — в меню ⋮, над письмами свободно
• Беседа: «Ответить» и «Ответить всем» вверху — на последнее письмо
</ru-RU>
<en-US>
• New Malachite look and app icon. Your theme is kept; switch in Appearance
• All messages use one text size that follows your interface settings
• Write “tomorrow” in a message to add a task or meeting with the recipients
• Dictation: words appear in the message as you speak
• Fixed a crash after closing the message window
• My day: next meeting, tasks, schedule and weather at a glance
• Search and Filter are now in the ⋮ menu
• Conversations: Reply and Reply All on top, for the latest message
</en-US>
<de-DE>
• Neues Aussehen „Malachit“ und neues Symbol; Wechsel unter „Darstellung“
• Mein Tag: nächster Termin, Aufgaben, Zeitplan und Wetter
• Alle Nachrichten in einer Schriftgröße, passend zu Ihren Einstellungen
• „Morgen“ in der E-Mail: Aufgabe oder Termin mit den Empfängern anlegen
• Diktieren: Wörter erscheinen schon beim Sprechen in der Nachricht
• Absturz nach dem Schließen des Nachrichtenfensters behoben
• Suche und Filter jetzt im Menü ⋮
• Unterhaltung: oben „Antworten“ und „Allen antworten“
</de-DE>
<fr-FR>
• Nouveau style Malachite et nouvelle icône ; à choisir dans Apparence
• Même taille de texte dans tous les messages, selon vos réglages
• Une date dans le message : créez une tâche ou une réunion avec les destinataires
• Dictée : les mots apparaissent dans le message pendant que vous parlez
• Plantage à la fermeture de la fenêtre du message corrigé
• Ma journée : prochaine réunion, tâches, agenda et météo
• Recherche et Filtre dans le menu ⋮
• Conversation : Répondre et Répondre à tous en haut
</fr-FR>
<ar>
• مظهر «ملكيت» الجديد وأيقونة جديدة؛ اختره من «المظهر»
• حجم نص واحد في كل الرسائل حسب إعدادات الواجهة
• اكتب موعدًا في الرسالة لإضافة مهمة أو اجتماع لك وللمستلمين
• الإملاء: تظهر الكلمات في الرسالة أثناء حديثك
• إصلاح توقف التطبيق بعد إغلاق نافذة الرسالة
• يومي: الاجتماع القادم والمهام والجدول والطقس في شاشة واحدة
• البحث والتصفية الآن في القائمة ⋮
• المحادثة: «رد» و«رد على الكل» في الأعلى لآخر رسالة
</ar>
<hu-HU>
• Új Malachit megjelenés és ikon; váltás a Megjelenés részben
• Minden levél azonos betűmérettel, a beállításai szerint
• Dátum a levélben: feladat vagy értekezlet Önnek és a címzetteknek
• Diktálás: a szavak már beszéd közben megjelennek az üzenetben
• Javítva: összeomlás az üzenetablak bezárása után
• Saját napom: következő értekezlet, feladatok, napirend és időjárás
• Keresés és Szűrő a ⋮ menüben
• Beszélgetés: fent Válasz és Válasz mindenkinek
</hu-HU>
<vi>
• Giao diện Malachit và biểu tượng mới; chọn trong mục Giao diện
• Mọi thư cùng một cỡ chữ, theo cài đặt giao diện
• Viết ngày trong thư để thêm việc hoặc cuộc họp cho bạn và người nhận
• Đọc để nhập: chữ hiện trong thư ngay khi bạn nói
• Sửa lỗi ứng dụng bị đóng sau khi đóng cửa sổ thư
• Ngày của tôi: cuộc họp sắp tới, việc cần làm, lịch và thời tiết
• Tìm kiếm và Bộ lọc nay ở trong menu ⋮
• Cuộc trò chuyện: Trả lời và Trả lời tất cả ở trên cùng
</vi>
<da-DK>
• Nyt udseende, Malakit, og nyt ikon; skift under Udseende
• Samme tekststørrelse i alle mails efter dine indstillinger
• En dato i meddelelsen: opret en opgave eller et møde med modtagerne
• Diktering: ordene vises i mailen, mens du taler
• Rettet: nedbrud efter lukning af mailvinduet
• Min dag: næste møde, opgaver, program og vejr samlet
• Søg og Filter er nu i menuen ⋮
• Samtale: Svar og Svar til alle øverst
</da-DK>
<iw-IL>
• מראה חדש, ״מלכיט״, וסמל חדש; בוחרים אותו ב״מראה״
• גודל טקסט אחד בכל ההודעות, לפי הגדרות הממשק
• כתבו תאריך בהודעה כדי להוסיף משימה או פגישה לכם ולנמענים
• הכתבה: המילים מופיעות בהודעה תוך כדי דיבור
• תוקנה קריסה אחרי סגירת חלון ההודעה
• היום שלי: הפגישה הבאה, משימות, לוח זמנים ומזג אוויר במסך אחד
• חיפוש וסינון עברו לתפריט ⋮
• שיחה: ״השב״ ו״השב לכולם״ למעלה, להודעה האחרונה
</iw-IL>
<id>
• Tampilan baru Malakit dan ikon baru; pilih di Tampilan
• Ukuran teks sama di semua pesan, mengikuti setelan Anda
• Tulis tanggal di pesan untuk menambah tugas atau rapat dengan penerima
• Dikte: kata muncul di pesan saat Anda berbicara
• Perbaikan: aplikasi berhenti setelah jendela pesan ditutup
• Hari saya: rapat berikutnya, tugas, jadwal, dan cuaca
• Cari dan Filter kini di menu ⋮
• Percakapan: Balas dan Balas semua di bagian atas
</id>
<es-ES>
• Nuevo aspecto Malaquita y nuevo icono; cámbielo en Apariencia
• Mismo tamaño de texto en todos los mensajes, según sus ajustes
• Una fecha en el mensaje: cree una tarea o reunión con los destinatarios
• Dictado: las palabras aparecen en el mensaje mientras habla
• Corregido un cierre inesperado al cerrar la ventana del mensaje
• Mi día: próxima reunión, tareas, agenda y tiempo
• Buscar y Filtrar, ahora en el menú ⋮
• Conversación: Responder y Responder a todos arriba
</es-ES>
<it-IT>
• Nuovo aspetto Malachite e nuova icona; si sceglie in Aspetto
• Stessa dimensione del testo in tutti i messaggi, secondo le impostazioni
• Una data nel messaggio: crea un’attività o una riunione con i destinatari
• Dettatura: le parole compaiono nel messaggio mentre parla
• Corretto un arresto dopo la chiusura della finestra del messaggio
• Il mio giorno: prossima riunione, attività, agenda e meteo
• Cerca e Filtra ora sono nel menu ⋮
• Conversazione: Rispondi e Rispondi a tutti in alto
</it-IT>
<zh-CN>
• 全新“孔雀石”外观和应用图标，可在“外观”中切换
• 所有邮件使用统一字号，随界面设置变化
• 在邮件中写日期，即可为您和收件人创建任务或会议
• 语音输入：边说边在邮件中显示文字
• 修复关闭邮件窗口后应用崩溃的问题
• 我的一天：下一场会议、任务、日程和天气一目了然
• 搜索和筛选移至 ⋮ 菜单
• 会话：顶部新增“回复”和“全部回复”，回复最新邮件
</zh-CN>
<ko-KR>
• 새로운 말라카이트 디자인과 앱 아이콘, ‘모양’에서 변경
• 모든 메일의 글자 크기가 같고 화면 설정을 따릅니다
• 메일에 날짜를 쓰면 받는 사람과 함께할 작업이나 회의를 추가할 수 있습니다
• 음성 입력: 말하는 동안 메일에 바로 글자가 나타납니다
• 메일 창을 닫은 뒤 앱이 종료되던 문제 수정
• 오늘 일정: 다음 회의, 작업, 일정, 날씨를 한 화면에서
• 검색과 필터는 이제 ⋮ 메뉴에 있습니다
• 대화: 맨 위에 최신 메일용 답장·전체 답장 버튼
</ko-KR>
<nl-NL>
• Nieuw uiterlijk Malachiet en nieuw pictogram; kies het bij Weergave
• Alle berichten in één tekstgrootte, volgens uw instellingen
• Een datum in het bericht: maak een taak of vergadering met de ontvangers
• Dicteren: woorden verschijnen in het bericht terwijl u spreekt
• Crash na het sluiten van het berichtvenster verholpen
• Mijn dag: volgende vergadering, taken, agenda en weer
• Zoeken en Filter staan nu in het menu ⋮
• Gesprek: Beantwoorden en Allen beantwoorden bovenaan
</nl-NL>
<no-NO>
• Nytt utseende, Malakitt, og nytt ikon; bytt under Utseende
• Samme tekststørrelse i alle e-poster, etter innstillingene dine
• En dato i meldingen: opprett en oppgave eller et møte med mottakerne
• Diktering: ordene vises i e-posten mens du snakker
• Rettet: krasj etter at meldingsvinduet ble lukket
• Min dag: neste møte, oppgaver, timeplan og vær samlet
• Søk og Filter er nå i menyen ⋮
• Samtale: Svar og Svar til alle øverst
</no-NO>
<pl-PL>
• Nowy wygląd Malachit i nowa ikona; zmiana w sekcji Wygląd
• Jeden rozmiar tekstu we wszystkich wiadomościach, według ustawień
• Data w wiadomości: utwórz zadanie lub spotkanie z odbiorcami
• Dyktowanie: słowa pojawiają się w wiadomości, gdy Państwo mówią
• Naprawiono awarię po zamknięciu okna wiadomości
• Mój dzień: najbliższe spotkanie, zadania, plan i pogoda
• Szukaj i Filtr są teraz w menu ⋮
• Rozmowa: Odpowiedz i Odpowiedz wszystkim u góry
</pl-PL>
<pt-BR>
• Novo visual Malaquita e novo ícone; troque em Aparência
• Mesmo tamanho de texto em todas as mensagens, conforme os ajustes
• Uma data na mensagem: crie uma tarefa ou reunião com os destinatários
• Ditado: as palavras aparecem na mensagem enquanto você fala
• Corrigida uma falha ao fechar a janela da mensagem
• Meu dia: próxima reunião, tarefas, agenda e tempo
• Pesquisar e Filtrar agora no menu ⋮
• Conversa: Responder e Responder a todos no topo
</pt-BR>
<ro>
• Aspect nou, Malachit, și pictogramă nouă; se alege în Aspect
• Aceeași mărime a textului în toate mesajele, după setările dvs.
• O dată în mesaj: creați o sarcină sau o întâlnire cu destinatarii
• Dictare: cuvintele apar în mesaj în timp ce vorbiți
• Remediată o blocare după închiderea ferestrei mesajului
• Ziua mea: următoarea întâlnire, sarcini, program și vreme
• Caută și Filtru sunt acum în meniul ⋮
• Conversație: Răspunde și Răspunde tuturor sus
</ro>
<sk>
• Nový vzhľad Malachit a nová ikona; zmena v časti Vzhľad
• Rovnaká veľkosť textu vo všetkých správach podľa nastavení
• Dátum v správe: vytvorte úlohu alebo schôdzku s príjemcami
• Diktovanie: slová sa v správe objavujú už počas reči
• Opravený pád po zatvorení okna správy
• Môj deň: najbližšia schôdzka, úlohy, program a počasie
• Hľadať a Filter sú teraz v ponuke ⋮
• Konverzácia: Odpovedať a Odpovedať všetkým hore
</sk>
<th>
• รูปลักษณ์ใหม่ “มาลาไคต์” และไอคอนใหม่ เลือกได้ใน “รูปลักษณ์”
• ทุกอีเมลใช้ขนาดตัวอักษรเดียวกันตามการตั้งค่า
• เขียนวันที่ในอีเมลเพื่อเพิ่มงานหรือการประชุมกับผู้รับ
• พูดเพื่อพิมพ์: คำปรากฏในอีเมลทันทีขณะที่คุณพูด
• แก้ไขแอปหยุดทำงานหลังปิดหน้าต่างอีเมล
• วันของฉัน: การประชุมถัดไป งาน ตารางเวลา และสภาพอากาศ
• ค้นหาและตัวกรองย้ายไปอยู่ในเมนู ⋮
• การสนทนา: ปุ่มตอบกลับและตอบกลับทั้งหมดด้านบน
</th>
<tr-TR>
• Yeni Malakit görünümü ve yeni simge; Görünüm bölümünden seçin
• Tüm iletilerde ayarlarınıza uyan tek metin boyutu
• İletiye tarih yazın: alıcılarla görev veya toplantı oluşturun
• Dikte: siz konuşurken sözcükler iletide belirir
• İleti penceresi kapatıldıktan sonraki çökme düzeltildi
• Günüm: sıradaki toplantı, görevler, program ve hava durumu
• Ara ve Filtre artık ⋮ menüsünde
• Görüşme: üstte Yanıtla ve Tümünü yanıtla
</tr-TR>
<fi-FI>
• Uusi Malakiitti-ulkoasu ja kuvake; vaihda kohdassa Ulkoasu
• Sama tekstikoko kaikissa viesteissä asetustesi mukaan
• Päivämäärä viestissä: luo tehtävä tai kokous vastaanottajien kanssa
• Sanelu: sanat ilmestyvät viestiin puhuessasi
• Korjattu kaatuminen viesti-ikkunan sulkemisen jälkeen
• Oma päivä: seuraava kokous, tehtävät, aikataulu ja sää
• Haku ja Suodata nyt ⋮-valikossa
• Keskustelu: Vastaa ja Vastaa kaikille ylhäällä
</fi-FI>
<hi-IN>
• नया मैलाकाइट रूप और नया आइकन; “रूप-रंग” में चुनें
• सभी मेल में एक ही टेक्स्ट आकार, आपकी सेटिंग के अनुसार
• संदेश में तारीख लिखें और प्राप्तकर्ताओं के साथ कार्य या मीटिंग जोड़ें
• बोलकर लिखें: बोलते समय ही शब्द मेल में दिखते हैं
• मेल विंडो बंद करने के बाद ऐप बंद होने की समस्या ठीक की गई
• मेरा दिन: अगली मीटिंग, कार्य, समय-सारणी और मौसम एक साथ
• खोजें और फ़िल्टर अब ⋮ मेनू में हैं
• बातचीत: ऊपर जवाब दें और सभी को जवाब दें
</hi-IN>
<cs-CZ>
• Nový vzhled Malachit a nová ikona; změna v části Vzhled
• Stejná velikost textu ve všech zprávách podle nastavení
• Datum ve zprávě: vytvořte úkol nebo schůzku s příjemci
• Diktování: slova se ve zprávě objevují už během řeči
• Opraven pád po zavření okna zprávy
• Můj den: nejbližší schůzka, úkoly, program a počasí
• Hledat a Filtr jsou nyní v nabídce ⋮
• Konverzace: Odpovědět a Odpovědět všem nahoře
</cs-CZ>
<sv-SE>
• Nytt utseende, Malakit, och ny ikon; byt under Utseende
• Samma textstorlek i alla mejl enligt dina inställningar
• Ett datum i meddelandet: skapa en uppgift eller ett möte med mottagarna
• Diktering: orden visas i mejlet medan du talar
• Åtgärdat: krasch efter att mejlfönstret stängts
• Min dag: nästa möte, uppgifter, schema och väder
• Sök och Filter finns nu i menyn ⋮
• Konversation: Svara och Svara alla högst upp
</sv-SE>
<ja-JP>
• 新しい外観「マラカイト」と新アイコン。「外観」で切り替え
• すべてのメールを同じ文字サイズで表示、画面の設定に連動
• メールに日付を書くと、宛先の人とのタスクや会議を追加できます
• 音声入力：話している間に、言葉がメールに表示されます
• メールのウィンドウを閉じた後に落ちる問題を修正
• 今日の予定：次の会議、タスク、予定、天気をひと目で
• 検索とフィルターは ⋮ メニューに移動
• スレッド：上部に「返信」「全員に返信」、最新メール宛て
</ja-JP>
```
