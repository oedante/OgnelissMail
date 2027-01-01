# Тестовые образцы S/MIME

Сделаны OpenSSL 3 для `test/unit/smime_test.dart`. Ключ и сертификат —
только для тестов (самоподписанный «Ivan Ivanov <ivanov@corp.test>»),
пароль .p12 — `secret`.

- `aes.p12` — PBES2 + AES-256-CBC (OpenSSL 3 по умолчанию);
- `expired.p12` — срок сертификата истёк 01.01.2025;
- `legacy.p12` — PBE-SHA1-3DES (как старые экспорты Windows);
- `signed.eml` — multipart/signed, SHA-256;
- `encrypted*.eml` — enveloped-data: AES-256, 3DES, AES-128 с RSA-OAEP.

Сертификаты собеседника «peer@corp.test» для `test/unit/smime_trust_test.dart`
(самоподписанные, без закрытых ключей):

- `peer.der` — первый; `peer_renewed.der` — тот же ключ, срок позже;
- `peer_new_key.der` — другой ключ, выпущен позже;
- `peer_older_key.der` — другой ключ, выпущен раньше.

`ca/` — тестовый удостоверяющий центр «Corp Root» → «Corp Mail CA» для
`test/unit/smime_org_ca_test.dart`, сделан `tool/dev/smime_test_ca.py`.
Ключей центров здесь нет; `.p12` — сертификаты собеседника, пароль `secret`.
