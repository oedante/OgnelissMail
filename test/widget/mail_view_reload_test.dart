// Окно письма: «По ширине экрана» в первые секунды после открытия
// (02.01.2027, нашёл эмулятор). Замер, назначенный прежним показом, приходил
// во время перезагрузки, видел ещё старую страницу — и под письмом оставалось
// пустое поле. Окно браузера здесь ненастоящее: высоту страницы задаёт тест.
import 'dart:async';
import 'dart:typed_data';

import 'package:cupertino_ui/cupertino_ui.dart' show GlobalCupertinoLocalizations;
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_localizations/flutter_localizations.dart' show GlobalWidgetsLocalizations;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ogneliss/features/mail/widgets/mail_html_view.dart';
import 'package:ogneliss/l10n/app_localizations.dart';

class _Platform extends InAppWebViewPlatform {
  final _Page page = _Page();

  @override
  PlatformInAppWebViewWidget createPlatformInAppWebViewWidget(PlatformInAppWebViewWidgetCreationParams params) =>
      _View(params, page);
}

/// Страница: её высота и сколько раз её загружали.
class _Page extends PlatformInAppWebViewController {
  _Page() : super.implementation(const PlatformInAppWebViewControllerCreationParams(id: 0));

  int height = 800;
  int loads = 0;

  @override
  Future<int?> getContentHeight() async => height;
  @override
  Future<int?> getContentWidth() async => null;
  @override
  Future<void> loadData({
    required String data,
    String mimeType = 'text/html',
    String encoding = 'utf8',
    WebUri? baseUrl,
    WebUri? historyUrl,
    WebUri? allowingReadAccessTo,
    Uri? androidHistoryUrl,
    Uri? iosAllowingReadAccessTo,
  }) async => loads++;
  @override
  Future<void> scrollTo({required int x, required int y, bool animated = false}) async {}
  @override
  Future<Uint8List?> takeScreenshot({ScreenshotConfiguration? screenshotConfiguration}) async => null;
  @override
  void dispose({bool isKeepAlive = false}) {}
}

class _View extends PlatformInAppWebViewWidget {
  final _Page page;
  _View(super.params, this.page) : super.implementation();

  static late PlatformInAppWebViewWidgetCreationParams last;
  static Object? controller;

  @override
  Widget build(BuildContext context) {
    last = params;
    if (controller == null) {
      controller = params.controllerFromPlatform!(page);
      scheduleMicrotask(() => params.onWebViewCreated?.call(controller));
    }
    return const SizedBox.expand();
  }

  /// Страница загружена.
  static void stop() => last.onLoadStop?.call(controller, null);

  @override
  T controllerFromPlatform<T>(PlatformInAppWebViewController controller) => throw UnimplementedError();
  @override
  void dispose() {}
}

void main() {
  testWidgets('замер прежнего показа во время перезагрузки не принимается', (t) async {
    // Телефон: таблица 640 шире экрана.
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(380, 800);
    addTearDown(t.view.reset);
    final platform = _Platform();
    InAppWebViewPlatform.instance = platform;
    _View.controller = null;
    var height = 0.0;
    MailHtmlView.debugProbe = MailHtmlViewProbe(onLayout: (l) => height = l.height);
    addTearDown(() => MailHtmlView.debugProbe = null);
    final scale = MailScaleControl();
    addTearDown(scale.dispose);
    final rows = [
      for (var i = 0; i < 4; i++)
        '<tr><td width="160">Накладная $i</td><td width="160">15.01.2027</td><td width="160">100</td>'
            '<td width="160">Оплачена</td></tr>',
    ].join();
    final doc = MailHtmlDocument.build('<p>Сверка</p><table width="640">$rows</table>', allowRemoteImages: false);
    expect(doc.declaredWidth, 640);
    await t.pumpWidget(MaterialApp(
      locale: const Locale('ru'),
      localizationsDelegates: const [AppLocalizations.delegate, GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate, GlobalWidgetsLocalizations.delegate],
      supportedLocales: const [Locale('ru')],
      home: Scaffold(
        body: SingleChildScrollView(
          child: MailHtmlView(
            document: doc,
            allowRemoteImages: false,
            scaleControl: scale,
            pageColor: Colors.white,
            onLink: (_, _) {},
          ),
        ),
      ),
    ));
    await t.pump(const Duration(milliseconds: 50));
    _View.stop();
    for (var i = 0; i < 30; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(height, 800);

    // Через 3 с — «По ширине экрана»; страница ещё не сменилась, а на пятой
    // секунде приходит последний замер прежнего показа.
    expect(scale.action, MailScaleAction.fitToWidth);
    scale.run();
    await t.pump();
    final estimate = height;
    expect(estimate, lessThan(800));
    expect(platform.page.loads, 1);
    for (var i = 0; i < 29; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(height, estimate, reason: 'высота прежней страницы принята за высоту новой');

    // Новая страница загрузилась — её высота и есть высота окна.
    platform.page.height = 690;
    _View.stop();
    for (var i = 0; i < 10; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(height, 690);
    await t.pump(const Duration(seconds: 6));
    await t.pumpWidget(const SizedBox());
  });
}
