// lib/services/security/sender_safety_service.dart
// Локальный антифишинг: анализ письма по данным EmailModel (без облака).
// SPF/DKIM/DMARC — по заголовку Authentication-Results, который поставил
// сервер получателя (IMAP — уже в списке писем, EWS — из заголовков письма;
// ActiveSync заголовков не отдаёт). Плюс эвристики из полей письма:
// внешний отправитель, спуфинг
// отображаемого имени, похожие/поддельные домены (punycode, кириллица в
// домене, близость к домену организации), опасные вложения, несовпадение
// видимого текста ссылки и её реального адреса, «первый контакт».

import 'package:mail_engine/mail_engine.dart' show isCyrillicDomain, readableAddress, readableDomain;
import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/security/html_sanitizer.dart';
import '../../core/security/link_opener.dart';
import '../../data/models/account_model.dart';
import '../../data/models/email_model.dart';
import '../../data/providers/database_provider.dart';
import '../mail/own_addresses.dart';
import 'bimi/bimi_rules.dart';

/// Уровень риска письма (для цвета баннера).
enum SafetyLevel { none, info, warning, danger }

/// Конкретный сигнал (UI сам мапит reason → локализованный текст).
enum SafetyReason {
  externalSender,     // отправитель вне домена организации
  firstContact,       // ранее переписки с этим адресом не было
  displayNameSpoof,   // отображаемое имя маскирует другой адрес/домен
  lookalikeDomain,    // домен похож на легитимный (punycode/кириллица/близость)
  dangerousAttachment,// исполняемое/опасное вложение
  linkMismatch,       // видимый текст ссылки не совпадает с реальным адресом
  authenticationFail, // SPF/DKIM/DMARC не прошли (из Authentication-Results)
  contactImpersonation, // имя как у контакта, а адрес другой (1.10.x)
  replyToMismatch,    // ответ уйдёт на адрес другой организации (1.10.x)
}

class SafetySignal {
  final SafetyReason reason;
  final SafetyLevel level;
  final String? detail; // напр. имя вложения или домен — подставляется в UI

  /// Второе значение для текста (1.5.10): у «имя похоже на адрес» — адрес,
  /// с которого письмо пришло на самом деле.
  final String? extra;
  const SafetySignal(this.reason, this.level, [this.detail, this.extra]);
}

class SenderSafetyReport {
  final List<SafetySignal> signals;
  const SenderSafetyReport(this.signals);

  bool get isEmpty => signals.isEmpty;

  SafetyLevel get level {
    var max = SafetyLevel.none;
    for (final s in signals) {
      if (s.level.index > max.index) max = s.level;
    }
    return max;
  }
}

final senderSafetyServiceProvider =
    Provider<SenderSafetyService>((ref) => SenderSafetyService(ref));

/// Контакты ящика для сравнения с отправителем.
typedef _ContactIndex = ({Set<String> domains, Map<String, List<({String name, Set<String> emails})>> names});

class SenderSafetyService {
  final Ref _ref;
  SenderSafetyService(this._ref);

  static const _dangerousExt = {
    'exe', 'scr', 'com', 'pif', 'bat', 'cmd', 'js', 'jse', 'vbs', 'vbe',
    'wsf', 'wsh', 'hta', 'jar', 'msi', 'ps1', 'reg', 'lnk', 'cpl', 'scf',
  };
  // Форматы, которые сами по себе не «опасны», но в письме от внешнего лица
  // требуют осторожности (макросы/скрипты внутри).
  static const _riskyDocExt = {'docm', 'xlsm', 'pptm', 'htm', 'html'};

  /// Последние проверки (1.5.9). Экран письма спрашивал проверку до трёх раз
  /// подряд (плашка безопасности, плашка отписки, карточка бронирования) —
  /// каждый раз заново: разбор ссылок всего HTML регулярным выражением на
  /// главном изоляте и запрос «первый контакт» в базу. Теперь одна проверка
  /// на письмо; ключ меняется, когда приходит то, от чего она зависит.
  final Map<String, Future<SenderSafetyReport>> _recent = {};
  static const _recentMax = 8;

