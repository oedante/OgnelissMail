// lib/services/mail/quick_reply_service.dart
// Быстрый ответ письмом без редактора (1.6.49): из уведомления и из строки
// «Ответить…» внизу письма (как поле ввода в Telegram). Письмо, а не «СМС»
// (09.10.2026): приветствие, текст отдельным абзацем, подпись ящика для
// ответов. Через очередь отправки: без связи ответ уйдёт позже, а не
// пропадёт. Цепочка — References исходного письма и его Message-ID.

import 'dart:convert' show HtmlEscape;
import 'dart:typed_data' show Uint8List;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../../core/logging/app_logger.dart';
import '../../core/utils/subject_prefix.dart';
import 'package:drift/drift.dart' show Value, BooleanExpressionOperators;

import '../../data/database/app_database.dart' show Email, EmailsCompanion;
import '../../data/models/account_model.dart';
import '../../data/models/email_model.dart';
import '../../data/providers/database_provider.dart';
import '../../features/mail/providers/mail_providers.dart' show emailModelFromRow;
import '../security/sender_safety_service.dart' show SenderSafetyService;
import 'draft_autosave_service.dart' show DraftData, draftAutosaveProvider;
import 'engine/mail_engine_service.dart' show mailEngineServiceProvider;
import 'offline_send_service.dart';
import 'reply_builder.dart';
import 'sent_placeholder.dart';
import 'signature_service.dart' show SignatureService;
import '../../core/utils/greeting_helper.dart';
import '../../l10n/strings_store.dart' show StringsStore;
import 'greeting_history.dart';
import 'greeting_mode.dart';
import 'mail_tags.dart';
import 'own_addresses.dart';
import '../../features/settings/providers/feature_flags_provider.dart' show FeatureFlags;
import 'compose_style_service.dart';

class QuickReplyService {
  QuickReplyService(this._ref);
  final Ref _ref;

