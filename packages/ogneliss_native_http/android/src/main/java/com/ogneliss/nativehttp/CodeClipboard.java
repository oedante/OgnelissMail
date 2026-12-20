package com.ogneliss.nativehttp;

// «Копировать код» в уведомлении о письме (19.12.2026), канал
// ogneliss/code_clipboard.
//
// Кнопка уведомления без открытия приложения выполняется в отдельном фоновом
// движке (ActionBroadcastReceiver плагина flutter_local_notifications). Буфер
// обмена Flutter (Clipboard.setData) работает только при открытом окне:
// в фоновом движке его обработчика нет. Плагины пакетов Flutter подключает к
// каждому движку (как AvatarPainter и ConversationShortcuts) — поэтому здесь.
//
// Код помечается как чувствительные данные: Android 13+ не показывает его в
// подтверждении копирования и в истории буфера клавиатуры. Android 13+
// показывает своё подтверждение, раньше — короткий тост.

import android.content.ClipData;
import android.content.ClipboardManager;
import android.content.Context;
import android.os.Build;
import android.os.Handler;
import android.os.Looper;
import android.os.PersistableBundle;
import android.widget.Toast;

import androidx.annotation.NonNull;

import io.flutter.plugin.common.MethodCall;
import io.flutter.plugin.common.MethodChannel;

final class CodeClipboard implements MethodChannel.MethodCallHandler {
    static final String CHANNEL = "ogneliss/code_clipboard";

    // ClipDescription.EXTRA_IS_SENSITIVE (Android 13); раньше флажок
    // просто не читается.
    private static final String EXTRA_IS_SENSITIVE = "android.content.extra.IS_SENSITIVE";

    private static final Handler MAIN = new Handler(Looper.getMainLooper());

    private final Context context;

    CodeClipboard(Context context) {
        this.context = context.getApplicationContext();
    }

    @Override
    public void onMethodCall(@NonNull MethodCall call, @NonNull MethodChannel.Result result) {
        if (!"copy".equals(call.method)) {
            result.notImplemented();
            return;
        }
        final String text = call.argument("text");
        final String toast = call.argument("toast");
        if (text == null || text.isEmpty()) {
            result.success(false);
            return;
        }
        MAIN.post(() -> {
            boolean ok;
            try {
                final ClipboardManager cm = (ClipboardManager) context.getSystemService(Context.CLIPBOARD_SERVICE);
                final ClipData clip = ClipData.newPlainText("code", text);
                final PersistableBundle extras = new PersistableBundle();
                extras.putBoolean(EXTRA_IS_SENSITIVE, true);
                clip.getDescription().setExtras(extras);
                cm.setPrimaryClip(clip);
                if (Build.VERSION.SDK_INT < 33 && toast != null && !toast.isEmpty()) {
                    Toast.makeText(context, toast, Toast.LENGTH_SHORT).show();
                }
                ok = true;
            } catch (Exception e) {
                ok = false;
            }
            result.success(ok);
        });
    }
}