  Future<SenderSafetyReport> analyze(AccountModel account, EmailModel email) {
    final key = '${account.id}|${account.isWork}|${email.id}|${email.from.email}'
        '|${email.bodyHtml?.length ?? email.bodyPlain?.length ?? 0}'
        '|${email.attachments.length}|${email.authResults?.length ?? 0}';
    final hit = _recent.remove(key);
    if (hit != null) return _recent[key] = hit;
    final f = _analyze(account, email);
    _recent[key] = f;
    if (_recent.length > _recentMax) _recent.remove(_recent.keys.first);
    f.catchError((Object _) {
      _recent.remove(key);
      return const SenderSafetyReport([]);
    });
    return f;
  }

  Future<SenderSafetyReport> _analyze(AccountModel account, EmailModel email) async {
    final signals = <SafetySignal>[];

    final fromDomain = _domainOf(email.from.email);
    // Домены организации — по всем адресам ящика (адрес входа, основной
    // адрес с сервера, алиасы): вход под «…@acmegrp.example» при ящике
    // «…@acmegroup.example» превращал всю почту коллег в «поддельный домен».
    final orgDomains = OwnAddresses.domains(account);
    final orgDomain = _domainOf(OwnAddresses.primary(account));
    bool ours(String d) => orgDomains.any((o) => d == o || d.endsWith('.$o'));

    // 1. Внешний отправитель — только для рабочего ящика. У личного (Gmail,
    // Яндекс…) «своего» домена организации нет: плашка висела на каждом письме.
    final isExternal = account.isWork && fromDomain.isNotEmpty && orgDomains.isNotEmpty && !ours(fromDomain);
    if (isExternal) {
      signals.add(const SafetySignal(SafetyReason.externalSender, SafetyLevel.info));
    }

    // 1b. Аутентификация отправителя из Authentication-Results (SPF/DKIM/DMARC).
    final authFail = authFailure(email.authResults, email.from.email);
    if (authFail != null) {
      signals.add(SafetySignal(SafetyReason.authenticationFail, SafetyLevel.danger, authFail));
    }

    // 2. Похожий/поддельный домен.
    // Сравнение с доменом ящика имеет смысл только для домена организации.
    // Свой домен (любой из доменов ящика) похожим на поддельный не бывает;
    // сравниваем с каждым доменом организации.
    String? lookalike;
    if (account.isWork && !ours(fromDomain)) {
      lookalike = _lookalikeReason(fromDomain, orgDomain);
      for (final o in orgDomains) {
        lookalike ??= _lookalikeReason(fromDomain, o);
      }
    }
    // 1.10.x (просьба владельца 01.11.2026): и у личных ящиков — домен в
    // punycode или с кириллицей, и домен, похожий на домен ваших контактов
    // или известного банка, магазина, госслужбы («sberbank-secure.ru»,
    // «paypa1.com»). Раньше похожие домены искались только у рабочего ящика
    // и только рядом с доменом организации.
    String? like;
    if (lookalike == null && fromDomain.isNotEmpty && !ours(fromDomain)) {
      if (foreignLetters(fromDomain)) {
        lookalike = fromDomain;
      } else {
        like = lookalikeOf(fromDomain, {...knownBrandDomains, ...(await _contactIndex(account.id)).domains});
        if (like != null) lookalike = fromDomain;
      }
    }
    if (lookalike != null) {
      signals.add(SafetySignal(SafetyReason.lookalikeDomain, SafetyLevel.danger, lookalike, like));
    }

    // 3. Спуфинг отображаемого имени: в display name «спрятан» другой адрес/домен,
    //    отличный от реального адреса отправителя.
    //    Коллеги (свой домен организации) не проверяются: имя служебного
    //    ящика задаёт своя служба, а подделку своего домена ловят SPF/DMARC
    //    (1.5.10: «1c.base.svc» — имя ящика 1С — давало «Признаки фишинга»).
    final internal = account.isWork && fromDomain.isNotEmpty && ours(fromDomain);
    //    Адрес в имени — признак фишинга; имя-сайт («Wildberries.ru» с
    //    адреса рассылки wb.ru) — бывает и у честных рассылок: «будьте
    //    внимательны», а не «признаки фишинга».
    final spoof = internal ? null : displayNameSpoof(email.from.displayName, email.from.email);
    if (spoof != null) {
      signals.add(SafetySignal(SafetyReason.displayNameSpoof, spoof.address ? SafetyLevel.danger : SafetyLevel.warning,
          spoof.found, email.from.email));
    }

    // 3b. Имя как у вашего контакта, а адрес чужой (подмена руководителя,
    //     коллеги, бухгалтерии — 1.10.x). Свой домен — не проверяем: там
    //     подделку ловят SPF/DMARC.
    if (!internal) {
      final imp = await _contactWithSameName(account.id, email.from.displayName, email.from.email);
      if (imp != null) {
        // Коллега с чужого адреса — признак фишинга; остальные — «будьте
        // внимательны»: тёзки и личные адреса знакомых бывают честными.
        final colleague = account.isWork && imp.domains.any(ours);
        signals.add(SafetySignal(SafetyReason.contactImpersonation,
            colleague ? SafetyLevel.danger : SafetyLevel.warning, imp.name, email.from.email));
      }
    }

    // 3c. Ответ уйдёт на адрес другой организации (Reply-To). У рассылок
    //     так бывает честно (ответы — в службу поддержки), поэтому только
    //     у писем без List-Unsubscribe.
    final rt = replyToElsewhere(email.from.email, [for (final a in email.replyTo) a.email],
        mailingList: (email.listUnsubscribe ?? '').isNotEmpty);
    if (rt != null) {
      signals.add(SafetySignal(SafetyReason.replyToMismatch, SafetyLevel.warning, rt));
    }

    // 4. Опасные вложения.
    for (final att in email.attachments) {
      final ext = _extOf(att.name);
      if (_dangerousExt.contains(ext) || _looksDoubleExt(att.name)) {
        signals.add(SafetySignal(SafetyReason.dangerousAttachment, SafetyLevel.danger, att.name));
      } else if (isExternal && _riskyDocExt.contains(ext)) {
        signals.add(SafetySignal(SafetyReason.dangerousAttachment, SafetyLevel.warning, att.name));
      }
    }

    // 5. Несовпадение ссылок (видимый текст vs href) в HTML-теле.
    final mismatch = linkMismatch(email.bodyHtml);
    if (mismatch != null) {
      signals.add(SafetySignal(SafetyReason.linkMismatch, SafetyLevel.warning, mismatch));
    }

    // 6. Первый контакт (только для внешних — от коллег плашка не нужна).
    if (isExternal && await _isFirstContact(account.id, email)) {
      signals.add(const SafetySignal(SafetyReason.firstContact, SafetyLevel.info));
    }

    return SenderSafetyReport(signals);
  }

