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
• Напишите в письме «завтра» — появится предложение создать задачу или встречу для вас и получателей
• Диктовка: слова появляются в письме сразу, пока вы говорите
• Исправлено падение после закрытия окна письма
• Приложение отвечает на каждое нажатие: что получилось, а что нет
• Голосовой ввод в задачах
• Плавные переходы, их скорость — в настройках
• Контакты: отметка VIP на портрете, алфавит во всю высоту
• Календари Google остаются на месте, даже если сервер не ответил
</ru-RU>
<en-US>
• Write “tomorrow” in a message to add a task or meeting for you and the recipients
• Dictation: words appear in the message as you speak
• Fixed a crash after closing the message window
• The app responds to every tap: what worked and what didn’t
• Voice input in tasks
• Smooth transitions, with their speed in settings
• Contacts: VIP mark on the photo, full-height alphabet index
• Google calendars stay in place even if the server doesn’t respond
</en-US>
<de-DE>
• „Morgen“ in der E-Mail: Aufgabe oder Termin für Sie und die Empfänger anlegen
• Diktieren: Wörter erscheinen schon beim Sprechen in der Nachricht
• Absturz nach dem Schließen des Nachrichtenfensters behoben
• Die App reagiert auf jedes Tippen: was geklappt hat und was nicht
• Spracheingabe in Aufgaben
• Sanfte Übergänge, Tempo in den Einstellungen
• Kontakte: VIP-Zeichen am Foto, Alphabet über die ganze Höhe
• Google-Kalender bleiben erhalten, auch wenn der Server nicht antwortet
</de-DE>
<fr-FR>
• Une date dans le message : créez une tâche ou une réunion avec les destinataires
• Dictée : les mots apparaissent dans le message pendant que vous parlez
• Plantage après la fermeture de la fenêtre du message corrigé
• L’app répond à chaque geste : ce qui a réussi ou non
• Saisie vocale dans les tâches
• Transitions fluides, vitesse dans les réglages
• Contacts : repère VIP sur la photo, alphabet sur toute la hauteur
• Les agendas Google restent en place même si le serveur ne répond pas
</fr-FR>
<ar>
• اكتب موعدًا في الرسالة لإضافة مهمة أو اجتماع لك وللمستلمين
• الإملاء: تظهر الكلمات في الرسالة أثناء حديثك
• إصلاح توقف التطبيق بعد إغلاق نافذة الرسالة
• يستجيب التطبيق لكل لمسة: ما نجح وما لم ينجح
• الإدخال الصوتي في المهام
• انتقالات سلسة، وسرعتها في الإعدادات
• جهات الاتصال: علامة VIP على الصورة وفهرس أبجدي بكامل الارتفاع
• تبقى تقاويم Google في مكانها حتى إن لم يستجب الخادم
</ar>
<hu-HU>
• Dátum a levélben: feladat vagy értekezlet Önnek és a címzetteknek
• Diktálás: a szavak már beszéd közben megjelennek az üzenetben
• Javítva: összeomlás az üzenetablak bezárása után
• Az alkalmazás minden koppintásra válaszol: mi sikerült és mi nem
• Hangbevitel a feladatokban
• Sima átmenetek, sebességük a beállításokban
• Névjegyek: VIP-jel a fotón, teljes magasságú betűsor
• A Google Naptárak akkor is megmaradnak, ha a kiszolgáló nem válaszol
</hu-HU>
<vi>
• Viết ngày trong thư để thêm việc hoặc cuộc họp cho bạn và người nhận
• Đọc để nhập: chữ hiện trong thư ngay khi bạn nói
• Sửa lỗi ứng dụng bị đóng sau khi đóng cửa sổ thư
• Ứng dụng phản hồi mỗi lần chạm: việc gì được, việc gì không
• Nhập bằng giọng nói trong tác vụ
• Chuyển cảnh mượt, chỉnh tốc độ trong cài đặt
• Danh bạ: dấu VIP trên ảnh, bảng chữ cái cao hết màn hình
• Lịch Google vẫn còn nguyên khi máy chủ không trả lời
</vi>
<da-DK>
• En dato i meddelelsen: opret en opgave eller et møde med modtagerne
• Diktering: ordene vises i mailen, mens du taler
• Rettet: nedbrud efter lukning af mailvinduet
• Appen svarer på hvert tryk: hvad der lykkedes, og hvad der ikke gjorde
• Stemmeindtastning i opgaver
• Glidende overgange, hastighed i indstillingerne
• Kontakter: VIP-mærke på billedet, alfabet i fuld højde
• Google-kalendere bliver på plads, selv om serveren ikke svarer
</da-DK>
<iw-IL>
• כתבו תאריך בהודעה כדי להוסיף משימה או פגישה לכם ולנמענים
• הכתבה: המילים מופיעות בהודעה תוך כדי דיבור
• תוקנה קריסה אחרי סגירת חלון ההודעה
• האפליקציה מגיבה לכל הקשה: מה הצליח ומה לא
• קלט קולי במשימות
• מעברים חלקים, והמהירות שלהם בהגדרות
• אנשי קשר: סימן VIP על התמונה ואלפבית לכל הגובה
• יומני Google נשארים במקומם גם אם השרת לא עונה
</iw-IL>
<id>
• Tulis tanggal di pesan untuk menambah tugas atau rapat dengan penerima
• Dikte: kata muncul di pesan saat Anda berbicara
• Perbaikan: aplikasi berhenti setelah jendela pesan ditutup
• Aplikasi merespons setiap ketukan: mana yang berhasil dan mana yang tidak
• Input suara di tugas
• Transisi halus, kecepatannya di setelan
• Kontak: tanda VIP di foto, indeks abjad setinggi layar
• Kalender Google tetap ada meski server tidak merespons
</id>
<es-ES>
• Una fecha en el mensaje: cree una tarea o reunión con los destinatarios
• Dictado: las palabras aparecen en el mensaje mientras habla
• Corregido un cierre inesperado al cerrar la ventana del mensaje
• La app responde a cada toque: qué salió bien y qué no
• Entrada por voz en las tareas
• Transiciones suaves, con velocidad ajustable
• Contactos: marca VIP en la foto, alfabeto a toda la altura
• Los calendarios de Google se conservan aunque el servidor no responda
</es-ES>
<it-IT>
• Una data nel messaggio: crea un’attività o una riunione con i destinatari
• Dettatura: le parole compaiono nel messaggio mentre parla
• Corretto un arresto dopo la chiusura della finestra del messaggio
• L’app risponde a ogni tocco: cosa è riuscito e cosa no
• Inserimento vocale nelle attività
• Transizioni fluide, velocità nelle impostazioni
• Contatti: segno VIP sulla foto, alfabeto a tutta altezza
• I calendari Google restano al loro posto anche se il server non risponde
</it-IT>
<zh-CN>
• 在邮件中写日期，即可为您和收件人创建任务或会议
• 语音输入：边说边在邮件中显示文字
• 修复关闭邮件窗口后应用崩溃的问题
• 每次点击都有回应：成功与否一目了然
• 任务支持语音输入
• 过渡更流畅，速度可在设置中调整
• 联系人：头像上显示 VIP 标记，字母索引占满高度
• 服务器无响应时，Google 日历也不会消失
</zh-CN>
<ko-KR>
• 메일에 날짜를 쓰면 받는 사람과 함께할 작업이나 회의를 추가할 수 있습니다
• 음성 입력: 말하는 동안 메일에 바로 글자가 나타납니다
• 메일 창을 닫은 뒤 앱이 종료되던 문제 수정
• 누를 때마다 결과를 알려 줍니다: 된 것과 안 된 것
• 작업에서 음성 입력
• 부드러운 전환, 속도는 설정에서 조절
• 연락처: 사진에 VIP 표시, 전체 높이 자모 색인
• 서버가 응답하지 않아도 Google 캘린더가 유지됩니다
</ko-KR>
<nl-NL>
• Een datum in het bericht: maak een taak of vergadering met de ontvangers
• Dicteren: woorden verschijnen in het bericht terwijl u spreekt
• Crash na het sluiten van het berichtvenster verholpen
• De app reageert op elke tik: wat is gelukt en wat niet
• Spraakinvoer in taken
• Vloeiende overgangen, snelheid in de instellingen
• Contacten: VIP-teken op de foto, alfabet over de volle hoogte
• Google-agenda’s blijven staan, ook als de server niet antwoordt
</nl-NL>
<no-NO>
• En dato i meldingen: opprett en oppgave eller et møte med mottakerne
• Diktering: ordene vises i e-posten mens du snakker
• Rettet: krasj etter at meldingsvinduet ble lukket
• Appen svarer på hvert trykk: hva som gikk, og hva som ikke gikk
• Taleinntasting i oppgaver
• Myke overganger, hastighet i innstillingene
• Kontakter: VIP-merke på bildet, alfabet i full høyde
• Google-kalendere blir på plass selv om serveren ikke svarer
</no-NO>
<pl-PL>
• Data w wiadomości: utwórz zadanie lub spotkanie z odbiorcami
• Dyktowanie: słowa pojawiają się w wiadomości, gdy Państwo mówią
• Naprawiono awarię po zamknięciu okna wiadomości
• Aplikacja odpowiada na każde dotknięcie: co się udało, a co nie
• Wprowadzanie głosowe w zadaniach
• Płynne przejścia, ich szybkość w ustawieniach
• Kontakty: znak VIP na zdjęciu, alfabet na całą wysokość
• Kalendarze Google pozostają, nawet gdy serwer nie odpowiada
</pl-PL>
<pt-BR>
• Uma data na mensagem: crie uma tarefa ou reunião com os destinatários
• Ditado: as palavras aparecem na mensagem enquanto você fala
• Corrigida uma falha ao fechar a janela da mensagem
• O app responde a cada toque: o que deu certo e o que não deu
• Entrada por voz nas tarefas
• Transições suaves, com velocidade nas configurações
• Contatos: marca VIP na foto, alfabeto em toda a altura
• As agendas do Google permanecem mesmo se o servidor não responder
</pt-BR>
<ro>
• O dată în mesaj: creați o sarcină sau o întâlnire cu destinatarii
• Dictare: cuvintele apar în mesaj în timp ce vorbiți
• Remediată o blocare după închiderea ferestrei mesajului
• Aplicația răspunde la fiecare atingere: ce a reușit și ce nu
• Introducere vocală în activități
• Tranziții line, cu viteza în setări
• Contacte: semn VIP pe fotografie, alfabet pe toată înălțimea
• Calendarele Google rămân la locul lor chiar dacă serverul nu răspunde
</ro>
<sk>
• Dátum v správe: vytvorte úlohu alebo schôdzku s príjemcami
• Diktovanie: slová sa v správe objavujú už počas reči
• Opravený pád po zatvorení okna správy
• Aplikácia odpovie na každé ťuknutie: čo sa podarilo a čo nie
• Hlasové zadávanie v úlohách
• Plynulé prechody, ich rýchlosť v nastaveniach
• Kontakty: značka VIP na fotke, abeceda na celú výšku
• Kalendáre Google zostávajú, aj keď server neodpovedá
</sk>
<th>
• เขียนวันที่ในอีเมลเพื่อเพิ่มงานหรือการประชุมกับผู้รับ
• พูดเพื่อพิมพ์: คำปรากฏในอีเมลทันทีขณะที่คุณพูด
• แก้ไขแอปหยุดทำงานหลังปิดหน้าต่างอีเมล
• แอปตอบสนองทุกการแตะ: อะไรสำเร็จ อะไรไม่สำเร็จ
• ป้อนข้อมูลด้วยเสียงในงาน
• การเปลี่ยนหน้าลื่นไหล ปรับความเร็วได้ในการตั้งค่า
• ผู้ติดต่อ: เครื่องหมาย VIP บนรูป ดัชนีตัวอักษรเต็มความสูง
• ปฏิทิน Google ยังอยู่ครบ แม้เซิร์ฟเวอร์ไม่ตอบ
</th>
<tr-TR>
• İletiye tarih yazın: alıcılarla görev veya toplantı oluşturun
• Dikte: siz konuşurken sözcükler iletide belirir
• İleti penceresi kapatıldıktan sonraki çökme düzeltildi
• Uygulama her dokunuşa yanıt verir: ne oldu, ne olmadı
• Görevlerde sesle giriş
• Akıcı geçişler, hızı ayarlarda
• Kişiler: fotoğrafta VIP işareti, tam yükseklikte alfabe
• Sunucu yanıt vermese de Google takvimleri yerinde kalır
</tr-TR>
<fi-FI>
• Päivämäärä viestissä: luo tehtävä tai kokous vastaanottajien kanssa
• Sanelu: sanat ilmestyvät viestiin puhuessasi
• Korjattu kaatuminen viesti-ikkunan sulkemisen jälkeen
• Sovellus vastaa jokaiseen napautukseen: mikä onnistui, mikä ei
• Puhesyöttö tehtävissä
• Sulavat siirtymät, nopeus asetuksissa
• Yhteystiedot: VIP-merkki kuvassa, aakkoset koko korkeudelta
• Google-kalenterit pysyvät paikallaan, vaikka palvelin ei vastaa
</fi-FI>
<hi-IN>
• संदेश में तारीख लिखें और प्राप्तकर्ताओं के साथ कार्य या मीटिंग जोड़ें
• बोलकर लिखें: बोलते समय ही शब्द मेल में दिखते हैं
• मेल विंडो बंद करने के बाद ऐप बंद होने की समस्या ठीक की गई
• ऐप हर टैप का जवाब देता है: क्या हुआ और क्या नहीं
• कार्यों में वॉइस इनपुट
• सहज ट्रांज़िशन, गति सेटिंग में
• संपर्क: फ़ोटो पर VIP चिह्न, पूरी ऊँचाई की वर्णमाला
• सर्वर जवाब न दे, तब भी Google कैलेंडर बने रहते हैं
</hi-IN>
<cs-CZ>
• Datum ve zprávě: vytvořte úkol nebo schůzku s příjemci
• Diktování: slova se ve zprávě objevují už během řeči
• Opraven pád po zavření okna zprávy
• Aplikace odpoví na každé klepnutí: co se povedlo a co ne
• Hlasové zadávání v úkolech
• Plynulé přechody, jejich rychlost v nastavení
• Kontakty: značka VIP na fotce, abeceda na celou výšku
• Kalendáře Google zůstávají, i když server neodpovídá
</cs-CZ>
<sv-SE>
• Ett datum i meddelandet: skapa en uppgift eller ett möte med mottagarna
• Diktering: orden visas i mejlet medan du talar
• Åtgärdat: krasch efter att mejlfönstret stängts
• Appen svarar på varje tryck: vad som gick och vad som inte gick
• Röstinmatning i uppgifter
• Mjuka övergångar, hastighet i inställningarna
• Kontakter: VIP-märke på bilden, alfabet i full höjd
• Google-kalendrar finns kvar även om servern inte svarar
</sv-SE>
<ja-JP>
• メールに日付を書くと、宛先の人とのタスクや会議を追加できます
• 音声入力：話している間に、言葉がメールに表示されます
• メールのウィンドウを閉じた後に落ちる問題を修正
• タップのたびに結果をお知らせ：できたこと、できなかったこと
• タスクでも音声入力
• なめらかな画面切り替え、速さは設定で
• 連絡先：写真に VIP マーク、画面の高さいっぱいの索引
• サーバーが応答しなくても Google カレンダーは消えません
</ja-JP>
```
