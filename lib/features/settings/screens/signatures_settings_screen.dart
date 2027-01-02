// lib/features/settings/screens/signatures_settings_screen.dart
// Управление подписями: список, создание, редактирование, удаление,
// выбор подписи по умолчанию, автовставка.

import 'dart:async';
import 'package:material_ui/material_ui.dart';
import '../../../widgets/ui/action_sheet.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/theme/app_theme.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../services/mail/signature_service.dart';
import '../../../services/mail/compose_style_service.dart';
import '../providers/settings_provider.dart';
import '../../../l10n/app_localizations.dart';
import '../../compose/widgets/mail_editor.dart';
import '../../../services/mail/signature_import_service.dart';
import '../../mail/providers/mail_providers.dart' show accountsProvider, settingsBoxProvider;
import '../../../services/accounts/account_labels.dart';
import '../widgets/box_gate.dart' show BoxHeader, boxTitle;
import '../../../widgets/common/app_sheet.dart';
import '../../../services/mail/greeting_mode.dart';
import '../../../core/utils/greeting_helper.dart';
import '../../../widgets/common/text_scale_cap.dart';
import '../../../widgets/common/inline_notice.dart' show showInlineNotice;
import '../../../widgets/ui/app_menu_button.dart';
import '../../../services/mail/mail_tags.dart';
import '../../../data/models/account_model.dart';
import '../widgets/mail_tag_chips.dart';
import '../../../widgets/ui/unsaved_guard.dart';
import '../../../widgets/ui/confirm_dialog.dart';
import '../../../widgets/ui/empty_state.dart';
import '../../../widgets/ui/settings_group.dart';
import '../../../core/utils/text_safe.dart' show cutSafe;
import '../../../widgets/common/glass_surface.dart';

class SignaturesSettingsScreen extends ConsumerWidget {
  const SignaturesSettingsScreen({super.key, this.accountId});

  /// Аккаунт, для которого открыт экран (из экрана аккаунта); null — активный.
  final String? accountId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final all = ref.watch(signaturesProvider);
    final choices = ref.watch(signatureChoicesProvider);
    final settings = ref.watch(settingsProvider);
    final account = ref.watch(settingsBoxProvider(accountId));
    // Подписи аккаунта: общие и его собственные (раньше — все подряд).
    final signatures = account == null
        ? all
        : SignatureChoicesNotifier.forAccount(all, account.id);

    String choiceLabel(bool reply) {
      if (account == null) return '';
      final s = SignatureChoicesNotifier.resolve(all, choices, account.id, reply: reply);
      return s?.name ?? l10n.tr('noSignature');
    }

    final greeting = account == null
        ? GreetingMode.off
        : ref.watch(greetingModeProvider)[account.id] ?? GreetingMode.helloName;

    // Звёздочка — у подписи, которая вставится в новое письмо.
    final inUse = account == null
        ? signatures.where((s) => s.isDefault).firstOrNull?.id
        : SignatureChoicesNotifier.resolve(all, choices, account.id, reply: false)?.id;