  // ─────────────────────────── эвристики ───────────────────────────

  /// Домены известных служб, под которые чаще всего подделываются письма:
  /// банки, магазины, госслужбы, почта, доставка, платежи (1.10.x).
  static const knownBrandDomains = <String>{
    // Россия
    'sberbank.ru', 'sber.ru', 'tbank.ru', 'tinkoff.ru', 'vtb.ru', 'alfabank.ru', 'gazprombank.ru',
    'raiffeisen.ru', 'rshb.ru', 'pochtabank.ru', 'sovcombank.ru', 'open.ru', 'psbank.ru', 'mkb.ru',
    'gosuslugi.ru', 'nalog.gov.ru', 'nalog.ru', 'mos.ru', 'pfr.gov.ru', 'sfr.gov.ru', 'cbr.ru',
    'pochta.ru', 'cdek.ru', 'ozon.ru', 'wildberries.ru', 'wb.ru', 'avito.ru', 'yandex.ru', 'ya.ru',
    'mail.ru', 'vk.com', 'mts.ru', 'megafon.ru', 'beeline.ru', 'rt.ru', 'rzd.ru', 'aeroflot.ru',
    'kaspersky.ru', 'kaspersky.com', '1c.ru', 'hh.ru', 'dns-shop.ru', 'mvideo.ru',
    // Мир
    'google.com', 'gmail.com', 'apple.com', 'icloud.com', 'microsoft.com', 'outlook.com', 'live.com',
    'office.com', 'microsoftonline.com', 'paypal.com', 'amazon.com', 'ebay.com', 'aliexpress.com',
    'aliexpress.ru', 'facebook.com', 'instagram.com', 'whatsapp.com', 'telegram.org', 'linkedin.com',
    'netflix.com', 'spotify.com', 'dhl.com', 'fedex.com', 'ups.com', 'booking.com', 'airbnb.com',
    'binance.com', 'coinbase.com', 'docusign.com', 'docusign.net', 'dropbox.com', 'adobe.com',
    'github.com', 'zoom.us', 'steampowered.com', 'visa.com', 'mastercard.com', 'americanexpress.com',
    // Почтовые службы — и как цели подделки, и как честные домены с похожими
    // именами (ymail.com рядом с gmail.com, email.com, inbox.ru).
    'ymail.com', 'yahoo.com', 'hotmail.com', 'msn.com', 'aol.com', 'mail.com', 'email.com', 'gmx.com',
    'gmx.de', 'gmx.net', 'web.de', 'inbox.ru', 'list.ru', 'bk.ru', 'internet.ru', 'rambler.ru',
    'yandex.com', 'yandex.by', 'yandex.kz', 'yandex.ua', 'proton.me', 'protonmail.com', 'zoho.com',
    'me.com', 'mac.com', 'qq.com', '163.com', 'naver.com', 'googlemail.com',
  };

