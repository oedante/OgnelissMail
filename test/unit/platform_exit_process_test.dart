// Журнал владельца 19.12.2026: в истории фоновой работы одно смахивание
// давало две записи «процесс завершён», а сбой — ещё и «завершилось само»:
// это завершался процесс WebView. В историю — только процесс приложения.

import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/core/platform/platform_diagnostics.dart';

void main() {
  test('история: процесс приложения — да, WebView и служебные — нет', () {
    expect(PlatformDiagnostics.isAppProcess({'process': 'com.example.mail'}), isTrue);
    // Старые записи без имени процесса — как раньше, в историю.
    expect(PlatformDiagnostics.isAppProcess({'process': ''}), isTrue);
    expect(PlatformDiagnostics.isAppProcess(<String, dynamic>{}), isTrue);
    expect(
      PlatformDiagnostics.isAppProcess({
        'process': 'com.google.android.webview:sandboxed_process0:'
            'org.chromium.content.app.SandboxedProcessService0:0',
      }),
      isFalse,
    );
    expect(PlatformDiagnostics.isAppProcess({'process': 'com.example.mail:restart'}), isFalse);
  });
}