    return Scaffold(
      appBar: TextScaleCapBar(child: AppBar(title: BarTitle(l10n.tr('signatures')))),
      floatingActionButton: AppFab(
        tooltip: l10n.tr('sigCreate'),
        onPressed: () => _editSignature(context, ref, null),
        icon: const Icon(AppIcons.add),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(Space.m, Space.s, Space.m, 88),
        children: [
          if (account != null) ...[
            BoxHeader(account: account, where: (a) => !a.isOnlineArchive),
            // Чей выбор меняется — написано прямо над ним (02.01.2027):
            // «Вставлять подпись» действует на все ящики и стоит отдельно.
            SettingsSectionTitle(l10n.tr('boxOwnSection')),
            SettingsGroup(children: [
              SettingsItem(
                key: const ValueKey('sig_for_new'),
                icon: AppIcons.edit,
                title: l10n.tr('signatureForNew'),
                value: choiceLabel(false),
                onTap: () => _pickChoice(context, ref, account.id, signatures, reply: false),
              ),
              SettingsItem(
                key: const ValueKey('sig_for_reply'),
                icon: AppIcons.reply,
                title: l10n.tr('signatureForReplies'),
                value: choiceLabel(true),
                onTap: () => _pickChoice(context, ref, account.id, signatures, reply: true),
              ),
              // Приветствие в начале письма — своё для ящика.
              SettingsItem(
                key: const ValueKey('sig_greeting'),
                icon: AppIcons.waving_hand,
                title: l10n.tr('greetingSetting'),
                subtitle: _greetingLabel(l10n, greeting,
                    custom: ref.watch(customGreetingsProvider).forAccount(account.id), account: account),
                onTap: () => _pickGreeting(context, ref, account),
              ),
            ]),
            _MailSample(
              from: account.email,
              greeting: greeting == GreetingMode.off
                  ? ''
                  : _greetingLabel(l10n, greeting,
                      custom: ref.watch(customGreetingsProvider).forAccount(account.id), account: account),
              signature: (reply) => !settings.autoInsertSignature
                  ? ''
                  : _sampleGreeting(
                      l10n,
                      SignatureChoicesNotifier.resolve(all, choices, account.id, reply: reply)?.plainContent ?? '',
                      account),
            ),
          ],
          SettingsSectionTitle(l10n.tr('signatures')),
          if (signatures.isEmpty)
            EmptyState(icon: AppIcons.draw, title: l10n.tr('noSignatures'))
          else
            SettingsGroup(children: [
              ...signatures.map((sig) => ListTile(
                leading: Icon(sig.id == inUse ? AppIcons.star : AppIcons.draw,
                    color: sig.id == inUse ? AppColors.brandAmber : null),
                title: Text(sig.name),
                subtitle: Text(_sampleGreeting(l10n, sig.plainContent, account),
                    maxLines: 2, overflow: TextOverflow.ellipsis),
                onTap: () => unawaited(_openSignature(context, ref, sig)),
                trailing: AppMenuButton<String>(
                  onSelected: (action) {
                    if (action == 'default') {
                      ref.read(signaturesProvider.notifier).setDefault(sig.id);
                      // Звёздочка — у той, что вставится: явный выбор ящика
                      // («Подпись для новых писем») меняем на неё же.
                      if (account != null) {
                        ref.read(signatureChoicesProvider.notifier).set(account.id, reply: false, signatureId: sig.id);
                      }
                    } else if (action == 'delete') {
                      final n = ref.read(signaturesProvider.notifier);
                      unawaited(confirmDestructive(context, title: l10n.tr('deleteNamedQ').replaceAll('{name}', sig.name))
                          .then((ok) => ok ? n.deleteSignature(sig.id) : null));
                    }
                  },
                  itemBuilder: (_) => [
                    AppMenuEntry(value: 'default', icon: AppIcons.star, label: l10n.tr('makeDefault')),
                    AppMenuEntry(value: 'delete', icon: AppIcons.delete, label: l10n.tr('delete'), destructive: true),
                  ],
                ),
              )),
            ]),
          if (account != null) ...[
            SettingsSectionTitle(l10n.tr('customGreeting')),
            SettingsGroup(children: [
            // Свои приветствия с полями {…} (18.11.2026) — общие для ящиков.
            for (final g in ref.watch(customGreetingsProvider).items)
              ListTile(
                contentPadding: const EdgeInsetsDirectional.only(start: 56, end: 8),
                title: Text(_sampleGreeting(l10n, g.text, account), maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Text(g.text, maxLines: 1, overflow: TextOverflow.ellipsis),
                onTap: () => _editGreeting(context, ref, account, g),
                trailing: AppMenuButton<String>(
                  onSelected: (action) {
                    final n = ref.read(customGreetingsProvider.notifier);
                    switch (action) {
                      case 'up':
                        n.move(g.id, -1);
                      case 'down':
                        n.move(g.id, 1);
                      case 'delete':
                        unawaited(confirmDestructive(context,
                                title: l10n.tr('deleteNamedQ').replaceAll('{name}', _sampleGreeting(l10n, g.text, account)))
                            .then((ok) => ok ? n.remove(g.id) : null));
                    }
                  },
                  // Порядок своих приветствий — в выборе по умолчанию и в
                  // меню письма тот же (21.11.2026).
                  itemBuilder: (_) {
                    final items = ref.read(customGreetingsProvider).items;
                    final i = items.indexWhere((x) => x.id == g.id);
                    return [
                      if (i > 0) AppMenuEntry(value: 'up', icon: AppIcons.arrow_upward, label: l10n.tr('moveUp')),
                      if (i >= 0 && i < items.length - 1)
                        AppMenuEntry(value: 'down', icon: AppIcons.arrow_downward, label: l10n.tr('moveDown')),
                      AppMenuEntry(value: 'delete', icon: AppIcons.delete, label: l10n.tr('delete'), destructive: true),
                    ];
                  },
                ),
              ),
            ListTile(
              contentPadding: const EdgeInsetsDirectional.only(start: 56, end: 16),
              title: Text(l10n.tr('customGreetingAdd')),
              trailing: const Icon(AppIcons.add),
              onTap: () => _editGreeting(context, ref, account, null),
            ),
            ]),
          ],
          SettingsSectionTitle(l10n.tr('boxAllSection')),
          SettingsGroup(children: [
            SettingsSwitchItem(
              key: const ValueKey('sig_auto'),
              icon: AppIcons.draw,
              title: l10n.tr('autoSignature'),
              subtitle: l10n.tr('sigAutoHint'),
              value: settings.autoInsertSignature,
              onChanged: (v) => ref.read(settingsProvider.notifier).setAutoInsertSignature(v),
            ),
          ]),
        ],
      ),
    );
  }

