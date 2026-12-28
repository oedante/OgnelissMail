// lib/features/compose/providers/templates_provider.dart
// Телефон для поля {телефон} и шаблоны писем. Хранятся в SharedPreferences
// (без миграции БД). Поля подставляет services/mail/template_text.dart.

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../data/providers/shared_prefs_provider.dart';

// ───────────────────────── Подпись ─────────────────────────

class SignatureSettings {
  final bool enabled;
  final String template; // может содержать плейсхолдеры
  final String phone; // источник для {телефон}
  const SignatureSettings({this.enabled = true, this.template = '', this.phone = ''});

  SignatureSettings copyWith({bool? enabled, String? template, String? phone}) => SignatureSettings(
        enabled: enabled ?? this.enabled,
        template: template ?? this.template,
        phone: phone ?? this.phone,
      );
}

class SignatureNotifier extends StateNotifier<SignatureSettings> {
  final SharedPreferences _p;
  SignatureNotifier(this._p) : super(_load(_p));

  static SignatureSettings _load(SharedPreferences p) => SignatureSettings(
        enabled: p.getBool('sig_enabled') ?? true,
        template: p.getString('sig_template') ?? '',
        phone: p.getString('sig_phone') ?? '',
      );

  Future<void> setTemplate(String t) async {
    state = state.copyWith(template: t);
    await _p.setString('sig_template', t);
  }

  Future<void> setPhone(String v) async {
    state = state.copyWith(phone: v);
    await _p.setString('sig_phone', v);
  }

  Future<void> setEnabled(bool v) async {
    state = state.copyWith(enabled: v);
    await _p.setBool('sig_enabled', v);
  }
}

final signatureProvider = StateNotifierProvider<SignatureNotifier, SignatureSettings>((ref) {
  return SignatureNotifier(ref.watch(sharedPrefsProvider));
});

// ───────────────────────── Шаблоны ответов ─────────────────────────

/// Готовые шаблоны (1.8.0+118, просьба владельца 27.10.2026): тексты — в
/// `assets/l10n`, на языке приложения. Добавляются один раз; их можно изменить
/// (становятся своими) и удалить.
///
/// Просьбы — для нового письма и пересылки: `<id>T` — название, `<id>B` — текст.
const requestTemplateIds = ['tmplFyi', 'tmplNote', 'tmplTakeOn', 'tmplApprove', 'tmplReview', 'tmplMeeting'];

/// Ответы — одной фразой, без названия (28.12.2026, замечание владельца:
/// «шаблоны дублируют друг друга»). Раньше такие фразы жили ещё в двух
/// списках: «Быстрые фразы» нового письма и «Быстрый ответ» под письмом.
const replyTemplateIds = [
  'templateAccepted', 'templateInProgress', 'templateApproved', 'tmplReceived', 'templateClarify', //
  'quickReply5', 'templateMeetingOk', 'templateCannotAttend',
];
const builtInTemplateIds = [...requestTemplateIds, ...replyTemplateIds];

@immutable
class ReplyTemplate {
  final String title;
  final String body;

  /// Готовый шаблон: id из [builtInTemplateIds], текст — из перевода.
  final String? builtIn;
  const ReplyTemplate({required this.title, required this.body, this.builtIn});

  /// Название и текст на языке приложения ([tr] — `l10n.tr`).
  ReplyTemplate resolve(String Function(String key) tr) {
    final id = builtIn;
    if (id == null) return this;
    return ReplyTemplate(
      title: isReply ? '' : tr('${id}T'),
      body: tr(id.startsWith('tmpl') ? '${id}B' : id),
      builtIn: id,
    );
  }

  /// Готовый ответ: в новом письме он ни к чему.
  bool get isReply => replyTemplateIds.contains(builtIn);

  /// Чем подписан в списке: ответ и свой шаблон без названия — самим текстом.
  String get label => title.trim().isEmpty ? body : title;