  /// Домен, на который [domain] похож, но им не является, или null.
  /// Сравниваются имена до зоны («sberbank» из sberbank.ru): одна опечатка
  /// или подмена похожих знаков (0→o, 1→l, rn→m, vv→w) при длине от 5
  /// знаков, или имя бренда с добавкой через дефис («paypal-secure.com»,
  /// «sberbank-online.ru»). Разные зоны одного имени (yandex.ru и
  /// yandex.by) — не подделка: так устроены честные службы.
  static String? lookalikeOf(String domain, Set<String> legit) {
    final d = readableDomain(domain.toLowerCase().trim().replaceAll(RegExp(r'\.$'), ''));
    if (d.isEmpty || legit.any((l) => readableDomain(l) == d)) return null;
    final own = _label(d);
    // «сбербанк-вход.рф» похож и на sberbank.ru.
    if (_cyrillic.hasMatch(own)) {
      final latin = _latin(own);
      final zone = d.substring(d.lastIndexOf('.'));
      final hit = lookalikeOf('$latin$zone', legit);
      if (hit != null) return hit;
    }
    final dl = own;
    if (dl.length < 4) return null;
    final dSkel = _skeleton(dl);
    for (final l in legit) {
      if (_sameOrg(d, readableDomain(l))) return null; // поддомен самой службы
    }
    // Известный домен в начале чужого: «bank.ru.вход.example». Отделение
    // службы в стране («google.com.ru») — честное.
    for (final l in legit) {
      final r = readableDomain(l);
      final at = '.$d'.indexOf('.$r.');
      if (at >= 0 && '.$d'.substring(at + r.length + 2).length > 2) return l;
    }
    for (final l in legit) {
      final ll = _label(readableDomain(l));
      if (ll.length < 4 || ll == dl) continue;
      final lSkel = _skeleton(ll);
      if (dSkel == lSkel) return l; // paypa1 → paypal, rnail → mail
      if (ll.length >= 5 && _lev(dl, ll) == 1) return l; // sberbamk → sberbank
      // Бренд с добавкой: «paypal-support», «secure-sberbank».
      if (ll.length >= 5 && (dl.startsWith('$ll-') || dl.endsWith('-$ll') || dl.contains('-$ll-'))) return l;
    }
    return null;
  }

  /// Имя домена без зоны: «online.sberbank.ru» → «sberbank»,
  /// «mail.example.co.uk» → «example».
  static String _label(String domain) {
    final p = domain.split('.');
    if (p.length < 2) return domain;
    const second = {'co', 'com', 'org', 'net', 'gov', 'ac', 'edu', 'msk', 'spb'};
    if (p.length >= 3 && second.contains(p[p.length - 2]) && p.last.length == 2) return p[p.length - 3];
    return p[p.length - 2];
  }

  /// «Скелет» имени: похожие знаки сведены к одному (1.10.x).
  static String _skeleton(String s) => s
      .replaceAll('rn', 'm')
      .replaceAll('vv', 'w')
      .replaceAll('0', 'o')
      .replaceAll('1', 'l')
      .replaceAll('3', 'e')
      .replaceAll('5', 's')
      .replaceAll('i', 'l');

  static int _lev(String a, String b) {
    final m = a.length, n = b.length;
    if ((m - n).abs() > 1) return 2;
    var prev = List<int>.generate(n + 1, (i) => i);
    var cur = List<int>.filled(n + 1, 0);
    for (var i = 1; i <= m; i++) {
      cur[0] = i;
      for (var j = 1; j <= n; j++) {
        final c = a[i - 1] == b[j - 1] ? 0 : 1;
        final x = cur[j - 1] + 1, y = prev[j] + 1, z = prev[j - 1] + c;
        cur[j] = x < y ? (x < z ? x : z) : (y < z ? y : z);
      }
      final tmp = prev;
      prev = cur;
      cur = tmp;
    }
    return prev[n];
  }

