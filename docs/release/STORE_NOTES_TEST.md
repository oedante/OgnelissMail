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
• Тема по умолчанию — «Классика», прежний значок, новая подсветка вкладок
• «Мой день»: ближайшая встреча, задачи, расписание и погода
• Фон — белый или тёмный без оттенка, больше контраста
• «Завтра» в письме — предложение создать задачу или встречу с получателями
• Диктовка: слова появляются в письме, пока вы говорите
• Настройки собраны заново, поиск ведёт сразу к нужной строке
• Поиск и фильтр — значками вверху и в меню ⋮
• Беседа: «Ответить» и «Ответить всем» вверху — на последнее письмо
</ru-RU>
<en-US>
• Classic is the default theme again, previous app icon, new tab highlight
• Plain white or dark background, more contrast
• Write “tomorrow” in a message to add a task or meeting with the recipients
• Dictation: words appear in the message as you speak
• Settings regrouped; search jumps straight to the option
• My day: next meeting, tasks, schedule and weather at a glance
• Search and Filter: icons at the top and in the ⋮ menu
• Conversations: Reply and Reply All on top, for the latest message
</en-US>
<de-DE>
• „Klassisch“ wieder Standard, bisheriges Symbol, neue Tab-Markierung
• Mein Tag: nächster Termin, Aufgaben, Zeitplan und Wetter
• Hintergrund weiß oder dunkel ohne Farbton, mehr Kontrast
• „Morgen“ in der E-Mail: Aufgabe oder Termin mit den Empfängern anlegen
• Diktieren: Wörter erscheinen schon beim Sprechen in der Nachricht
• Einstellungen neu geordnet; die Suche führt direkt zur Option
• Suche und Filter: Symbole oben und im Menü ⋮
• Unterhaltung: oben „Antworten“ und „Allen antworten“
</de-DE>
<fr-FR>
• Thème Classique par défaut, ancienne icône, onglet actif illuminé
• Fond blanc ou sombre sans teinte, contraste renforcé
• Une date dans le message : créez une tâche ou une réunion avec les destinataires
• Dictée : les mots apparaissent dans le message pendant que vous parlez
• Paramètres réorganisés ; la recherche mène droit à l’option
• Ma journée : prochaine réunion, tâches, agenda et météo
• Recherche et Filtre : icônes en haut
• Conversation : Répondre et Répondre à tous en haut
</fr-FR>
<ar>
• السمة «كلاسيكي» افتراضية والأيقونة السابقة وإبراز جديد للتبويب
• خلفية بيضاء أو داكنة بلا تلوين وتباين أوضح
• اكتب موعدًا في الرسالة لإضافة مهمة أو اجتماع لك وللمستلمين
• الإملاء: تظهر الكلمات في الرسالة أثناء حديثك
• إعدادات مرتبة من جديد والبحث ينقلك مباشرة إلى الخيار
• يومي: الاجتماع القادم والمهام والجدول والطقس في شاشة واحدة
• البحث والتصفية: أيقونتان في الأعلى وفي القائمة ⋮
• المحادثة: «رد» و«رد على الكل» في الأعلى لآخر رسالة
</ar>
<hu-HU>
• Alapértelmezett a Klasszikus téma, a korábbi ikon, új fülkiemelés
• Fehér vagy sötét háttér színárnyalat nélkül, jobb kontraszt
• Dátum a levélben: feladat vagy értekezlet Önnek és a címzetteknek
• Diktálás: a szavak már beszéd közben megjelennek az üzenetben
• Újrarendezett beállítások; a keresés a kívánt sorhoz visz
• Saját napom: következő értekezlet, feladatok, napirend és időjárás
• Keresés és Szűrő: ikon felül és a ⋮ menüben
• Beszélgetés: fent Válasz és Válasz mindenkinek
</hu-HU>
<vi>
• Chủ đề Cổ điển là mặc định, biểu tượng cũ, thẻ đang chọn phát sáng
• Nền trắng hoặc tối không pha màu, độ tương phản rõ hơn
• Viết ngày trong thư để thêm việc hoặc cuộc họp cho bạn và người nhận
• Đọc để nhập: chữ hiện trong thư ngay khi bạn nói
• Cài đặt sắp xếp lại; tìm kiếm đưa thẳng đến mục cần
• Ngày của tôi: cuộc họp sắp tới, việc cần làm, lịch và thời tiết
• Tìm kiếm và Bộ lọc: biểu tượng ở trên và trong menu ⋮
• Cuộc trò chuyện: Trả lời và Trả lời tất cả ở trên cùng
</vi>
<da-DK>
• Temaet Klassisk er standard, det tidligere ikon, ny fanemarkering
• Hvid eller mørk baggrund uden farvetone, mere kontrast
• En dato i meddelelsen: opret en opgave eller et møde med modtagerne
• Diktering: ordene vises i mailen, mens du taler
• Nyordnede indstillinger; søgning fører direkte til punktet
• Min dag: næste møde, opgaver, program og vejr samlet
• Søg og Filter: ikoner øverst og i menuen ⋮
• Samtale: Svar og Svar til alle øverst
</da-DK>
<iw-IL>
• ערכת ״קלאסי״ כברירת מחדל, הסמל הקודם והדגשת לשונית חדשה
• רקע לבן או כהה ללא גוון, ניגודיות ברורה יותר
• כתבו תאריך בהודעה כדי להוסיף משימה או פגישה לכם ולנמענים
• הכתבה: המילים מופיעות בהודעה תוך כדי דיבור
• ההגדרות סודרו מחדש; החיפוש מוביל ישר לאפשרות
• היום שלי: הפגישה הבאה, משימות, לוח זמנים ומזג אוויר במסך אחד
• חיפוש וסינון: סמלים למעלה ובתפריט ⋮
• שיחה: ״השב״ ו״השב לכולם״ למעלה, להודעה האחרונה
</iw-IL>
<id>
• Tema Klasik jadi bawaan, ikon sebelumnya, sorotan tab baru
• Latar putih atau gelap tanpa rona, kontras lebih jelas
• Tulis tanggal di pesan untuk menambah tugas atau rapat dengan penerima
• Dikte: kata muncul di pesan saat Anda berbicara
• Setelan ditata ulang; pencarian langsung ke opsinya
• Hari saya: rapat berikutnya, tugas, jadwal, dan cuaca
• Cari dan Filter: ikon di atas dan di menu ⋮
• Percakapan: Balas dan Balas semua di bagian atas
</id>
<es-ES>
• Tema Clásico por defecto, icono anterior, nuevo resalte de pestaña
• Fondo blanco u oscuro sin tono de color, más contraste
• Una fecha en el mensaje: cree una tarea o reunión con los destinatarios
• Dictado: las palabras aparecen en el mensaje mientras habla
• Ajustes reorganizados; la búsqueda lleva directo a la opción
• Mi día: próxima reunión, tareas, agenda y tiempo
• Buscar y Filtrar: iconos arriba y en el menú ⋮
• Conversación: Responder y Responder a todos arriba
</es-ES>
<it-IT>
• Tema Classico predefinito, icona precedente, nuova evidenza scheda
• Sfondo bianco o scuro senza tinta, più contrasto
• Una data nel messaggio: crea un’attività o una riunione con i destinatari
• Dettatura: le parole compaiono nel messaggio mentre parla
• Impostazioni riordinate; la ricerca porta dritto all’opzione
• Il mio giorno: prossima riunione, attività, agenda e meteo
• Cerca e Filtra: icone in alto e nel menu ⋮
• Conversazione: Rispondi e Rispondi a tutti in alto
</it-IT>
<zh-CN>
• 默认主题恢复为“经典”，沿用原图标，标签新增高亮
• 背景为纯白或深色，不带色调，对比更清晰
• 在邮件中写日期，即可为您和收件人创建任务或会议
• 语音输入：边说边在邮件中显示文字
• 设置重新整理，搜索可直达所需选项
• 我的一天：下一场会议、任务、日程和天气一目了然
• 搜索和筛选：顶部图标和 ⋮ 菜单均可使用
• 会话：顶部新增“回复”和“全部回复”，回复最新邮件
</zh-CN>
<ko-KR>
• 기본 테마는 ‘클래식’, 이전 앱 아이콘, 새로운 탭 강조
• 색조 없는 흰색 또는 어두운 배경, 더 뚜렷한 대비
• 메일에 날짜를 쓰면 받는 사람과 함께할 작업이나 회의를 추가할 수 있습니다
• 음성 입력: 말하는 동안 메일에 바로 글자가 나타납니다
• 설정을 새로 정리했고 검색하면 해당 항목으로 바로 이동
• 오늘 일정: 다음 회의, 작업, 일정, 날씨를 한 화면에서
• 검색과 필터: 상단 아이콘과 ⋮ 메뉴에서 사용
• 대화: 맨 위에 최신 메일용 답장·전체 답장 버튼
</ko-KR>
<nl-NL>
• Thema Klassiek als standaard, vorige pictogram, nieuwe tabmarkering
• Witte of donkere achtergrond zonder tint, meer contrast
• Een datum in het bericht: maak een taak of vergadering met de ontvangers
• Dicteren: woorden verschijnen in het bericht terwijl u spreekt
• Instellingen opnieuw ingedeeld; zoeken leidt direct naar de optie
• Mijn dag: volgende vergadering, taken, agenda en weer
• Zoeken en Filter: bovenaan en in menu ⋮
• Gesprek: Beantwoorden en Allen beantwoorden bovenaan
</nl-NL>
<no-NO>
• Temaet Klassisk er standard, tidligere ikon, ny fanemarkering
• Hvit eller mørk bakgrunn uten fargetone, mer kontrast
• En dato i meldingen: opprett en oppgave eller et møte med mottakerne
• Diktering: ordene vises i e-posten mens du snakker
• Nyordnede innstillinger; søk fører rett til valget
• Min dag: neste møte, oppgaver, timeplan og vær samlet
• Søk og Filter: ikoner øverst og i menyen ⋮
• Samtale: Svar og Svar til alle øverst
</no-NO>
<pl-PL>
• Domyślny motyw Klasyczny, poprzednia ikona, nowe wyróżnienie kart
• Białe lub ciemne tło bez odcienia, większy kontrast
• Data w wiadomości: utwórz zadanie lub spotkanie z odbiorcami
• Dyktowanie: słowa pojawiają się w wiadomości, gdy Państwo mówią
• Ustawienia ułożone na nowo; wyszukiwanie prowadzi wprost do opcji
• Mój dzień: najbliższe spotkanie, zadania, plan i pogoda
• Szukaj i Filtr: ikony u góry i w menu ⋮
• Rozmowa: Odpowiedz i Odpowiedz wszystkim u góry
</pl-PL>
<pt-BR>
• Tema Clássico como padrão, ícone anterior, novo destaque da aba
• Fundo branco ou escuro sem tom de cor, mais contraste
• Uma data na mensagem: crie uma tarefa ou reunião com os destinatários
• Ditado: as palavras aparecem na mensagem enquanto você fala
• Ajustes reorganizados; a busca leva direto à opção
• Meu dia: próxima reunião, tarefas, agenda e tempo
• Pesquisar e Filtrar: ícones no topo e no menu ⋮
• Conversa: Responder e Responder a todos no topo
</pt-BR>
<ro>
• Tema Clasic implicită, pictograma anterioară, evidențiere nouă a filei
• Fundal alb sau întunecat fără nuanță, contrast mai bun
• O dată în mesaj: creați o sarcină sau o întâlnire cu destinatarii
• Dictare: cuvintele apar în mesaj în timp ce vorbiți
• Setări reorganizate; căutarea duce direct la opțiune
• Ziua mea: următoarea întâlnire, sarcini, program și vreme
• Caută și Filtru: pictograme sus și în meniul ⋮
• Conversație: Răspunde și Răspunde tuturor sus
</ro>
<sk>
• Predvolený motív Klasický, predošlá ikona, nové zvýraznenie karty
• Biele alebo tmavé pozadie bez odtieňa, lepší kontrast
• Dátum v správe: vytvorte úlohu alebo schôdzku s príjemcami
• Diktovanie: slová sa v správe objavujú už počas reči
• Nastavenia usporiadané nanovo; hľadanie vedie priamo k voľbe
• Môj deň: najbližšia schôdzka, úlohy, program a počasie
• Hľadať a Filter: ikony hore a v ponuke ⋮
• Konverzácia: Odpovedať a Odpovedať všetkým hore
</sk>
<th>
• ธีมเริ่มต้นเป็น “คลาสสิก” ไอคอนเดิม และไฮไลต์แท็บแบบใหม่
• พื้นหลังขาวหรือเข้มไม่เจือสี คอนทราสต์ชัดขึ้น
• เขียนวันที่ในอีเมลเพื่อเพิ่มงานหรือการประชุมกับผู้รับ
• พูดเพื่อพิมพ์: คำปรากฏในอีเมลทันทีขณะที่คุณพูด
• จัดการตั้งค่าใหม่ ค้นหาแล้วไปยังตัวเลือกได้ทันที
• วันของฉัน: การประชุมถัดไป งาน ตารางเวลา และสภาพอากาศ
• ค้นหาและตัวกรอง: ไอคอนด้านบนและในเมนู ⋮
• การสนทนา: ปุ่มตอบกลับและตอบกลับทั้งหมดด้านบน
</th>
<tr-TR>
• Varsayılan tema Klasik, önceki simge, yeni sekme vurgusu
• Renk tonu olmayan beyaz veya koyu arka plan, daha net kontrast
• İletiye tarih yazın: alıcılarla görev veya toplantı oluşturun
• Dikte: siz konuşurken sözcükler iletide belirir
• Ayarlar yeniden düzenlendi; arama doğrudan seçeneğe götürür
• Günüm: sıradaki toplantı, görevler, program ve hava durumu
• Ara ve Filtre: üstte simgeler ve ⋮ menüsünde
• Görüşme: üstte Yanıtla ve Tümünü yanıtla
</tr-TR>
<fi-FI>
• Oletusteemana Klassinen, entinen kuvake, uusi välilehden korostus
• Valkoinen tai tumma tausta ilman sävyä, selkeämpi kontrasti
• Päivämäärä viestissä: luo tehtävä tai kokous vastaanottajien kanssa
• Sanelu: sanat ilmestyvät viestiin puhuessasi
• Asetukset järjestetty uudelleen; haku vie suoraan kohtaan
• Oma päivä: seuraava kokous, tehtävät, aikataulu ja sää
• Haku ja Suodata: kuvakkeet ylhäällä ja ⋮-valikossa
• Keskustelu: Vastaa ja Vastaa kaikille ylhäällä
</fi-FI>
<hi-IN>
• डिफ़ॉल्ट थीम “क्लासिक”, पहले वाला आइकन, टैब की नई हाइलाइट
• बिना रंगत की सफ़ेद या गहरी पृष्ठभूमि, बेहतर कंट्रास्ट
• संदेश में तारीख लिखें और प्राप्तकर्ताओं के साथ कार्य या मीटिंग जोड़ें
• बोलकर लिखें: बोलते समय ही शब्द मेल में दिखते हैं
• सेटिंग नए क्रम में; खोज सीधे विकल्प तक ले जाती है
• मेरा दिन: अगली मीटिंग, कार्य, समय-सारणी और मौसम एक साथ
• खोजें और फ़िल्टर: ऊपर आइकन और ⋮ मेनू में
• बातचीत: ऊपर जवाब दें और सभी को जवाब दें
</hi-IN>
<cs-CZ>
• Výchozí motiv Klasický, dřívější ikona, nové zvýraznění karty
• Bílé nebo tmavé pozadí bez odstínu, lepší kontrast
• Datum ve zprávě: vytvořte úkol nebo schůzku s příjemci
• Diktování: slova se ve zprávě objevují už během řeči
• Nastavení uspořádáno nově; hledání vede přímo k volbě
• Můj den: nejbližší schůzka, úkoly, program a počasí
• Hledat a Filtr: ikony nahoře a v nabídce ⋮
• Konverzace: Odpovědět a Odpovědět všem nahoře
</cs-CZ>
<sv-SE>
• Temat Klassisk är standard, tidigare ikon, ny flikmarkering
• Vit eller mörk bakgrund utan färgton, tydligare kontrast
• Ett datum i meddelandet: skapa en uppgift eller ett möte med mottagarna
• Diktering: orden visas i mejlet medan du talar
• Omgjorda inställningar; sökningen leder direkt till valet
• Min dag: nästa möte, uppgifter, schema och väder
• Sök och Filter: ikoner högst upp och i menyn ⋮
• Konversation: Svara och Svara alla högst upp
</sv-SE>
<ja-JP>
• 既定テーマは「クラシック」、以前のアイコン、新しいタブ強調
• 背景は色味のない白またはダークに、コントラストも向上
• メールに日付を書くと、宛先の人とのタスクや会議を追加できます
• 音声入力：話している間に、言葉がメールに表示されます
• 設定を整理し直し、検索から目的の項目へ直接移動
• 今日の予定：次の会議、タスク、予定、天気をひと目で
• 検索とフィルター：上部のアイコンと ⋮ メニューから
• スレッド：上部に「返信」「全員に返信」、最新メール宛て
</ja-JP>
```
