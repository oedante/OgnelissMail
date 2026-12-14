# «Что нового» — 2.7.21 (193), после 2.7.20 (192)

Версию 2.7.21 владелец попросил 14.12.2026 («Подними версию,
пожалуйста»). Тег `v2.7.20` стоит на `b315420f` (PR #219, 13.12): в 2.7.20
вошли пункты до раздела 4.33 HANDOFF и нижняя панель «островом» по
умолчанию. После тега слиты PR #220 (тест резервной копии на Windows — в
приложение не входит), PR #221 (матовое стекло острова) и PR #224 (отклик
нажатия вкладок по форме пилюли) — это и есть 2.7.21. Шаги владельца — `OWNER_STEPS_2.7.21.md`. Что и почему —
`docs/HANDOFF.md`, раздел 4.32 (пункт «Стекло»). Изменён только код Dart
нижней панели: схема базы (31), библиотеки, серверы, строки интерфейса,
`Info.plist`, Kotlin, Swift, `AndroidManifest.xml` и файлы Xcode с 2.7.20 не
менялись.

**Какие тексты брать.** Тексты ниже — «после 2.7.20» (тег `v2.7.20`
стоит). Если 2.7.20 к пользователям не выходила — взять тексты 2.7.20 в том
виде, в каком они были при теге (`STORE_NOTES_2.7.20.md`), и заменить в них
пункт о нижней панели на вариант «вместо пункта 2.7.20» ниже (у Google Play
предел 500 знаков на язык; с заменой самый длинный текст — 443 знака).

## Сделано в 2.7.21

- **Нижняя панель — матовое стекло, чуть выше** (13.12, владелец: «Давай у
  нижней панели немного увеличим высоту и сделаем полупрозрачный фон как у
  Ogneliss Dialer»). Подложка острова — цвет панели темы с непрозрачностью
  0,72, под ней размытая лента, как у острова Dialer; тени больше нет (под
  полупрозрачной подложкой она просвечивала бы), край — тонкая линия. В
  высококонтрастной теме подложка плотная, без размытия. Остров выше на
  8 точек: больше поля сверху и снизу и зазор между значком и подписью.
  Панель во всю ширину (выключатель «Панель островом») — как была (раздел
  4.32 HANDOFF). В текстах для магазинов — единственный пункт.
- **Отклик нажатия вкладок — по форме пилюли** (14.12, владелец: «При
  нажатии на нижнюю панель прямоугольное затемнение, что не подходит
  закруглённым кнопкам»). Затемнение и волна — только на скруглённой пилюле
  над подписью, как у кнопки «Написать»; нажимается по-прежнему вся вкладка
  (раздел 4.32 HANDOFF, пункт «Отклик нажатия»). Мелочь вида — в тексты не
  входит.
- Тест резервной копии с меньшим числом повторов PBKDF2 (PR #220: на Windows
  он не укладывался в 30 с) — только тесты; в приложении копия шифруется
  как раньше, 150 000 повторов. В тексты не входит.

## Кратко (RU / EN), после 2.7.20

**RU.** Нижняя панель стала чуть выше и полупрозрачной: сквозь неё видна
размытая лента, как в Ogneliss Dialer.

**EN.** The bottom bar is a little taller and now translucent: the list shows
through it, blurred, as in Ogneliss Dialer.

## Google Play — короткий текст (27 языков), после 2.7.20

Один пункт; все 27 текстов — до 500 знаков (самый длинный — 92).

