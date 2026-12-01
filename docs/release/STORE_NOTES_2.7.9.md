# «Что нового» — 2.7.9 (180), после 2.7.8 (179)

Просьба владельца 01.12.2026: «на нижней панели почту нельзя поменять … почту
можно поменять на „Мои аккаунты“», «режимы отображения папок — показывать
название папок, не показывать название папок, показ значков убираем» и
«подними версию». Шаги владельца — `OWNER_STEPS_2.7.9.md`. Ключи, схема базы
(31, как в 2.7.8), `Info.plist`, файлы Xcode, серверы и библиотеки не
менялись.

## Сделано в 2.7.9

- **«Почта» и «Мои аккаунты» на нижней панели взаимозаменяемы.** Раньше
  «Почту» можно было только переставить. Теперь на её место можно поставить
  «Мои аккаунты» (и обратно): на панели всегда остаётся хотя бы один из этих
  двух разделов. Если «Почты» на панели нет, число непрочитанных писем —
  на значке «Аккаунты». «Настройки → Оформление → Нижняя панель».
- **Подпись раздела на панели — «Аккаунты»** (27 языков): с переименования
  «Сводки ящиков» в «Мои аккаунты» (2.7.8) на нижней панели оставалось
  прежнее «Сводка».
- **Названия папок в ленте — «Показывать» или «Не показывать»** («Настройки
  → Лента и письма → Названия папок в ленте»). Значки папок вместо названий
  (2.7.8) убраны; кто выбрал «Без названий — значки», тому названия не
  показываются, остальным — показываются, как до 2.7.8. 27 языков.
- **Главный экран настроек — без отдельного пункта «Добавить аккаунт»**:
  кнопка «Добавить аккаунт» — на экране «Аккаунты» (и в поиске по
  настройкам).

## Кратко (RU / EN)

**RU.** «Почта» и «Мои аккаунты» на нижней панели взаимозаменяемы; без почты
на панели число новых писем — на «Аккаунтах». Названия папок в ленте можно
показывать или не показывать.

**EN.** “Mail” and “My accounts” are interchangeable on the bottom bar;
without Mail on the bar, the unread count moves to “Accounts”. Folder names
in the list can be shown or hidden.

## Google Play — короткий текст (27 языков)

Самый длинный — 206 знаков (fr-FR; предел — 500).