  /// Адрес из Reply-To другой организации, чем отправитель, или null.
  static String? replyToElsewhere(String from, List<String> replyTo, {bool mailingList = false}) {
    if (mailingList || replyTo.isEmpty) return null;
    final f = from.toLowerCase().trim();
    final fd = f.contains('@') ? f.substring(f.lastIndexOf('@') + 1) : '';
    if (fd.isEmpty) return null;
    for (final r in replyTo) {
      final a = r.toLowerCase().trim();
      if (!a.contains('@') || a == f) continue;
      final d = a.substring(a.lastIndexOf('@') + 1);
      if (!_sameOrg(d, fd)) return a;
    }
    return null;
  }

  /// Нормализованное имя для сравнения: без кавычек, регистра и лишних
  /// пробелов, «ё» как «е».
  static String normalizeName(String? s) => visibleText(s ?? '')
      .toLowerCase()
      .replaceAll(RegExp('["\'«»]'), '')
      .replaceAll('ё', 'е')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  /// Имя годится для сравнения с контактами: два слова или от 6 знаков, без
  /// адреса внутри (адрес в имени ловит [displayNameSpoof]).
  static bool comparableName(String n) =>
      !n.contains('@') && (n.contains(' ') ? n.length >= 5 : n.length >= 6);

  /// Текст без невидимых знаков (нулевая ширина, смена направления, мягкий
  /// перенос): в имени отправителя их нет, а сравнить имя они мешают.
  /// Полноширинные «＠» и «．» — как обычные.
  static String visibleText(String s) => s
      .replaceAll(_invisible, '')
      .replaceAll(RegExp('[\uFF20\uFE6B]'), '@')
      .replaceAll(RegExp('[\uFF0E\uFE52\uFF61\u2024]'), '.');

  static final _invisible = RegExp(
      '[\u00AD\u034F\u061C\u115F\u1160\u17B4\u17B5\u180B-\u180E\u200B-\u200F\u202A-\u202E\u2060-\u206F\uFE00-\uFE0F\uFEFF]');

  /// Ключ имени для поиска среди контактов: русские буквы, похожие на
  /// латинские, — латинскими, слова — по алфавиту («Иванов Пётр» и «Пётр
  /// Иванов» — один человек).
  @visibleForTesting
  static String nameKey(String? name) {
    const same = {
      'а': 'a', 'в': 'b', 'е': 'e', 'к': 'k', 'м': 'm', 'н': 'h', 'о': 'o', 'р': 'p', 'с': 'c', 'т': 't', //
      'у': 'y', 'х': 'x', 'і': 'i', 'ї': 'i', 'ј': 'j', 'ѕ': 's',
    };
    final words = [for (final c in normalizeName(name).split('')) same[c] ?? c].join().split(' ')..sort();
    return words.join(' ');
  }

  /// Контакты ящика для сравнения с отправителем: домены адресов и адреса
  /// по имени ([nameKey]). Собирается раз в 10 минут: в базе имя без учёта
  /// регистра не найти — её lower() знает только латиницу.
  final Map<String, ({DateTime at, Future<_ContactIndex> index})> _contactIndexCache = {};

  Future<_ContactIndex> _contactIndex(String accountId) {
    final hit = _contactIndexCache[accountId];
    if (hit != null && DateTime.now().difference(hit.at) < const Duration(minutes: 10)) return hit.index;
    final index = _readContacts(accountId);
    _contactIndexCache[accountId] = (at: DateTime.now(), index: index);
    return index;
  }

  Future<_ContactIndex> _readContacts(String accountId) async {
    final domains = <String>{};
    final names = <String, List<({String name, Set<String> emails})>>{};
    try {
      final db = _ref.read(databaseProvider);
      final c = db.contacts;
      final q = db.selectOnly(c)
        ..addColumns([c.displayName, c.email, c.additionalEmails])
        ..where(c.accountId.equals(accountId) | c.accountId.isNull())
        ..limit(20000);
      for (final r in await q.get()) {
        final emails = {
          (r.read(c.email) ?? '').toLowerCase().trim(),
          for (final a in (r.read(c.additionalEmails) ?? '').split(RegExp(r'[,;\s]+'))) a.toLowerCase().trim(),
        }..removeWhere((e) => !e.contains('@') || e.endsWith('@'));
        if (emails.isEmpty) continue;
        for (final e in emails) {
          domains.add(e.substring(e.lastIndexOf('@') + 1));
        }
        final name = r.read(c.displayName) ?? '';
        if (comparableName(normalizeName(name))) (names[nameKey(name)] ??= []).add((name: name, emails: emails));
      }
    } catch (_) {
      _contactIndexCache.remove(accountId);
    }
    return (domains: domains, names: names);
  }

