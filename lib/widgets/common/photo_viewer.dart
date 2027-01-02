// lib/widgets/common/photo_viewer.dart
// Фото человека на весь экран (1.6.49, как фото профиля в Telegram):
// нажатие на фото в карточке человека. Пальцами — приблизить, касание или
// «Назад» — закрыть. Фото — в исходном размере (в списках оно уменьшено до
// 288 точек, см. photoImage).

import 'dart:convert';

import 'package:flutter/foundation.dart' show Uint8List;

import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_icons.dart';
import '../../core/theme/tokens.dart';
import '../../l10n/app_localizations.dart';
import 'image_actions.dart';
import 'inline_notice.dart' show showInlineError, showInlineNotice;
import '../../core/utils/motion.dart';
import '../ui/motion_widgets.dart';

/// Картинка без уменьшения: data URI или https-ссылка.
ImageProvider? fullPhotoImage(String? photo) {
  if (photo == null || photo.isEmpty) return null;
  if (photo.startsWith('data:')) {
    final comma = photo.indexOf(',');
    if (comma <= 0) return null;
    try {
      final bytes = base64.decode(photo.substring(comma + 1));
      return bytes.isEmpty ? null : MemoryImage(bytes);
    } catch (_) {
      return null;
    }
  }
  if (photo.startsWith('https://')) return NetworkImage(photo);
  if (photo.startsWith('http://')) return NetworkImage('https://${photo.substring(7)}');
  return null;
}

/// Не декодировать картинку больше [maxSide] точек по длинной стороне
/// (08.11.2026, чёрный экран на Huawei: падение графики при передаче
/// картинки в видеопамять). Фото 50 Мп (8160×6120) в полном размере —
/// ~200 МБ памяти видеокарты, 108 Мп — ~430 МБ; 4096 точек — до 64 МБ и всё
/// ещё чётко при увеличении пальцами. Меньшие картинки — как есть.
ImageProvider limitDecode(ImageProvider image, {int maxSide = 4096}) => image is ResizeImage
    ? image
    : ResizeImage(image, width: maxSide, height: maxSide, policy: ResizeImagePolicy.fit);

Future<void> showPhotoViewer(BuildContext context, {required String photo, String? title}) {
  final image = fullPhotoImage(photo);
  if (image == null) return Future.value();
  return showImageViewer(context, image, title: title);
}

/// Картинка на весь экран (1.8.12: картинка в письме — по нажатию, «иногда
/// они мелкие»): пальцами — приблизить до ×6, касание или «Назад» — закрыть.
/// [bytes] — данные картинки для «Копировать», «Сохранить», «Поделиться»
/// (кнопки — только когда задано); [name] — имя файла, если известно.
Future<void> showImageViewer(BuildContext context, ImageProvider image,
    {String? title, Future<Uint8List?> Function()? bytes, String? name}) {
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: MaterialLocalizations.of(context).closeButtonLabel,
    barrierColor: Colors.black.withValues(alpha: 0.92),
    transitionDuration: Motion.ms(context, Motion.sheet),
    pageBuilder: (ctx, _, _) => _PhotoView(image: image, title: title, bytes: bytes, name: name),
    transitionBuilder: (ctx, anim, _, child) => FadeTransition(
      opacity: CurvedAnimation(parent: anim, curve: Motion.enter),
      child: ScaleTransition(
        scale: Tween(begin: 0.92, end: 1.0).animate(CurvedAnimation(parent: anim, curve: Motion.enter)),
        child: child,
      ),
    ),
  );
}

class _PhotoView extends StatefulWidget {
  final ImageProvider image;
  final String? title;
  final Future<Uint8List?> Function()? bytes;
  final String? name;
  const _PhotoView({required this.image, this.title, this.bytes, this.name});

  @override
  State<_PhotoView> createState() => _PhotoViewState();
}

class _PhotoViewState extends State<_PhotoView> {
  /// Поворот при просмотре (07.11.2026): четверти оборота по часовой;
  /// «Сохранить» и «Поделиться» отдают исходную картинку.
  int _turns = 0;

  ImageProvider get image => widget.image;
  String? get title => widget.title;
  Future<Uint8List?> Function()? get bytes => widget.bytes;
  String? get name => widget.name;

  /// true — скопировано или сохранено.
  Future<bool> _act(BuildContext context, String what) async {
    final l10n = AppLocalizations.of(context);
    final b = await bytes?.call();
    if (b == null || b.isEmpty) {
      showInlineError(l10n.tr('error'));
      return false;
    }
    switch (what) {
      case 'copy':
        if (await ImageActions.copy(b, name: name)) return true;
        showInlineError(l10n.tr('error'));
      case 'save':
        final r = await ImageActions.save(b, name: name);
        if (r != null) showInlineNotice(l10n.tr('savedToDownloads').replaceAll('{name}', r.name), log: 'фото сохранено');
        return r != null;
      case 'share':
        await ImageActions.share(b, name: name);
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final close = MaterialLocalizations.of(context).closeButtonLabel;
    return Material(
      type: MaterialType.transparency,
      child: SafeArea(
        child: Stack(children: [
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => Navigator.of(context).pop(),
              child: InteractiveViewer(
                maxScale: 6,
                child: Center(
                  child: Semantics(
                    image: true,
                    label: title,
                    child: RotatedBox(
                      quarterTurns: _turns,
                      child: Image(image: limitDecode(image), fit: BoxFit.contain, gaplessPlayback: true),
                    ),
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            left: Space.xs,
            right: Space.l,
            top: Space.xs,
            child: Row(children: [
              IconButton(
                tooltip: close,
                color: Colors.white,
                icon: const Icon(AppIcons.close),
                onPressed: () => Navigator.of(context).pop(),
              ),
              Expanded(
                child: (title ?? '').isEmpty
                    ? const SizedBox.shrink()
                    : Text(title!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleMedium?.copyWith(color: Colors.white)),
              ),
              IconButton(
                tooltip: AppLocalizations.of(context).tr('imageRotate'),
                color: Colors.white,
                icon: const Icon(AppIcons.rotate_90_degrees_cw),
                onPressed: () => setState(() => _turns = (_turns + 1) % 4),
              ),
              // Копировать, сохранить, поделиться (1.8.12).
              if (bytes != null) ...[
                if (ImageActions.canCopy)
                  TickButton(
                    icon: AppIcons.content_copy,
                    color: Colors.white,
                    label: AppLocalizations.of(context).tr('copy'),
                    done: AppLocalizations.of(context).tr('copied'),
                    onPressed: () => _act(context, 'copy'),
                  ),
                TickButton(
                  icon: AppIcons.download,
                  color: Colors.white,
                  label: AppLocalizations.of(context).tr('save'),
                  onPressed: () => _act(context, 'save'),
                ),
                IconButton(
                  tooltip: AppLocalizations.of(context).tr('share'),
                  color: Colors.white,
                  icon: const Icon(AppIcons.share),
                  onPressed: () => _act(context, 'share'),
                ),
              ],
            ]),
          ),
        ]),
      ),
    );
  }
}
