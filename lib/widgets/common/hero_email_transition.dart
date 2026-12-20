// lib/widgets/common/hero_email_transition.dart
// Портрет человека в ленте, шапке письма, контактах. Полёт портрета из
// ленты в письмо (Hero) — только с «Анимацией открытия письма», которой с
// 07.11.2026 нет (Appearance.openAnimation всегда false). «Анимации
// интерфейса» в «Экспериментальном» (05.12.2026) портрет не трогают —
// решение владельца: «без перелетающего аватара, как раньше».

import '../../core/utils/text_safe.dart';
import 'package:material_ui/material_ui.dart';
import '../../core/utils/avatar_colors.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/appearance.dart' show AppearanceLook;
import '../../features/settings/providers/module_settings_provider.dart' show moduleSettingsProvider;
import '../../services/contacts/mail_contacts_service.dart' show mailContactsServiceProvider;
import 'bimi_avatar.dart';
import 'mail_open_motion.dart' show mailAvatarShuttle;
import 'person_photo.dart';

/// Обёртка для Hero-анимации аватарки. Есть фото (контакт, аккаунт) —
/// показывается оно, нет — буква на цветном круге.
class HeroEmailAvatar extends ConsumerWidget {
  final String emailId;
  final String initial;
  final Color color;
  final double radius;
  /// Адрес человека: по нему ищется фото в контактах.
  final String? email;
  /// Фото задано явно (например, у аккаунта).
  final String? photo;
  /// Authentication-Results письма: при dmarc=pass вместо буквы — логотип
  /// отправителя BIMI (1.9.x). null — только фото или буква.
  final String? authResults;

  /// Ящик и папка письма (2.6.1): в «Спаме» иконок организаций нет.
  final ({String account, String folder})? folder;

  /// false — без Hero. В split-view (Windows, планшет) список и карточка
  /// письма в одном маршруте: два Hero с одним тегом роняют перерисовку
  /// («multiple heroes share the same tag»).
  final bool hero;

  /// Портрет строки ленты и шапки письма: летит при открытии письма, если
  /// включена «Анимация открытия письма» (1.9.x). Остальные портреты
  /// (контакты, меню, беседа) не летают — у них ярлыки могут совпасть.
  final bool openHero;

  const HeroEmailAvatar({
    super.key,
    required this.emailId,
    required this.initial,
    required this.color,
    this.radius = 24,
    this.hero = true,
    this.openHero = false,
    this.email,
    this.photo,
    this.authResults,
    this.folder,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    String? src = photo;
    // Второе фото того же адреса — на случай, если первое не загрузится.
    String? alt;
    if (email != null && email!.isNotEmpty) {
      final photos = ref.watch(personPhotosProvider);
      final mapped = photos.value?[email!.toLowerCase()];
      if (src == null) {
        src = mapped;
      } else if (mapped != src) {
        alt = mapped;
      }
      // Фото нет — спросить в адресной книге организации, как это делает
      // вкладка «Контакты» (1.6.32). Раньше лента ждала фонового прохода
      // (20 человек за синхронизацию, по частоте переписки), и у редких
      // собеседников фото появлялись только после захода в «Контакты»
      // (замечание 18.10.2026). Адрес — не чаще раза за запуск, «нет фото» —
      // раз в неделю; только когда карта фото уже загружена из базы.
      if (src == null &&
          photos.hasValue &&
          email!.contains('@') &&
          ref.read(moduleSettingsProvider).showContactPhotos) {
        ref.read(mailContactsServiceProvider).requestPhoto(email!);
      }
    }
    final image = photoImage(src);
    // Фото — в рамке (PhotoRing): светлые портреты сливались с белым фоном,
    // тёмные — с тёмным (замечания 07.10 и 10.10.2026). Пока фото грузится
    // или если не загрузилось — другое фото того же адреса или буквы
    // (замечание владельца 19.12.2026: у контакта со звёздочкой вместо
    // фото был пустой цветной круг — ссылка на фото из другой записи не
    // открывалась, а рабочее фото было в карте адресов).
    final Widget avatar;
    if (image != null) {
      final mono = _monogram(context);
      final second = photoImage(alt);
      final ring = radius >= 14 ? 1.5 : 1.0;
      avatar = _PhotoCircle(
        image: image,
        radius: radius,
        color: color,
        ring: ring,
        fallback: second == null
            ? mono
            : _PhotoCircle(image: second, radius: radius, color: color, ring: ring, fallback: mono),
      );
    } else {
      avatar = authResults != null && email != null
          ? BimiAvatar(
              email: email!, authResults: authResults, folder: folder, radius: radius, fallback: _monogram(context))
          : _monogram(context);
    }
    if (hero && openHero && AppearanceLook.of(context).openAnimation) {
      return Hero(tag: 'avatar_$emailId', flightShuttleBuilder: mailAvatarShuttle, child: avatar);
    }
    return avatar;
  }

  /// Кружок с буквой: с 1.8.0 светлый, буква — оттенком человека
  /// (avatarTones); в высоком контрасте — насыщенный с белой буквой.
  Widget _monogram(BuildContext context) {
    final tones = avatarTones(context, color);
    return CircleAvatar(
      radius: radius,
      backgroundColor: tones.fill,
      child: Text(
        // Половинка эмодзи без пары роняла отрисовку — страховка.
        fixUtf16(initial),
        style: TextStyle(
          color: tones.letter,
          fontSize: radius * 0.75,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  /// Цвет аватарки по email — общая палитра (core/utils/avatar_colors.dart).
  static Color colorForEmail(String email) => Color(avatarColorValue(email));
}

/// Круглое фото. Пока картинка не готова или не открылась — [fallback]
/// (буквы или второе фото), а не пустой цветной круг.
class _PhotoCircle extends StatelessWidget {
  final ImageProvider image;
  final double radius;
  final Color color;
  final double ring;
  final Widget fallback;
  const _PhotoCircle(
      {required this.image, required this.radius, required this.color, required this.ring, required this.fallback});

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: radius * 2,
      child: Image(
        image: image,
        fit: BoxFit.cover,
        gaplessPlayback: true,
        excludeFromSemantics: true,
        frameBuilder: (context, child, frame, sync) => frame == null && !sync
            ? fallback
            : PhotoRing(
                width: ring,
                child: ClipOval(child: DecoratedBox(decoration: BoxDecoration(color: color), child: child)),
              ),
        errorBuilder: (context, error, stack) => fallback,
      ),
    );
  }
}