  /// Отправить ответ. true — ушёл сразу, false — в очереди (нет сети).
  /// Ошибка — исключение.
  Future<bool> send({
    required AccountModel account,
    required List<EmailAddress> to,
    List<EmailAddress> cc = const [],
    required String subject,
    required String text,
    String? originalEmailId,
    /// Фото и файлы («+» в строке ответа, 2.2.0); текст тогда может быть пуст.
    List<({String name, String? contentType, Uint8List bytes})> attachments = const [],
    /// «Отменить отправку» (ревью 01.01.2027): столько письмо ждёт в
    /// «Исходящих», как из редактора. Ноль — сразу (уведомление).
    Duration undo = Duration.zero,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final db = _ref.read(databaseProvider);
    Email? parent;
    if (originalEmailId != null) {
      try {
        parent = await db.getEmailById(originalEmailId, accountId: account.id);
      } catch (_) {}
    }
    final html = await _html(account, to, parent, prefs, text);
    // Цепочка «References родителя + его Message-ID» (1.8.13), как у ответа
    // из редактора: с одним Message-ID родителя ответ в длинной переписке
    // уходил в отдельную беседу — и у нас, и у получателей.
    String? messageId;
    final mid = parent?.internetMessageId?.trim();
    if (mid != null && mid.contains('@')) {
      final refs = parent?.referencesStr?.trim() ?? '';
      messageId = refs.isEmpty ? mid : '$refs $mid';
    }
    final receipt = prefs.getBool(FeatureFlags.readReceiptsKey) ?? false;
    if (undo > Duration.zero) {
      await _ref.read(offlineSendProvider).scheduleUndoSend(
            accountId: account.id,
            fromEmail: account.email,
            to: to,
            cc: cc,
            subject: SubjectPrefix.reply(subject),
            bodyHtml: html,
            inReplyTo: messageId,
            attachments: attachments,
            requestReadReceipt: receipt,
            window: undo,
          );
      await _markReplied(account, parent?.id);
      AppLogger.info('Быстрый ответ — в «Исходящих», отправка через ${undo.inSeconds} с');
      return false;
    }
    final sent = await _ref.read(offlineSendProvider).sendOrQueue(
          accountId: account.id,
          to: to,
          cc: cc,
          subject: SubjectPrefix.reply(subject),
          bodyHtml: html,
          inReplyTo: messageId,
          attachments: attachments,
          // Уведомление о прочтении — как задано для всех писем (2.2.0).
          requestReadReceipt: receipt,
          // Свою временную строку в беседе ставит сам — с набранным текстом.
          showInConversation: false,
        );
    AppLogger.info('${sent ? 'Быстрый ответ отправлен' : 'Быстрый ответ — в очереди (нет сети)'}'
        '${attachments.isEmpty ? '' : ', вложений: ${attachments.length}'}');
    if (sent) {
      await _showInConversation(account, originalEmailId,
          to: to,
          cc: cc,
          subject: SubjectPrefix.reply(subject),
          html: html,
          text: text.trim(),
          hasAttachments: attachments.isNotEmpty);
    }
    return sent;
  }

  /// Кому уйдёт ответ на письмо [emailId], если отвечают не с его экрана
  /// (уведомление): по письму из базы, как у строки «Ответить…». null —
  /// письма в базе нет.
  ///
  /// [ask] — «Ответить на» ведёт в другую организацию: экран письма об этом
  /// предупреждает, из шторки предупредить нельзя — без человека не
  /// отправлять.
  Future<({List<EmailAddress> to, String subject, bool ask})?> target(AccountModel account, String emailId) async {
    final row = await _ref.read(databaseProvider).getEmailById(emailId, accountId: account.id);
    if (row == null) return null;
    var e = emailModelFromRow(row);
    // EWS отдаёт «Кому» и «Ответить на» только с полным письмом — как в
    // редакторе, спрашиваем недолго; не вышло — ответ отправителю.
    if (e.to.isEmpty && (account.usesEws || account.isExchange)) {
      try {
        final full = await _ref
            .read(mailEngineServiceProvider)
            .fetchEmailDetailEws(account, emailId)
            .timeout(const Duration(seconds: 4));
        if (full != null) e = e.copyWith(to: full.to, replyTo: full.replyTo.isEmpty ? e.replyTo : full.replyTo);
      } catch (err) {
        AppLogger.warning('Ответ из уведомления: письмо не дочитано: $err');
      }
    }
    final to = [
      for (final a in ReplyBuilder.forEmail(e, account, all: false).to)
        if (a.email.trim().isNotEmpty) a,
    ];
    final ask = !OwnAddresses.isMine(account, e.from.email) &&
        SenderSafetyService.replyToElsewhere(e.from.email, [for (final a in e.replyTo) a.email],
                mailingList: (e.listUnsubscribe ?? '').isNotEmpty) !=
            null;
    return (to: to, subject: e.subject, ask: ask);
  }

  /// Ответ, который отправить нельзя, — черновиком при исходном письме, в
  /// том же виде, в каком он ушёл бы. true — записан.
  Future<bool> keepAsDraft({
    required AccountModel account,
    required List<EmailAddress> to,
    required String subject,
    required String text,
    required String originalEmailId,
  }) async {
    String body;
    try {
      final parent = await _ref.read(databaseProvider).getEmailById(originalEmailId, accountId: account.id);
      body = await _html(account, to, parent, await SharedPreferences.getInstance(), text);
    } catch (e) {
      // Главное — набранное; приветствие и подпись добавит человек.
      AppLogger.warning('Черновик ответа: без приветствия и подписи — $e');
      body = '<div>${const HtmlEscape().convert(text.trim()).replaceAll('\n', '<br>')}</div>';
    }
    return _ref.read(draftAutosaveProvider).saveStandalone(DraftData(
          id: 'draft-${const Uuid().v4()}',
          accountId: account.id,
          to: [
            for (final a in to) {'email': a.email, if ((a.displayName ?? '').isNotEmpty) 'name': a.displayName!},
          ],
          subject: SubjectPrefix.reply(subject),
          body: body,
          replyToId: originalEmailId,
          parentAccountId: account.id,
          savedAt: DateTime.now(),
        ));
  }

  /// Письмо ответа: приветствие, набранное, подпись ящика — в стиле писем.
  Future<String> _html(
      AccountModel account, List<EmailAddress> to, Email? parent, SharedPreferences prefs, String text) async {
    final db = _ref.read(databaseProvider);
    final greeting = await _greeting(account, to, parent, prefs);
    final signature = await SignatureService.replySignatureHtml(db, prefs, account) ??
        const HtmlEscape().convert(account.displayName);
    final body = const HtmlEscape().convert(text.trim()).replaceAll('\n', '<br>');
    // Шрифт и размер — стиль писем ящика, как в редакторе (27.12.2026: ответ
    // уходил без шрифта, и у получателя был не тот, что в новых письмах).
    final style = ComposeStylesNotifier.styleFor(_ref.read(composeStylesProvider), account.id);
    final content = '${greeting.isEmpty ? '' : '<div>${const HtmlEscape().convert(greeting)}</div><div><br></div>'}'
        '${body.isEmpty ? '' : '<div>$body</div><div><br></div>'}'
        '<div>$signature</div>';
    return '<html><body>${style.wrap(content)}</body></html>';
  }

  /// Ответ — сразу в беседе (1.7.1, замечание владельца 20.10.2026: «не
  /// засчитывается — надо перезаходить в переписку»): копия в «Отправленных»
  /// приходит с сервера через несколько секунд, а до тех пор — временная
  /// строка «qr_…» в «Отправленных» с беседой исходного письма. Её убирает
  /// SentPlaceholder.dropReplaced, когда пришла серверная копия.
  /// Исходное письмо — «Отвечено».
  Future<void> _showInConversation(AccountModel account, String? originalEmailId,
      {required List<EmailAddress> to,
      required List<EmailAddress> cc,
      required String subject,
      required String html,
      required String text,
      bool hasAttachments = false}) async {
    try {
      final db = _ref.read(databaseProvider);
      final orig = originalEmailId == null ? null : await db.getEmailById(originalEmailId, accountId: account.id);
      await _markReplied(account, orig?.id);
      await SentPlaceholder.insert(db, account,
          conversationId: orig?.conversationId,
          to: to,
          cc: cc,
          subject: subject,
          html: html,
          text: text,
          hasAttachments: hasAttachments);
    } catch (e) {
      AppLogger.debug('Быстрый ответ в беседе: $e');
    }
  }

  /// Исходное письмо — «Отвечено» (значок в списке).
  Future<void> _markReplied(AccountModel account, String? emailId) async {
    if (emailId == null) return;
    final db = _ref.read(databaseProvider);
    await (db.update(db.emails)..where((e) => e.id.equals(emailId) & e.accountId.equals(account.id)))
        .write(const EmailsCompanion(isReplied: Value(true)));
  }

  /// Приветствие быстрого ответа — как в редакторе письма (1.7.3): по
  /// настройке ящика (нет, «Добрый день!», «Добрый день, Имя Отчество,»),
  /// в переписке, где вы уже писали, — короткое «Имя Отчество,»; на языке
  /// приложения или адресата. '' — без приветствия.
  Future<String> _greeting(AccountModel account, List<EmailAddress> to, Email? parent, SharedPreferences prefs) async {
    final mode = _ref.read(greetingModeProvider.notifier).of(account.id);
    if (mode == GreetingMode.off) return '';
    GreetingSet build() => GreetingHelper.variants(
          names: [for (final a in to) a.displayName ?? ''],
          emails: [for (final a in to) a.email],
          appLang: SignatureService.appLanguage(prefs),
          ownDomains: OwnAddresses.domains(account),
          now: DateTime.now(),
        );
    var set = build();
    if (!StringsStore.isLoaded(set.lang)) {
      await StringsStore.ensure(set.lang);
      set = build();
    }
    if (mode == GreetingMode.hello) return set.hello;
    // Своё приветствие ящика (18.11.2026) — с полями {…}.
    final custom = mode == GreetingMode.custom ? _ref.read(customGreetingsProvider).forAccount(account.id) : null;
    if (custom != null) {
      return MailTags.apply(
          custom.text,
          MailTagValues(
            sender: MailTags.sender(displayName: account.displayName, email: account.email),
            recipient: MailTags.recipient(
              names: [for (final a in to) a.displayName ?? ''],
              emails: [for (final a in to) a.email],
              lang: set.lang,
              ownDomains: OwnAddresses.domains(account),
            ),
            lang: set.lang,
          ),
          cleanup: true);
    }
    final wrote = parent != null && await GreetingHistory.wroteBefore(_ref.read(databaseProvider), account, parent);
    return set.text(wrote ? GreetingVariant.short : GreetingVariant.full);
  }
}

final quickReplyServiceProvider = Provider<QuickReplyService>((ref) => QuickReplyService(ref));