  /// Образцы — из тех же шаблонов, что вставляются в письмо (на языке
  /// приложения): «Добрый день!», «Добрый день, Имя Отчество,».
  static String _greetingLabel(AppLocalizations l10n, GreetingMode m,
          {CustomGreeting? custom, AccountModel? account}) =>
      switch (m) {
        GreetingMode.off => l10n.tr('greetingOff'),
        GreetingMode.hello => GreetingHelper.sample(l10n.localeCode, withName: false),
        GreetingMode.helloName => GreetingHelper.sample(l10n.localeCode),
        GreetingMode.custom => custom == null
            ? GreetingHelper.sample(l10n.localeCode)
            : _sampleGreeting(l10n, custom.text, account),
      };

  /// Своё приветствие [text] на образце адресата («Иван Петрович») и с
  /// вашими полями из ящика [account].
  static String _sampleGreeting(AppLocalizations l10n, String text, AccountModel? account) {
    final lang = l10n.localeCode;
    return MailTags.apply(
        text,
        MailTagValues(
          sender: account == null
              ? const {}
              : MailTags.sender(displayName: account.displayName, email: account.email),
          recipient: MailTags.sampleRecipient(lang),
          lang: lang,
        ),
        cleanup: true);
  }

  /// Приветствие: нет / «Добрый день!» / «Добрый день, Имя Отчество,» /
  /// свои приветствия / добавить своё.
  Future<void> _pickGreeting(BuildContext context, WidgetRef ref, AccountModel account) async {
    final l10n = AppLocalizations.of(context);
    final current = ref.read(greetingModeProvider.notifier).of(account.id);
    final custom = ref.read(customGreetingsProvider);
    final currentCustom = current == GreetingMode.custom ? custom.forAccount(account.id) : null;
    // Карточкой (1.8.8), как меню «⋮»; текущее — с галочкой. Свои — «c:<id>».
    final picked = await showChoiceSheet<String>(
      context,
      title: l10n.tr('greetingSetting'),
      subtitle: l10n.tr('greetingSettingDesc'),
      selected: currentCustom != null ? 'c:${currentCustom.id}' : current.name,
      entries: [
        for (final m in const [GreetingMode.off, GreetingMode.hello, GreetingMode.helloName])
          AppMenuEntry(value: m.name, label: _greetingLabel(l10n, m)),
        for (final g in custom.items)
          AppMenuEntry(value: 'c:${g.id}', label: _sampleGreeting(l10n, g.text, account), subtitle: g.text),
        AppMenuEntry(value: 'add', icon: AppIcons.add, label: l10n.tr('customGreetingAdd')),
      ],
    );
    if (picked == null || !context.mounted) return;
    final modes = ref.read(greetingModeProvider.notifier);
    if (picked == 'add') {
      await _editGreeting(context, ref, account, null);
      return;
    }
    if (picked.startsWith('c:')) {
      await ref.read(customGreetingsProvider.notifier).choose(account.id, picked.substring(2));
      await modes.set(account.id, GreetingMode.custom);
      return;
    }
    final mode = GreetingMode.values.where((m) => m.name == picked).firstOrNull;
    if (mode != null) await modes.set(account.id, mode);
  }

