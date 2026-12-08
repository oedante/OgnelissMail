# «Что нового» — 2.7.18 (190), после 2.7.17 (189)

Версию 2.7.18 владелец попросил 08.12.2026 («Версию поднимай, но архив пока
не надо. Подождем ещё отзывов пользователей.») — архив исходников пока не
собирался; в эту же версию могут войти исправления по следующим отзывам.
Шаги владельца — `OWNER_STEPS_2.7.18.md`. Что и почему — `docs/HANDOFF.md`,
раздел 4.21. Схема базы — 31; библиотеки, серверы, код Swift и Kotlin,
`AndroidManifest.xml`, `Info.plist` и файлы Xcode с 2.7.17 не менялись. Новых
строк интерфейса нет.

**Какие тексты брать.** Тексты ниже — «после 2.7.17» (тег `v2.7.17` стоит).
Если 2.7.17 к пользователям не выходила — сложить с
`STORE_NOTES_2.7.17.md` (у Google Play предел 500 знаков на язык: тогда
пункты 2.7.17 сократить).

## Сделано в 2.7.18

- **Размер шрифта подписи.** Размер, выбранный в редакторе подписи (например,
  10), сохраняется и в письме — раньше подпись вставлялась размером текста
  письма (11). Редактор подписи показывает её шрифтом и размером писем
  ящика — как она будет выглядеть в письме. Чужое оформление подписей из
  Outlook и Gmail (шрифт, цвет, размер в пикселях) по-прежнему убирается.
- **Выбор писем проведением пальца.** Удержать портрет отправителя и вести
  палец — снова отмечает письма подряд (не работало с 1.10.5: строка письма
  перестраивалась посреди жеста). В режиме выбора проведение по флажкам
  отмечает или снимает письма подряд, а не прокручивает ленту; «потянуть —
  обновить» в режиме выбора не срабатывает. Лента у края катится сама, только
  если палец повели к краю. Сняли проведением все отметки — выбор закрывается.

## Кратко (RU / EN), после 2.7.17

**RU.** Подпись сохраняет размер шрифта, выбранный в её редакторе. Выбор
нескольких писем проведением пальца снова работает и не путается с
прокруткой и обновлением списка.

**EN.** The signature keeps the font size chosen in its editor. Selecting
several messages by sliding a finger works again and no longer gets confused
with scrolling or pull-to-refresh.

## Google Play — короткий текст (27 языков), после 2.7.17