```
<ru-RU>
• «Почта» и «Мои аккаунты» на нижней панели взаимозаменяемы
• Без почты на панели число новых писем — на «Аккаунтах»
• Названия папок в ленте: показывать или не показывать
</ru-RU>
<en-US>
• “Mail” and “My accounts” are interchangeable on the bottom bar
• Without Mail on the bar, the unread count moves to “Accounts”
• Folder names in the list: show or hide
</en-US>
<de-DE>
• „E-Mail“ und „Meine Konten“ sind in der unteren Leiste austauschbar
• Ohne E-Mail in der Leiste zeigt „Konten“ die ungelesenen Nachrichten
• Ordnernamen in der Liste: anzeigen oder ausblenden
</de-DE>
<fr-FR>
• « Courrier » et « Mes comptes » sont interchangeables dans la barre du bas
• Sans Courrier dans la barre, le nombre de non-lus passe sur « Comptes »
• Noms des dossiers dans la liste : afficher ou masquer
</fr-FR>
<ar>
• «البريد» و«حساباتي» قابلان للتبديل في الشريط السفلي
• دون البريد في الشريط يظهر عدد غير المقروء على «الحسابات»
• أسماء المجلدات في القائمة: إظهار أو إخفاء
</ar>
<hu-HU>
• A „Levelezés” és a „Saját fiókok” felcserélhető az alsó sávon
• Levelezés nélkül az olvasatlanok száma a „Fiókok” elemen látszik
• Mappanevek a listában: megjelenítés vagy elrejtés
</hu-HU>
<vi>
• “Thư” và “Tài khoản của tôi” có thể đổi cho nhau trên thanh dưới
• Không có Thư trên thanh, số chưa đọc hiện ở “Tài khoản”
• Tên thư mục trong danh sách: hiện hoặc ẩn
</vi>
<da-DK>
• “Mail” og “Mine konti” kan bytte plads på bundbjælken
• Uden Mail på bjælken vises antal ulæste på “Konti”
• Mappenavne på listen: vis eller skjul
</da-DK>
<iw-IL>
• „דואר” ו„החשבונות שלי” ניתנים להחלפה בסרגל התחתון
• בלי דואר בסרגל, מספר ההודעות שלא נקראו מוצג ב„חשבונות”
• שמות תיקיות ברשימה: הצג או הסתר
</iw-IL>
<id>
• “Email” dan “Akun saya” bisa saling ditukar di bilah bawah
• Tanpa Email di bilah, jumlah belum dibaca tampil di “Akun”
• Nama folder di daftar: tampilkan atau sembunyikan
</id>
<es-ES>
• «Correo» y «Mis cuentas» son intercambiables en la barra inferior
• Sin Correo en la barra, el número de no leídos pasa a «Cuentas»
• Nombres de carpetas en la lista: mostrar u ocultar
</es-ES>
<it-IT>
• «Posta» e «I miei account» sono intercambiabili nella barra in basso
• Senza Posta nella barra, il numero di non letti passa su «Account»
• Nomi delle cartelle nell’elenco: mostra o nascondi
</it-IT>
<zh-CN>
• 底栏中的“邮件”和“我的账户”可以互换
• 底栏没有邮件时，未读数显示在“账户”上
• 列表中的文件夹名称：显示或不显示
</zh-CN>
<ko-KR>
• 하단 바의 “메일”과 “내 계정”을 서로 바꿀 수 있습니다
• 바에 메일이 없으면 읽지 않은 수를 “계정”에 표시합니다
• 목록의 폴더 이름: 표시 또는 숨기기
</ko-KR>
<nl-NL>
• ‘E-mail’ en ‘Mijn accounts’ zijn uitwisselbaar in de onderbalk
• Zonder E-mail in de balk staat het aantal ongelezen bij ‘Accounts’
• Mapnamen in de lijst: tonen of verbergen
</nl-NL>
<no-NO>
• «E-post» og «Mine kontoer» kan byttes på bunnlinjen
• Uten E-post på linjen vises uleste på «Kontoer»
• Mappenavn i listen: vis eller skjul
</no-NO>
<pl-PL>
• „Poczta” i „Moje konta” są wymienne na dolnym pasku
• Bez Poczty na pasku liczba nieprzeczytanych jest przy „Konta”
• Nazwy folderów na liście: pokazuj lub nie
</pl-PL>
<pt-BR>
• “E-mail” e “Minhas contas” são intercambiáveis na barra inferior
• Sem E-mail na barra, o número de não lidos vai para “Contas”
• Nomes das pastas na lista: mostrar ou ocultar
</pt-BR>
<ro>
• „E-mail” și „Conturile mele” sunt interschimbabile în bara de jos
• Fără E-mail în bară, numărul de necitite apare la „Conturi”
• Numele dosarelor în listă: afișează sau ascunde
</ro>
<sk>
• „Pošta“ a „Moje účty“ sú na spodnej lište zameniteľné
• Bez Pošty na lište je počet neprečítaných pri „Účty“
• Názvy priečinkov v zozname: zobrazovať alebo nie
</sk>
<th>
• สลับ “อีเมล” กับ “บัญชีของฉัน” บนแถบล่างได้
• ถ้าไม่มีอีเมลบนแถบ จำนวนที่ยังไม่อ่านจะแสดงที่ “บัญชี”
• ชื่อโฟลเดอร์ในรายการ: แสดงหรือซ่อน
</th>
<tr-TR>
• “Posta” ve “Hesaplarım” alt çubukta birbirinin yerine geçebilir
• Çubukta Posta yoksa okunmamış sayısı “Hesaplar”da görünür
• Listede klasör adları: göster veya gizle
</tr-TR>
<fi-FI>
• Sähköposti ja Omat tilit ovat vaihdettavissa alapalkissa
• Ilman Sähköpostia lukemattomien määrä näkyy Tileissä
• Kansioiden nimet listassa: näytä tai piilota
</fi-FI>
<hi-IN>
• निचली पट्टी पर "मेल" और "मेरे खाते" आपस में बदले जा सकते हैं
• पट्टी पर मेल न हो तो अपठित संख्या "खाते" पर दिखती है
• सूची में फ़ोल्डर के नाम: दिखाएँ या छिपाएँ
</hi-IN>
<cs-CZ>
• „Pošta“ a „Moje účty“ jsou na spodní liště zaměnitelné
• Bez Pošty na liště je počet nepřečtených u „Účty“
• Názvy složek v seznamu: zobrazovat, nebo ne
</cs-CZ>
<sv-SE>
• ”E-post” och ”Mina konton” är utbytbara i nedre fältet
• Utan E-post i fältet visas olästa på ”Konton”
• Mappnamn i listan: visa eller dölj
</sv-SE>
<ja-JP>
• 下部バーの「メール」と「マイアカウント」を入れ替えられます
• バーにメールがないときは未読数を「アカウント」に表示します
• 一覧のフォルダ名：表示する／表示しない
</ja-JP>
```

## App Store — iPhone, iPad и Mac (ru, en, de, fr)

```
<ru-RU>
• «Почта» и «Мои аккаунты» на нижней панели взаимозаменяемы
• Без почты на панели число новых писем — на «Аккаунтах»
• Названия папок в ленте: показывать или не показывать
</ru-RU>
<en-US>
• “Mail” and “My accounts” are interchangeable on the bottom bar
• Without Mail on the bar, the unread count moves to “Accounts”
• Folder names in the list: show or hide
</en-US>
<de-DE>
• „E-Mail“ und „Meine Konten“ sind in der unteren Leiste austauschbar
• Ohne E-Mail in der Leiste zeigt „Konten“ die ungelesenen Nachrichten
• Ordnernamen in der Liste: anzeigen oder ausblenden
</de-DE>
<fr-FR>
• « Courrier » et « Mes comptes » sont interchangeables dans la barre du bas
• Sans Courrier dans la barre, le nombre de non-lus passe sur « Comptes »
• Noms des dossiers dans la liste : afficher ou masquer
</fr-FR>
```