  /// Конструктор своего приветствия: текст с полями {…}, кнопки полей,
  /// образец. Новое приветствие сразу становится приветствием ящика.
  Future<void> _editGreeting(BuildContext context, WidgetRef ref, AccountModel? account, CustomGreeting? existing) {
    final l10n = AppLocalizations.of(context);
    final text = TextEditingController(text: existing?.text ?? '');
    return showAppSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => UnsavedGuard(
        isDirty: () => text.text != (existing?.text ?? ''),
        listenable: text,
        child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.of(ctx).viewInsets.bottom,
          left: Space.l, right: Space.l,
        ),
        child: SingleChildScrollView(
          child: StatefulBuilder(
            builder: (ctx, setLocal) {
              final sample = _sampleGreeting(l10n, text.text, account);
              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(l10n.tr('customGreeting'), style: Theme.of(ctx).textTheme.titleMedium),
                  const SizedBox(height: Space.m),
                  TextField(
                    controller: text,
                    autofocus: existing == null,
                    // До трёх строк (21.11.2026): «Доброе утро» и дата —
                    // разными строками.
                    maxLines: 4,
                    minLines: 2,
                    keyboardType: TextInputType.multiline,
                    onChanged: (_) => setLocal(() {}),
                    decoration: InputDecoration(
                      hintText: l10n.tr('customGreetingHint'),
                    ),
                  ),
                  const SizedBox(height: Space.s),
                  // Образец: как приветствие будет выглядеть в письме.
                  if (sample.isNotEmpty)
                    Text('${l10n.tr('customGreetingSample')}:\n$sample',
                        style: Theme.of(ctx).textTheme.bodySmall),
                  const SizedBox(height: Space.m),
                  MailTagChips(
                    tags: MailTags.forGreeting,
                    newLine: true,
                    onInsert: (t) {
                      insertAtCursor(text, t);
                      setLocal(() {});
                    },
                  ),
                  const SizedBox(height: Space.l),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () => Navigator.pop(ctx),
                          child: Text(l10n.tr('cancel')),
                        ),
                      ),
                      const SizedBox(width: Space.m),
                      Expanded(
                        child: FilledButton(
                          onPressed: () async {
                            final t = text.text.trim();
                            if (t.isEmpty) return;
                            final notifier = ref.read(customGreetingsProvider.notifier);
                            if (existing == null) {
                              final g = await notifier.add(t);
                              // Новое — сразу приветствие ящика.
                              if (account != null) {
                                await notifier.choose(account.id, g.id);
                                await ref.read(greetingModeProvider.notifier).set(account.id, GreetingMode.custom);
                              }
                            } else {
                              await notifier.update(existing.id, t);
                            }
                            if (ctx.mounted) Navigator.pop(ctx);
                          },
                          child: Text(l10n.tr('save')),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: Space.l),
                ],
              );
            },
          ),
        ),
      ),
      ),
    );
  }

  /// Выбор подписи для новых писем или для ответов и пересылки.
  void _pickChoice(BuildContext context, WidgetRef ref, String accId,
      List<SignatureModel> signatures, {required bool reply}) {
    final l10n = AppLocalizations.of(context);
    final current = SignatureChoicesNotifier.resolve(
        ref.read(signaturesProvider), ref.read(signatureChoicesProvider), accId,
        reply: reply);
    // Карточкой (1.8.8), как меню «⋮»; текущая — с галочкой ('' — без подписи).
    unawaited(showChoiceSheet<String>(
      context,
      title: l10n.tr(reply ? 'signatureForReplies' : 'signatureForNew'),
      selected: current?.id ?? '',
      entries: [
        AppMenuEntry(value: '', label: l10n.tr('noSignature')),
        for (final s in signatures)
          AppMenuEntry(
            value: s.id,
            label: s.name,
            icon: AppIcons.draw,
            subtitle: () {
              final t = s.plainContent.replaceAll('\n', ' ').trim();
              return t.length > 60 ? '${t.substring(0, 60)}…' : t;
            }(),
          ),
      ],
    ).then((id) {
      if (id != null) ref.read(signatureChoicesProvider.notifier).set(accId, reply: reply, signatureId: id);
    }));
  }

  /// Ящики, в письма которых сейчас вставляется [sig].
  List<AccountModel> _usedBy(WidgetRef ref, SignatureModel sig) {
    final all = ref.read(signaturesProvider), choices = ref.read(signatureChoicesProvider);
    bool uses(AccountModel a, bool reply) =>
        SignatureChoicesNotifier.resolve(all, choices, a.id, reply: reply)?.id == sig.id;
    return [
      for (final a in ref.read(accountsProvider))
        if (uses(a, false) || uses(a, true)) a,
    ];
  }

  /// Подпись вставляют и другие ящики — до правки сказать какие и
  /// предложить копию: иначе меняли подпись «рабочего», а менялась и у
  /// «личного».
  Future<void> _openSignature(BuildContext context, WidgetRef ref, SignatureModel sig) async {
    final boxes = _usedBy(ref, sig);
    final id = ref.read(settingsBoxProvider(accountId))?.id;
    if (id == null || !boxes.any((a) => a.id != id)) return _editSignature(context, ref, sig);
    final l10n = AppLocalizations.of(context);
    final labels = ref.read(accountLabelsProvider);
    final copy = await showActionSheet<bool>(
      context,
      title: l10n.tr('sigSharedTitle'),
      subtitle: '${l10n.tr('sigSharedBody')}\n${boxes.map((a) => '${boxTitle(a, labels)} · ${a.email}').join('\n')}',
      items: [
        ActionSheetItem(icon: AppIcons.content_copy, label: l10n.tr('sigSharedCopy'), value: true),
        ActionSheetItem(icon: AppIcons.edit, label: l10n.tr('sigSharedEdit'), value: false),
      ],
    );
    if (copy != null && context.mounted) _editSignature(context, ref, sig, copy: copy);
  }

  /// [copy] — сохранить новой подписью этого ящика: там, где вставлялась
  /// [existing], теперь копия.
  void _editSignature(BuildContext context, WidgetRef ref, SignatureModel? existing, {bool copy = false}) {
    final l10n = AppLocalizations.of(context);
    final nameController = TextEditingController(text: existing?.name ?? '');
    final plainController = TextEditingController(text: existing?.plainContent ?? '');
    final htmlController = MailEditorController();
    final useHtml = mailEditorSupported;
    // Редактор не загрузился — переходим на простое поле.
    var editorFailed = false;
    // В редакторе подпись выглядит так же, как в письме (08.12.2026): текст
    // — шрифтом и размером писем ящика, чужое оформление (шрифт и размер из
    // Outlook или Gmail) убрано. Иначе размер, поставленный поверх чужого,
    // при вставке в письмо пропадал.
    final initialHtml = SignatureService.normalizeFont(existing?.htmlContent ?? '');
    String? lastHtml = existing == null ? null : initialHtml;
    // Правка в редакторе. Окно из запаса само присылает HTML сразу после
    // подстановки подписи — в счёт идёт то, что после касания текста.
    final htmlTouched = ValueNotifier(false);
    var editorFocused = false;
    final emptyText = ValueNotifier(false);
    final bodyStyle = ComposeStylesNotifier.styleFor(
            ref.read(composeStylesProvider), ref.read(settingsBoxProvider(accountId))?.id)
        .css;

    unawaited(showAppSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => UnsavedGuard(
        isDirty: () =>
            htmlTouched.value ||
            nameController.text != (existing?.name ?? '') ||
            plainController.text != (existing?.plainContent ?? ''),
        listenable: Listenable.merge([nameController, plainController, htmlTouched]),
        child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.of(ctx).viewInsets.bottom,
          left: Space.l, right: Space.l,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameController,
                decoration: InputDecoration(labelText: l10n.tr('signatureName')),
              ),
              const SizedBox(height: Space.m),
              // Редактор подписи: HugeRTE (таблицы, форматирование) или простое поле.
              if (useHtml)
                StatefulBuilder(
                  builder: (context, setLocal) => editorFailed
                      ? TextField(
                          controller: plainController,
                          maxLines: 6,
                          decoration: InputDecoration(
                            labelText: l10n.tr('signatureText'),
                            alignLabelWithHint: true,
                          ),
                        )
                      : MailEditor(
                          controller: htmlController,
                          initialHtml: initialHtml,
                          bodyStyle: bodyStyle,
                          placeholder: l10n.tr('signatureText'),
                          height: 320,
                          onChanged: (h) {
                            lastHtml = h;
                            if (editorFocused) htmlTouched.value = true;
                          },
                          onFocus: () => editorFocused = true,
                          onPickImage: pickInlineImage,
                          onFailed: () => setLocal(() => editorFailed = true),
                        ),
                )
              else
                TextField(
                  controller: plainController,
                  maxLines: 6,
                  decoration: InputDecoration(
                    labelText: l10n.tr('signatureText'),
                    alignLabelWithHint: true,
                  ),
                ),
              ValueListenableBuilder<bool>(
                valueListenable: emptyText,
                builder: (ctx, empty, _) => empty
                    ? Padding(
                        padding: const EdgeInsets.only(top: Space.xs),
                        child: Text(l10n.tr('sigTextEmpty'),
                            style: Theme.of(ctx).textTheme.bodySmall?.copyWith(color: AppColors.errorText(ctx))),
                      )
                    : const SizedBox.shrink(),
              ),
              const SizedBox(height: Space.m),
              // Поля {…} подписи (18.11.2026): вставляются в место курсора.
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: MailTagChips(
                  tags: MailTags.forSignature,
                  onInsert: (t) {
                    if (useHtml && !editorFailed) {
                      unawaited(htmlController.insertHtml(t));
                      htmlTouched.value = true;
                    } else {
                      insertAtCursor(plainController, t);
                    }
                  },
                ),
              ),
              const SizedBox(height: Space.m),
              // Импорт подписи из почтового ящика (Gmail/Exchange/эвристика по «Отправленным»).
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  icon: const Icon(AppIcons.cloud_download, size: 18),
                  label: Text(l10n.tr('importFromMailbox')),
                  onPressed: () async {
                    final account = ref.read(settingsBoxProvider(accountId));
                    if (account == null) return;
                    // Текст уже есть — импорт его заменит: спрашиваем.
                    final has = useHtml && !editorFailed
                        ? (lastHtml ?? '').replaceAll(RegExp(r'<[^>]*>|&nbsp;'), '').trim().isNotEmpty
                        : plainController.text.trim().isNotEmpty;
                    if (has &&
                        !await confirmDestructive(ctx,
                            title: l10n.tr('oofReplaceTitle'), action: l10n.tr('replaceAction'))) {
                      return;
                    }
                    showInlineNotice(l10n.tr('importingSignature'));
                    final imported =
                        await ref.read(signatureImportServiceProvider).importSignature(account);
                    if (!ctx.mounted) return;
                    if (imported == null) {
                      showInlineNotice(l10n.tr('signatureNotFound'));
                    } else {
                      if (useHtml && !editorFailed) {
                        final html = SignatureService.normalizeFont(imported.html);
                        unawaited(htmlController.setHtml(html));
                        lastHtml = html;
                        htmlTouched.value = true;
                      } else {
                        plainController.text = imported.plain;
                      }
                      if (nameController.text.trim().isEmpty) {
                        nameController.text = account.email;
                      }
                      showInlineNotice(l10n.tr('signatureImported'));
                    }
                  },
                ),
              ),
              const SizedBox(height: Space.l),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: Text(l10n.tr('cancel')),
                    ),
                  ),
                  const SizedBox(width: Space.m),
                  Expanded(
                    child: FilledButton(
                      onPressed: () async {
                        var name = nameController.text.trim();
                        String html;
                        String plain;
                        if (useHtml && !editorFailed) {
                          html = await htmlController.getHtml() ?? lastHtml ?? '';
                          plain = html
                              .replaceAll(RegExp(r'<br\s*/?>'), '\n')
                              .replaceAll(RegExp(r'<[^>]*>'), '')
                              .trim();
                        } else {
                          plain = plainController.text.trim();
                          html = '<div>${plain.replaceAll('\n', '<br>')}</div>';
                        }
                        // Без названия — по первой строке текста; без текста
                        // сохранять нечего: говорим об этом, а не молчим.
                        final bare = plain.replaceAll('&nbsp;', ' ').trim();
                        if (bare.isEmpty && !html.contains('<img')) {
                          emptyText.value = true;
                          return;
                        }
                        if (name.isEmpty) {
                          final first = bare.split('\n').firstWhere((l) => l.trim().isNotEmpty, orElse: () => l10n.tr('signature')).trim();
                          name = first.length > 40 ? '${cutSafe(first, 40)}…' : first;
                        }
                        final notifier = ref.read(signaturesProvider.notifier);
                        if (existing == null || copy) {
                          // Создана на экране аккаунта — подпись этого аккаунта.
                          final id = 'sig_${DateTime.now().millisecondsSinceEpoch}';
                          final box = accountId;
                          final choices = ref.read(signatureChoicesProvider.notifier);
                          final all = ref.read(signaturesProvider), chosen = ref.read(signatureChoicesProvider);
                          final replaced = [
                            if (copy && box != null)
                              for (final reply in const [false, true])
                                if (SignatureChoicesNotifier.resolve(all, chosen, box, reply: reply)?.id == existing!.id) reply,
                          ];
                          unawaited(notifier.addSignature(SignatureModel(
                            id: id,
                            name: name,
                            htmlContent: html,
                            plainContent: plain,
                            accountId: box,
                          )));
                          for (final reply in replaced) {
                            await choices.set(box!, reply: reply, signatureId: id);
                          }
                        } else {
                          unawaited(notifier.updateSignature(existing.copyWith(
                            name: name,
                            plainContent: plain,
                            htmlContent: html,
                          )));
                        }
                        if (ctx.mounted) Navigator.pop(ctx);
                      },
                      child: Text(l10n.tr('save')),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: Space.l),
            ],
          ),
        ),
      ),
      ),
    ));
  }
}