  Map<String, dynamic> toJson() => builtIn != null ? {'builtIn': builtIn} : {'title': title, 'body': body};
  factory ReplyTemplate.fromJson(Map<String, dynamic> j) {
    final b = j['builtIn']?.toString();
    if (b != null && builtInTemplateIds.contains(b)) return ReplyTemplate(title: '', body: '', builtIn: b);
    return ReplyTemplate(title: j['title']?.toString() ?? '', body: j['body']?.toString() ?? '');
  }
}

class TemplatesNotifier extends StateNotifier<List<ReplyTemplate>> {
  final SharedPreferences _p;
  static const _key = 'reply_templates_v1';
  static const _seededKey = 'reply_templates_builtin_v1';

  /// Ответы добавлены позже (28.12.2026) — своя отметка.
  static const _repliesKey = 'reply_templates_builtin_v2';
  TemplatesNotifier(this._p) : super(_load(_p)) {
    // Готовые шаблоны — один раз, после своих: удалённые не возвращаются.
    final requests = _p.getBool(_seededKey) != true;
    final replies = _p.getBool(_repliesKey) != true;
    if (!requests && !replies) return;
    final have = {for (final t in state) t.builtIn};
    state = [
      ...state,
      for (final id in [
        if (requests) ...requestTemplateIds,
        if (replies)
          // «Получил, отвечу позже» был и в первом списке: удалили — не вернётся.
          for (final id in replyTemplateIds)
            if (requests || id != 'tmplReceived') id,
      ])
        if (!have.contains(id)) ReplyTemplate(title: '', body: '', builtIn: id),
    ];
    unawaited(_persist().then((_) async {
      await _p.setBool(_seededKey, true);
      await _p.setBool(_repliesKey, true);
    }));
  }

  static List<ReplyTemplate> _load(SharedPreferences p) {
    final raw = p.getString(_key);
    if (raw == null || raw.isEmpty) return const [];
    try {
      final list = jsonDecode(raw) as List;
      return list.map((e) => ReplyTemplate.fromJson(e as Map<String, dynamic>)).toList();
    } catch (_) {
      return const [];
    }
  }

  Future<void> _persist() async =>
      _p.setString(_key, jsonEncode(state.map((t) => t.toJson()).toList()));

  Future<void> add(ReplyTemplate t) async {
    state = [...state, t];
    await _persist();
  }

  Future<void> removeAt(int i) async {
    if (i < 0 || i >= state.length) return;
    final copy = [...state]..removeAt(i);
    state = copy;
    await _persist();
  }

  Future<void> update(int i, ReplyTemplate t) async {
    if (i < 0 || i >= state.length) return;
    final copy = [...state];
    copy[i] = t;
    state = copy;
    await _persist();
  }
}

/// Шаблоны для письма, группами: свои, затем для ответа — ответы и просьбы,
/// для нового письма и пересылки — только просьбы. Одинаковый текст — один раз.
List<List<ReplyTemplate>> templateGroups(List<ReplyTemplate> all, String Function(String key) tr, {required bool reply}) {
  final seen = <String>{};
  final fresh = [
    // Свои — первыми: из одинаковых остаётся свой, с его названием.
    for (final t in [...all.where((t) => t.builtIn == null), ...all.where((t) => t.builtIn != null)])
      if (t.resolve(tr) case final r when r.body.trim().isNotEmpty && seen.add(_same(r.body))) r,
  ];
  return [
    [for (final t in fresh) if (t.builtIn == null) t],
    if (reply) [for (final t in fresh) if (t.isReply) t],
    [for (final t in fresh) if (t.builtIn != null && !t.isReply) t],
  ].where((g) => g.isNotEmpty).toList();
}

String _same(String s) => s.toLowerCase().replaceAll(RegExp(r'[\s.,!?;:]+'), ' ').trim();

final templatesProvider =
    StateNotifierProvider<TemplatesNotifier, List<ReplyTemplate>>((ref) {
  return TemplatesNotifier(ref.watch(sharedPrefsProvider));
});
