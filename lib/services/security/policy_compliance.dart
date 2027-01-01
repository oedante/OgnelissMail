// lib/services/security/policy_compliance.dart
// Выполняет ли устройство политику Exchange. Чистая логика без платформы —
// покрыта тестами (test/unit/policy_compliance_test.dart).
//
// Android 10+ не сообщает длину и состав PIN — только уровень сложности
// блокировки экрана (low/medium/high). Поэтому требования политики
// переводятся в минимальный уровень с запасом в сторону строгости: при
// «длина не меньше 5–7» нужен уровень high (PIN от 8 цифр или пароль
// от 6 символов) — medium гарантирует только 4.

import 'device_security_service.dart';
import 'eas_policy_store.dart';

int _rank(LockComplexity c) => switch (c) {
      LockComplexity.none => 0,
      LockComplexity.low => 1,
      LockComplexity.medium => 2,
      LockComplexity.high => 3,
      LockComplexity.unknown => -1,
    };

/// Минимальная сложность блокировки экрана, которая выполняет [p].
LockComplexity requiredLockComplexity(StoredEasPolicy p) {
  if (!p.pinRequired) return LockComplexity.none;
  if (p.minPasswordLength > 4) return LockComplexity.high;
  if (p.alphanumericRequired || !p.allowSimplePassword) return LockComplexity.medium;
  return LockComplexity.low;
}

class PolicyCompliance {
  /// Устройство можно проверить (Android) и политика что-то от него требует.
  final bool applies;
  final LockComplexity required;
  final bool screenLockOk;
  final bool encryptionOk;

  /// Политика задаёт тайм-аут блокировки, а администратор устройства,
  /// который мог бы его применить, не включён.
  final bool adminWanted;

  const PolicyCompliance({
    required this.applies,
    required this.required,
    required this.screenLockOk,
    required this.encryptionOk,
    required this.adminWanted,
  });

  /// Почту показывать нельзя, пока требование не выполнено.
  bool get blocking => applies && (!screenLockOk || !encryptionOk);

  /// Длина из политики (5–7) строже, чем уровень medium, но мягче high.
  static bool lengthRoundedUp(StoredEasPolicy p) =>
      p.pinRequired && p.minPasswordLength > 4 && p.minPasswordLength < 8;
}

PolicyCompliance evaluatePolicy(StoredEasPolicy p, DeviceSecurityStatus s) {
  final need = requiredLockComplexity(p);
  final applies = s.supported && p.hasDeviceRequirements;

  bool lockOk;
  if (need == LockComplexity.none) {
    lockOk = true;
  } else if (s.complexity == LockComplexity.unknown) {
    // Android 7–9 или устройство не разблокировано после перезагрузки:
    // уровень не узнать, проверяем хотя бы наличие блокировки.
    lockOk = s.deviceSecure;
  } else {
    lockOk = _rank(s.complexity) >= _rank(need);
  }

  final encOk = !p.requireEncryption ||
      switch (s.encryption) {
        StorageEncryption.active || StorageEncryption.activating => true,
        // Ключ по умолчанию: блокировки экрана нет (её потребует проверка
        // выше) либо это Android 7–9 с полным шифрованием без «безопасного
        // запуска» — при установленной блокировке это принимаем.
        StorageEncryption.defaultKey => s.deviceSecure,
        StorageEncryption.inactive => false,
        // Устройство не умеет шифровать / не удалось узнать — не блокируем
        // почту без возможности что-то исправить.
        StorageEncryption.unsupported || StorageEncryption.unknown => true,
      };

  return PolicyCompliance(
    applies: applies,
    required: need,
    screenLockOk: lockOk,
    encryptionOk: encOk,
    adminWanted: applies && p.maxInactivitySeconds > 0 && !s.adminActive,
  );
}

/// Выполнено ли отдельное требование. [unverifiable] — приложение не может ни
/// установить это, ни проверить: решает администратор или MDM.
enum DemandState { met, notMet, unverifiable }

/// Каждое требование политики по отдельности — для экрана ящика, отчёта в
/// консоль MDM и журнала поддержки. Почту закрывает [evaluatePolicy]; здесь —
/// честный ответ, что именно известно. Имена — ключи отчёта, по-английски.
Map<String, DemandState> policyDemands(StoredEasPolicy p, DeviceSecurityStatus s) {
  final none = s.supported && (!s.deviceSecure || s.complexity == LockComplexity.none);
  // Символов в блокировке — не меньше (0 — неизвестно): «высокий» уровень
  // допускает пароль из шести, «средний» — из четырёх.
  final chars = !s.supported
      ? 0
      : switch (s.complexity) {
          LockComplexity.high => 6,
          LockComplexity.medium => 4,
          _ => 0,
        };
  DemandState lock(DemandState whenSet) => none ? DemandState.notMet : whenSet;
  return {
    if (p.pinRequired) ...{
      // Не Android: блокировку устройства не узнать, почту закрывает PIN
      // приложения.
      'screen_lock': lock(s.supported ? DemandState.met : DemandState.unverifiable),
      if (p.minPasswordLength > 0)
        'password_length': lock(p.minPasswordLength <= chars
            ? DemandState.met
            : p.minPasswordLength > 4 && s.complexity == LockComplexity.medium
                ? DemandState.notMet
                : DemandState.unverifiable),
      if (!p.allowSimplePassword)
        'no_simple_pin': lock(chars > 0
            ? DemandState.met
            : s.complexity == LockComplexity.low
                ? DemandState.notMet
                : DemandState.unverifiable),
      if (p.alphanumericRequired) 'letters': lock(DemandState.unverifiable),
      // Стирание после неудачных попыток задаёт только владелец устройства.
      if (p.maxFailedAttempts > 0) 'max_failed_attempts': DemandState.unverifiable,
    },
    if (p.maxInactivitySeconds > 0) 'idle_lock': s.adminActive ? DemandState.met : DemandState.unverifiable,
    if (p.requireEncryption)
      'encryption': switch (s.encryption) {
        StorageEncryption.active || StorageEncryption.activating => DemandState.met,
        StorageEncryption.defaultKey => s.deviceSecure ? DemandState.met : DemandState.notMet,
        StorageEncryption.inactive => DemandState.notMet,
        StorageEncryption.unsupported || StorageEncryption.unknown => DemandState.unverifiable,
      },
    // Выполняет само приложение: другим письмо из ящика не уйдёт.
    if (p.signMail) 'signed_mail': DemandState.met,
    if (p.encryptMail) 'encrypted_mail': DemandState.met,
  };
}