/// «Пример письма»: от кого, приветствие, текст и подпись — для нового
/// письма или ответа. Только показ: ничего не отправляется.
class _MailSample extends StatefulWidget {
  const _MailSample({required this.from, required this.greeting, required this.signature});

  final String from;
  final String greeting;
  final String Function(bool reply) signature;

  @override
  State<_MailSample> createState() => _MailSampleState();
}

class _MailSampleState extends State<_MailSample> {
  bool _reply = false;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodyMedium?.copyWith(color: AppColors.mutedText(context));
    final sign = widget.signature(_reply).trim();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SettingsSectionTitle(l10n.tr('sigSample')),
      SettingsGroup(children: [
        Padding(
          padding: const EdgeInsets.all(Space.l),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Wrap(spacing: Space.s, runSpacing: Space.xs, children: [
              for (final reply in const [false, true])
                ChoiceChip(
                  key: ValueKey('sig_sample_${reply ? 'reply' : 'new'}'),
                  label: Text(l10n.tr(reply ? 'sigSampleReply' : 'sigSampleNew')),
                  selected: _reply == reply,
                  onSelected: (_) => setState(() => _reply = reply),
                ),
            ]),
            const SizedBox(height: Space.m),
            Text(widget.from, style: muted),
            const Divider(height: Space.xl),
            if (widget.greeting.isNotEmpty) ...[
              Text(widget.greeting, style: theme.textTheme.bodyLarge),
              const SizedBox(height: Space.s),
            ],
            Text(l10n.tr('sigSampleText'), style: theme.textTheme.bodyLarge),
            if (sign.isNotEmpty) ...[
              const SizedBox(height: Space.l),
              Text(sign, key: const ValueKey('sig_sample_text'), style: muted),
            ],
          ]),
        ),
      ]),
    ]);
  }
}