```
<ru-RU>
• Подпись вставляется в письмо с размером шрифта, выбранным в её редакторе, а не размером текста письма
• Выбор нескольких писем проведением пальца снова работает и не путается с прокруткой и обновлением списка: удержите портрет отправителя и ведите палец или ведите по флажкам
</ru-RU>
<en-US>
• The signature is inserted with the font size chosen in its editor, not the size of the message text
• Selecting several messages by sliding a finger works again and no longer gets confused with scrolling or pull-to-refresh: hold a sender picture and slide, or slide along the checkboxes
</en-US>
<de-DE>
• Die Signatur wird in der Schriftgröße eingefügt, die in ihrem Editor gewählt ist, nicht in der Größe des Nachrichtentexts
• Mehrere E-Mails durch Ziehen mit dem Finger auswählen funktioniert wieder und wird nicht mehr mit Scrollen oder Aktualisieren verwechselt: Absenderbild gedrückt halten und ziehen oder über die Kontrollkästchen ziehen
</de-DE>
<fr-FR>
• La signature est insérée avec la taille de police choisie dans son éditeur, et non celle du texte du message
• La sélection de plusieurs messages en glissant le doigt fonctionne de nouveau et ne se confond plus avec le défilement ou l’actualisation : maintenez la photo de l’expéditeur et glissez, ou glissez le long des cases
</fr-FR>
<ar>
• يُدرج التوقيع بحجم الخط المحدد في محرره، وليس بحجم نص الرسالة
• عاد تحديد عدة رسائل بسحب الإصبع للعمل ولم يعد يختلط بالتمرير أو التحديث: اضغط مطولًا على صورة المرسل واسحب، أو اسحب على مربعات الاختيار
</ar>
<hu-HU>
• Az aláírás a szerkesztőjében választott betűmérettel kerül a levélbe, nem a levélszöveg méretével
• Ismét működik több levél kijelölése az ujj húzásával, és már nem keveredik a görgetéssel vagy a frissítéssel: tartsa nyomva a feladó képét és húzza, vagy húzza végig a jelölőnégyzeteken
</hu-HU>
<vi>
• Chữ ký được chèn với cỡ chữ đã chọn trong trình soạn chữ ký, không theo cỡ chữ của nội dung thư
• Chọn nhiều thư bằng cách vuốt ngón tay đã hoạt động trở lại và không còn bị nhầm với cuộn hay làm mới danh sách: nhấn giữ ảnh người gửi rồi vuốt, hoặc vuốt dọc các ô chọn
</vi>
<da-DK>
• Signaturen indsættes i den skriftstørrelse, der er valgt i dens editor, ikke i beskedtekstens størrelse
• Valg af flere beskeder ved at trække fingeren virker igen og forveksles ikke længere med rulning eller opdatering: hold på afsenderens billede og træk, eller træk hen over afkrydsningsfelterne
</da-DK>
<iw-IL>
• החתימה מוכנסת בגודל הגופן שנבחר בעורך שלה, ולא בגודל טקסט ההודעה
• בחירת כמה הודעות בהחלקת אצבע עובדת שוב ולא מתבלבלת עוד עם גלילה או רענון: לחצו לחיצה ארוכה על תמונת השולח והחליקו, או החליקו לאורך תיבות הסימון
</iw-IL>
<id>
• Tanda tangan disisipkan dengan ukuran huruf yang dipilih di editornya, bukan ukuran teks email
• Memilih beberapa email dengan menggeser jari kembali berfungsi dan tak lagi tertukar dengan menggulir atau memuat ulang: tekan lama foto pengirim lalu geser, atau geser di sepanjang kotak centang
</id>
<es-ES>
• La firma se inserta con el tamaño de letra elegido en su editor, no con el del texto del mensaje
• Seleccionar varios mensajes deslizando el dedo vuelve a funcionar y ya no se confunde con desplazar o actualizar: mantén pulsada la foto del remitente y desliza, o desliza por las casillas
</es-ES>
<it-IT>
• La firma viene inserita con la dimensione del carattere scelta nel suo editor, non con quella del testo del messaggio
• La selezione di più messaggi trascinando il dito funziona di nuovo e non si confonde più con lo scorrimento o l’aggiornamento: tieni premuta la foto del mittente e trascina, oppure trascina lungo le caselle
</it-IT>
<zh-CN>
• 签名插入邮件时使用签名编辑器中选择的字号，而不是邮件正文的字号
• 滑动手指多选邮件恢复正常，不再与滚动或下拉刷新冲突：长按发件人头像后滑动，或沿复选框滑动
</zh-CN>
<ko-KR>
• 서명이 메일 본문 크기가 아니라 서명 편집기에서 고른 글자 크기로 삽입됩니다
• 손가락으로 밀어 여러 메일을 선택하는 기능이 다시 작동하며 스크롤이나 새로 고침과 헷갈리지 않습니다: 보낸 사람 사진을 길게 누른 채 밀거나 체크박스를 따라 밀면 됩니다
</ko-KR>
<nl-NL>
• De handtekening wordt ingevoegd in de lettergrootte die in de editor ervan is gekozen, niet in die van de berichttekst
• Meerdere berichten selecteren door met je vinger te vegen werkt weer en wordt niet meer verward met scrollen of vernieuwen: houd de afzenderfoto vast en veeg, of veeg langs de selectievakjes
</nl-NL>
<no-NO>
• Signaturen settes inn med skriftstørrelsen som er valgt i redigeringsprogrammet for den, ikke størrelsen på meldingsteksten
• Å velge flere meldinger ved å dra fingeren virker igjen og forveksles ikke lenger med rulling eller oppdatering: hold på avsenderbildet og dra, eller dra langs avmerkingsboksene
</no-NO>
<pl-PL>
• Podpis jest wstawiany czcionką o rozmiarze wybranym w jego edytorze, a nie rozmiarem tekstu wiadomości
• Zaznaczanie kilku wiadomości przesunięciem palca znów działa i nie myli się już z przewijaniem ani odświeżaniem: przytrzymaj zdjęcie nadawcy i przesuń albo przesuń wzdłuż pól wyboru
</pl-PL>
<pt-BR>
• A assinatura é inserida com o tamanho de fonte escolhido no editor dela, e não com o do texto da mensagem
• Selecionar várias mensagens deslizando o dedo voltou a funcionar e não se confunde mais com rolar ou atualizar: toque e segure a foto do remetente e deslize, ou deslize pelas caixas de seleção
</pt-BR>
<ro>
• Semnătura se inserează cu dimensiunea fontului aleasă în editorul ei, nu cu cea a textului mesajului
• Selectarea mai multor mesaje prin glisarea degetului funcționează din nou și nu se mai confundă cu derularea sau actualizarea: țineți apăsat pe poza expeditorului și glisați sau glisați de-a lungul casetelor
</ro>
<sk>
• Podpis sa vkladá veľkosťou písma zvolenou v jeho editore, nie veľkosťou textu správy
• Výber viacerých správ potiahnutím prsta opäť funguje a už sa nepletie s posúvaním ani obnovovaním: podržte fotku odosielateľa a potiahnite alebo ťahajte po začiarkavacích políčkach
</sk>
<th>
• ลายเซ็นจะถูกแทรกด้วยขนาดตัวอักษรที่เลือกไว้ในตัวแก้ไขลายเซ็น ไม่ใช่ขนาดตัวอักษรของเนื้อความอีเมล
• การเลือกหลายอีเมลโดยลากนิ้วกลับมาใช้งานได้และไม่สับสนกับการเลื่อนหรือรีเฟรชอีก: กดค้างที่รูปผู้ส่งแล้วลาก หรือลากไปตามช่องทำเครื่องหมาย
</th>
<tr-TR>
• İmza, mesaj metninin boyutuyla değil, imza düzenleyicisinde seçilen yazı tipi boyutuyla eklenir
• Parmağınızı kaydırarak birden çok e-posta seçmek yeniden çalışıyor ve artık kaydırma veya yenileme ile karışmıyor: gönderen resmine basılı tutup kaydırın veya onay kutuları boyunca kaydırın
</tr-TR>
<fi-FI>
• Allekirjoitus lisätään sen editorissa valitulla fonttikoolla, ei viestitekstin koolla
• Useiden viestien valinta sormella vetämällä toimii taas eikä enää sekoitu vieritykseen tai päivitykseen: pidä lähettäjän kuvaa painettuna ja vedä tai vedä valintaruutuja pitkin
</fi-FI>
<hi-IN>
• हस्ताक्षर अब संदेश के टेक्स्ट के आकार में नहीं, बल्कि उसके एडिटर में चुने गए फ़ॉन्ट आकार में जोड़ा जाता है
• उंगली खिसकाकर कई मेल चुनना फिर से काम करता है और अब स्क्रॉल या रीफ़्रेश से नहीं उलझता: भेजने वाले की तस्वीर को देर तक दबाकर खिसकाएँ या चेकबॉक्स के साथ-साथ खिसकाएँ
</hi-IN>
<cs-CZ>
• Podpis se vkládá velikostí písma zvolenou v jeho editoru, ne velikostí textu zprávy
• Výběr více zpráv tažením prstu opět funguje a už se neplete s posouváním ani obnovováním: podržte fotku odesílatele a táhněte, nebo táhněte po zaškrtávacích políčkách
</cs-CZ>
<sv-SE>
• Signaturen infogas med den teckenstorlek som valts i dess redigerare, inte med meddelandetextens storlek
• Att markera flera meddelanden genom att dra med fingret fungerar igen och förväxlas inte längre med rullning eller uppdatering: håll på avsändarbilden och dra, eller dra längs kryssrutorna
</sv-SE>
<ja-JP>
• 署名は、メール本文の文字サイズではなく、署名エディタで選んだ文字サイズで挿入されます
• 指でなぞって複数のメールを選択する操作が再び使えるようになり、スクロールや更新と混同されなくなりました：差出人の画像を長押ししてなぞるか、チェックボックスに沿ってなぞります
</ja-JP>
```