  /// Контакт с тем же именем, что у отправителя, но без его адреса и не из
  /// его организации: имя (как в адресной книге) и домены его адресов; null —
  /// такого нет.
  Future<({String name, Set<String> domains})?> _contactWithSameName(
      String accountId, String? displayName, String fromEmail) async {
    if (!comparableName(normalizeName(displayName))) return null;
    final from = fromEmail.toLowerCase().trim();
    final fromDomain = _domainOf(from);
    // Банк или служба из списка известных пишет с нескольких своих доменов.
    if (fromDomain.isEmpty || knownBrandDomains.any((b) => fromDomain == b && !_mailHosts.contains(b))) return null;
    final same = (await _contactIndex(accountId)).names[nameKey(displayName)];
    if (same == null) return null;
    final domains = <String>{};
    for (final c in same) {
      if (c.emails.contains(from)) return null; // это он и есть
      for (final e in c.emails) {
        final d = _domainOf(e);
        // Новый адрес той же организации. Общая почтовая служба — не
        // организация: два ящика gmail.com — два разных человека.
        if (_sameOrg(d, fromDomain) && !_mailHosts.contains(fromDomain)) return null;
        domains.add(d);
      }
    }
    return (name: same.first.name, domains: domains);
  }

  /// Почтовые службы для всех желающих: общий домен — не одна организация.
  static const _mailHosts = {
    'gmail.com', 'googlemail.com', 'icloud.com', 'me.com', 'mac.com', 'outlook.com', 'live.com', 'hotmail.com',
    'msn.com', 'yahoo.com', 'ymail.com', 'aol.com', 'mail.com', 'email.com', 'gmx.com', 'gmx.de', 'gmx.net', 'web.de',
    'mail.ru', 'inbox.ru', 'list.ru', 'bk.ru', 'internet.ru', 'rambler.ru', 'yandex.ru', 'ya.ru', 'yandex.com',
    'yandex.by', 'yandex.kz', 'yandex.ua', 'proton.me', 'protonmail.com', 'zoho.com', 'qq.com', '163.com', 'naver.com',
  };

  /// Непройденные проверки отправителя («SPF, DMARC») или null — прошли либо
  /// сервер их не пишет. Если письмо подтверждено для домена отправителя
  /// ([senderAligned]), остальное — не признак подделки: пересланное письмо
  /// не проходит SPF, а вторая подпись DKIM бывает чужой (02.01.2027).
  @visibleForTesting
  static String? authFailure(String? authResults, String fromEmail) {
    if (authResults == null || authResults.trim().isEmpty) return null;
    final parts = authResultParts(authResults);
    if (senderAligned(parts, fromEmail)) return null;
    final failed = failedChecks(parts);
    return failed.isEmpty ? null : failed.join(', ');
  }

  /// Отправитель подтверждён сервером ящика [account] — для отписки в одно
  /// нажатие и карточек бронирования.
  static bool confirmed(AccountModel account, EmailModel email) => senderConfirmed(
        email.authResults,
        email.from.email,
        ownServers: ownMailServerDomains([
          (email: account.email, hosts: [account.imapServer, account.ewsUrl, account.exchangeServer, account.smtpServer]),
        ]),
      );

  String _domainOf(String email) {
    final at = email.lastIndexOf('@');
    return at >= 0 ? email.substring(at + 1).toLowerCase().trim() : '';
  }

  String _extOf(String name) {
    final dot = name.lastIndexOf('.');
    return dot >= 0 ? name.substring(dot + 1).toLowerCase().trim() : '';
  }

  bool _looksDoubleExt(String name) {
    // Напр. «отчёт.pdf.exe», «фото.jpg.scr».
    final parts = name.toLowerCase().split('.');
    if (parts.length < 3) return false;
    final last = parts.last;
    final prev = parts[parts.length - 2];
    const docLike = {'pdf', 'doc', 'docx', 'xls', 'xlsx', 'jpg', 'jpeg', 'png', 'txt'};
    return _dangerousExt.contains(last) && docLike.contains(prev);
  }

