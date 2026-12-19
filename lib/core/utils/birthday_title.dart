/// День рождения по названию события. Календари Exchange и Outlook пишут
/// «День рождения …» / «… birthday», люди сами — часто «ДР …».
///
/// Значок торта в сетке месяца, подпись «День рождения» в виджетах при
/// PIN-коде (замечание владельца 19.12.2026: день рождения в виджете
/// назывался «Встреча»).
final _birthday = RegExp(
  r'день рождени|birthday|geburtstag|anniversaire|^\s*(?:др|д\.\s?р\.)(?!\p{L})',
  caseSensitive: false,
  unicode: true,
);

bool looksLikeBirthday(String title) => _birthday.hasMatch(title);