## App Store — iPhone, iPad и Mac (ru, en, de, fr), после 2.7.17

```
<ru-RU>
• Подпись вставляется в письмо с размером шрифта, выбранным в её редакторе, а не размером текста письма
• Выбор нескольких писем проведением снова работает и не путается с прокруткой и обновлением списка: удержите портрет отправителя и ведите или ведите по флажкам
</ru-RU>
<en-US>
• The signature is inserted with the font size chosen in its editor, not the size of the message text
• Selecting several messages by dragging works again and no longer gets confused with scrolling or pull-to-refresh: hold a sender picture and drag, or drag along the checkboxes
</en-US>
<de-DE>
• Die Signatur wird in der Schriftgröße eingefügt, die in ihrem Editor gewählt ist, nicht in der Größe des Nachrichtentexts
• Mehrere E-Mails durch Ziehen auswählen funktioniert wieder und wird nicht mehr mit Scrollen oder Aktualisieren verwechselt: Absenderbild gedrückt halten und ziehen oder über die Kontrollkästchen ziehen
</de-DE>
<fr-FR>
• La signature est insérée avec la taille de police choisie dans son éditeur, et non celle du texte du message
• La sélection de plusieurs messages en faisant glisser fonctionne de nouveau et ne se confond plus avec le défilement ou l’actualisation : maintenez la photo de l’expéditeur et faites glisser, ou glissez le long des cases
</fr-FR>
```
