// Разделы над буквами в «Контактах» (1.10.3, замечание владельца 03.11.2026:
// «открепление и закрепление контактов не обновляется»): закреплённые и VIP
// — разными разделами, закреплённый VIP — только в «Закреплённых»; после
// «Открепить» VIP переходит в раздел «VIP».

import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/features/contacts/contact_prefs.dart';

typedef _C = ({String key, String email, String name});

({List<_C> pinned, List<_C> vip}) _split(List<_C> all, Set<String> pins, Set<String> vip) => splitTopContacts<_C>(
      all,
      key: (c) => c.key,
      email: (c) => c.email,
      name: (c) => c.name,
      pinKeys: pins,
      vipEmails: vip,
    );

void main() {
  final all = <_C>[
    (key: 'a|1', email: 'a.tikhonov@partnergas.example', name: 'Тихонов Андрей'),
    (key: 'a|2', email: 'r.gimaev@northlng.example', name: 'Гимаев Руслан'),
    (key: 'a|3', email: 'yu.agapov@northlng.example', name: 'Агапов Юрий'),
    (key: 'b|1', email: 'A.Tikhonov@partnergas.example', name: 'Тихонов (копия)'),
  ];

  test('закреплённый VIP — только в «Закреплённых»; остальные VIP — в «VIP»', () {
    final s = _split(all, {'a|1'}, {'a.tikhonov@partnergas.example', 'r.gimaev@northlng.example'});
    expect(s.pinned.map((c) => c.key), ['a|1']);
    // Копия того же адреса из другого ящика — тоже VIP (регистр не важен).
    expect(s.vip.map((c) => c.name), ['Гимаев Руслан', 'Тихонов (копия)']);
  });

  test('«Открепить» у VIP — контакт переходит в раздел «VIP»', () {
    final vip = {'a.tikhonov@partnergas.example'};
    final before = _split(all, {'a|1'}, vip);
    final after = _split(all, {}, vip);
    expect(before.pinned.map((c) => c.key), contains('a|1'));
    expect(after.pinned, isEmpty);
    expect(after.vip.map((c) => c.key), containsAll(['a|1', 'b|1']));
  });

  test('закреплённый не-VIP — в «Закреплённых»; по алфавиту', () {
    final s = _split(all, {'a|3', 'a|1'}, {});
    expect(s.pinned.map((c) => c.name), ['Агапов Юрий', 'Тихонов Андрей']);
    expect(s.vip, isEmpty);
  });
}