```
<ru-RU>
• Нижняя панель стала чуть выше и полупрозрачной — сквозь неё видна лента
</ru-RU>
<en-US>
• The bottom bar is a little taller and now translucent — the list shows through it
</en-US>
<de-DE>
• Die untere Leiste ist etwas höher und jetzt durchscheinend – die Liste schimmert hindurch
</de-DE>
<fr-FR>
• La barre du bas est un peu plus haute et désormais translucide : la liste transparaît
</fr-FR>
<ar>
• أصبح الشريط السفلي أطول قليلًا وشبه شفاف، وتظهر القائمة من خلاله
</ar>
<hu-HU>
• Az alsó sáv kicsit magasabb és áttetsző lett – átlátszik rajta a lista
</hu-HU>
<vi>
• Thanh dưới cùng cao hơn một chút và trong mờ — có thể thấy danh sách phía sau
</vi>
<da-DK>
• Bundbjælken er lidt højere og nu gennemsigtig – listen skinner igennem
</da-DK>
<iw-IL>
• הסרגל התחתון גבוה מעט יותר ושקוף למחצה – הרשימה נראית דרכו
</iw-IL>
<id>
• Bilah bawah kini sedikit lebih tinggi dan tembus pandang — daftar terlihat di baliknya
</id>
<es-ES>
• La barra inferior es un poco más alta y ahora translúcida: la lista se ve a través de ella
</es-ES>
<it-IT>
• La barra inferiore è un po’ più alta e ora traslucida: l’elenco si intravede sotto
</it-IT>
<zh-CN>
• 底部栏略微增高并改为半透明，可透过它看到列表
</zh-CN>
<ko-KR>
• 하단 바가 조금 더 높아지고 반투명해져 뒤의 목록이 비쳐 보입니다
</ko-KR>
<nl-NL>
• De onderste balk is iets hoger en nu doorschijnend – de lijst schemert erdoorheen
</nl-NL>
<no-NO>
• Bunnlinjen er litt høyere og nå gjennomskinnelig – listen skinner gjennom
</no-NO>
<pl-PL>
• Dolny pasek jest nieco wyższy i półprzezroczysty – prześwituje przez niego lista
</pl-PL>
<pt-BR>
• A barra inferior ficou um pouco mais alta e translúcida: a lista aparece por trás
</pt-BR>
<ro>
• Bara de jos este puțin mai înaltă și acum translucidă – lista se vede prin ea
</ro>
<sk>
• Spodný panel je o niečo vyšší a priesvitný – presvitá cezeň zoznam
</sk>
<th>
• แถบด้านล่างสูงขึ้นเล็กน้อยและโปร่งแสง มองเห็นรายการด้านหลังได้
</th>
<tr-TR>
• Alt çubuk biraz daha yüksek ve artık yarı saydam; liste arkasından görünür
</tr-TR>
<fi-FI>
• Alapalkki on hieman korkeampi ja nyt läpikuultava – luettelo näkyy sen läpi
</fi-FI>
<hi-IN>
• नीचे की पट्टी थोड़ी ऊँची और पारभासी हो गई है — उसके पीछे सूची दिखती है
</hi-IN>
<cs-CZ>
• Spodní panel je o něco vyšší a průsvitný – prosvítá jím seznam
</cs-CZ>
<sv-SE>
• Bottenfältet är lite högre och nu genomskinligt – listan syns igenom
</sv-SE>
<ja-JP>
• 下部バーが少し高くなり、半透明になりました。一覧が透けて見えます
</ja-JP>
```

### Вместо пункта 2.7.20 о нижней панели (если 2.7.20 не выходила)

Четвёртый пункт текстов 2.7.20 («Нижняя панель — «островом»…»)
заменить строкой своего языка; первые три пункта — без изменений.