  /// Причина «похожего домена» или null. Ловит: буквы, которые
  /// могут изображать латиницу ([foreignLetters]), и близость к домену организации (Левенштейн ≤2, но ≠).
  String? _lookalikeReason(String fromDomain, String orgDomain) {
    if (fromDomain.isEmpty) return null;
    if (foreignLetters(fromDomain)) return fromDomain;
    if (orgDomain.isNotEmpty && fromDomain != orgDomain) {
      final d = _levenshtein(readableDomain(fromDomain), readableDomain(orgDomain));
      if (d > 0 && d <= 2) return fromDomain; // почти как у организации
    }
    // Смешение кириллицы и латиницы в адресной книге не проверяем здесь —
    // достаточно наличия кириллицы выше.
    return null;
  }

  /// Буквы домена могут изображать латиницу: «xn--…» или кириллица. Домен в
  /// кириллической зоне («почта.рф») — обычный адрес, а не подделка.
  static bool foreignLetters(String domain) =>
      (domain.contains('xn--') || RegExp(r'[^\x00-\x7F]').hasMatch(domain)) && !isCyrillicDomain(domain);

  static final _cyrillic = RegExp(r'[а-яё]', caseSensitive: false);

  /// Русское имя домена латиницей, как пишут бренды: «сбербанк» → «sberbank».
  static String _latin(String s) {
    const map = {
      'а': 'a', 'б': 'b', 'в': 'v', 'г': 'g', 'д': 'd', 'е': 'e', 'ё': 'e', 'ж': 'zh', 'з': 'z', 'и': 'i', //
      'й': 'y', 'к': 'k', 'л': 'l', 'м': 'm', 'н': 'n', 'о': 'o', 'п': 'p', 'р': 'r', 'с': 's', 'т': 't',
      'у': 'u', 'ф': 'f', 'х': 'h', 'ц': 'ts', 'ч': 'ch', 'ш': 'sh', 'щ': 'sch', 'ъ': '', 'ы': 'y', 'ь': '',
      'э': 'e', 'ю': 'yu', 'я': 'ya',
    };
    return [for (final c in s.split('')) map[c] ?? c].join();
  }

  /// В отображаемом имени «спрятан» адрес или домен другой организации:
  /// «support@bank.ru <x@evil.com>», «bank.ru <x@evil.com>». Возвращает
  /// найденный адрес или домен ([address] — найден именно адрес) или null.
  ///
  /// Не подделка (1.5.10):
  ///  · имя — это сам адрес отправителя или его часть до «@» («1c.base.svc»
  ///    у ящика 1c.base.svc@…: так подписываются служебные ящики);
  ///  · адрес в имени — того же домена, что и отправитель (старый адрес
  ///    коллеги, псевдоним);
  ///  · «домен» с несуществующей зоной («1c.base.svc», «v1.2.3»): зона —
  ///    из списка общих (com, net, org…) или двухбуквенная страны, или .рф.
  static ({String found, bool address})? displayNameSpoof(String? displayName, String realEmail) {
    if (displayName == null || displayName.trim().isEmpty) return null;
    final dn = visibleText(displayName).replaceAll(RegExp(r'\s*@\s*'), '@').toLowerCase().trim();
    final wire = realEmail.toLowerCase().trim();
    final real = readableAddress(wire);
    final at = real.lastIndexOf('@');
    final realLocal = at > 0 ? real.substring(0, at) : real;
    final realDomain = at > 0 ? real.substring(at + 1) : '';
    if (dn == real || dn == realLocal || dn == wire) return null;

    // Адрес в имени — другого домена.
    final emailInName = RegExp(r'[\wа-яё.+-]+@[\wа-яё.-]+\.(?:xn--[a-z0-9-]+|[a-zа-яё]{2,})').firstMatch(dn)?.group(0);
    if (emailInName != null) {
      if (emailInName == real || emailInName == wire) return null;
      final d = emailInName.substring(emailInName.lastIndexOf('@') + 1);
      if (realDomain.isNotEmpty && _sameOrg(readableDomain(d), realDomain)) return null;
      return (found: emailInName, address: true);
    }
    // Имя похоже на домен (сайт) другой организации.
    for (final m in RegExp(r'(?<![\wа-яё@.-])(?:[\wа-яё-]+\.)+([a-zа-яё]{2,})(?![\wа-яё.-])').allMatches(dn)) {
      final host = m.group(0)!;
      if (!_realTld(m.group(1)!)) continue;
      // Часть адреса отправителя («ivanov.petr» у ivanov.petr@…) — не домен.
      if (realLocal.contains(host)) continue;
      if (realDomain.isNotEmpty && _sameOrg(readableDomain(host), realDomain)) continue;
      return (found: host, address: false);
    }
    return null;
  }