```
<ru-RU>
• Нижняя панель — полупрозрачным «островом», со скруглением и полями; вернуть во всю ширину можно в настройках
</ru-RU>
<en-US>
• The bottom bar floats as a translucent rounded island; switch back to full width in Settings
</en-US>
<de-DE>
• Die untere Leiste schwebt als durchscheinende, abgerundete Insel; volle Breite in den Einstellungen
</de-DE>
<fr-FR>
• La barre du bas flotte en îlot arrondi et translucide ; pleine largeur dans les réglages
</fr-FR>
<ar>
• يطفو الشريط السفلي كجزيرة شبه شفافة مستديرة الحواف؛ ويمكن إعادته بعرض كامل من الإعدادات
</ar>
<hu-HU>
• Az alsó sáv áttetsző, lekerekített szigetként lebeg; a teljes szélesség a beállításokban állítható vissza
</hu-HU>
<vi>
• Thanh dưới cùng nổi dạng đảo bo tròn trong mờ; có thể đổi lại toàn chiều rộng trong Cài đặt
</vi>
<da-DK>
• Bundbjælken svæver som en gennemsigtig, afrundet ø; fuld bredde kan vælges i indstillingerne
</da-DK>
<iw-IL>
• הסרגל התחתון צף כאי מעוגל ושקוף למחצה; אפשר להחזיר אותו לרוחב מלא בהגדרות
</iw-IL>
<id>
• Bilah bawah melayang sebagai pulau membulat yang tembus pandang; kembali ke lebar penuh lewat Setelan
</id>
<es-ES>
• La barra inferior flota como una isla redondeada y translúcida; vuelve al ancho completo en Ajustes
</es-ES>
<it-IT>
• La barra inferiore fluttua come un’isola arrotondata e traslucida; larghezza piena nelle Impostazioni
</it-IT>
<zh-CN>
• 底部栏以半透明圆角悬浮岛样式显示；可在设置中恢复为全宽
</zh-CN>
<ko-KR>
• 하단 바가 반투명한 둥근 섬 모양으로 떠 있으며, 설정에서 전체 너비로 되돌릴 수 있습니다
</ko-KR>
<nl-NL>
• De onderste balk zweeft als doorschijnend, afgerond eiland; volle breedte kan terug via Instellingen
</nl-NL>
<no-NO>
• Bunnlinjen svever som en gjennomskinnelig, avrundet øy; full bredde kan velges i innstillingene
</no-NO>
<pl-PL>
• Dolny pasek unosi się jako półprzezroczysta, zaokrąglona wyspa; pełną szerokość przywrócisz w ustawieniach
</pl-PL>
<pt-BR>
• A barra inferior flutua como uma ilha arredondada e translúcida; volte à largura total nas Configurações
</pt-BR>
<ro>
• Bara de jos plutește ca o insulă rotunjită și translucidă; lățimea completă se poate alege din setări
</ro>
<sk>
• Spodný panel pláva ako priesvitný zaoblený ostrov; plnú šírku vrátite v nastaveniach
</sk>
<th>
• แถบด้านล่างลอยเป็นเกาะขอบมนแบบโปร่งแสง เปลี่ยนกลับเป็นเต็มความกว้างได้ในการตั้งค่า
</th>
<tr-TR>
• Alt çubuk yarı saydam, yuvarlak köşeli bir ada gibi yüzer; tam genişliğe Ayarlar’dan dönebilirsiniz
</tr-TR>
<fi-FI>
• Alapalkki leijuu läpikuultavana, pyöristettynä saarekkeena; täyden leveyden saa takaisin asetuksista
</fi-FI>
<hi-IN>
• नीचे की पट्टी गोल किनारों वाले पारभासी द्वीप की तरह तैरती है; सेटिंग्स में पूरी चौड़ाई पर लौट सकते हैं
</hi-IN>
<cs-CZ>
• Spodní panel se vznáší jako průsvitný zaoblený ostrov; plnou šířku vrátíte v nastavení
</cs-CZ>
<sv-SE>
• Bottenfältet svävar som en genomskinlig, rundad ö; full bredd går att välja i inställningarna
</sv-SE>
<ja-JP>
• 下部バーは角の丸い半透明の島のように浮かびます。設定で全幅に戻せます
</ja-JP>
```

## App Store — iPhone и iPad (ru, en, de, fr), после 2.7.20

На Mac нижней панели нет (остров только на телефоне), но тексты App Store
общие для iPhone, iPad и Mac — пункт начинается с «На iPhone».

```
<ru-RU>
• На iPhone нижняя панель стала чуть выше и полупрозрачной — сквозь неё видна лента
</ru-RU>
<en-US>
• On iPhone the bottom bar is a little taller and now translucent — the list shows through it
</en-US>
<de-DE>
• Auf dem iPhone ist die untere Leiste etwas höher und jetzt durchscheinend – die Liste schimmert hindurch
</de-DE>
<fr-FR>
• Sur iPhone, la barre du bas est un peu plus haute et désormais translucide : la liste transparaît
</fr-FR>
```

Если 2.7.20 в App Store не выходила — в текстах 2.7.20 четвёртый пункт
(«Нижняя панель на iPhone — «островом»…») заменить:

```
<ru-RU>
• Нижняя панель на iPhone — полупрозрачным «островом», со скруглением и полями; вернуть во всю ширину можно в настройках
</ru-RU>
<en-US>
• On iPhone the bottom bar floats as a translucent rounded island; switch back to full width in Settings
</en-US>
<de-DE>
• Auf dem iPhone schwebt die untere Leiste als durchscheinende, abgerundete Insel; volle Breite lässt sich in den Einstellungen wiederherstellen
</de-DE>
<fr-FR>
• Sur iPhone, la barre du bas flotte en îlot arrondi et translucide ; la pleine largeur se rétablit dans les réglages
</fr-FR>
```