  static const _gTlds = {
    'com', 'net', 'org', 'info', 'biz', 'edu', 'gov', 'mil', 'int', 'io', 'app', 'dev', 'online', 'site',
    'shop', 'store', 'xyz', 'top', 'club', 'pro', 'cloud', 'tech', 'email', 'link', 'live', 'mobi', 'name',
    'рф', 'рус', 'москва', 'дети', 'орг', 'сайт', 'онлайн',
  };

  static bool _realTld(String tld) =>
      _gTlds.contains(tld) || (tld.length == 2 && RegExp(r'^[a-z]{2}$').hasMatch(tld));

  /// Один домен организации: совпадает или один — поддомен другого, или
  /// одинаковы последние две части («mail.acmegroup.example» и «acmegroup.example»).
  static bool _sameOrg(String a, String b) {
    if (a == b || a.endsWith('.$b') || b.endsWith('.$a')) return true;
    String reg(String h) {
      final p = h.split('.');
      return p.length <= 2 ? h : p.sublist(p.length - 2).join('.');
    }
    return reg(a) == reg(b);
  }

  /// Пример несовпадающей ссылки: видимый текст — сайт, а ведёт она на
  /// другой. Сравнение — то же, что при нажатии на ссылку ([LinkOpener.check]).
  @visibleForTesting
  static String? linkMismatch(String? html) {
    if (html == null || html.isEmpty) return null;
    final re = RegExp(
        r'<a\b[^>]*?\bhref\s*=\s*(?:"([^"]*)"|' r"'([^']*)'" r'|([^\s>]+))[^>]*>(.*?)</a\s*>',
        caseSensitive: false, dotAll: true);
    for (final m in re.allMatches(html)) {
      final text = visibleText(HtmlSanitizer.decodeEntities((m.group(4) ?? '').replaceAll(RegExp(r'<[^>]*>'), ''))).trim();
      if (text.isEmpty || text.length > 300) continue;
      var href = HtmlSanitizer.decodeEntities(m.group(1) ?? m.group(2) ?? m.group(3) ?? '').replaceAll(RegExp(r'[\t\r\n]'), '').trim();
      if (href.startsWith('//')) href = 'https:$href';
      final c = LinkOpener.check(href, linkText: text);
      if (c == null || !c.textMismatch) continue;
      final shown = readableDomain(c.shownDomain!), host = readableDomain(c.uri.host.toLowerCase());
      // Тот же сайт под другим именем узла: «www.shop.ru» → «click.shop.ru».
      if (!_sameOrg(shown, host)) return '$shown → $host';
    }
    return null;
  }

  Future<bool> _isFirstContact(String accountId, EmailModel email) async {
    try {
      final db = _ref.read(databaseProvider);
      // Только id (1.5.9): раньше читалась вся строка письма — с телом,
      // которое с 1.5.5 хранится в базе и расшифровывается постранично.
      // Поиск — по индексу idx_emails_sender (account_id, from_email);
      // без него для действительно первого контакта просматривались все
      // письма ящика.
      final q = db.selectOnly(db.emails)
        ..addColumns([db.emails.id])
        ..where(db.emails.accountId.equals(accountId) &
            db.emails.fromEmail.equals(email.from.email) &
            db.emails.id.equals(email.id).not())
        ..limit(1);
      final rows = await q.get();
      return rows.isEmpty;
    } catch (_) {
      return false; // при ошибке не пугаем ложным «первым контактом»
    }
  }

  int _levenshtein(String a, String b) {
    final m = a.length, n = b.length;
    if (m == 0) return n;
    if (n == 0) return m;
    var prev = List<int>.generate(n + 1, (i) => i);
    var cur = List<int>.filled(n + 1, 0);
    for (var i = 1; i <= m; i++) {
      cur[0] = i;
      for (var j = 1; j <= n; j++) {
        final cost = a[i - 1] == b[j - 1] ? 0 : 1;
        cur[j] = [cur[j - 1] + 1, prev[j] + 1, prev[j - 1] + cost].reduce((x, y) => x < y ? x : y);
      }
      final tmp = prev; prev = cur; cur = tmp;
    }
    return prev[n];
  }
}
